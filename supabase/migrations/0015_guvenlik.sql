-- Saldırı denemelerinde bulunan açıklar.

-- Yazışma işlemleri kişi başına sıraya girer ve dakikada 30'da durur (mesaj, soru, buluşma önerisi birlikte).
create function private.my_turn_to_write(u uuid) returns void language plpgsql as
$$ begin
     perform pg_advisory_xact_lock(hashtextextended('yaz' || u::text, 0));
     if (select count(*) from private.messages where sender = u and created_at > now() - interval '1 minute') >= 30 then perform private.fail('rate_limit'); end if;
   end $$;

-- Onay pozu artık 16 birleşim: çalıntı bir fotoğrafın istenen poza denk gelmesi çok zor.
alter table private.verifications drop constraint verifications_gesture_check;
alter table private.verifications add constraint verifications_gesture_check check (gesture between 0 and 15);

-- Depoya yükleme: yalnızca kendi klasörü, yalnızca yeni ad. Profilde, onayda ya da açık şikayette geçen bir
-- fotoğrafın dosyası silinip aynı adla başkasıyla değiştirilemez. Günde 200 dosya; yasaklı yükleyemez.
create function public.upload_ok(p_bucket text, p_name text) returns boolean language sql stable security definer set search_path = '' as
$$ select p_name ~ ('^' || auth.uid()::text || '/[A-Za-z0-9_-]{8,64}\.jpg$')
     and not exists (select 1 from private.profiles where id = auth.uid() and banned_at is not null)
     and (select count(*) from storage.objects o where o.bucket_id = p_bucket and o.name like auth.uid()::text || '/%' and o.created_at > now() - interval '24 hours')
         < case p_bucket when 'dogrulama' then 10 else 200 end
     and not exists (select 1 from (select regexp_replace(p_name, '_k\.jpg$', '.jpg') f) x
           where exists (select 1 from private.profile_photos where path = x.f) or exists (select 1 from private.venue_photos where path = x.f)
              or exists (select 1 from private.verifications v where v.user_id = auth.uid() and (v.path = x.f or x.f = any (v.photos)))
              or exists (select 1 from private.reports r where r.target_user = auth.uid() and r.status = 'open' and (r.evidence->>'path' = x.f or r.evidence->'photos' ? x.f))) $$;
revoke all on function public.upload_ok(text, text) from public, anon, authenticated;
grant execute on function public.upload_ok(text, text) to authenticated;
drop policy "kendi klasorune yukle" on storage.objects;
create policy "kendi klasorune yukle" on storage.objects for insert to authenticated with check (bucket_id = 'photos' and public.upload_ok(bucket_id, name));
drop policy "onay cekimini yukle" on storage.objects;
create policy "onay cekimini yukle" on storage.objects for insert to authenticated with check (bucket_id = 'dogrulama' and public.upload_ok(bucket_id, name));

create or replace function public.send_message(p_match uuid, p_body text, p_nonce uuid default null) returns jsonb language plpgsql security definer set search_path = '' as
$$ declare me private.presence := private.require_city(); m private.matches; g private.messages; begin
     m := private.my_match(me.user_id, p_match);
     -- Aynı mesaj yeniden denenirse (yanıt yolda kaybolduysa) ikinci kez yazılmaz.
     if p_nonce is not null then
       select * into g from private.messages where sender = me.user_id and nonce = p_nonce;
       if found then return private.message_json(g, me.user_id); end if;
     end if;
     p_body := btrim(p_body, E' \n\t');
     if p_body is null or char_length(p_body) not between 1 and 1000 then perform private.fail('bad_message'); end if;
     perform private.my_turn_to_write(me.user_id);
     insert into private.messages (match_id, sender, body, nonce) values (m.id, me.user_id, p_body, p_nonce)
       on conflict (sender, nonce) do update set nonce = excluded.nonce returning * into g;
     return private.message_json(g, me.user_id);
   end $$;

create or replace function public.ask_question(p_match uuid, p_question text, p_answer text) returns jsonb language plpgsql security definer set search_path = '' as
$$ declare me private.presence := private.require_city(); m private.matches; g private.messages; begin
     m := private.my_match(me.user_id, p_match);
     perform private.my_turn_to_write(me.user_id);
     p_question := btrim(p_question, E' \n\t'); p_answer := btrim(p_answer, E' \n\t');
     if p_question is null or char_length(p_question) not between 5 and 140 then perform private.fail('bad_question'); end if;
     if p_answer is null or char_length(p_answer) not between 1 and 200 then perform private.fail('bad_reply'); end if;
     select x.* into g from private.messages x where x.match_id = m.id and x.sender = me.user_id and x.kind = 'question' and not x.hidden and x.body = p_question
        and x.created_at > now() - interval '10 minutes' order by x.id desc limit 1;
     if found then return private.message_json(g, me.user_id); end if;
     -- Yanıtlanmamış soru yığılmasın: aynı anda en fazla bir açık soru.
     if exists (select 1 from private.messages x where x.match_id = m.id and x.sender = me.user_id and x.kind = 'question' and not x.hidden
                  and (select count(*) from private.message_answers a where a.message_id = x.id) < 2) then perform private.fail('question_open'); end if;
     insert into private.messages (match_id, sender, body, kind) values (m.id, me.user_id, p_question, 'question') returning * into g;
     insert into private.message_answers values (g.id, me.user_id, p_answer);
     return private.message_json(g, me.user_id);
   end $$;

create or replace function public.propose_meetup(p_match uuid, p_venue uuid, p_at timestamptz) returns jsonb language plpgsql security definer set search_path = '' as
$$ declare me private.presence := private.require_city(); m private.matches; v private.venues; g private.messages; begin
     m := private.my_match(me.user_id, p_match);
     perform private.my_turn_to_write(me.user_id);
     select * into v from private.venues where id = p_venue and city_id = me.city_id and not hidden;
     if not found then perform private.fail('not_found'); end if;
     if p_at is null or p_at < now() - interval '5 minutes' or p_at > now() + interval '30 days' then perform private.fail('bad_time'); end if;
     -- Aynı yer ve saat için açık öneri varsa o döner: yeniden deneme ikinci kart açmaz.
     select x.* into g from private.messages x join private.meetups t on t.message_id = x.id
      where x.match_id = m.id and x.sender = me.user_id and t.status = 'open' and t.venue_id = v.id and t.starts_at = p_at limit 1;
     if found then return private.message_json(g, me.user_id); end if;
     if (select count(*) from private.messages x join private.meetups t on t.message_id = x.id
          where x.match_id = m.id and x.sender = me.user_id and t.status = 'open' and t.starts_at > now()) >= 3 then perform private.fail('too_many_meetups'); end if;
     insert into private.messages (match_id, sender, body, kind) values (m.id, me.user_id, 'Buluşma önerisi: ' || v.name, 'meetup') returning * into g;
     insert into private.meetups (message_id, venue_id, starts_at) values (g.id, v.id, p_at);
     return private.message_json(g, me.user_id);
   end $$;

create or replace function public.swipe(p_to uuid, p_like boolean, p_note text default null) returns jsonb language plpgsql security definer set search_path = '' as
$$ declare me private.presence := private.require_city(); m private.matches; x uuid; y uuid; mutual boolean; begin
     if p_to = me.user_id or p_like is null then perform private.fail('not_found'); end if;
     if private.is_blocked(me.user_id, p_to) or not exists (
          select 1 from private.presence s join private.profiles p on p.id = s.user_id
           where s.user_id = p_to and s.city_id = me.city_id and p.banned_at is null) then
       perform private.fail('not_found');
     end if;
     p_note := nullif(btrim(regexp_replace(p_note, '\s+', ' ', 'g')), '');
     if char_length(p_note) > 140 then perform private.fail('bad_note'); end if;
     -- Aynı kişinin eşzamanlı istekleri sıraya girer; günlük sınır böyle aşılamaz.
     perform pg_advisory_xact_lock(hashtextextended('yaz' || me.user_id::text, 0));
     if p_like and (select count(*) from private.swipes where from_id = me.user_id and liked
                     and created_at > now() - interval '24 hours') >= 100 then perform private.fail('like_limit'); end if;

     x := least(me.user_id, p_to); y := greatest(me.user_id, p_to);
     -- İki kişi aynı anda beğenirse eşleşme kaçmasın.
     perform pg_advisory_xact_lock(hashtextextended(x::text || y::text, 0));
     select * into m from private.matches where a = x and b = y;
     if found then
       return jsonb_build_object('matched', m.ended_at is null, 'match_id', case when m.ended_at is null then m.id end);
     end if;
     insert into private.swipes (from_id, to_id, liked, note) values (me.user_id, p_to, p_like, case when p_like then p_note end)
       on conflict (from_id, to_id) do update set liked = excluded.liked, note = excluded.note, created_at = now();
     mutual := p_like and exists (select 1 from private.swipes where from_id = p_to and to_id = me.user_id and liked);
     if not mutual then return jsonb_build_object('matched', false, 'match_id', null); end if;
     insert into private.matches (a, b) values (x, y) returning * into m;
     -- Beğeniye eklenen notlar ancak eşleşince, ilk mesaj olarak ulaşır; eşleşme yoksa kimse görmez.
     insert into private.messages (match_id, sender, body)
       select m.id, w.from_id, w.note from private.swipes w
        where w.note is not null and ((w.from_id = x and w.to_id = y) or (w.from_id = y and w.to_id = x)) order by w.created_at;
     update private.swipes set note = null where note is not null and ((from_id = x and to_id = y) or (from_id = y and to_id = x));
     return jsonb_build_object('matched', true, 'match_id', m.id);
   end $$;

create or replace function public.person(p_user uuid) returns jsonb language plpgsql stable security definer set search_path = '' as
$$ declare me private.presence := private.require_city(); p private.profiles; o private.presence; m private.matches; prox jsonb; begin
     select * into p from private.profiles where id = p_user and banned_at is null;
     if not found or private.is_blocked(me.user_id, p_user) then perform private.fail('not_found'); end if;
     select * into o from private.presence where user_id = p_user;
     select * into m from private.matches where a = least(me.user_id, p_user) and b = greatest(me.user_id, p_user) and ended_at is null;
     if p_user <> me.user_id and m.id is null and o.city_id is distinct from me.city_id then perform private.fail('not_found'); end if;
     -- Başka şehirdeki eşleşmenin yakınlığı söylenmez.
     -- Mola veren ve gizli gezinen, keşfette görünmediği kişiye uzaklığını da göstermez.
     if p_user <> me.user_id and o.city_id = me.city_id and (p.visibility = 'open' or (p.visibility = 'liked_only'
          and exists (select 1 from private.swipes w where w.from_id = p_user and w.to_id = me.user_id and w.liked))) then
       prox := private.proximity(me, private.active_checkin(me.user_id), p_user);
     end if;
     return private.details_json(p, me.user_id) || jsonb_build_object('id', p.id, 'name', p.name, 'age', private.age(p.birth_date), 'bio', p.bio,
       'photos', private.photo_list(p.id), 'proximity', prox->>'label', 'close', coalesce((prox->>'rank')::int < 2, false),
       'me', p_user = me.user_id, 'match_id', m.id,
       'liked', exists (select 1 from private.swipes where from_id = me.user_id and to_id = p_user and liked),
       -- Eşleşmesi kaldırılmış kişi yeniden beğenilemez.
       'can_like', p_user <> me.user_id and o.city_id = me.city_id
                   and not exists (select 1 from private.matches where a = least(me.user_id, p_user) and b = greatest(me.user_id, p_user)));
   end $$;

create or replace function public.venue(p_id uuid) returns jsonb language plpgsql stable security definer set search_path = '' as
$$ declare me private.presence := private.require_city(); v private.venues; here_now boolean; begin
     select * into v from private.venues where id = p_id and city_id = me.city_id and not hidden;
     if not found then perform private.fail('not_found'); end if;
     -- Şu an mekânda kimlerin olduğunu yalnızca orada check-in yapmış olanlar görür.
     here_now := coalesce((private.active_checkin(me.user_id)).venue_id = v.id, false);
     return private.venue_json(v, me) || jsonb_build_object(
       'here_now', here_now, 'hours', private.busy_hours(v.id),
       'photos', (select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'path', x.path, 'user_id', x.user_id)), '[]') from (
          select vp.id, vp.path, c.user_id from private.venue_photos vp join private.checkins c on c.id = vp.checkin_id
           join private.profiles pr on pr.id = c.user_id
           where c.venue_id = v.id and not vp.hidden and pr.banned_at is null and not private.is_blocked(me.user_id, c.user_id)
            -- Fotoğraf da check-in kuralına uyar: sürerken yalnızca oradakiler görür, gizleyeninki hiç görünmez.
            and (c.user_id = me.user_id or (not pr.hide_checkins and (c.expires_at <= now() or here_now)))
           order by vp.id desc limit 30) x),
       'checkins', (select coalesce(jsonb_agg(x.j order by x.created_at desc), '[]') from (
          select c.created_at, jsonb_build_object('id', c.id, 'user_id', c.user_id, 'name', pr.name,
             'rating', c.rating, 'comment', case when c.comment_hidden then null else c.comment end,
             'active', c.expires_at > now(),
             'days_ago', (now()::date - c.created_at::date)) j
            from private.checkins c join private.profiles pr on pr.id = c.user_id
           where c.venue_id = v.id and pr.banned_at is null and not private.is_blocked(me.user_id, c.user_id)
             and (c.user_id = me.user_id or (not pr.hide_checkins and (c.expires_at <= now() or here_now)))
           order by c.created_at desc limit 20) x));
   end $$;

create or replace function public.save_profile(p_name text, p_birth_date date, p_bio text, p_photos text[], p_accept_terms boolean)
returns jsonb language plpgsql security definer set search_path = '' as
$$ declare u uuid := auth.uid(); old private.profiles; mail text; begin
     if u is null then perform private.fail('not_signed_in'); end if;
     p_name := btrim(regexp_replace(p_name, '\s+', ' ', 'g')); p_bio := btrim(p_bio);
     if p_name is null or char_length(p_name) not between 2 and 30 then perform private.fail('bad_name'); end if;
     -- Görünmeyen ya da yazı yönünü çeviren karakterle ve yetkiliymiş gibi görünen adla kandırmaca olmasın.
     if p_name ~ E'[\u200B-\u200F\u202A-\u202E\u2060-\u2069\uFEFF]' or regexp_replace(p_name, '[[:space:][:digit:][:punct:]]', '', 'g') = '' then perform private.fail('bad_name'); end if;
     if lower(p_name) ~ '(semtda[sş]|moderat[oö]r|y[oö]netici|destek ekibi|\madmin\M)' then perform private.fail('reserved_name'); end if;
     if private.has_contact(p_name) or private.has_contact(p_bio) then perform private.fail('no_contact_public'); end if;
     if p_bio is null or char_length(p_bio) not between 10 and 300 then perform private.fail('bad_bio'); end if;
     if coalesce(cardinality(p_photos), 0) not between 1 and 6 then perform private.fail('photo_required'); end if;
     if not private.valid_paths(u, p_photos) then perform private.fail('bad_photo'); end if;

     select * into old from private.profiles where id = u for update;
     if found then
       if old.banned_at is not null then perform private.fail('banned'); end if;
       -- Doğum tarihi sonradan değiştirilemez; yaş kuralı böyle aşılamaz.
       update private.profiles set name = p_name, bio = p_bio where id = u;
     else
       if p_accept_terms is not true then perform private.fail('terms_required'); end if;
       if p_birth_date is null or p_birth_date < date '1900-01-01' then perform private.fail('bad_birth_date'); end if;
       if private.age(p_birth_date) < 18 then perform private.fail('underage'); end if;
       select email into mail from auth.users where id = u;
       if exists (select 1 from private.banned_emails where email_hash = private.email_hash(mail)) then perform private.fail('banned'); end if;
       insert into private.profiles (id, name, birth_date, bio) values (u, p_name, p_birth_date, p_bio);
     end if;

     delete from private.reports where created_at < now() - interval '12 months';
     -- Moderatörün kaldırdığı fotoğraf aynı yolla geri gelemez.
     if exists (select 1 from private.profile_photos where user_id = u and hidden and path = any (p_photos)) then
       perform private.fail('bad_photo');
     end if;
     delete from private.profile_photos where user_id = u and not hidden;
     insert into private.profile_photos (user_id, path, position)
       select u, x.path, x.n from unnest(p_photos) with ordinality x(path, n);
     return public.me();
   end $$;

create or replace function public.save_details(p_job text, p_intent text, p_interests text[], p_prompts jsonb, p_venues uuid[]) returns jsonb
language plpgsql security definer set search_path = '' as
$$ declare u uuid := private.require_user(); clean jsonb; begin
     p_job := nullif(btrim(regexp_replace(p_job, '\s+', ' ', 'g')), '');
     if char_length(p_job) not between 2 and 40 then perform private.fail('bad_job'); end if;
     if p_intent is not null and p_intent not in ('arkadas','sohbet','etkinlik','iliski','bakalim') then perform private.fail('bad_details'); end if;
     p_interests := coalesce(p_interests, '{}');
     if cardinality(p_interests) > 6 or not p_interests <@ private.interest_keys()
        or (select count(distinct x) from unnest(p_interests) x) <> cardinality(p_interests) then perform private.fail('bad_details'); end if;
     if jsonb_typeof(coalesce(p_prompts, '[]')) <> 'array' or jsonb_array_length(coalesce(p_prompts, '[]')) > 2 then perform private.fail('bad_details'); end if;
     select coalesce(jsonb_agg(jsonb_build_object('q', x->>'q', 'a', btrim(regexp_replace(x->>'a', '\s+', ' ', 'g'))) order by n), '[]') into clean
       from jsonb_array_elements(coalesce(p_prompts, '[]')) with ordinality t(x, n);
     if exists (select 1 from jsonb_array_elements(clean) x where x->>'q' is null
                 or x->>'q' not in ('pazar','kose','sor','guldur','kesif','onsuz') or x->>'a' is null or char_length(x->>'a') not between 3 and 120) then
       perform private.fail('bad_answer');
     end if;
     if (select count(distinct x->>'q') from jsonb_array_elements(clean) x) <> jsonb_array_length(clean) then perform private.fail('bad_details'); end if;
     if private.has_contact(p_job) or exists (select 1 from jsonb_array_elements(clean) x where private.has_contact(x->>'a')) then perform private.fail('no_contact_public'); end if;
     if cardinality(p_venues) > 3 then perform private.fail('bad_details'); end if;
     update private.profiles set job = p_job, intent = p_intent, interests = p_interests, prompts = clean where id = u;
     delete from private.favorite_venues where user_id = u;
     -- Hiç gitmediği yeri favori gösteremez.
     insert into private.favorite_venues (user_id, venue_id, position)
       select u, x.v, min(x.n) from unnest(coalesce(p_venues, '{}')) with ordinality x(v, n)
        where exists (select 1 from private.checkins c where c.user_id = u and c.venue_id = x.v) group by x.v;
     return public.me();
   end $$;

create or replace function public.check_in_venue(p_venue uuid, p_lat float8, p_lon float8, p_accuracy float8, p_mocked boolean,
                                      p_rating int default null, p_comment text default null, p_photos text[] default '{}')
returns jsonb language plpgsql security definer set search_path = '' as
$$ declare me private.presence; v private.venues; cid uuid; begin
     me := private.locate(p_lat, p_lon, p_accuracy, p_mocked);
     if me.city_id is null then perform private.fail('outside_city'); end if;
     select * into v from private.venues where id = p_venue and city_id = me.city_id and not hidden;
     if not found then perform private.fail('not_found'); end if;
     if private.distance_m(me.lat, me.lon, v.lat, v.lon) > v.radius_m then perform private.fail('not_at_venue'); end if;
     if p_rating is not null and p_rating not between 1 and 5 then perform private.fail('bad_rating'); end if;
     if char_length(p_comment) > 280 then perform private.fail('bad_comment'); end if;
     if private.has_contact(p_comment) then perform private.fail('no_contact_public'); end if;
     if coalesce(cardinality(p_photos), 0) > 3 then perform private.fail('too_many_photos'); end if;
     if not private.valid_paths(me.user_id, p_photos) then perform private.fail('bad_photo'); end if;
     cid := private.new_checkin(me, v.id, v.neighborhood_id, p_rating, p_comment);
     insert into private.venue_photos (checkin_id, path) select cid, x from unnest(p_photos) x;
     return public.me();
   end $$;

create or replace function public.add_venue(p_name text, p_category text, p_lat float8, p_lon float8, p_accuracy float8, p_mocked boolean)
returns jsonb language plpgsql security definer set search_path = '' as
$$ declare me private.presence; v private.venues; begin
     me := private.locate(p_lat, p_lon, p_accuracy, p_mocked);
     if me.city_id is null then perform private.fail('outside_city'); end if;
     p_name := btrim(regexp_replace(p_name, '\s+', ' ', 'g'));
     if p_name is null or char_length(p_name) not between 2 and 80 then perform private.fail('bad_name'); end if;
     if private.has_contact(p_name) then perform private.fail('no_contact_public'); end if;
     -- Okul, hastane, ibadethane, konut bilerek yok: kişilerin hassas bilgisini açığa çıkarır.
     if p_category is null or p_category not in ('kafe','restoran','bar','park','spor','kultur','alisveris','diger') then
       perform private.fail('bad_category');
     end if;
     select * into v from private.venues where city_id = me.city_id and not hidden and lower(name) = lower(p_name)
        and private.distance_m(me.lat, me.lon, lat, lon) < 150 limit 1;
     if not found then
       if (select count(*) from private.venues where created_by = me.user_id and created_at > now() - interval '24 hours') >= 5 then
         perform private.fail('rate_limit');
       end if;
       insert into private.venues (city_id, neighborhood_id, name, category, lat, lon, created_by)
         values (me.city_id, me.neighborhood_id, p_name, p_category, me.lat, me.lon, me.user_id) returning * into v;
     end if;
     return private.venue_json(v, me);
   end $$;

create or replace function public.report(p_kind text, p_target text, p_reason text, p_details text default null)
returns void language plpgsql security definer set search_path = '' as
$$ declare u uuid := private.require_user(); who uuid; ev jsonb; reporters int; begin
     if p_reason is null or p_reason not in ('taciz','cinsel','yas','sahte','nefret','spam','diger') then perform private.fail('bad_reason'); end if;
     if char_length(p_details) > 500 then perform private.fail('bad_details'); end if;
     if (select count(*) from private.reports where reporter = u and created_at > now() - interval '24 hours') >= 30 then
       perform private.fail('rate_limit');
     end if;
     begin
       case p_kind
         when 'user' then
           select id, jsonb_build_object('name', name, 'bio', bio, 'photos', private.photo_list(id), 'job', job, 'status', status,
                    'answers', (select string_agg(x->>'a', ' / ') from jsonb_array_elements(prompts) x))
             into who, ev from private.profiles where id = p_target::uuid;
         when 'venue' then
           select created_by, jsonb_build_object('name', name) into who, ev from private.venues where id = p_target::uuid;
         when 'venue_photo' then
           select c.user_id, jsonb_build_object('path', vp.path) into who, ev
             from private.venue_photos vp join private.checkins c on c.id = vp.checkin_id where vp.id = p_target::bigint;
         when 'comment' then
           select user_id, jsonb_build_object('comment', comment) into who, ev from private.checkins where id = p_target::uuid;
         when 'message' then
           -- Yalnızca kendi sohbetindeki, karşı tarafın yazdığı mesaj şikayet edilebilir.
           -- Soru oyununda karşı tarafın cevabı da (açıldıysa) şikayet edilebilir ve kanıta girer.
           select o.id, jsonb_build_object('body', concat_ws(' / ', case when g.sender = u then 'Soru: ' || g.body else coalesce(g.unsent_body, g.body) end,
                    (select 'Cevap: ' || x.body from private.message_answers x where x.message_id = g.id and x.user_id = o.id
                        and exists (select 1 from private.message_answers y where y.message_id = g.id and y.user_id = u))))
             into who, ev
             from private.messages g join private.matches m on m.id = g.match_id, lateral (select case when m.a = u then m.b else m.a end) o(id)
            where g.id = p_target::bigint and u in (m.a, m.b)
              and (g.sender <> u or (g.kind = 'question' and (select count(*) from private.message_answers x where x.message_id = g.id) = 2));
         when 'city_message' then
           -- Yalnızca bulunduğu şehrin sohbetindeki, başkasının yazdığı mesaj.
           select g.sender, jsonb_build_object('body', g.body) into who, ev
             from private.city_messages g join private.presence s on s.user_id = u and s.city_id = g.city_id
            where g.id = p_target::bigint and g.sender <> u;
         else null;
       end case;
     exception when invalid_text_representation or numeric_value_out_of_range then ev := null;
     end;
     if ev is null then perform private.fail('not_found'); end if;

     -- Gizlilik metnindeki söz: şikayetler en fazla 12 ay saklanır.
     delete from private.reports where created_at < now() - interval '12 months';
     insert into private.reports (reporter, kind, target_id, target_user, reason, details, evidence)
       values (u, p_kind, p_target, who, p_reason, nullif(btrim(p_details), ''), ev)
       on conflict do nothing;

     -- Üç farklı kişinin şikayet ettiği içerik, moderatör bakana kadar gizlenir.
     select count(distinct reporter) into reporters from private.reports
      where kind = p_kind and target_id = p_target and status = 'open';
     if reporters >= 3 then
       if p_kind = 'venue' then update private.venues set hidden = true where id = p_target::uuid and created_by is not null;   -- haritadan gelen yer topluca şikayetle silinemez, moderatör bakar
       elsif p_kind = 'venue_photo' then update private.venue_photos set hidden = true where id = p_target::bigint;
       elsif p_kind = 'comment' then update private.checkins set comment_hidden = true where id = p_target::uuid;
       elsif p_kind = 'city_message' then update private.city_messages set hidden = true where id = p_target::bigint;
       end if;
     end if;
   end $$;

create or replace function public.mod_resolve(p_report bigint, p_action text) returns jsonb
language plpgsql security definer set search_path = '' as
$$ declare r private.reports; paths jsonb := '[]'; begin
     if not public.is_moderator() then perform private.fail('forbidden'); end if;
     select * into r from private.reports where id = p_report and status = 'open' for update;
     if not found then perform private.fail('not_found'); end if;
     if p_action = 'dismiss' then
       if r.kind = 'venue' then update private.venues set hidden = false where id = r.target_id::uuid;
       elsif r.kind = 'venue_photo' then update private.venue_photos set hidden = false where id = r.target_id::bigint;
       elsif r.kind = 'comment' then update private.checkins set comment_hidden = false where id = r.target_id::uuid;
       elsif r.kind = 'city_message' then update private.city_messages set hidden = false where id = r.target_id::bigint;
       end if;
     elsif p_action = 'remove' then
       if r.kind = 'venue' then update private.venues set hidden = true where id = r.target_id::uuid;
       elsif r.kind = 'venue_photo' then
         update private.venue_photos set hidden = true where id = r.target_id::bigint;
         paths := jsonb_build_array(r.evidence->>'path');
       elsif r.kind = 'comment' then update private.checkins set comment_hidden = true where id = r.target_id::uuid;
       elsif r.kind = 'message' then update private.messages set hidden = true, rev = nextval('private.message_rev') where id = r.target_id::bigint;
       elsif r.kind = 'city_message' then update private.city_messages set hidden = true where id = r.target_id::bigint;
       elsif r.kind = 'user' then
         update private.profile_photos set hidden = true where user_id = r.target_user and r.evidence->'photos' ? path;
         update private.profiles set job = null, status = null, status_until = null, prompts = '[]',
              bio = case when bio = r.evidence->>'bio' then 'Tanıtım yazısı kaldırıldı.' else bio end where id = r.target_user;
         paths := coalesce(r.evidence->'photos', '[]');
       end if;
     elsif p_action = 'ban' then
       if r.target_user is null then perform private.fail('not_found'); end if;
       select coalesce(jsonb_agg(path), '[]') into paths from (
         select path from private.profile_photos where user_id = r.target_user
         union all select vp.path from private.venue_photos vp join private.checkins c on c.id = vp.checkin_id where c.user_id = r.target_user) x;
       update private.profiles set banned_at = now() where id = r.target_user;
       update private.checkins set expires_at = now() where user_id = r.target_user and expires_at > now();
       insert into private.banned_emails (email_hash) select private.email_hash(email) from auth.users where id = r.target_user on conflict do nothing;
     else perform private.fail('bad_action');
     end if;
     -- İçeriği kaldırılan kişi nedenini bilir; kimin şikayet ettiği söylenmez.
     if p_action = 'remove' and r.target_user is not null then insert into private.notices (user_id, kind, reason) values (r.target_user, r.kind, r.reason); end if;
     update private.reports set resolved_by = auth.uid(), resolved_at = now(),
            status = case p_action when 'dismiss' then 'dismissed' when 'remove' then 'removed' else 'banned' end
      where status = 'open' and kind = r.kind and target_id = r.target_id;
     return paths;
   end $$;

create or replace function public.is_moderator() returns boolean language sql stable security definer set search_path = '' as
$$ select exists (select 1 from private.moderators m join private.profiles p on p.id = m.user_id where m.user_id = auth.uid() and p.banned_at is null) $$;

create or replace function private.message_json(g private.messages, me uuid) returns jsonb language sql stable as
$$ select jsonb_build_object('id', g.id, 'rev', g.rev, 'mine', g.sender = me, 'kind', g.kind, 'at', g.created_at,
     'body', case when g.hidden then 'Mesaj kaldırıldı' else g.body end, 'gone', g.hidden or g.unsent_at is not null,
     'my_reaction', (select emoji from private.message_reactions where message_id = g.id and user_id = me),
     'their_reaction', (select emoji from private.message_reactions where message_id = g.id and user_id <> me),
     'meetup', (select jsonb_build_object('venue_id', v.id, 'venue', v.name, 'category', v.category, 'neighborhood', n.name, 'lat', round(v.lat::numeric, 5), 'lon', round(v.lon::numeric, 5), 'starts_at', t.starts_at, 'status', t.status)
                  from private.meetups t join private.venues v on v.id = t.venue_id left join private.neighborhoods n on n.id = v.neighborhood_id where t.message_id = g.id and not g.hidden),
     'question', case when g.kind = 'question' and not g.hidden then (
        select jsonb_build_object('mine', max(a.body) filter (where a.user_id = me), 'answered', count(*) filter (where a.user_id <> me) > 0,
                                  'theirs', case when count(*) = 2 then max(a.body) filter (where a.user_id <> me) end)
          from private.message_answers a where a.message_id = g.id) end) $$;

create or replace function public.start_verification() returns jsonb language plpgsql security definer set search_path = '' as
$$ declare u uuid := private.require_user(); v private.verifications; begin
     if not exists (select 1 from private.moderators) then perform private.fail('not_found'); end if;
     select * into v from private.verifications where user_id = u for update;
     if v.status = 'pending' or private.is_verified(u) then perform private.fail('not_found'); end if;
     if v.tries >= 5 and v.created_at > now() - interval '24 hours' then perform private.fail('rate_limit'); end if;
     insert into private.verifications (user_id, gesture) values (u, floor(random() * 16))
       on conflict (user_id) do update set status = 'started', gesture = excluded.gesture, photos = '{}', decided_at = null,
         tries = case when private.verifications.created_at > now() - interval '24 hours' then private.verifications.tries + 1 else 1 end, created_at = now()
       returning * into v;
     return jsonb_build_object('gesture', v.gesture);
   end $$;

create or replace function public.export_me() returns jsonb language plpgsql stable security definer set search_path = '' as
$$ declare u uuid := auth.uid(); begin
     if u is null then perform private.fail('not_signed_in'); end if;
     return jsonb_build_object('tarih', now(),
       'hesap', (select jsonb_build_object('eposta', email, 'acilis', created_at) from auth.users where id = u),
       'profil', (select to_jsonb(p) - 'id' from private.profiles p where id = u),
       'fotograflar', (select coalesce(jsonb_agg(path order by position), '[]') from private.profile_photos where user_id = u),
       'son_konum', (select jsonb_build_object('enlem', lat, 'boylam', lon, 'zaman', updated_at) from private.presence where user_id = u),
       'checkinler', (select coalesce(jsonb_agg(jsonb_build_object('yer', coalesce(v.name, n.name), 'zaman', c.created_at, 'puan', c.rating, 'yorum', c.comment) order by c.created_at), '[]')
                        from private.checkins c left join private.venues v on v.id = c.venue_id left join private.neighborhoods n on n.id = c.neighborhood_id where c.user_id = u),
       'kaydedilen_mekanlar', (select coalesce(jsonb_agg(v.name), '[]') from private.saved_venues s join private.venues v on v.id = s.venue_id where s.user_id = u),
       'gonderdigin_mesajlar', (select coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object('metin', body, 'geri_alinan_metin', unsent_body, 'zaman', created_at)) order by id), '[]') from private.messages where sender = u),
       'begeni_notlarin', (select coalesce(jsonb_agg(note), '[]') from private.swipes where from_id = u and note is not null),
       'tepkilerin', (select coalesce(jsonb_agg(emoji), '[]') from private.message_reactions where user_id = u),
       'favori_mekanlarin', (select coalesce(jsonb_agg(v.name order by f.position), '[]') from private.favorite_venues f join private.venues v on v.id = f.venue_id where f.user_id = u),
       'ekledigin_mekanlar', (select coalesce(jsonb_agg(name), '[]') from private.venues where created_by = u),
       'mekan_fotograflarin', (select coalesce(jsonb_agg(x.path), '[]') from private.venue_photos x join private.checkins c on c.id = x.checkin_id where c.user_id = u),
       'kaldirilan_iceriklerin', (select coalesce(jsonb_agg(jsonb_build_object('tur', kind, 'neden', reason, 'zaman', created_at)), '[]') from private.notices where user_id = u),
       'soru_cevaplarin', (select coalesce(jsonb_agg(jsonb_build_object('soru', g.body, 'cevap', a.body, 'zaman', g.created_at) order by g.id), '[]') from private.message_answers a join private.messages g on g.id = a.message_id where a.user_id = u),
       'fotograf_onayi', (select jsonb_build_object('durum', status, 'zaman', created_at) from private.verifications where user_id = u),
       'sehir_mesajlari', (select coalesce(jsonb_agg(jsonb_build_object('metin', body, 'zaman', created_at) order by id), '[]') from private.city_messages where sender = u),
       'begeni_sayisi', (select count(*) from private.swipes where from_id = u and liked),
       'eslesme_sayisi', (select count(*) from private.matches where u in (a, b)),
       'engellediklerin', (select count(*) from private.blocks where blocker = u),
       'yaptigin_sikayetler', (select coalesce(jsonb_agg(jsonb_build_object('tur', kind, 'sebep', reason, 'zaman', created_at)), '[]') from private.reports where reporter = u));
   end $$;
