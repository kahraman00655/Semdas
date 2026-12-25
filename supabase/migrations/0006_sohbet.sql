-- Sohbet geliştirmeleri: beğeniye not, tepki, geri alma, buluşma önerisi, eski mesajlar. 0005'ten sonra çalıştırılır.

alter table private.swipes add column note text check (char_length(note) <= 140);

-- rev: satır her değiştiğinde büyür. Uygulama "şu rev'den sonra ne değişti" diye sorar;
-- böylece tepki, geri alma ve buluşma yanıtı da yeni mesaj gibi anında görünür.
create sequence private.message_rev;
alter table private.messages
  add column kind        text not null default 'text' check (kind in ('text','meetup')),
  add column unsent_at   timestamptz,
  add column unsent_body text,
  add column rev         bigint not null default nextval('private.message_rev');
create index on private.messages (match_id, rev);

create table private.message_reactions (
  message_id  bigint not null references private.messages on delete cascade,
  user_id     uuid not null references private.profiles on delete cascade,
  emoji       text not null check (emoji in ('❤️','😂','👍','😮','😢','🔥')),
  primary key (message_id, user_id)
);

create table private.meetups (
  message_id  bigint primary key references private.messages on delete cascade,
  venue_id    uuid not null references private.venues on delete cascade,
  starts_at   timestamptz not null,
  status      text not null default 'open' check (status in ('open','accepted','declined','cancelled'))
);

create function private.message_json(g private.messages, me uuid) returns jsonb language sql stable as
$$ select jsonb_build_object('id', g.id, 'rev', g.rev, 'mine', g.sender = me, 'kind', g.kind, 'at', g.created_at,
     'body', case when g.hidden then 'Mesaj kaldırıldı' else g.body end, 'gone', g.hidden or g.unsent_at is not null,
     'my_reaction', (select emoji from private.message_reactions where message_id = g.id and user_id = me),
     'their_reaction', (select emoji from private.message_reactions where message_id = g.id and user_id <> me),
     'meetup', (select jsonb_build_object('venue_id', v.id, 'venue', v.name, 'category', v.category, 'neighborhood', n.name, 'starts_at', t.starts_at, 'status', t.status)
                  from private.meetups t join private.venues v on v.id = t.venue_id left join private.neighborhoods n on n.id = v.neighborhood_id where t.message_id = g.id)) $$;

drop function public.messages(uuid, bigint);
-- p_rev = 0: son 50 mesaj. p_rev > 0: o zamandan beri değişenler. p_before: daha eski 50 mesaj.
create function public.messages(p_match uuid, p_rev bigint default 0, p_before bigint default null) returns jsonb
language plpgsql security definer set search_path = '' as
$$ declare me private.presence := private.require_city(); m private.matches; r jsonb; last_id bigint; begin
     m := private.my_match(me.user_id, p_match);
     select coalesce(jsonb_agg(private.message_json(x, me.user_id) order by x.id), '[]'), max(x.id) into r, last_id
       from (select g.* from private.messages g where g.match_id = m.id
               and case when p_before is not null then g.id < p_before else g.rev > coalesce(p_rev, 0) end
              order by g.id desc limit case when p_before is null and coalesce(p_rev, 0) > 0 then 200 else 50 end) x;
     if last_id is not null and p_before is null then
       update private.matches set a_read = case when a = me.user_id then greatest(a_read, last_id) else a_read end,
                                  b_read = case when b = me.user_id then greatest(b_read, last_id) else b_read end where id = m.id;
     end if;
     return r;
   end $$;

create or replace function public.send_message(p_match uuid, p_body text) returns jsonb language plpgsql security definer set search_path = '' as
$$ declare me private.presence := private.require_city(); m private.matches; g private.messages; begin
     m := private.my_match(me.user_id, p_match);
     p_body := btrim(p_body, E' \n\t');
     if p_body is null or char_length(p_body) not between 1 and 1000 then perform private.fail('bad_message'); end if;
     if (select count(*) from private.messages where sender = me.user_id and created_at > now() - interval '1 minute') >= 30 then
       perform private.fail('rate_limit');
     end if;
     insert into private.messages (match_id, sender, body) values (m.id, me.user_id, p_body) returning * into g;
     return private.message_json(g, me.user_id);
   end $$;

-- Kendi sohbetindeki bir mesajı getirir, değilse hata verir.
create function private.my_message(u uuid, p_id bigint) returns private.messages language plpgsql stable as
$$ declare g private.messages; begin
     select * into g from private.messages where id = p_id;
     if not found then perform private.fail('not_found'); end if;
     perform private.my_match(u, g.match_id);
     return g;
   end $$;
create function private.touch(p_id bigint, u uuid) returns jsonb language plpgsql as
$$ declare g private.messages; begin
     update private.messages set rev = nextval('private.message_rev') where id = p_id returning * into g;
     return private.message_json(g, u);
   end $$;

create function public.react(p_message bigint, p_emoji text) returns jsonb language plpgsql security definer set search_path = '' as
$$ declare me private.presence := private.require_city(); g private.messages; begin
     g := private.my_message(me.user_id, p_message);
     if g.hidden or g.unsent_at is not null then perform private.fail('not_found'); end if;
     if p_emoji is null then delete from private.message_reactions where message_id = g.id and user_id = me.user_id;
     elsif p_emoji not in ('❤️','😂','👍','😮','😢','🔥') then perform private.fail('bad_details');
     else insert into private.message_reactions values (g.id, me.user_id, p_emoji) on conflict (message_id, user_id) do update set emoji = excluded.emoji;
     end if;
     return private.touch(g.id, me.user_id);
   end $$;

-- 10 dakika içinde geri alınır. Asıl metin 30 gün yalnızca şikayet için saklanır: "yaz, incit, sil" yoluyla kaçılamasın.
create function public.unsend_message(p_message bigint) returns jsonb language plpgsql security definer set search_path = '' as
$$ declare me private.presence := private.require_city(); g private.messages; begin
     g := private.my_message(me.user_id, p_message);
     if g.sender <> me.user_id or g.kind <> 'text' or g.unsent_at is not null then perform private.fail('not_found'); end if;
     if g.created_at < now() - interval '10 minutes' then perform private.fail('too_late'); end if;
     update private.messages set unsent_body = body, body = 'Mesaj geri alındı', unsent_at = now() where id = g.id;
     delete from private.message_reactions where message_id = g.id;
     update private.messages set unsent_body = null where unsent_at < now() - interval '30 days' and unsent_body is not null;
     return private.touch(g.id, me.user_id);
   end $$;

create function public.propose_meetup(p_match uuid, p_venue uuid, p_at timestamptz) returns jsonb language plpgsql security definer set search_path = '' as
$$ declare me private.presence := private.require_city(); m private.matches; v private.venues; g private.messages; begin
     m := private.my_match(me.user_id, p_match);
     select * into v from private.venues where id = p_venue and city_id = me.city_id and not hidden;
     if not found then perform private.fail('not_found'); end if;
     if p_at is null or p_at < now() - interval '5 minutes' or p_at > now() + interval '30 days' then perform private.fail('bad_time'); end if;
     if (select count(*) from private.messages x join private.meetups t on t.message_id = x.id
          where x.match_id = m.id and x.sender = me.user_id and t.status = 'open' and t.starts_at > now()) >= 3 then perform private.fail('too_many_meetups'); end if;
     insert into private.messages (match_id, sender, body, kind) values (m.id, me.user_id, 'Buluşma önerisi: ' || v.name, 'meetup') returning * into g;
     insert into private.meetups (message_id, venue_id, starts_at) values (g.id, v.id, p_at);
     return private.message_json(g, me.user_id);
   end $$;

-- Öneriyi yalnızca karşı taraf kabul ya da reddeder; iki taraf da istediği an iptal edebilir.
create function public.answer_meetup(p_message bigint, p_answer text) returns jsonb language plpgsql security definer set search_path = '' as
$$ declare me private.presence := private.require_city(); g private.messages; t private.meetups; begin
     g := private.my_message(me.user_id, p_message);
     select * into t from private.meetups where message_id = g.id for update;
     if not found then perform private.fail('not_found'); end if;
     if p_answer = 'cancelled' and t.status in ('open','accepted') then null;
     elsif p_answer in ('accepted','declined') and t.status = 'open' and g.sender <> me.user_id then
       if t.starts_at < now() - interval '3 hours' then perform private.fail('too_late'); end if;
     else perform private.fail('not_found'); end if;
     update private.meetups set status = p_answer where message_id = g.id;
     return private.touch(g.id, me.user_id);
   end $$;

drop function public.swipe(uuid, boolean);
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

create or replace function public.matches() returns jsonb language plpgsql stable security definer set search_path = '' as
$$ declare me private.presence := private.require_city(); begin
     return (select coalesce(jsonb_agg(j order by t desc), '[]') from (
       select coalesce(l.created_at, m.created_at) t, jsonb_build_object(
          'id', m.id, 'user_id', o.id, 'name', o.name, 'age', private.age(o.birth_date), 'bio', o.bio,
          'photos', private.photo_list(o.id), 'created_at', m.created_at,
          'last', case when l.id is null then null else jsonb_build_object('body', case when l.hidden then 'Mesaj kaldırıldı' else l.body end,
                         'mine', l.sender = me.user_id, 'at', l.created_at) end,
          -- Son sözü karşı taraf söylediyse sıra sende.
          'my_turn', coalesce(l.sender <> me.user_id, false),
          'unread', (select count(*) from private.messages g where g.match_id = m.id and g.sender <> me.user_id
                      and g.id > case when m.a = me.user_id then m.a_read else m.b_read end)) j
         from private.matches m
         join private.profiles o on o.id = case when m.a = me.user_id then m.b else m.a end
         left join lateral (select * from private.messages g where g.match_id = m.id order by g.id desc limit 1) l on true
        where me.user_id in (m.a, m.b) and m.ended_at is null and o.banned_at is null
          and not private.is_blocked(me.user_id, o.id)) x);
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

revoke all on function public.messages(uuid, bigint, bigint), public.react(bigint, text), public.unsend_message(bigint), public.propose_meetup(uuid, uuid, timestamptz),
  public.answer_meetup(bigint, text), public.swipe(uuid, boolean, text) from public, anon, authenticated;
grant execute on function public.messages(uuid, bigint, bigint), public.react(bigint, text), public.unsend_message(bigint), public.propose_meetup(uuid, uuid, timestamptz),
  public.answer_meetup(bigint, text), public.swipe(uuid, boolean, text) to authenticated;
