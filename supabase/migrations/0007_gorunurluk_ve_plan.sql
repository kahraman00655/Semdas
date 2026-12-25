-- Görünürlük (açık, gizli gezinme, mola) ve 24 saatlik "günün planı". 0006'dan sonra çalıştırılır.

alter table private.profiles
  add column visibility   text not null default 'open' check (visibility in ('open','liked_only','paused')),
  add column status       text check (char_length(status) between 2 and 80),
  add column status_until timestamptz;

create function public.set_visibility(p_mode text) returns void language plpgsql security definer set search_path = '' as
$$ begin
     if p_mode is null or p_mode not in ('open','liked_only','paused') then perform private.fail('bad_details'); end if;
     update private.profiles set visibility = p_mode where id = private.require_user();
   end $$;

-- Bağlantı, telefon ve IBAN içeren metin mi? (Herkese görünen kısa yazılar için.)
create function private.has_contact(t text) returns boolean language sql immutable as
$$ select t ~* '(https?://|www\.|\mt\.me/|\mwa\.me|\m[a-z0-9-]+\.(com|net|org|info|app|xyz|link|site|online|shop|club|vip)\M)' or t ~ '(\d[\s().+/-]*){10,}' $$;

create function public.set_status(p_text text) returns jsonb language plpgsql security definer set search_path = '' as
$$ declare u uuid := private.require_user(); begin
     p_text := nullif(btrim(regexp_replace(p_text, '\s+', ' ', 'g')), '');
     if char_length(p_text) not between 2 and 80 then perform private.fail('bad_status'); end if;
     if private.has_contact(p_text) then perform private.fail('no_contact_status'); end if;
     update private.profiles set status = p_text, status_until = case when p_text is not null then now() + interval '24 hours' end where id = u;
     return public.me();
   end $$;

revoke all on function public.set_visibility(text), public.set_status(text) from public, anon, authenticated;
grant execute on function public.set_visibility(text), public.set_status(text) to authenticated;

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

create or replace function private.details_json(p private.profiles, viewer uuid) returns jsonb language sql stable as
$$ select jsonb_build_object('status', case when p.status_until > now() then p.status end, 'gender', case when p.show_gender then p.gender end, 'job', p.job, 'intent', p.intent, 'interests', to_jsonb(p.interests), 'prompts', p.prompts,
     'common', case when p.id = viewer then '[]' else to_jsonb(private.common_interests(p.interests, viewer)) end,
     'venues', (select coalesce(jsonb_agg(jsonb_build_object('id', v.id, 'name', v.name, 'category', v.category) order by f.position), '[]')
                  from private.favorite_venues f join private.venues v on v.id = f.venue_id where f.user_id = p.id and not v.hidden),
     'since', to_char(p.created_at, 'YYYY-MM'),
     'stats', case when p.hide_checkins and p.id <> viewer then null else (
        select jsonb_build_object('checkins', count(*), 'rated', count(distinct c.venue_id) filter (where c.rating is not null))
          from private.checkins c where c.user_id = p.id) end) $$;

create or replace function public.discover() returns jsonb language plpgsql stable security definer set search_path = '' as
$$ declare me private.presence := private.require_city(); mine private.checkins; self private.profiles; begin
     select * into self from private.profiles where id = me.user_id;
     if self.visibility = 'paused' then return '[]'; end if;
     select * into mine from private.active_checkin(me.user_id);
     return (select coalesce(jsonb_agg(x.card order by x.rank, x.updated_at desc), '[]') from (
       select (pr.prox->>'rank')::int as rank, pr.updated_at,
              jsonb_build_object('id', pr.id, 'name', pr.name, 'age', private.age(pr.birth_date), 'bio', pr.bio,
                                 'photos', private.photo_list(pr.id), 'job', pr.job, 'status', case when pr.status_until > now() then pr.status end, 'interests', to_jsonb(pr.interests),
                                 'common', to_jsonb(private.common_interests(pr.interests, me.user_id)), 'proximity', pr.prox->>'label',
                                 'close', (pr.prox->>'rank')::int < 2) as card
         from (select p.*, s.updated_at, private.proximity(me, mine, p.id) prox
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
           select g.sender, jsonb_build_object('body', coalesce(g.unsent_body, g.body)) into who, ev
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
       elsif r.kind = 'message' then update private.messages set hidden = true, rev = nextval('private.message_rev') where id = r.target_id::bigint;
       elsif r.kind = 'city_message' then update private.city_messages set hidden = true where id = r.target_id::bigint;
       elsif r.kind = 'user' then
         update private.profile_photos set hidden = true where user_id = r.target_user and r.evidence->'photos' ? path;
         update private.profiles set job = null, status = null, prompts = '[]' where id = r.target_user;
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
