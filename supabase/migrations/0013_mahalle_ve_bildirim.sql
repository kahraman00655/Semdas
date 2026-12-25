-- Mahalle sayfası, mekânın hareketli saatleri, şikayet sonucu ve kaldırılan içerik bildirimi.
create table private.notices (
  id          bigint generated always as identity primary key,
  user_id     uuid not null references private.profiles on delete cascade,
  kind        text not null,
  reason      text not null,
  created_at  timestamptz not null default now(),
  seen_at     timestamptz
);
create index on private.notices (user_id) where seen_at is null;

create function public.seen_notices() returns void language plpgsql security definer set search_path = '' as
$$ begin update private.notices set seen_at = now() where user_id = private.require_user() and seen_at is null; end $$;

-- Kişinin yaptığı şikayetler ve sonucu. Karşı tarafa ne yapıldığı ayrıntısıyla söylenmez.
create function public.my_reports() returns jsonb language plpgsql stable security definer set search_path = '' as
$$ declare u uuid := private.require_user(); begin
     return (select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'kind', r.kind, 'reason', r.reason, 'at', r.created_at,
               'result', case r.status when 'open' then 'open' when 'dismissed' then 'none' else 'acted' end) order by r.id desc), '[]')
       from (select * from private.reports where reporter = u order by id desc limit 50) r);
   end $$;

-- Son 90 günde günün 3 saatlik dilimlerine göre ziyaret. En az 5 farklı kişi yoksa gösterilmez:
-- hem anlamsız olur hem de tek kişinin düzenini ele verir.
create function private.busy_hours(p_venue uuid) returns jsonb language sql stable as
$$ with c as (select distinct user_id, created_at::date d, floor(extract(hour from created_at at time zone 'Europe/Istanbul') / 3)::int slot
               from private.checkins where venue_id = p_venue and created_at > now() - interval '90 days')
   select case when (select count(distinct user_id) from c) >= 5
          then (select jsonb_agg((select count(*) from c where c.slot = s) order by s) from generate_series(0, 7) s) end $$;

create function public.hood() returns jsonb language plpgsql stable security definer set search_path = '' as
$$ declare me private.presence := private.require_city(); begin
     if me.neighborhood_id is null then return null; end if;
     return (select jsonb_build_object('name', n.name, 'district', n.district,
         'now', (select count(distinct user_id) from private.checkins where neighborhood_id = n.id and expires_at > now()),
         'week', (select count(distinct user_id) from private.checkins where neighborhood_id = n.id and created_at > now() - interval '7 days'),
         'venues', (select coalesce(jsonb_agg(private.venue_json(v, me) order by x.k desc, v.name), '[]') from (
              select c.venue_id, count(distinct c.user_id) k from private.checkins c join private.venues q on q.id = c.venue_id
               where q.neighborhood_id = n.id and not q.hidden and c.created_at > now() - interval '60 days' group by c.venue_id order by 2 desc limit 5) x
              join private.venues v on v.id = x.venue_id))
       from private.neighborhoods n where n.id = me.neighborhood_id);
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
       'notices', (select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'kind', x.kind, 'reason', x.reason, 'at', x.created_at) order by x.id), '[]') from private.notices x where x.user_id = u and x.seen_at is null),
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
  -- Son konum da süresiz durmaz: 30 gün uygulamayı açmayanın konumu silinir.
  delete from private.presence where updated_at < now() - interval '30 days' and user_id not in (select p.user_id from private.presence p join private.cities c on c.id = p.city_id where c.is_demo);
$$;

do $$ declare f record; begin
  for f in select p.oid::regprocedure sig from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('seen_notices','my_reports','hood') loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig); execute format('grant execute on function %s to authenticated', f.sig);
  end loop;
end $$;
