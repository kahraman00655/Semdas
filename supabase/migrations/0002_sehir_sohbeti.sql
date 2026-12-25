-- Şehir sohbeti: o an şehirde olan herkesin yazabildiği tek oda. 0001'den sonra çalıştırılır.
-- Mesajlar 24 saat sonra silinir. Şehirden çıkan ne okuyabilir ne yazabilir.

create table private.city_messages (
  id          bigint generated always as identity primary key,
  city_id     bigint not null references private.cities on delete cascade,
  sender      uuid not null references private.profiles on delete cascade,
  body        text not null check (char_length(body) between 1 and 300),
  hidden      boolean not null default false,
  created_at  timestamptz not null default now()
);
create index on private.city_messages (city_id, id desc);
create index on private.city_messages (sender, created_at desc);

alter table private.reports drop constraint reports_kind_check;
alter table private.reports add constraint reports_kind_check
  check (kind in ('user','venue','venue_photo','comment','message','city_message'));

create function private.city_message_json(g private.city_messages, me uuid) returns jsonb language sql stable as
$$ select jsonb_build_object('id', g.id, 'user_id', p.id, 'name', p.name, 'age', private.age(p.birth_date),
     'photo', private.photo_list(p.id)->>0, 'mine', p.id = me, 'body', g.body, 'at', g.created_at)
     from private.profiles p where p.id = g.sender $$;

create function public.city_messages(p_after bigint default 0) returns jsonb
language plpgsql stable security definer set search_path = '' as
$$ declare me private.presence := private.require_city(); demo boolean; begin
     select is_demo into demo from private.cities where id = me.city_id;
     return (select coalesce(jsonb_agg(private.city_message_json(x, me.user_id) order by x.id), '[]') from (
       select g.* from private.city_messages g join private.profiles p on p.id = g.sender
        where g.city_id = me.city_id and g.id > coalesce(p_after, 0) and not g.hidden and p.banned_at is null
          and (demo or g.created_at > now() - interval '24 hours')
          and not private.is_blocked(me.user_id, g.sender)
        order by g.id desc limit 100) x);
   end $$;

create function public.send_city_message(p_body text) returns jsonb language plpgsql security definer set search_path = '' as
$$ declare me private.presence := private.require_city(); g private.city_messages; begin
     p_body := btrim(regexp_replace(p_body, '\s+', ' ', 'g'));
     if p_body is null or char_length(p_body) not between 1 and 300 then perform private.fail('bad_city_message'); end if;
     -- Herkese açık odada bağlantı, telefon ve IBAN yasak: spam ve dolandırıcılık buradan gelir.
     if p_body ~* '(https?://|www\.|\mt\.me/|\mwa\.me|\m[a-z0-9-]+\.(com|net|org|info|app|xyz|link|site|online|shop|club|vip)\M)'
        or p_body ~ '(\d[\s().+/-]*){10,}' then perform private.fail('no_contact'); end if;
     -- Aynı kişinin eşzamanlı istekleri sınırı aşamasın.
     perform pg_advisory_xact_lock(hashtextextended('sehir' || me.user_id::text, 0));
     if (select count(*) from private.city_messages where sender = me.user_id and created_at > now() - interval '1 minute') >= 6
        or (select count(*) from private.city_messages where sender = me.user_id and created_at > now() - interval '24 hours') >= 150 then
       perform private.fail('rate_limit');
     end if;
     if exists (select 1 from private.city_messages where sender = me.user_id and lower(body) = lower(p_body)
                 and created_at > now() - interval '10 minutes') then perform private.fail('duplicate'); end if;
     delete from private.city_messages old using private.cities c
      where c.id = old.city_id and not c.is_demo and old.created_at < now() - interval '24 hours';
     insert into private.city_messages (city_id, sender, body) values (me.city_id, me.user_id, p_body) returning * into g;
     return private.city_message_json(g, me.user_id);
   end $$;

create function public.delete_city_message(p_id bigint) returns void language plpgsql security definer set search_path = '' as
$$ begin delete from private.city_messages where id = p_id and sender = private.require_user(); end $$;

-- 0001'deki iki fonksiyonun, şehir mesajlarını da tanıyan sürümleri.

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
           select id, jsonb_build_object('name', name, 'bio', bio, 'photos', private.photo_list(id))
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

revoke all on function public.city_messages(bigint), public.send_city_message(text), public.delete_city_message(bigint) from public, anon, authenticated;
grant execute on function public.city_messages(bigint), public.send_city_message(text), public.delete_city_message(bigint) to authenticated;
