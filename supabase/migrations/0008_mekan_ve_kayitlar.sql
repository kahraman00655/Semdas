-- Mekân süzgeci, gitmek istediklerim, check-in geçmişi, rozet sayaçları ve verilerimi indir. 0007'den sonra çalıştırılır.

create table private.saved_venues (
  user_id     uuid not null references private.profiles on delete cascade,
  venue_id    uuid not null references private.venues on delete cascade,
  created_at  timestamptz not null default now(),
  primary key (user_id, venue_id)
);

create or replace function private.venue_json(v private.venues, me private.presence) returns jsonb language sql stable as
$$ select jsonb_build_object(
     'id', v.id, 'saved', exists (select 1 from private.saved_venues x where x.user_id = me.user_id and x.venue_id = v.id), 'name', v.name, 'category', v.category,
     'neighborhood', (select name from private.neighborhoods where id = v.neighborhood_id),
     'distance_m', round(private.distance_m(me.lat, me.lon, v.lat, v.lon)),
     'here', private.distance_m(me.lat, me.lon, v.lat, v.lon) <= v.radius_m,
     'rating', (select round(avg(rating), 1) from (
         select distinct on (user_id) rating from private.checkins
          where venue_id = v.id and rating is not null order by user_id, created_at desc) x),
     'rating_count', (select count(distinct user_id) from private.checkins where venue_id = v.id and rating is not null),
     'active_count', (select count(distinct user_id) from private.checkins where venue_id = v.id and expires_at > now())) $$;

create function public.toggle_saved(p_venue uuid) returns jsonb language plpgsql security definer set search_path = '' as
$$ declare u uuid := private.require_user(); begin
     delete from private.saved_venues where user_id = u and venue_id = p_venue;
     if found then return 'false'; end if;
     if not exists (select 1 from private.venues where id = p_venue and not hidden) then perform private.fail('not_found'); end if;
     if (select count(*) from private.saved_venues where user_id = u) >= 200 then perform private.fail('rate_limit'); end if;
     insert into private.saved_venues values (u, p_venue);
     return 'true';
   end $$;

-- p_sort: near (yakın), rating (puan), busy (şu an kalabalık), saved (kaydettiklerim)
create function public.find_venues(p_query text default '', p_category text default null, p_sort text default 'near') returns jsonb
language plpgsql stable security definer set search_path = '' as
$$ declare me private.presence := private.require_city(); q text; begin
     q := translate(lower('%' || replace(replace(replace(btrim(coalesce(p_query, '')), '\', '\\'), '%', '\%'), '_', '\_') || '%'), 'ıi̇', 'ii');
     return (select coalesce(jsonb_agg(private.venue_json(x.v, me) order by x.n), '[]') from (
       select v, row_number() over (order by
                case p_sort when 'rating' then -(coalesce(s.total, 0) + 10.5) / (coalesce(s.raters, 0) + 3)   -- az oylu mekân tek 5 yıldızla başa geçmesin
                            when 'busy' then -coalesce(b.here, 0) else 0 end,
                private.distance_m(me.lat, me.lon, v.lat, v.lon)) n
         from private.venues v
         left join (select venue_id, sum(rating) total, count(*) raters from (
                      select distinct on (user_id, venue_id) venue_id, rating from private.checkins
                       where city_id = me.city_id and rating is not null order by user_id, venue_id, created_at desc) z group by 1) s on s.venue_id = v.id
         left join (select venue_id, count(distinct user_id) here from private.checkins where city_id = me.city_id and expires_at > now() and venue_id is not null group by 1) b on b.venue_id = v.id
        where v.city_id = me.city_id and not v.hidden
          and (p_category is null or v.category = p_category)
          and (q = '%%' or translate(lower(v.name), 'ıi̇', 'ii') like q)
          and case p_sort when 'rating' then s.raters > 0 when 'busy' then b.here > 0
                          when 'saved' then exists (select 1 from private.saved_venues k where k.user_id = me.user_id and k.venue_id = v.id) else true end
        order by n limit 30) x);
   end $$;

create function public.my_checkins(p_before timestamptz default null) returns jsonb language plpgsql stable security definer set search_path = '' as
$$ declare u uuid := private.require_user(); begin
     return (select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'venue_id', c.venue_id, 'name', coalesce(v.name, n.name), 'category', v.category,
                'city', t.name, 'rating', c.rating, 'comment', c.comment, 'at', c.created_at, 'active', c.expires_at > now(),
                'photos', (select coalesce(jsonb_agg(path), '[]') from private.venue_photos where checkin_id = c.id and not hidden)) order by c.created_at desc), '[]')
       from (select * from private.checkins where user_id = u and (p_before is null or created_at < p_before) order by created_at desc limit 30) c
       join private.cities t on t.id = c.city_id left join private.venues v on v.id = c.venue_id left join private.neighborhoods n on n.id = c.neighborhood_id);
   end $$;

-- Check-in'i puanı, yorumu ve fotoğraflarıyla siler; depodan silinecek dosyaları döndürür.
create function public.delete_checkin(p_id uuid) returns jsonb language plpgsql security definer set search_path = '' as
$$ declare u uuid := private.require_user(); paths jsonb; v uuid; begin
     select venue_id into v from private.checkins where id = p_id and user_id = u;
     if not found then perform private.fail('not_found'); end if;
     select coalesce(jsonb_agg(path), '[]') into paths from private.venue_photos where checkin_id = p_id;
     delete from private.checkins where id = p_id;
     -- O mekânda başka check-in kalmadıysa favorilerden de düşer.
     delete from private.favorite_venues f where f.user_id = u and f.venue_id = v
        and not exists (select 1 from private.checkins c where c.user_id = u and c.venue_id = v);
     return paths;
   end $$;

-- Rozetler için sayaçlar. Yalnızca kişinin kendisine verilir.
create function public.my_stats() returns jsonb language plpgsql stable security definer set search_path = '' as
$$ declare u uuid := private.require_user(); begin
     return (select jsonb_build_object('checkins', count(*), 'venues', count(distinct c.venue_id), 'hoods', count(distinct c.neighborhood_id),
        'categories', count(distinct v.category), 'rated', count(distinct c.venue_id) filter (where c.rating is not null),
        'photos', (select count(*) from private.venue_photos p join private.checkins k on k.id = p.checkin_id where k.user_id = u),
        'mornings', count(*) filter (where extract(hour from c.created_at at time zone 'Europe/Istanbul') between 5 and 8),
        'nights', count(*) filter (where extract(hour from c.created_at at time zone 'Europe/Istanbul') >= 22),
        'regular', coalesce((select max(k) from (select count(*) k from private.checkins where user_id = u and venue_id is not null group by venue_id) x), 0))
       from private.checkins c left join private.venues v on v.id = c.venue_id where c.user_id = u);
   end $$;

-- KVKK erişim hakkı: kişinin kendi verisinin tamamı. Karşı tarafın yazdıkları ve kimin beğendiği dahil edilmez.
create function public.export_me() returns jsonb language plpgsql stable security definer set search_path = '' as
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
       'sehir_mesajlari', (select coalesce(jsonb_agg(jsonb_build_object('metin', body, 'zaman', created_at) order by id), '[]') from private.city_messages where sender = u),
       'begeni_sayisi', (select count(*) from private.swipes where from_id = u and liked),
       'eslesme_sayisi', (select count(*) from private.matches where u in (a, b)),
       'engellediklerin', (select count(*) from private.blocks where blocker = u),
       'yaptigin_sikayetler', (select coalesce(jsonb_agg(jsonb_build_object('tur', kind, 'sebep', reason, 'zaman', created_at)), '[]') from private.reports where reporter = u));
   end $$;

revoke all on function public.toggle_saved(uuid), public.find_venues(text, text, text), public.my_checkins(timestamptz), public.delete_checkin(uuid), public.my_stats(), public.export_me() from public, anon, authenticated;
grant execute on function public.toggle_saved(uuid), public.find_venues(text, text, text), public.my_checkins(timestamptz), public.delete_checkin(uuid), public.my_stats(), public.export_me() to authenticated;
