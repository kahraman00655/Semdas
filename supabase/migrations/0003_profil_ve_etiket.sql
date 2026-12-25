-- Profil görüntüleme, şehir sohbetinde etiketleme ve okunmamış sayısı, yanlış geçişi geri alma.
-- 0002'den sonra çalıştırılır.

-- ───────────── Profil ─────────────

-- Görebilen: eşleşmesi olan ya da o an aynı şehirde bulunan kişi. Engelli ve kapatılmış hesaplar görünmez.
create function public.person(p_user uuid) returns jsonb language plpgsql stable security definer set search_path = '' as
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
     return jsonb_build_object('id', p.id, 'name', p.name, 'age', private.age(p.birth_date), 'bio', p.bio,
       'photos', private.photo_list(p.id), 'proximity', prox->>'label', 'close', coalesce((prox->>'rank')::int < 2, false),
       'me', p_user = me.user_id, 'match_id', m.id,
       'liked', exists (select 1 from private.swipes where from_id = me.user_id and to_id = p_user and liked),
       -- Eşleşmesi kaldırılmış kişi yeniden beğenilemez.
       'can_like', p_user <> me.user_id and o.city_id = me.city_id
                   and not exists (select 1 from private.matches where a = least(me.user_id, p_user) and b = greatest(me.user_id, p_user)));
   end $$;

-- Son 10 dakikada yanlışlıkla "Geç" denen kişiyi geri getirir.
create function public.undo_pass(p_to uuid) returns jsonb language plpgsql security definer set search_path = '' as
$$ declare me private.presence := private.require_city(); n int; begin
     delete from private.swipes where from_id = me.user_id and to_id = p_to and not liked and created_at > now() - interval '10 minutes';
     get diagnostics n = row_count;
     return to_jsonb(n > 0);
   end $$;

-- ───────────── Etiketleme ─────────────

create table private.city_mentions (
  message_id  bigint not null references private.city_messages on delete cascade,
  user_id     uuid not null references private.profiles on delete cascade,
  name        text not null,                    -- mesajda yazdığı hâliyle
  primary key (message_id, user_id)
);
create index on private.city_mentions (user_id, message_id desc);

create table private.city_reads (
  user_id  uuid primary key references private.profiles on delete cascade,
  city_id  bigint not null references private.cities on delete cascade,
  last_id  bigint not null
);

create or replace function private.city_message_json(g private.city_messages, me uuid) returns jsonb language sql stable as
$$ select jsonb_build_object('id', g.id, 'user_id', p.id, 'name', p.name, 'age', private.age(p.birth_date),
     'photo', private.photo_list(p.id)->>0, 'mine', p.id = me, 'body', g.body, 'at', g.created_at,
     'mentions', (select coalesce(jsonb_agg(jsonb_build_object('id', t.user_id, 'name', t.name)), '[]') from private.city_mentions t where t.message_id = g.id),
     'to_me', exists (select 1 from private.city_mentions t where t.message_id = g.id and t.user_id = me))
     from private.profiles p where p.id = g.sender $$;

drop function public.send_city_message(text);
create function public.send_city_message(p_body text, p_mentions uuid[] default '{}') returns jsonb
language plpgsql security definer set search_path = '' as
$$ declare me private.presence := private.require_city(); g private.city_messages; begin
     p_body := btrim(regexp_replace(p_body, '\s+', ' ', 'g'));
     if p_body is null or char_length(p_body) not between 1 and 300 then perform private.fail('bad_city_message'); end if;
     if p_body ~* '(https?://|www\.|\mt\.me/|\mwa\.me|\m[a-z0-9-]+\.(com|net|org|info|app|xyz|link|site|online|shop|club|vip)\M)'
        or p_body ~ '(\d[\s().+/-]*){10,}' then perform private.fail('no_contact'); end if;
     if cardinality(p_mentions) > 3 then perform private.fail('too_many_mentions'); end if;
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
     -- Etiketlenebilen: aynı şehirde olan ve ya odada yazmış ya da eşleşilmiş kişi. Uymayan etiket sessizce düşer;
     -- hata verilseydi engellendiği anlaşılırdı.
     insert into private.city_mentions (message_id, user_id, name)
       select g.id, p.id, p.name from private.profiles p join private.presence s on s.user_id = p.id
        where p.id = any (coalesce(p_mentions, '{}')) and p.id <> me.user_id and s.city_id = me.city_id and p.banned_at is null
          and not private.is_blocked(me.user_id, p.id) and position('@' || p.name in p_body) > 0
          and (exists (select 1 from private.city_messages w where w.sender = p.id and w.city_id = me.city_id)
               or exists (select 1 from private.matches m where m.a = least(me.user_id, p.id) and m.b = greatest(me.user_id, p.id) and m.ended_at is null));
     return private.city_message_json(g, me.user_id);
   end $$;

-- Sohbetler ekranındaki şehir satırı: son mesaj, okunmamış sayısı ve kaç kez etiketlendiğin.
create function public.city_status() returns jsonb language plpgsql stable security definer set search_path = '' as
$$ declare me private.presence := private.require_city(); demo boolean; seen bigint; begin
     select is_demo into demo from private.cities where id = me.city_id;
     select last_id into seen from private.city_reads where user_id = me.user_id and city_id = me.city_id;
     return (with room as (
       select g.id, g.sender, g.body, p.name from private.city_messages g join private.profiles p on p.id = g.sender
        where g.city_id = me.city_id and not g.hidden and p.banned_at is null
          and (demo or g.created_at > now() - interval '24 hours') and not private.is_blocked(me.user_id, g.sender)
        order by g.id desc limit 300)
       select jsonb_build_object(
         'last', (select jsonb_build_object('name', name, 'body', body, 'mine', sender = me.user_id) from room order by id desc limit 1),
         -- Odaya hiç girmemiş kişiye "99 okunmamış" gösterilmez.
         'unread', case when seen is null then 0 else (select count(*) from room where id > seen and sender <> me.user_id) end,
         'mentions', (select count(*) from room r join private.city_mentions t on t.message_id = r.id and t.user_id = me.user_id where r.id > coalesce(seen, 0))));
   end $$;

create function public.city_seen(p_id bigint) returns void language plpgsql security definer set search_path = '' as
$$ declare me private.presence := private.require_city(); begin
     insert into private.city_reads (user_id, city_id, last_id)
       select me.user_id, me.city_id, g.id from private.city_messages g where g.id = p_id and g.city_id = me.city_id
       on conflict (user_id) do update set last_id = case when private.city_reads.city_id = excluded.city_id
         then greatest(private.city_reads.last_id, excluded.last_id) else excluded.last_id end, city_id = excluded.city_id;
   end $$;

revoke all on function public.person(uuid), public.undo_pass(uuid), public.send_city_message(text, uuid[]), public.city_status(), public.city_seen(bigint) from public, anon, authenticated;
grant execute on function public.person(uuid), public.undo_pass(uuid), public.send_city_message(text, uuid[]), public.city_status(), public.city_seen(bigint) to authenticated;
