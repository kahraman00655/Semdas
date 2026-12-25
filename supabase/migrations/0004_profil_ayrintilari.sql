-- Profil ayrıntıları: iş, ne aradığı, ilgi alanları, soru-cevap ve favori mekânlar. Hepsi isteğe bağlıdır.
-- 0003'ten sonra çalıştırılır.

alter table private.profiles
  add column job       text check (char_length(job) between 2 and 40),
  add column intent    text check (intent in ('arkadas','sohbet','etkinlik','iliski','bakalim')),
  add column interests text[] not null default '{}',
  add column prompts   jsonb not null default '[]';

create table private.favorite_venues (
  user_id   uuid not null references private.profiles on delete cascade,
  venue_id  uuid not null references private.venues on delete cascade,
  position  int not null,
  primary key (user_id, venue_id)
);

create function private.interest_keys() returns text[] language sql immutable as
$$ select array['kahve','yuruyus','bisiklet','kosu','yuzme','futbol','basketbol','fitness','yoga','kamp','seyahat','fotograf','sinema','dizi','tiyatro','konser','muzik','plak','kitap','yemek','tatli','sokak','oyun','kutuoyunu','satranc','resim','seramik','dans','kedi','kopek','dil','muze','gonullu','motosiklet'] $$;

create function private.common_interests(theirs text[], me uuid) returns text[] language sql stable as
$$ select coalesce(array_agg(x order by n), '{}') from unnest(theirs) with ordinality t(x, n)
    where x = any ((select interests from private.profiles where id = me)::text[]) $$;

-- Check-in sayıları yalnızca kişi check-in'lerini gizlemediyse gösterilir. Favori mekânları kişi kendi seçer.
create function private.details_json(p private.profiles, viewer uuid) returns jsonb language sql stable as
$$ select jsonb_build_object('job', p.job, 'intent', p.intent, 'interests', to_jsonb(p.interests), 'prompts', p.prompts,
     'common', case when p.id = viewer then '[]' else to_jsonb(private.common_interests(p.interests, viewer)) end,
     'venues', (select coalesce(jsonb_agg(jsonb_build_object('id', v.id, 'name', v.name, 'category', v.category) order by f.position), '[]')
                  from private.favorite_venues f join private.venues v on v.id = f.venue_id where f.user_id = p.id and not v.hidden),
     'since', to_char(p.created_at, 'YYYY-MM'),
     'stats', case when p.hide_checkins and p.id <> viewer then null else (
        select jsonb_build_object('checkins', count(*), 'rated', count(distinct c.venue_id) filter (where c.rating is not null))
          from private.checkins c where c.user_id = p.id) end) $$;

-- Favori seçerken gösterilen liste: kişinin check-in yaptığı mekânlar.
create function public.my_venues() returns jsonb language plpgsql stable security definer set search_path = '' as
$$ declare u uuid := private.require_user(); begin
     return (select coalesce(jsonb_agg(jsonb_build_object('id', v.id, 'name', v.name, 'category', v.category) order by x.t desc), '[]')
       from (select venue_id, max(created_at) t from private.checkins where user_id = u and venue_id is not null group by 1 order by 2 desc limit 30) x
       join private.venues v on v.id = x.venue_id where not v.hidden);
   end $$;

create function public.save_details(p_job text, p_intent text, p_interests text[], p_prompts jsonb, p_venues uuid[]) returns jsonb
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
     if cardinality(p_venues) > 3 then perform private.fail('bad_details'); end if;
     update private.profiles set job = p_job, intent = p_intent, interests = p_interests, prompts = clean where id = u;
     delete from private.favorite_venues where user_id = u;
     -- Hiç gitmediği yeri favori gösteremez.
     insert into private.favorite_venues (user_id, venue_id, position)
       select u, x.v, min(x.n) from unnest(coalesce(p_venues, '{}')) with ordinality x(v, n)
        where exists (select 1 from private.checkins c where c.user_id = u and c.venue_id = x.v) group by x.v;
     return public.me();
   end $$;

revoke all on function public.my_venues(), public.save_details(text, text, text[], jsonb, uuid[]) from public, anon, authenticated;
grant execute on function public.my_venues(), public.save_details(text, text, text[], jsonb, uuid[]) to authenticated;

-- Önceki fonksiyonların ayrıntıları da veren (ve şikayette saklayan) sürümleri.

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
       'hide_checkins', p.hide_checkins,
       'profile', jsonb_build_object('name', p.name, 'birth_date', p.birth_date, 'age', private.age(p.birth_date),
                                     'bio', p.bio, 'photos', private.photo_list(u)) || private.details_json(p, u),
       'checkin', case when c.id is null then null else jsonb_build_object(
         'id', c.id, 'kind', case when c.venue_id is null then 'neighborhood' else 'venue' end,
         'venue_id', c.venue_id,
         'name', coalesce((select name from private.venues where id = c.venue_id),
                          (select name from private.neighborhoods where id = c.neighborhood_id)),
         'expires_at', c.expires_at) end);
   end $$;

create or replace function public.person(p_user uuid) returns jsonb language plpgsql stable security definer set search_path = '' as
$$ declare me private.presence := private.require_city(); p private.profiles; o private.presence; m private.matches; prox jsonb; begin
     select * into p from private.profiles where id = p_user and banned_at is null;
     if not found or private.is_blocked(me.user_id, p_user) then perform private.fail('not_found'); end if;
     select * into o from private.presence where user_id = p_user;
     select * into m from private.matches where a = least(me.user_id, p_user) and b = greatest(me.user_id, p_user) and ended_at is null;
     if p_user <> me.user_id and m.id is null and o.city_id is distinct from me.city_id then perform private.fail('not_found'); end if;
     -- Başka şehirdeki eşleşmenin yakınlığı söylenmez.
     if p_user <> me.user_id and o.city_id = me.city_id then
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

create or replace function public.discover() returns jsonb language plpgsql stable security definer set search_path = '' as
$$ declare me private.presence := private.require_city(); mine private.checkins; begin
     select * into mine from private.active_checkin(me.user_id);
     return (select coalesce(jsonb_agg(x.card order by x.rank, x.updated_at desc), '[]') from (
       select (pr.prox->>'rank')::int as rank, pr.updated_at,
              jsonb_build_object('id', pr.id, 'name', pr.name, 'age', private.age(pr.birth_date), 'bio', pr.bio,
                                 'photos', private.photo_list(pr.id), 'job', pr.job, 'interests', to_jsonb(pr.interests),
                                 'common', to_jsonb(private.common_interests(pr.interests, me.user_id)), 'proximity', pr.prox->>'label',
                                 'close', (pr.prox->>'rank')::int < 2) as card
         from (select p.*, s.updated_at, private.proximity(me, mine, p.id) prox
                 from private.presence s join private.profiles p on p.id = s.user_id
                where s.city_id = me.city_id and s.updated_at > now() - interval '14 days'
                  and p.id <> me.user_id and p.banned_at is null
                  and exists (select 1 from private.profile_photos ph where ph.user_id = p.id and not ph.hidden)
                  and not private.is_blocked(me.user_id, p.id)
                  -- "Geç" denen kişi 30 gün sonra yeniden çıkabilir.
                  and not exists (select 1 from private.swipes w where w.from_id = me.user_id and w.to_id = p.id
                                   and (w.liked or w.created_at > now() - interval '30 days'))
                order by (exists (select 1 from private.checkins c where c.user_id = p.id and c.expires_at > now()
                                   and c.neighborhood_id = mine.neighborhood_id)) desc, s.updated_at desc
                limit 200) pr
        order by 1, 2 desc limit 20) x);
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
           select id, jsonb_build_object('name', name, 'bio', bio, 'photos', private.photo_list(id), 'job', job,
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
           select g.sender, jsonb_build_object('body', g.body) into who, ev
             from private.messages g join private.matches m on m.id = g.match_id
            where g.id = p_target::bigint and u in (m.a, m.b) and g.sender <> u;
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
       elsif r.kind = 'message' then update private.messages set hidden = true where id = r.target_id::bigint;
       elsif r.kind = 'city_message' then update private.city_messages set hidden = true where id = r.target_id::bigint;
       elsif r.kind = 'user' then
         update private.profile_photos set hidden = true where user_id = r.target_user and r.evidence->'photos' ? path;
         update private.profiles set job = null, prompts = '[]' where id = r.target_user;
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
     update private.reports set resolved_by = auth.uid(), resolved_at = now(),
            status = case p_action when 'dismiss' then 'dismissed' when 'remove' then 'removed' else 'banned' end
      where status = 'open' and kind = r.kind and target_id = r.target_id;
     return paths;
   end $$;
