-- İşletme: hesap kapatma ve içerik kaldırma kararına itiraz, yardım ve hata kayıtları, şehir bekleme listesi,
-- uygulama kapalıyken bildirim (Firebase'siz) ve yönetim özeti.

-- min_app: bundan eski sürümler "güncelle" ekranı görür.  Örnek: update private.settings set value = '25' where key = 'min_app';
create table private.settings (key text primary key, value jsonb not null);
insert into private.settings values ('min_app', '0');

-- ───────────── İtiraz ─────────────

alter table private.notices add column note text;
create table private.appeals (
  id          bigint generated always as identity primary key,
  user_id     uuid not null references private.profiles on delete cascade,
  notice_id   bigint unique references private.notices on delete cascade,     -- boşsa hesap kapatmaya itiraz
  body        text not null check (char_length(body) between 10 and 1000),
  created_at  timestamptz not null default now(),
  decided_at  timestamptz,
  decided_by  uuid,
  accepted    boolean,
  answer      text check (char_length(answer) <= 500)
);
create unique index appeals_ban_once on private.appeals (user_id) where notice_id is null and decided_at is null;

-- Kapatılan hesap da itiraz edebilir; o yüzden require_user kullanılmaz.
create function public.appeal(p_text text, p_notice bigint default null) returns void language plpgsql security definer set search_path = '' as
$$ declare u uuid := auth.uid(); p private.profiles; begin
     if u is null then perform private.fail('not_signed_in'); end if;
     select * into p from private.profiles where id = u for update;
     if not found then perform private.fail('no_profile'); end if;
     if p_text is null or char_length(btrim(p_text)) not between 10 and 1000 then perform private.fail('bad_appeal'); end if;
     if p_notice is null then
       if p.banned_at is null then perform private.fail('not_found'); end if;
       -- Karar başına bir itiraz.
       if exists (select 1 from private.appeals where user_id = u and notice_id is null and created_at > p.banned_at) then perform private.fail('appeal_sent'); end if;
     else
       if p.banned_at is not null then perform private.fail('banned'); end if;
       if not exists (select 1 from private.notices where id = p_notice and user_id = u and kind <> 'itiraz') then perform private.fail('not_found'); end if;
       if exists (select 1 from private.appeals where notice_id = p_notice) then perform private.fail('appeal_sent'); end if;
     end if;
     insert into private.appeals (user_id, notice_id, body) values (u, p_notice, btrim(p_text));
   end $$;

-- Kararın dayandığı şikayet: hesap kapatmada son "banned", içerik kaldırmada bildirimle aynı anda çözülen kayıt.
create function private.appeal_report(a private.appeals) returns private.reports language sql stable as
$$ select r.* from private.reports r left join private.notices n on n.id = a.notice_id
    where r.target_user = a.user_id and case when a.notice_id is null then r.status = 'banned' else r.status = 'removed' and r.kind = n.kind and r.resolved_at = n.created_at end
    order by r.resolved_at desc limit 1 $$;

create function public.mod_appeals() returns jsonb language plpgsql stable security definer set search_path = '' as
$$ begin
     if not public.is_moderator() then perform private.fail('forbidden'); end if;
     return (select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'ban', a.notice_id is null, 'name', p.name, 'body', a.body, 'at', a.created_at,
               'kind', r.kind, 'reason', r.reason, 'details', r.details, 'evidence', r.evidence) order by a.id), '[]')
       from private.appeals a join private.profiles p on p.id = a.user_id left join lateral private.appeal_report(a) r on true where a.decided_at is null);
   end $$;

-- Hesabın bütün fotoğraf kayıtlarını siler, dosya yollarını döner (dosyayı moderatörün uygulaması siler).
create function private.drop_photos(u uuid) returns jsonb language plpgsql as
$$ declare paths jsonb; begin
     with a as (delete from private.profile_photos where user_id = u returning path),
          b as (delete from private.venue_photos vp using private.checkins c where c.id = vp.checkin_id and c.user_id = u returning vp.path)
     select coalesce(jsonb_agg(path), '[]') into paths from (select path from a union all select path from b) x;
     return paths;
   end $$;

create function public.mod_decide_appeal(p_id bigint, p_accept boolean, p_answer text default null) returns jsonb
language plpgsql security definer set search_path = '' as
$$ declare a private.appeals; r private.reports; paths jsonb := '[]'; say text := nullif(btrim(p_answer), ''); begin
     if not public.is_moderator() then perform private.fail('forbidden'); end if;
     if p_accept is null then perform private.fail('bad_action'); end if;
     if char_length(say) > 500 then perform private.fail('bad_details'); end if;
     select * into a from private.appeals where id = p_id and decided_at is null for update;
     if not found then perform private.fail('not_found'); end if;
     r := private.appeal_report(a);
     update private.appeals set decided_at = now(), decided_by = auth.uid(), accepted = p_accept, answer = say where id = a.id;
     if a.notice_id is null then
       if p_accept then
         update private.profiles set banned_at = null where id = a.user_id;
         delete from private.banned_emails where email_hash = (select private.email_hash(email) from auth.users where id = a.user_id);
       else paths := private.drop_photos(a.user_id);
       end if;
     elsif p_accept then
       -- Silinmiş fotoğraf geri gelmez; yazı, mekân ve yorum yeniden görünür.
       if r.kind = 'comment' then update private.checkins set comment_hidden = false where id = r.target_id::uuid;
       elsif r.kind = 'venue' then update private.venues set hidden = false where id = r.target_id::uuid;
       elsif r.kind = 'message' then update private.messages set hidden = false, rev = nextval('private.message_rev') where id = r.target_id::bigint;
       elsif r.kind = 'city_message' then update private.city_messages set hidden = false where id = r.target_id::bigint;
       end if;
     end if;
     -- Hesap kapalı kaldıysa sonuç "Hesabın kapatıldı" ekranında görünür, ayrıca bildirim gerekmez.
     if a.notice_id is not null or p_accept then
       insert into private.notices (user_id, kind, reason, note) values (a.user_id, 'itiraz', case when p_accept then 'kabul' else 'ret' end, say);
     end if;
     return paths;
   end $$;

-- Kapatılalı 30 gün olmuş ve bekleyen itirazı olmayan hesapların fotoğrafları. Moderatör paneli açılınca çağrılır.
create function public.mod_expired_files() returns jsonb language plpgsql security definer set search_path = '' as
$$ declare paths jsonb := '[]'; u uuid; begin
     if not public.is_moderator() then perform private.fail('forbidden'); end if;
     for u in select p.id from private.profiles p where p.banned_at < now() - interval '30 days' and exists (select 1 from private.profile_photos where user_id = p.id)
               and not exists (select 1 from private.appeals where user_id = p.id and decided_at is null) limit 20 loop
       paths := paths || private.drop_photos(u);
     end loop;
     return paths;
   end $$;

-- ───────────── Yardım, hata kaydı, bekleme listesi ─────────────

create table private.feedback (
  id          bigint generated always as identity primary key,
  user_id     uuid not null references private.profiles on delete cascade,
  kind        text not null check (kind in ('sorun','oneri')),
  body        text not null check (char_length(body) between 5 and 1000),
  device      text check (char_length(device) <= 200),
  created_at  timestamptz not null default now(),
  done_at     timestamptz
);
create function public.send_feedback(p_kind text, p_text text, p_device text default null) returns void language plpgsql security definer set search_path = '' as
$$ declare u uuid := private.require_user(); begin
     if p_kind is null or p_kind not in ('sorun','oneri') or p_text is null or char_length(btrim(p_text)) not between 5 and 1000 then perform private.fail('bad_feedback'); end if;
     perform pg_advisory_xact_lock(hashtextextended('feedback' || u, 0));
     if (select count(*) from private.feedback where user_id = u and created_at > now() - interval '24 hours') >= 5 then perform private.fail('rate_limit'); end if;
     insert into private.feedback (user_id, kind, body, device) values (u, p_kind, btrim(p_text), left(p_device, 200));
   end $$;

-- Uygulamanın kendi hataları. Kimde olduğu yazılmaz, yalnızca kaç kez olduğu sayılır.
create table private.client_errors (hash text primary key, sample text not null, device text, n int not null default 1, first_at timestamptz not null default now(), last_at timestamptz not null default now());
create function public.log_error(p_text text, p_device text default null) returns void language plpgsql security definer set search_path = '' as
$$ declare t text := left(btrim(p_text), 500); h text := md5(t); begin
     perform private.require_user();
     if t is null or t = '' then return; end if;
     update private.client_errors set n = n + 1, last_at = now(), device = left(p_device, 200) where hash = h;
     if not found and (select count(*) from private.client_errors) < 300 then
       insert into private.client_errors (hash, sample, device) values (h, t, left(p_device, 200)) on conflict (hash) do update set n = private.client_errors.n + 1;
     end if;
   end $$;

create table private.city_wishes (
  user_id     uuid primary key references private.profiles on delete cascade,
  plate       smallint not null check (plate between 1 and 81),
  created_at  timestamptz not null default now()
);
create index on private.city_wishes (plate);
-- İl seçerse kaydeder; boş çağrılırsa yalnızca son seçimi döner.
create function public.wish_city(p_plate int default null) returns jsonb language plpgsql security definer set search_path = '' as
$$ declare u uuid := private.require_user(); begin
     if p_plate is not null then
       if p_plate not between 1 and 81 then perform private.fail('not_found'); end if;
       insert into private.city_wishes (user_id, plate) values (u, p_plate) on conflict (user_id) do update set plate = excluded.plate, created_at = now();
     end if;
     return (select jsonb_build_object('plate', w.plate, 'count', (select count(*) from private.city_wishes x where x.plate = w.plate)) from private.city_wishes w where w.user_id = u);
   end $$;

-- ───────────── Uygulama kapalıyken bildirim ─────────────
-- Telefon yaklaşık 15 dakikada bir, yalnızca bu işe yarayan bir anahtarla "yeni bir şey var mı" diye sorar.
-- Anahtar oturum açmaz; ad, mesaj metni ya da konum döndürmez. Sunucuda yalnızca özeti durur.

create table private.notice_keys (
  key_hash    text primary key,
  user_id     uuid not null references private.profiles on delete cascade,
  created_at  timestamptz not null default clock_timestamp(),
  used_on     date not null default current_date
);
create index on private.notice_keys (user_id, created_at);

create function public.notify_on() returns text language plpgsql security definer set search_path = '' as
$$ declare u uuid := private.require_user(); k text := replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', ''); begin
     insert into private.notice_keys (key_hash, user_id) values (encode(sha256(convert_to(k, 'UTF8')), 'hex'), u);
     -- En çok 5 telefon: en eskisi düşer.
     delete from private.notice_keys where key_hash in (select key_hash from private.notice_keys where user_id = u order by created_at desc offset 5);
     return k;
   end $$;
create function public.notify_off(p_key text) returns void language sql security definer set search_path = '' as
$$ delete from private.notice_keys where key_hash = encode(sha256(convert_to(p_key, 'UTF8')), 'hex') $$;

-- Dönen saatler Unix saniyesidir; telefon kendi son bakış saatiyle karşılaştırır. Anahtar geçersizse null döner ve telefon sormayı bırakır.
create function public.notify_check(p_key text) returns jsonb language plpgsql security definer set search_path = '' as
$$ declare u uuid; h text := encode(sha256(convert_to(coalesce(p_key, ''), 'UTF8')), 'hex'); begin
     select k.user_id into u from private.notice_keys k join private.profiles p on p.id = k.user_id where k.key_hash = h and p.banned_at is null;
     if not found then return null; end if;
     update private.notice_keys set used_on = current_date where key_hash = h and used_on <> current_date;
     return (with m as (
         select m.id, m.created_at, case when m.a = u then m.a_read else m.b_read end seen from private.matches m
           join private.profiles o on o.id = case when m.a = u then m.b else m.a end
          where u in (m.a, m.b) and m.ended_at is null and o.banned_at is null and not private.is_blocked(u, o.id)),
       g as (select g.created_at from m join private.messages g on g.match_id = m.id and g.id > m.seen and g.sender <> u and not g.hidden and g.unsent_at is null)
       select jsonb_build_object(
         'mesaj', (select count(*) from g), 'mesaj_at', (select floor(extract(epoch from max(created_at))) from g),
         'esles_at', (select floor(extract(epoch from max(created_at))) from m),
         'etiket_at', (select floor(extract(epoch from max(c.created_at))) from private.city_mentions t join private.city_messages c on c.id = t.message_id left join private.city_reads r on r.user_id = u and r.city_id = c.city_id
                        where t.user_id = u and not c.hidden and c.id > coalesce(r.last_id, 0) and c.created_at > now() - interval '24 hours' and not private.is_blocked(u, c.sender)),
         'bulusma_at', (select floor(extract(epoch from min(t.starts_at))) from m join private.messages x on x.match_id = m.id join private.meetups t on t.message_id = x.id
                         where t.status = 'accepted' and t.starts_at between now() and now() + interval '75 minutes')));
   end $$;

-- ───────────── Yönetim özeti ─────────────

create function public.mod_stats() returns jsonb language plpgsql stable security definer set search_path = '' as
$$ begin
     if not public.is_moderator() then perform private.fail('forbidden'); end if;
     return jsonb_build_object(
       'people', (select count(*) from private.profiles where banned_at is null), 'new7', (select count(*) from private.profiles where created_at > now() - interval '7 days'),
       'day', (select count(*) from private.presence where updated_at > now() - interval '24 hours'), 'week', (select count(*) from private.presence where updated_at > now() - interval '7 days'),
       'checkins7', (select count(*) from private.checkins where created_at > now() - interval '7 days'), 'matches7', (select count(*) from private.matches where created_at > now() - interval '7 days'),
       'messages7', (select count(*) from private.messages where created_at > now() - interval '7 days'),
       'reports', (select count(*) from private.reports where status = 'open'), 'oldest', (select min(created_at) from private.reports where status = 'open'),
       'verifications', (select count(*) from private.verifications where status = 'pending'), 'appeals', (select count(*) from private.appeals where decided_at is null),
       'wishes', (select coalesce(jsonb_agg(jsonb_build_object('plate', plate, 'count', c) order by c desc, plate), '[]') from (select plate, count(*) c from private.city_wishes group by plate order by 2 desc, 1 limit 10) w),
       'feedback', (select coalesce(jsonb_agg(jsonb_build_object('id', f.id, 'kind', f.kind, 'body', f.body, 'device', f.device, 'at', f.created_at, 'name', p.name) order by f.id desc), '[]')
                      from (select * from private.feedback where done_at is null order by id desc limit 50) f join private.profiles p on p.id = f.user_id),
       'errors', (select coalesce(jsonb_agg(jsonb_build_object('text', sample, 'device', device, 'n', n, 'at', last_at) order by n desc), '[]') from (select * from private.client_errors order by n desc limit 10) e));
   end $$;
create function public.mod_feedback_done(p_id bigint) returns void language plpgsql security definer set search_path = '' as
$$ begin if not public.is_moderator() then perform private.fail('forbidden'); end if; update private.feedback set done_at = now() where id = p_id; end $$;

-- ───────────── Değişen fonksiyonlar ─────────────
-- report: "telif" sebebi.  me: kapatma nedeni, itiraz durumu, en düşük sürüm.  mod_resolve: itiraz süresince fotoğraf silinmez.
-- cancel_verification: kapatılmış hesap da kendini silebilsin.

create or replace function public.report(p_kind text, p_target text, p_reason text, p_details text default null)
returns void language plpgsql security definer set search_path = '' as
$$ declare u uuid := private.require_user(); who uuid; ev jsonb; reporters int; begin
     if p_reason is null or p_reason not in ('taciz','cinsel','yas','sahte','nefret','spam','telif','diger') then perform private.fail('bad_reason'); end if;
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

create or replace function public.me() returns jsonb language plpgsql stable security definer set search_path = '' as
$$ declare u uuid := auth.uid(); p private.profiles; c private.checkins; begin
     if u is null then perform private.fail('not_signed_in'); end if;
     select * into p from private.profiles where id = u;
     if not found then return jsonb_build_object('id', u, 'profile', null); end if;
     select * into c from private.active_checkin(u);
     return jsonb_build_object('id', u,
       'banned', p.banned_at is not null, 'min_app', (select value from private.settings where key = 'min_app'),
       'ban', case when p.banned_at is not null then jsonb_build_object('at', p.banned_at,
          'reason', (select r.reason from private.reports r where r.target_user = u and r.status = 'banned' order by r.resolved_at desc limit 1),
          'appeal', (select jsonb_build_object('at', a.created_at, 'open', a.decided_at is null, 'answer', a.answer) from private.appeals a
                      where a.user_id = u and a.notice_id is null and a.created_at > p.banned_at order by a.id desc limit 1)) end,
       'moderator', exists (select 1 from private.moderators where user_id = u),
       'reviewer', exists (select 1 from private.reviewers where user_id = u),
       'hide_checkins', p.hide_checkins, 'visibility', p.visibility,
       'notices', (select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'kind', x.kind, 'reason', x.reason, 'note', x.note, 'at', x.created_at) order by x.id), '[]') from private.notices x where x.user_id = u and x.seen_at is null),
       'verify', jsonb_build_object('open', exists (select 1 from private.moderators), 'status', case when private.is_verified(u) then 'approved' else
                    (select case v.status when 'started' then null when 'approved' then 'stale' else v.status end from private.verifications v where v.user_id = u and (v.status <> 'rejected' or v.decided_at is not null)) end),
       'filters', jsonb_build_object('gender', p.gender, 'show_gender', p.show_gender, 'want', to_jsonb(p.want),
                                     'age_min', p.age_min, 'age_max', p.age_max, 'consent', p.filter_consent_at is not null),
       'profile', jsonb_build_object('name', p.name, 'birth_date', p.birth_date, 'age', private.age(p.birth_date),
                                     'bio', p.bio, 'photos', private.photo_list(u)) || private.details_json(p, u),
       'checkin', case when c.id is null then null else jsonb_build_object(
         'id', c.id, 'kind', case when c.venue_id is null then 'neighborhood' else 'venue' end,
         'venue_id', c.venue_id,
         'name', coalesce((select name from private.venues where id = c.venue_id),
                          (select name from private.neighborhoods where id = c.neighborhood_id)),
         'expires_at', c.expires_at) end);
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
       -- İtiraz sonuçlanana kadar fotoğraflar silinmez, yalnızca kimse göremez. Cinsel içerik ve çocuk güvenliğinde hemen silinir.
       if r.reason in ('cinsel','yas') then paths := private.drop_photos(r.target_user); end if;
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

create or replace function private.sweep() returns void language sql set search_path = '' as $$
  update private.messages set unsent_body = null where unsent_body is not null and unsent_at < now() - interval '30 days';
  update private.profiles set status = null, status_until = null where status_until < now();
  delete from private.city_messages g using private.cities c where c.id = g.city_id and not c.is_demo and g.created_at < now() - interval '24 hours';
  delete from private.notices where seen_at < now() - interval '90 days';
  delete from private.reports where created_at < now() - interval '12 months';
  delete from private.appeals where decided_at < now() - interval '12 months';
  delete from private.feedback where created_at < now() - interval '12 months';
  delete from private.client_errors where last_at < now() - interval '30 days';
  -- 60 gündür sormayan telefonun bildirim anahtarı.
  delete from private.notice_keys where used_on < current_date - 60;
  -- Son konum da süresiz durmaz: 30 gün uygulamayı açmayanın konumu silinir.
  delete from private.presence where updated_at < now() - interval '30 days' and user_id not in (select p.user_id from private.presence p join private.cities c on c.id = p.city_id where c.is_demo);
$$;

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
       'itirazlarin', (select coalesce(jsonb_agg(jsonb_build_object('metin', body, 'zaman', created_at, 'kabul', accepted, 'cevap', answer) order by id), '[]') from private.appeals where user_id = u),
       'geri_bildirimlerin', (select coalesce(jsonb_agg(jsonb_build_object('tur', kind, 'metin', body, 'telefon', device, 'zaman', created_at) order by id), '[]') from private.feedback where user_id = u),
       'bekledigin_sehir', (select plate from private.city_wishes where user_id = u),
       'bildirim_acik_telefon', (select count(*) from private.notice_keys where user_id = u),
       'yaptigin_sikayetler', (select coalesce(jsonb_agg(jsonb_build_object('tur', kind, 'sebep', reason, 'zaman', created_at)), '[]') from private.reports where reporter = u));
   end $$;

create or replace function public.cancel_verification() returns jsonb language plpgsql security definer set search_path = '' as
$$ declare u uuid := auth.uid(); p text; begin
     select path into p from private.verifications where user_id = u;
     update private.verifications set status = 'rejected', path = null, photos = '{}', decided_at = null where user_id = u;
     return to_jsonb(array_remove(array[p], null));
   end $$;

do $$ declare f record; begin
  for f in select p.oid::regprocedure sig from pg_proc p where p.pronamespace = 'public'::regnamespace
            and p.proname in ('appeal','mod_appeals','mod_decide_appeal','mod_expired_files','send_feedback','log_error','wish_city','notify_on','notify_off','notify_check','mod_stats','mod_feedback_done') loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig); execute format('grant execute on function %s to authenticated', f.sig);
  end loop;
end $$;
-- Telefon arka planda oturumsuz sorar; anahtarı bilmeyen hiçbir şey öğrenemez.
grant execute on function public.notify_check(text) to anon;
