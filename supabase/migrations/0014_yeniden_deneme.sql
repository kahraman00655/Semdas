-- Kopan bağlantıda yeniden deneme: aynı istek ikinci kez gelirse kayıt çoğalmaz, hata da çıkmaz.
create or replace function private.new_checkin(me private.presence, p_venue uuid, p_neighborhood bigint, p_rating int, p_comment text)
returns uuid language plpgsql as
$$ declare new_id uuid; begin
     -- Yanıtı yolda kaybolan check-in yeniden denenirse (aynı yer, aynı puan ve yorum) ilki yerine geçer; iki kez sayılmaz.
     delete from private.checkins c where c.user_id = me.user_id and c.created_at > now() - interval '10 minutes'
        and c.venue_id is not distinct from p_venue and c.neighborhood_id is not distinct from p_neighborhood
        and c.rating is not distinct from p_rating and c.comment is not distinct from nullif(btrim(p_comment), '');
     if (select count(*) from private.checkins where user_id = me.user_id and created_at > now() - interval '24 hours') >= 20 then
       perform private.fail('rate_limit');
     end if;
     update private.checkins set expires_at = now() where user_id = me.user_id and expires_at > now();
     insert into private.checkins (user_id, city_id, neighborhood_id, venue_id, rating, comment)
       values (me.user_id, me.city_id, p_neighborhood, p_venue, p_rating, nullif(btrim(p_comment), '')) returning id into new_id;
     return new_id;
   end $$;

create or replace function public.send_city_message(p_body text, p_mentions uuid[] default '{}') returns jsonb
language plpgsql security definer set search_path = '' as
$$ declare me private.presence := private.require_city(); g private.city_messages; begin
     p_body := btrim(regexp_replace(p_body, '\s+', ' ', 'g'));
     if p_body is null or char_length(p_body) not between 1 and 300 then perform private.fail('bad_city_message'); end if;
     if p_body ~* '(https?://|www\.|\mt\.me/|\mwa\.me|\m[a-z0-9-]+\.(com|net|org|info|app|xyz|link|site|online|shop|club|vip)\M)'
        or p_body ~ '(\d[\s().+/-]*){10,}' then perform private.fail('no_contact'); end if;
     if cardinality(p_mentions) > 3 then perform private.fail('too_many_mentions'); end if;
     perform pg_advisory_xact_lock(hashtextextended('sehir' || me.user_id::text, 0));
     -- Hemen yeniden denenen aynı mesaj hata değil, zaten yazılmış olandır.
     select * into g from private.city_messages where sender = me.user_id and city_id = me.city_id and body = p_body and not hidden
        and created_at > now() - interval '1 minute' order by id desc limit 1;
     if found then return private.city_message_json(g, me.user_id); end if;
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

create or replace function public.propose_meetup(p_match uuid, p_venue uuid, p_at timestamptz) returns jsonb language plpgsql security definer set search_path = '' as
$$ declare me private.presence := private.require_city(); m private.matches; v private.venues; g private.messages; begin
     m := private.my_match(me.user_id, p_match);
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

create or replace function public.ask_question(p_match uuid, p_question text, p_answer text) returns jsonb language plpgsql security definer set search_path = '' as
$$ declare me private.presence := private.require_city(); m private.matches; g private.messages; begin
     m := private.my_match(me.user_id, p_match);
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
