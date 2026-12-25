-- Soru oyunu, fotoğraf onayı, mekân koordinatı (yol tarifi) ve keşfet sıralaması.

-- ───────────── Soru oyunu ─────────────
-- Soran kendi cevabını da yazar. Cevaplar ancak ikisi de yazınca açılır.
alter table private.messages drop constraint messages_kind_check;
alter table private.messages add constraint messages_kind_check check (kind in ('text','meetup','question'));
create table private.message_answers (
  message_id  bigint not null references private.messages on delete cascade,
  user_id     uuid not null references private.profiles on delete cascade,
  body        text not null check (char_length(body) between 1 and 200),
  primary key (message_id, user_id)
);

create or replace function private.message_json(g private.messages, me uuid) returns jsonb language sql stable as
$$ select jsonb_build_object('id', g.id, 'rev', g.rev, 'mine', g.sender = me, 'kind', g.kind, 'at', g.created_at,
     'body', case when g.hidden then 'Mesaj kaldırıldı' else g.body end, 'gone', g.hidden or g.unsent_at is not null,
     'my_reaction', (select emoji from private.message_reactions where message_id = g.id and user_id = me),
     'their_reaction', (select emoji from private.message_reactions where message_id = g.id and user_id <> me),
     'meetup', (select jsonb_build_object('venue_id', v.id, 'venue', v.name, 'category', v.category, 'neighborhood', n.name, 'lat', round(v.lat::numeric, 5), 'lon', round(v.lon::numeric, 5), 'starts_at', t.starts_at, 'status', t.status)
                  from private.meetups t join private.venues v on v.id = t.venue_id left join private.neighborhoods n on n.id = v.neighborhood_id where t.message_id = g.id),
     'question', case when g.kind = 'question' and not g.hidden then (
        select jsonb_build_object('mine', max(a.body) filter (where a.user_id = me), 'answered', count(*) filter (where a.user_id <> me) > 0,
                                  'theirs', case when count(*) = 2 then max(a.body) filter (where a.user_id <> me) end)
          from private.message_answers a where a.message_id = g.id) end) $$;

alter table private.matches add column a_seen bigint not null default 0, add column b_seen bigint not null default 0;
create function private.both_answered(g private.messages) returns boolean language sql stable as
$$ select g.kind = 'question' and (select count(*) from private.message_answers a where a.message_id = g.id) = 2 $$;
-- Sohbet listesindeki son satır.
create function private.last_text(g private.messages) returns text language sql stable as
$$ select case when g.hidden then 'Mesaj kaldırıldı'
       when private.both_answered(g) then 'Cevaplar açıldı: ' || g.body
       when g.kind = 'question' then 'Soru: ' || g.body
       when g.kind = 'meetup' then (select case t.status when 'open' then 'Buluşma önerisi: ' when 'accepted' then 'Buluşma kesinleşti: ' when 'declined' then 'Buluşma olmadı: ' else 'Buluşma iptal edildi: ' end || v.name
                                      from private.meetups t join private.venues v on v.id = t.venue_id where t.message_id = g.id)
       else g.body end $$;

create or replace function public.matches() returns jsonb language plpgsql stable security definer set search_path = '' as
$$ declare me private.presence := private.require_city(); begin
     return (select coalesce(jsonb_agg(j order by t desc), '[]') from (
       select coalesce(l.created_at, m.created_at) t, jsonb_build_object(
          'id', m.id, 'user_id', o.id, 'name', o.name, 'age', private.age(o.birth_date), 'bio', o.bio,
          'photos', private.photo_list(o.id), 'created_at', m.created_at,
          'last', case when l.id is null then null else jsonb_build_object('body', private.last_text(l),
                         'mine', l.sender = me.user_id, 'at', l.created_at) end,
          -- Son sözü karşı taraf söylediyse sıra sende.
          'my_turn', coalesce(case when private.both_answered(l) then l.sender = me.user_id else l.sender <> me.user_id end, false),
          -- Sen yokken önerin yanıtlandı ya da cevaplar açıldı.
          'news', exists (select 1 from private.messages g where g.match_id = m.id and not g.hidden and g.rev > case when m.a = me.user_id then m.a_seen else m.b_seen end
                     and (private.both_answered(g) or exists (select 1 from private.meetups t where t.message_id = g.id and t.status <> 'open'))),
          'unread', (select count(*) from private.messages g where g.match_id = m.id and g.sender <> me.user_id
                      and g.id > case when m.a = me.user_id then m.a_read else m.b_read end)) j
         from private.matches m
         join private.profiles o on o.id = case when m.a = me.user_id then m.b else m.a end
         left join lateral (select * from private.messages g where g.match_id = m.id order by g.id desc limit 1) l on true
        where me.user_id in (m.a, m.b) and m.ended_at is null and o.banned_at is null
          and not private.is_blocked(me.user_id, o.id)) x);
   end $$;

create or replace function public.messages(p_match uuid, p_rev bigint default 0, p_before bigint default null) returns jsonb
language plpgsql security definer set search_path = '' as
$$ declare me private.presence := private.require_city(); m private.matches; r jsonb; last_id bigint; last_rev bigint; begin
     m := private.my_match(me.user_id, p_match);
     select coalesce(jsonb_agg(private.message_json(x, me.user_id) order by x.id), '[]'), max(x.id), max(x.rev) into r, last_id, last_rev
       from (select g.* from private.messages g where g.match_id = m.id
               and case when p_before is not null then g.id < p_before else g.rev > coalesce(p_rev, 0) end
              order by g.id desc limit case when p_before is null and coalesce(p_rev, 0) > 0 then 200 else 50 end) x;
     if last_id is not null and p_before is null then
       update private.matches set a_read = case when a = me.user_id then greatest(a_read, last_id) else a_read end,
                                  b_read = case when b = me.user_id then greatest(b_read, last_id) else b_read end,
                                  a_seen = case when a = me.user_id then greatest(a_seen, last_rev) else a_seen end,
                                  b_seen = case when b = me.user_id then greatest(b_seen, last_rev) else b_seen end where id = m.id;
     end if;
     return r;
   end $$;

create function public.ask_question(p_match uuid, p_question text, p_answer text) returns jsonb language plpgsql security definer set search_path = '' as
$$ declare me private.presence := private.require_city(); m private.matches; g private.messages; begin
     m := private.my_match(me.user_id, p_match);
     p_question := btrim(p_question, E' \n\t'); p_answer := btrim(p_answer, E' \n\t');
     if p_question is null or char_length(p_question) not between 5 and 140 then perform private.fail('bad_question'); end if;
     if p_answer is null or char_length(p_answer) not between 1 and 200 then perform private.fail('bad_answer'); end if;
     -- Yanıtlanmamış soru yığılmasın: aynı anda en fazla bir açık soru.
     if exists (select 1 from private.messages x where x.match_id = m.id and x.sender = me.user_id and x.kind = 'question' and not x.hidden
                  and (select count(*) from private.message_answers a where a.message_id = x.id) < 2) then perform private.fail('question_open'); end if;
     insert into private.messages (match_id, sender, body, kind) values (m.id, me.user_id, p_question, 'question') returning * into g;
     insert into private.message_answers values (g.id, me.user_id, p_answer);
     return private.message_json(g, me.user_id);
   end $$;

create function public.answer_question(p_message bigint, p_answer text) returns jsonb language plpgsql security definer set search_path = '' as
$$ declare me private.presence := private.require_city(); g private.messages; begin
     g := private.my_message(me.user_id, p_message); p_answer := btrim(p_answer, E' \n\t');
     if g.kind <> 'question' or g.hidden then perform private.fail('not_found'); end if;
     if p_answer is null or char_length(p_answer) not between 1 and 200 then perform private.fail('bad_answer'); end if;
     -- Cevap bir kez yazılır; karşınınkini görünce değiştirilemez.
     insert into private.message_answers values (g.id, me.user_id, p_answer) on conflict do nothing;
     if not found then perform private.fail('not_found'); end if;
     return private.touch(g.id, me.user_id);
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
       if p_kind = 'venue' then update private.venues set hidden = true where id = p_target::uuid;
       elsif p_kind = 'venue_photo' then update private.venue_photos set hidden = true where id = p_target::bigint;
       elsif p_kind = 'comment' then update private.checkins set comment_hidden = true where id = p_target::uuid;
       elsif p_kind = 'city_message' then update private.city_messages set hidden = true where id = p_target::bigint;
       end if;
     end if;
   end $$;

-- Yol tarifi için mekânın (herkese açık) koordinatı.
create or replace function private.venue_json(v private.venues, me private.presence) returns jsonb language sql stable as
$$ select jsonb_build_object(
     'id', v.id, 'saved', exists (select 1 from private.saved_venues x where x.user_id = me.user_id and x.venue_id = v.id), 'name', v.name, 'category', v.category, 'lat', round(v.lat::numeric, 5), 'lon', round(v.lon::numeric, 5),
     'neighborhood', (select name from private.neighborhoods where id = v.neighborhood_id),
     'distance_m', round(private.distance_m(me.lat, me.lon, v.lat, v.lon)),
     'here', private.distance_m(me.lat, me.lon, v.lat, v.lon) <= v.radius_m,
     'rating', (select round(avg(rating), 1) from (
         select distinct on (user_id) rating from private.checkins
          where venue_id = v.id and rating is not null order by user_id, created_at desc) x),
     'rating_count', (select count(distinct user_id) from private.checkins where venue_id = v.id and rating is not null),
     'active_count', (select count(distinct user_id) from private.checkins where venue_id = v.id and expires_at > now())) $$;

-- ───────────── Fotoğraf onayı ─────────────
-- Kişi istenen pozu verip çeker, moderatör gözle karşılaştırır. Yüz tanıma kullanılmaz, çekim karardan sonra silinir.
create table private.verifications (
  user_id     uuid primary key references private.profiles on delete cascade,
  status      text not null default 'started' check (status in ('started','pending','approved','rejected')),
  gesture     smallint not null check (gesture between 0 and 5),
  path        text,
  photos      text[] not null default '{}',     -- onay istenirken profildeki fotoğraflar
  tries       smallint not null default 1,
  created_at  timestamptz not null default now(),
  decided_at  timestamptz
);
create index on private.verifications (created_at) where status = 'pending';

-- Rozet, onaydan sonra yeni fotoğraf eklenirse düşer: onay yalnızca bakılan fotoğraflar içindir.
create function private.is_verified(u uuid) returns boolean language sql stable as
$$ select exists (select 1 from private.verifications v where v.user_id = u and v.status = 'approved'
                    and not exists (select 1 from private.profile_photos p where p.user_id = u and not p.hidden and p.path <> all (v.photos))) $$;

create function public.start_verification() returns jsonb language plpgsql security definer set search_path = '' as
$$ declare u uuid := private.require_user(); v private.verifications; begin
     if not exists (select 1 from private.moderators) then perform private.fail('not_found'); end if;
     select * into v from private.verifications where user_id = u for update;
     if v.status = 'pending' or private.is_verified(u) then perform private.fail('not_found'); end if;
     if v.tries >= 5 and v.created_at > now() - interval '24 hours' then perform private.fail('rate_limit'); end if;
     insert into private.verifications (user_id, gesture) values (u, floor(random() * 6))
       on conflict (user_id) do update set status = 'started', gesture = excluded.gesture, photos = '{}', decided_at = null,
         tries = case when private.verifications.created_at > now() - interval '24 hours' then private.verifications.tries + 1 else 1 end, created_at = now()
       returning * into v;
     return jsonb_build_object('gesture', v.gesture);
   end $$;

create function public.submit_verification(p_path text) returns void language plpgsql security definer set search_path = '' as
$$ declare u uuid := private.require_user(); begin
     if p_path is null or p_path !~ ('^' || u::text || '/[A-Za-z0-9_-]{8,64}\.jpg$') then perform private.fail('bad_photos'); end if;
     update private.verifications set status = 'pending', path = p_path, created_at = now(),
            photos = array(select x.path from private.profile_photos x where x.user_id = u and not x.hidden)
      where user_id = u and status = 'started' and created_at > now() - interval '15 minutes';
     if not found then perform private.fail('too_late'); end if;
   end $$;

-- İsteği ya da rozeti kaldırır; depodan silinecek çekimin yolunu döndürür.
create function public.cancel_verification() returns jsonb language plpgsql security definer set search_path = '' as
$$ declare u uuid := private.require_user(); p text; begin
     select path into p from private.verifications where user_id = u;
     update private.verifications set status = 'rejected', path = null, photos = '{}', decided_at = null where user_id = u;
     return to_jsonb(array_remove(array[p], null));
   end $$;

create function public.mod_verifications() returns jsonb language plpgsql stable security definer set search_path = '' as
$$ begin
     if not public.is_moderator() then perform private.fail('forbidden'); end if;
     return (select coalesce(jsonb_agg(jsonb_build_object('user_id', v.user_id, 'name', p.name, 'age', private.age(p.birth_date), 'gesture', v.gesture, 'path', v.path,
                 'photos', to_jsonb(v.photos), 'at', v.created_at) order by v.created_at), '[]')
       from (select * from private.verifications where status = 'pending' order by created_at limit 30) v join private.profiles p on p.id = v.user_id where p.banned_at is null);
   end $$;

create function public.mod_verify(p_user uuid, p_ok boolean) returns jsonb language plpgsql security definer set search_path = '' as
$$ declare v private.verifications; begin
     if not public.is_moderator() then perform private.fail('forbidden'); end if;
     select * into v from private.verifications where user_id = p_user and status = 'pending' for update;
     if not found or p_ok is null then perform private.fail('not_found'); end if;
     update private.verifications set status = case when p_ok then 'approved' else 'rejected' end, path = null, decided_at = now() where user_id = p_user;
     return jsonb_build_array(v.path);
   end $$;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
  values ('dogrulama', 'dogrulama', false, 3145728, array['image/jpeg']) on conflict (id) do nothing;
create policy "onay cekimini yukle" on storage.objects for insert to authenticated
  with check (bucket_id = 'dogrulama' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "onay cekimini gor" on storage.objects for select to authenticated
  using (bucket_id = 'dogrulama' and ((storage.foldername(name))[1] = auth.uid()::text or public.is_moderator()));
create policy "onay cekimini sil" on storage.objects for delete to authenticated
  using (bucket_id = 'dogrulama' and ((storage.foldername(name))[1] = auth.uid()::text or public.is_moderator()));

create or replace function private.details_json(p private.profiles, viewer uuid) returns jsonb language sql stable as
$$ select jsonb_build_object('verified', private.is_verified(p.id), 'status', case when p.status_until > now() then p.status end, 'gender', case when p.show_gender then p.gender end, 'job', p.job, 'intent', p.intent, 'interests', to_jsonb(p.interests), 'prompts', p.prompts,
     'common', case when p.id = viewer then '[]' else to_jsonb(private.common_interests(p.interests, viewer)) end,
     'venues', (select coalesce(jsonb_agg(jsonb_build_object('id', v.id, 'name', v.name, 'category', v.category) order by f.position), '[]')
                  from private.favorite_venues f join private.venues v on v.id = f.venue_id where f.user_id = p.id and not v.hidden),
     'since', to_char(p.created_at, 'YYYY-MM'),
     'stats', case when p.hide_checkins and p.id <> viewer then null else (
        select jsonb_build_object('checkins', count(*), 'rated', count(distinct c.venue_id) filter (where c.rating is not null))
          from private.checkins c where c.user_id = p.id) end) $$;

create or replace function public.me() returns jsonb language plpgsql stable security definer set search_path = '' as
$$ declare u uuid := auth.uid(); p private.profiles; c private.checkins; begin
     if u is null then perform private.fail('not_signed_in'); end if;
     select * into p from private.profiles where id = u;
     if not found then return jsonb_build_object('id', u, 'profile', null); end if;
     select * into c from private.active_checkin(u);
     return jsonb_build_object('id', u,
       'banned', p.banned_at is not null,
       'moderator', exists (select 1 from private.moderators where user_id = u),
       'reviewer', exists (select 1 from private.reviewers where user_id = u),
       'hide_checkins', p.hide_checkins, 'visibility', p.visibility,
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

create or replace function public.discover() returns jsonb language plpgsql stable security definer set search_path = '' as
$$ declare me private.presence := private.require_city(); mine private.checkins; self private.profiles; begin
     select * into self from private.profiles where id = me.user_id;
     if self.visibility = 'paused' then return '[]'; end if;
     select * into mine from private.active_checkin(me.user_id);
     return (select coalesce(jsonb_agg(x.card order by x.rank, x.liked_me desc, x.updated_at desc), '[]') from (
       select (pr.prox->>'rank')::int as rank, pr.liked_me, pr.updated_at,
              jsonb_build_object('id', pr.id, 'name', pr.name, 'verified', private.is_verified(pr.id), 'age', private.age(pr.birth_date), 'bio', pr.bio,
                                 'photos', private.photo_list(pr.id), 'job', pr.job, 'status', case when pr.status_until > now() then pr.status end, 'interests', to_jsonb(pr.interests),
                                 'common', to_jsonb(private.common_interests(pr.interests, me.user_id)), 'proximity', pr.prox->>'label',
                                 'close', (pr.prox->>'rank')::int < 2) as card
         from (select p.*, s.updated_at, private.proximity(me, mine, p.id) prox,
                      exists (select 1 from private.swipes w where w.from_id = p.id and w.to_id = me.user_id and w.liked) liked_me
                 from private.presence s join private.profiles p on p.id = s.user_id
                where s.city_id = me.city_id and s.updated_at > now() - interval '14 days'
                  and p.id <> me.user_id and p.banned_at is null
                  and exists (select 1 from private.profile_photos ph where ph.user_id = p.id and not ph.hidden)
                  and not private.is_blocked(me.user_id, p.id)
                  -- İki taraf da birbirinin tercihine uymalı.
                  and private.fits(self, p) and private.fits(p, self)
                  -- Mola veren hiç, gizli gezinen yalnızca beğendiği kişilere görünür.
                  and (p.visibility = 'open' or (p.visibility = 'liked_only' and exists (
                        select 1 from private.swipes w where w.from_id = p.id and w.to_id = me.user_id and w.liked)))
                  -- "Geç" denen kişi 30 gün sonra yeniden çıkabilir.
                  and not exists (select 1 from private.swipes w where w.from_id = me.user_id and w.to_id = p.id
                                   and (w.liked or w.created_at > now() - interval '30 days'))
                order by (exists (select 1 from private.checkins c where c.user_id = p.id and c.expires_at > now()
                                   and c.neighborhood_id = mine.neighborhood_id)) desc, s.updated_at desc
                limit 200) pr
        -- Eşit yakınlıkta, seni beğenmiş olan önce gelir: karşılıklı beğeni şansı artar, kim olduğu söylenmez.
        order by 1, 2 desc, 3 desc limit 20) x);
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
       'gonderdigin_mesajlar', (select coalesce(jsonb_agg(jsonb_build_object('metin', body, 'zaman', created_at) order by id), '[]') from private.messages where sender = u),
       'soru_cevaplarin', (select coalesce(jsonb_agg(jsonb_build_object('soru', g.body, 'cevap', a.body, 'zaman', g.created_at) order by g.id), '[]') from private.message_answers a join private.messages g on g.id = a.message_id where a.user_id = u),
       'fotograf_onayi', (select jsonb_build_object('durum', status, 'zaman', created_at) from private.verifications where user_id = u),
       'sehir_mesajlari', (select coalesce(jsonb_agg(jsonb_build_object('metin', body, 'zaman', created_at) order by id), '[]') from private.city_messages where sender = u),
       'begeni_sayisi', (select count(*) from private.swipes where from_id = u and liked),
       'eslesme_sayisi', (select count(*) from private.matches where u in (a, b)),
       'engellediklerin', (select count(*) from private.blocks where blocker = u),
       'yaptigin_sikayetler', (select coalesce(jsonb_agg(jsonb_build_object('tur', kind, 'sebep', reason, 'zaman', created_at)), '[]') from private.reports where reporter = u));
   end $$;

do $$ declare f record; begin
  for f in select p.oid::regprocedure sig from pg_proc p where p.pronamespace = 'public'::regnamespace
             and p.proname in ('ask_question','answer_question','start_verification','submit_verification','cancel_verification','mod_verifications','mod_verify') loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig); execute format('grant execute on function %s to authenticated', f.sig);
  end loop;
end $$;
