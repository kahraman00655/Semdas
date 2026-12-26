-- Semtdaş: yeni bir Supabase projesi için tek seferlik kurulum. Elle düzenleme; scripts/kurulum-dosyasi.sh üretir.
begin;
-- Semtdaş: veritabanı şeması ve tüm iş kuralları.
-- Tablolar "private" şemasında durur, API'den doğrudan okunamaz.
-- Uygulama yalnızca aşağıdaki public.* fonksiyonlarını çağırabilir.
-- Kimsenin koordinatı hiçbir fonksiyondan dışarı çıkmaz.

create schema if not exists private;
revoke all on schema private from public, anon, authenticated;

-- ───────────────────────── Tablolar ─────────────────────────

create table private.cities (
  id          bigint generated always as identity primary key,
  name        text not null,
  osm_id      bigint unique,
  center_lat  float8 not null,
  center_lon  float8 not null,
  is_demo     boolean not null default false,
  active      boolean not null default true
);

create table private.neighborhoods (
  id        bigint generated always as identity primary key,
  city_id   bigint not null references private.cities on delete cascade,
  name      text not null,
  district  text,
  osm_id    bigint unique
);
create index on private.neighborhoods (city_id);

-- Bir alanın birden fazla parçası olabilir (adalar, ayrık bölgeler).
create table private.rings (
  id               bigint generated always as identity primary key,
  city_id          bigint references private.cities on delete cascade,
  neighborhood_id  bigint references private.neighborhoods on delete cascade,
  ring             polygon not null,                       -- (lon, lat) noktaları
  bbox             box generated always as (box(ring)) stored,
  check (num_nonnulls(city_id, neighborhood_id) = 1)
);
create index rings_bbox on private.rings using gist (bbox);

create table private.profiles (
  id            uuid primary key references auth.users on delete cascade,
  name          text not null check (char_length(name) between 2 and 30),
  birth_date    date not null,
  bio           text not null check (char_length(bio) between 10 and 300),
  hide_checkins boolean not null default false,
  terms_at      timestamptz not null default now(),
  banned_at     timestamptz,
  created_at    timestamptz not null default now()
);

create table private.profile_photos (
  id        bigint generated always as identity primary key,
  user_id   uuid not null references private.profiles on delete cascade,
  path      text not null unique,
  position  int not null,
  hidden    boolean not null default false
);
create index on private.profile_photos (user_id, position);

create table private.presence (
  user_id          uuid primary key references private.profiles on delete cascade,
  city_id          bigint references private.cities on delete set null,
  neighborhood_id  bigint references private.neighborhoods on delete set null,
  lat              float8 not null,
  lon              float8 not null,
  updated_at       timestamptz not null default now()
);
create index on private.presence (city_id, updated_at desc);

create table private.venues (
  id               uuid primary key default gen_random_uuid(),
  city_id          bigint not null references private.cities on delete cascade,
  neighborhood_id  bigint references private.neighborhoods on delete set null,
  name             text not null check (char_length(name) between 2 and 80),
  category         text not null,
  lat              float8 not null,
  lon              float8 not null,
  radius_m         int not null default 80 check (radius_m between 30 and 600),
  osm_key          text unique,
  created_by       uuid references private.profiles on delete set null,
  hidden           boolean not null default false,
  created_at       timestamptz not null default now()
);
create index on private.venues (city_id, lat, lon);

create table private.checkins (
  id               uuid primary key default gen_random_uuid(),
  user_id          uuid not null references private.profiles on delete cascade,
  city_id          bigint not null references private.cities on delete cascade,
  neighborhood_id  bigint references private.neighborhoods on delete cascade,
  venue_id         uuid references private.venues on delete cascade,
  rating           int check (rating between 1 and 5),
  comment          text check (char_length(comment) <= 280),
  comment_hidden   boolean not null default false,
  created_at       timestamptz not null default now(),
  expires_at       timestamptz not null default now() + interval '3 hours',
  check (venue_id is not null or neighborhood_id is not null),
  check (venue_id is not null or (rating is null and comment is null))
);
create index on private.checkins (user_id, expires_at desc);
create index on private.checkins (venue_id, created_at desc);
create index on private.checkins (neighborhood_id, expires_at desc);

create table private.venue_photos (
  id          bigint generated always as identity primary key,
  checkin_id  uuid not null references private.checkins on delete cascade,
  path        text not null unique,
  hidden      boolean not null default false
);
create index on private.venue_photos (checkin_id);

create table private.swipes (
  from_id     uuid not null references private.profiles on delete cascade,
  to_id       uuid not null references private.profiles on delete cascade,
  liked       boolean not null,
  created_at  timestamptz not null default now(),
  primary key (from_id, to_id),
  check (from_id <> to_id)
);
create index on private.swipes (to_id, from_id) where liked;

create table private.matches (
  id          uuid primary key default gen_random_uuid(),
  a           uuid not null references private.profiles on delete cascade,
  b           uuid not null references private.profiles on delete cascade,
  a_read      bigint not null default 0,
  b_read      bigint not null default 0,
  created_at  timestamptz not null default now(),
  ended_at    timestamptz,
  unique (a, b),
  check (a < b)
);
create index on private.matches (b);

create table private.messages (
  id          bigint generated always as identity primary key,
  match_id    uuid not null references private.matches on delete cascade,
  sender      uuid not null references private.profiles on delete cascade,
  body        text not null check (char_length(body) between 1 and 1000),
  hidden      boolean not null default false,
  created_at  timestamptz not null default now()
);
create index on private.messages (match_id, id desc);
create index on private.messages (sender, created_at desc);

create table private.blocks (
  blocker     uuid not null references private.profiles on delete cascade,
  blocked     uuid not null references private.profiles on delete cascade,
  created_at  timestamptz not null default now(),
  primary key (blocker, blocked)
);
create index on private.blocks (blocked);

create table private.reports (
  id           bigint generated always as identity primary key,
  reporter     uuid references private.profiles on delete set null,
  kind         text not null check (kind in ('user','venue','venue_photo','comment','message')),
  target_id    text not null,
  target_user  uuid references private.profiles on delete set null,
  reason       text not null,
  details      text check (char_length(details) <= 500),
  evidence     jsonb,                       -- şikayet anındaki içerik
  status       text not null default 'open' check (status in ('open','dismissed','removed','banned')),
  resolved_by  uuid,
  resolved_at  timestamptz,
  created_at   timestamptz not null default now()
);
create index on private.reports (status, created_at);
create unique index reports_once on private.reports (reporter, kind, target_id) where status = 'open';

create table private.moderators (user_id uuid primary key references auth.users on delete cascade);

-- Google Play incelemecisi şehir dışında olduğu için uygulamaya giremez.
-- Bu tablodaki hesaplar yalnızca "demo" şehrini görür; gerçek kullanıcıları göremez.
create table private.reviewers (
  user_id  uuid primary key references auth.users on delete cascade,
  city_id  bigint not null references private.cities on delete cascade
);

-- Kapatılan hesapla yeniden kayıt olunmasın diye e-postanın özeti saklanır.
create table private.banned_emails (email_hash text primary key, created_at timestamptz not null default now());

-- ───────────────────────── Yardımcılar ─────────────────────────

create function private.fail(code text) returns void language plpgsql as
$$ begin raise exception using errcode = 'P0001', message = code; end $$;

create function private.distance_m(lat1 float8, lon1 float8, lat2 float8, lon2 float8)
returns float8 language sql immutable parallel safe as
$$ select 12742000 * asin(least(1, sqrt(
     sin(radians(lat2 - lat1) / 2) ^ 2 +
     cos(radians(lat1)) * cos(radians(lat2)) * sin(radians(lon2 - lon1) / 2) ^ 2))) $$;

create function private.email_hash(mail text) returns text language sql immutable as
$$ select encode(sha256(convert_to(lower(mail), 'UTF8')), 'hex') $$;

create function private.age(birth date) returns int language sql stable as
$$ select extract(year from age(current_date, birth))::int $$;

create function private.city_at(p_lat float8, p_lon float8) returns bigint language sql stable as
$$ select r.city_id from private.rings r join private.cities c on c.id = r.city_id
    where c.active and r.bbox @> box(point(p_lon, p_lat), point(p_lon, p_lat))
      and r.ring @> point(p_lon, p_lat) limit 1 $$;

create function private.neighborhood_at(p_city bigint, p_lat float8, p_lon float8) returns bigint language sql stable as
$$ select n.id from private.rings r join private.neighborhoods n on n.id = r.neighborhood_id
    where n.city_id = p_city and r.bbox @> box(point(p_lon, p_lat), point(p_lon, p_lat))
      and r.ring @> point(p_lon, p_lat) order by area(r.bbox) limit 1 $$;

-- Giriş yapmış, profili tamam, kapatılmamış kullanıcı.
create function private.require_user() returns uuid language plpgsql stable as
$$ declare u uuid := auth.uid(); b timestamptz; begin
     if u is null then perform private.fail('not_signed_in'); end if;
     select banned_at into b from private.profiles where id = u;
     if not found then perform private.fail('no_profile'); end if;
     if b is not null then perform private.fail('banned'); end if;
     return u;
   end $$;

-- Son 15 dakikada desteklenen bir şehirde görülmüş olmak zorunlu.
create function private.require_city() returns private.presence language plpgsql stable as
$$ declare u uuid := private.require_user(); p private.presence; begin
     select * into p from private.presence where user_id = u;
     if not found or p.updated_at < now() - interval '15 minutes' then perform private.fail('location_stale'); end if;
     if p.city_id is null then perform private.fail('outside_city'); end if;
     return p;
   end $$;

create function private.is_blocked(x uuid, y uuid) returns boolean language sql stable as
$$ select exists (select 1 from private.blocks where (blocker = x and blocked = y) or (blocker = y and blocked = x)) $$;

-- Konumu doğrular ve kaydeder. Tüm konum kararları bu fonksiyondan geçer.
create function private.locate(p_lat float8, p_lon float8, p_accuracy float8, p_mocked boolean)
returns private.presence language plpgsql as
$$ declare
     u uuid := private.require_user();
     prev private.presence; cur private.presence;
     d float8; secs float8; demo private.cities; demo_city bigint;
   begin
     select city_id into demo_city from private.reviewers where user_id = u;
     if demo_city is not null then
       select * into demo from private.cities where id = demo_city;
       p_lat := demo.center_lat; p_lon := demo.center_lon; p_accuracy := 10; p_mocked := false;
     end if;

     if p_lat is null or p_lon is null or p_lat not between -90 and 90 or p_lon not between -180 and 180
        or p_lat = 'NaN' or p_lon = 'NaN' then perform private.fail('bad_location'); end if;
     if p_mocked then perform private.fail('mock_location'); end if;
     if p_accuracy is null or p_accuracy < 0 or p_accuracy > 150 then perform private.fail('low_accuracy'); end if;

     -- Aynı hesabın eşzamanlı iki isteği hız kontrolünü atlatamasın.
     select * into prev from private.presence where user_id = u for update;
     if found and demo_city is null then
       d := private.distance_m(prev.lat, prev.lon, p_lat, p_lon);
       secs := greatest(1, extract(epoch from now() - prev.updated_at));
       -- 2 km üstü sıçramalar: karada 250 km/s, uçuş mesafesinde 900 km/s üstü inandırıcı değil.
       if d > 2000 and d / secs > (case when d > 100000 then 250 else 70 end) then
         perform private.fail('impossible_speed');
       end if;
     end if;

     cur.user_id := u; cur.lat := p_lat; cur.lon := p_lon; cur.updated_at := now();
     cur.city_id := coalesce(demo_city, private.city_at(p_lat, p_lon));
     cur.neighborhood_id := case when cur.city_id is null then null
                                 else private.neighborhood_at(cur.city_id, p_lat, p_lon) end;
     insert into private.presence values (cur.*)
       on conflict (user_id) do update set city_id = excluded.city_id, neighborhood_id = excluded.neighborhood_id,
         lat = excluded.lat, lon = excluded.lon, updated_at = excluded.updated_at;

     -- Şehirden çıkan kişinin check-in'i hemen biter.
     update private.checkins set expires_at = now()
       where user_id = u and expires_at > now() and city_id is distinct from cur.city_id;
     return cur;
   end $$;

create function private.photo_list(u uuid) returns jsonb language sql stable as
$$ select coalesce(jsonb_agg(path order by position), '[]') from private.profile_photos where user_id = u and not hidden $$;

create function private.active_checkin(u uuid) returns private.checkins language sql stable as
$$ select * from private.checkins where user_id = u and expires_at > now() order by created_at desc limit 1 $$;

-- İki kişi arasındaki yakınlık. Mesafe, karşı tarafın yaklaşık 1 km'lik kareye
-- yuvarlanmış konumundan hesaplanır ve aralık olarak verilir; böylece konum
-- değiştirip mesafe okuyarak (üçgenleme) kimsenin yeri bulunamaz.
create function private.proximity(me private.presence, mine private.checkins, other uuid)
returns jsonb language plpgsql stable as
$$ declare o private.presence; c private.checkins; hidden boolean; km float8; begin
     select * into o from private.presence where user_id = other;
     select hide_checkins into hidden from private.profiles where id = other;
     select * into c from private.active_checkin(other);
     if c.id is not null and mine.id is not null and not hidden then
       if c.venue_id = mine.venue_id then
         return jsonb_build_object('rank', 0, 'label', 'Aynı mekânda');
       elsif c.neighborhood_id = mine.neighborhood_id then
         return jsonb_build_object('rank', 1, 'label', 'Aynı mahallede');
       end if;
     end if;
     km := private.distance_m(me.lat, me.lon, floor(o.lat * 100) / 100 + 0.005, floor(o.lon * 80) / 80 + 0.00625) / 1000;
     return case when km < 2  then jsonb_build_object('rank', 2, 'label', '2 km''den yakın')
                 when km < 5  then jsonb_build_object('rank', 3, 'label', '2-5 km uzakta')
                 when km < 10 then jsonb_build_object('rank', 4, 'label', '5-10 km uzakta')
                 else              jsonb_build_object('rank', 5, 'label', '10 km''den uzak') end;
   end $$;

create function private.venue_json(v private.venues, me private.presence) returns jsonb language sql stable as
$$ select jsonb_build_object(
     'id', v.id, 'name', v.name, 'category', v.category,
     'neighborhood', (select name from private.neighborhoods where id = v.neighborhood_id),
     'distance_m', round(private.distance_m(me.lat, me.lon, v.lat, v.lon)),
     'here', private.distance_m(me.lat, me.lon, v.lat, v.lon) <= v.radius_m,
     'rating', (select round(avg(rating), 1) from (
         select distinct on (user_id) rating from private.checkins
          where venue_id = v.id and rating is not null order by user_id, created_at desc) x),
     'rating_count', (select count(distinct user_id) from private.checkins where venue_id = v.id and rating is not null),
     'active_count', (select count(distinct user_id) from private.checkins where venue_id = v.id and expires_at > now())) $$;

create function private.valid_paths(u uuid, paths text[]) returns boolean language sql immutable as
$$ select coalesce(bool_and(p ~ ('^' || u::text || '/[A-Za-z0-9_-]{8,64}\.jpg$')), true)
          and count(distinct p) = count(*) from unnest(paths) p $$;

-- ───────────────────────── API: hesap ─────────────────────────

create function public.me() returns jsonb language plpgsql stable security definer set search_path = '' as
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
                                     'bio', p.bio, 'photos', private.photo_list(u)),
       'checkin', case when c.id is null then null else jsonb_build_object(
         'id', c.id, 'kind', case when c.venue_id is null then 'neighborhood' else 'venue' end,
         'venue_id', c.venue_id,
         'name', coalesce((select name from private.venues where id = c.venue_id),
                          (select name from private.neighborhoods where id = c.neighborhood_id)),
         'expires_at', c.expires_at) end);
   end $$;

create function public.save_profile(p_name text, p_birth_date date, p_bio text, p_photos text[], p_accept_terms boolean)
returns jsonb language plpgsql security definer set search_path = '' as
$$ declare u uuid := auth.uid(); old private.profiles; mail text; begin
     if u is null then perform private.fail('not_signed_in'); end if;
     p_name := btrim(regexp_replace(p_name, '\s+', ' ', 'g')); p_bio := btrim(p_bio);
     if p_name is null or char_length(p_name) not between 2 and 30 then perform private.fail('bad_name'); end if;
     if p_bio is null or char_length(p_bio) not between 10 and 300 then perform private.fail('bad_bio'); end if;
     if coalesce(cardinality(p_photos), 0) not between 1 and 6 then perform private.fail('photo_required'); end if;
     if not private.valid_paths(u, p_photos) then perform private.fail('bad_photo'); end if;

     select * into old from private.profiles where id = u for update;
     if found then
       if old.banned_at is not null then perform private.fail('banned'); end if;
       -- Doğum tarihi sonradan değiştirilemez; yaş kuralı böyle aşılamaz.
       update private.profiles set name = p_name, bio = p_bio where id = u;
     else
       if p_accept_terms is not true then perform private.fail('terms_required'); end if;
       if p_birth_date is null or p_birth_date < date '1900-01-01' then perform private.fail('bad_birth_date'); end if;
       if private.age(p_birth_date) < 18 then perform private.fail('underage'); end if;
       select email into mail from auth.users where id = u;
       if exists (select 1 from private.banned_emails where email_hash = private.email_hash(mail)) then perform private.fail('banned'); end if;
       insert into private.profiles (id, name, birth_date, bio) values (u, p_name, p_birth_date, p_bio);
     end if;

     delete from private.reports where created_at < now() - interval '12 months';
     -- Moderatörün kaldırdığı fotoğraf aynı yolla geri gelemez.
     if exists (select 1 from private.profile_photos where user_id = u and hidden and path = any (p_photos)) then
       perform private.fail('bad_photo');
     end if;
     delete from private.profile_photos where user_id = u and not hidden;
     insert into private.profile_photos (user_id, path, position)
       select u, x.path, x.n from unnest(p_photos) with ordinality x(path, n);
     return public.me();
   end $$;

create function public.set_hide_checkins(p_hide boolean) returns void language plpgsql security definer set search_path = '' as
$$ begin update private.profiles set hide_checkins = p_hide where id = private.require_user(); end $$;

create function public.my_photo_paths() returns jsonb language sql stable security definer set search_path = '' as
$$ select coalesce(jsonb_agg(path), '[]') from (
     select path from private.profile_photos where user_id = auth.uid()
     union all
     select vp.path from private.venue_photos vp join private.checkins c on c.id = vp.checkin_id where c.user_id = auth.uid()) x $$;

-- Hesabı ve bağlı her şeyi siler (profil, konum, check-in, beğeni, eşleşme, mesaj).
create function public.delete_account() returns void language plpgsql security definer set search_path = '' as
$$ declare u uuid := auth.uid(); begin
     if u is null then perform private.fail('not_signed_in'); end if;
     delete from auth.users where id = u;
   end $$;

-- ───────────────────────── API: konum ─────────────────────────

create function public.ping(p_lat float8, p_lon float8, p_accuracy float8, p_mocked boolean)
returns jsonb language plpgsql security definer set search_path = '' as
$$ declare p private.presence; begin
     p := private.locate(p_lat, p_lon, p_accuracy, p_mocked);
     return jsonb_build_object('in_city', p.city_id is not null,
       'city', (select name from private.cities where id = p.city_id),
       'neighborhood', (select name from private.neighborhoods where id = p.neighborhood_id),
       'district', (select district from private.neighborhoods where id = p.neighborhood_id));
   end $$;

-- ───────────────────────── API: mekân ve check-in ─────────────────────────

create function public.nearby_venues() returns jsonb language plpgsql stable security definer set search_path = '' as
$$ declare me private.presence := private.require_city(); begin
     return (select coalesce(jsonb_agg(j order by (j->>'distance_m')::float8), '[]') from (
       select private.venue_json(v, me) j from private.venues v
        where v.city_id = me.city_id and not v.hidden
          and v.lat between me.lat - 0.02 and me.lat + 0.02 and v.lon between me.lon - 0.03 and me.lon + 0.03
        order by private.distance_m(me.lat, me.lon, v.lat, v.lon) limit 30) x);
   end $$;

create function public.search_venues(p_query text) returns jsonb language plpgsql stable security definer set search_path = '' as
$$ declare me private.presence := private.require_city(); q text; begin
     q := '%' || replace(replace(replace(btrim(p_query), '\', '\\'), '%', '\%'), '_', '\_') || '%';
     if char_length(q) < 4 then return '[]'; end if;
     return (select coalesce(jsonb_agg(j order by (j->>'distance_m')::float8), '[]') from (
       select private.venue_json(v, me) j from private.venues v
        where v.city_id = me.city_id and not v.hidden
          and translate(lower(v.name), 'ıi̇', 'ii') like translate(lower(q), 'ıi̇', 'ii')
        order by private.distance_m(me.lat, me.lon, v.lat, v.lon) limit 30) x);
   end $$;

create function public.venue(p_id uuid) returns jsonb language plpgsql stable security definer set search_path = '' as
$$ declare me private.presence := private.require_city(); v private.venues; here_now boolean; begin
     select * into v from private.venues where id = p_id and city_id = me.city_id and not hidden;
     if not found then perform private.fail('not_found'); end if;
     -- Şu an mekânda kimlerin olduğunu yalnızca orada check-in yapmış olanlar görür.
     here_now := coalesce((private.active_checkin(me.user_id)).venue_id = v.id, false);
     return private.venue_json(v, me) || jsonb_build_object(
       'here_now', here_now,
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

create function private.new_checkin(me private.presence, p_venue uuid, p_neighborhood bigint, p_rating int, p_comment text)
returns uuid language plpgsql as
$$ declare new_id uuid; begin
     if (select count(*) from private.checkins where user_id = me.user_id and created_at > now() - interval '24 hours') >= 20 then
       perform private.fail('rate_limit');
     end if;
     update private.checkins set expires_at = now() where user_id = me.user_id and expires_at > now();
     insert into private.checkins (user_id, city_id, neighborhood_id, venue_id, rating, comment)
       values (me.user_id, me.city_id, p_neighborhood, p_venue, p_rating, nullif(btrim(p_comment), '')) returning id into new_id;
     return new_id;
   end $$;

create function public.check_in_neighborhood(p_lat float8, p_lon float8, p_accuracy float8, p_mocked boolean)
returns jsonb language plpgsql security definer set search_path = '' as
$$ declare me private.presence; begin
     me := private.locate(p_lat, p_lon, p_accuracy, p_mocked);
     if me.city_id is null then perform private.fail('outside_city'); end if;
     if me.neighborhood_id is null then perform private.fail('no_neighborhood'); end if;
     perform private.new_checkin(me, null, me.neighborhood_id, null, null);
     return public.me();
   end $$;

create function public.check_in_venue(p_venue uuid, p_lat float8, p_lon float8, p_accuracy float8, p_mocked boolean,
                                      p_rating int default null, p_comment text default null, p_photos text[] default '{}')
returns jsonb language plpgsql security definer set search_path = '' as
$$ declare me private.presence; v private.venues; cid uuid; begin
     me := private.locate(p_lat, p_lon, p_accuracy, p_mocked);
     if me.city_id is null then perform private.fail('outside_city'); end if;
     select * into v from private.venues where id = p_venue and city_id = me.city_id and not hidden;
     if not found then perform private.fail('not_found'); end if;
     if private.distance_m(me.lat, me.lon, v.lat, v.lon) > v.radius_m then perform private.fail('not_at_venue'); end if;
     if p_rating is not null and p_rating not between 1 and 5 then perform private.fail('bad_rating'); end if;
     if char_length(p_comment) > 280 then perform private.fail('bad_comment'); end if;
     if coalesce(cardinality(p_photos), 0) > 3 then perform private.fail('too_many_photos'); end if;
     if not private.valid_paths(me.user_id, p_photos) then perform private.fail('bad_photo'); end if;
     cid := private.new_checkin(me, v.id, v.neighborhood_id, p_rating, p_comment);
     insert into private.venue_photos (checkin_id, path) select cid, x from unnest(p_photos) x;
     return public.me();
   end $$;

create function public.check_out() returns jsonb language plpgsql security definer set search_path = '' as
$$ begin
     update private.checkins set expires_at = now() where user_id = private.require_user() and expires_at > now();
     return public.me();
   end $$;

create function public.add_venue(p_name text, p_category text, p_lat float8, p_lon float8, p_accuracy float8, p_mocked boolean)
returns jsonb language plpgsql security definer set search_path = '' as
$$ declare me private.presence; v private.venues; begin
     me := private.locate(p_lat, p_lon, p_accuracy, p_mocked);
     if me.city_id is null then perform private.fail('outside_city'); end if;
     p_name := btrim(regexp_replace(p_name, '\s+', ' ', 'g'));
     if p_name is null or char_length(p_name) not between 2 and 80 then perform private.fail('bad_name'); end if;
     -- Okul, hastane, ibadethane, konut bilerek yok: kişilerin hassas bilgisini açığa çıkarır.
     if p_category is null or p_category not in ('kafe','restoran','bar','park','spor','kultur','alisveris','diger') then
       perform private.fail('bad_category');
     end if;
     select * into v from private.venues where city_id = me.city_id and not hidden and lower(name) = lower(p_name)
        and private.distance_m(me.lat, me.lon, lat, lon) < 150 limit 1;
     if not found then
       if (select count(*) from private.venues where created_by = me.user_id and created_at > now() - interval '24 hours') >= 5 then
         perform private.fail('rate_limit');
       end if;
       insert into private.venues (city_id, neighborhood_id, name, category, lat, lon, created_by)
         values (me.city_id, me.neighborhood_id, p_name, p_category, me.lat, me.lon, me.user_id) returning * into v;
     end if;
     return private.venue_json(v, me);
   end $$;

-- ───────────────────────── API: keşfet, beğeni, sohbet ─────────────────────────

create function public.discover() returns jsonb language plpgsql stable security definer set search_path = '' as
$$ declare me private.presence := private.require_city(); mine private.checkins; begin
     select * into mine from private.active_checkin(me.user_id);
     return (select coalesce(jsonb_agg(x.card order by x.rank, x.updated_at desc), '[]') from (
       select (pr.prox->>'rank')::int as rank, pr.updated_at,
              jsonb_build_object('id', pr.id, 'name', pr.name, 'age', private.age(pr.birth_date), 'bio', pr.bio,
                                 'photos', private.photo_list(pr.id), 'proximity', pr.prox->>'label',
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

create function public.swipe(p_to uuid, p_like boolean) returns jsonb language plpgsql security definer set search_path = '' as
$$ declare me private.presence := private.require_city(); m private.matches; x uuid; y uuid; mutual boolean; begin
     if p_to = me.user_id or p_like is null then perform private.fail('not_found'); end if;
     if private.is_blocked(me.user_id, p_to) or not exists (
          select 1 from private.presence s join private.profiles p on p.id = s.user_id
           where s.user_id = p_to and s.city_id = me.city_id and p.banned_at is null) then
       perform private.fail('not_found');
     end if;
     if p_like and (select count(*) from private.swipes where from_id = me.user_id and liked
                     and created_at > now() - interval '24 hours') >= 100 then perform private.fail('like_limit'); end if;

     x := least(me.user_id, p_to); y := greatest(me.user_id, p_to);
     -- İki kişi aynı anda beğenirse eşleşme kaçmasın.
     perform pg_advisory_xact_lock(hashtextextended(x::text || y::text, 0));
     select * into m from private.matches where a = x and b = y;
     if found then
       return jsonb_build_object('matched', m.ended_at is null, 'match_id', case when m.ended_at is null then m.id end);
     end if;
     insert into private.swipes (from_id, to_id, liked) values (me.user_id, p_to, p_like)
       on conflict (from_id, to_id) do update set liked = excluded.liked, created_at = now();
     mutual := p_like and exists (select 1 from private.swipes where from_id = p_to and to_id = me.user_id and liked);
     if not mutual then return jsonb_build_object('matched', false, 'match_id', null); end if;
     insert into private.matches (a, b) values (x, y) returning * into m;
     return jsonb_build_object('matched', true, 'match_id', m.id);
   end $$;

create function public.matches() returns jsonb language plpgsql stable security definer set search_path = '' as
$$ declare me private.presence := private.require_city(); begin
     return (select coalesce(jsonb_agg(j order by t desc), '[]') from (
       select coalesce(l.created_at, m.created_at) t, jsonb_build_object(
          'id', m.id, 'user_id', o.id, 'name', o.name, 'age', private.age(o.birth_date), 'bio', o.bio,
          'photos', private.photo_list(o.id), 'created_at', m.created_at,
          'last', case when l.id is null then null else jsonb_build_object('body', case when l.hidden then 'Mesaj kaldırıldı' else l.body end,
                         'mine', l.sender = me.user_id, 'at', l.created_at) end,
          'unread', (select count(*) from private.messages g where g.match_id = m.id and g.sender <> me.user_id
                      and g.id > case when m.a = me.user_id then m.a_read else m.b_read end)) j
         from private.matches m
         join private.profiles o on o.id = case when m.a = me.user_id then m.b else m.a end
         left join lateral (select * from private.messages g where g.match_id = m.id order by g.id desc limit 1) l on true
        where me.user_id in (m.a, m.b) and m.ended_at is null and o.banned_at is null
          and not private.is_blocked(me.user_id, o.id)) x);
   end $$;

create function private.my_match(u uuid, p_match uuid) returns private.matches language plpgsql stable as
$$ declare m private.matches; o uuid; begin
     select * into m from private.matches where id = p_match and u in (a, b) and ended_at is null;
     if not found then perform private.fail('no_match'); end if;
     o := case when m.a = u then m.b else m.a end;
     if private.is_blocked(u, o) or exists (select 1 from private.profiles where id = o and banned_at is not null) then
       perform private.fail('no_match');
     end if;
     return m;
   end $$;

create function public.messages(p_match uuid, p_after bigint default 0) returns jsonb
language plpgsql security definer set search_path = '' as
$$ declare me private.presence := private.require_city(); m private.matches; r jsonb; last_id bigint; begin
     m := private.my_match(me.user_id, p_match);
     select coalesce(jsonb_agg(jsonb_build_object('id', id, 'mine', sender = me.user_id,
              'body', case when hidden then 'Mesaj kaldırıldı' else body end, 'at', created_at) order by id), '[]'), max(id)
       into r, last_id
       from (select * from private.messages where match_id = m.id and id > coalesce(p_after, 0) order by id desc limit 200) x;
     if last_id is not null then
       update private.matches set a_read = case when a = me.user_id then greatest(a_read, last_id) else a_read end,
                                  b_read = case when b = me.user_id then greatest(b_read, last_id) else b_read end where id = m.id;
     end if;
     return r;
   end $$;

create function public.send_message(p_match uuid, p_body text) returns jsonb language plpgsql security definer set search_path = '' as
$$ declare me private.presence := private.require_city(); m private.matches; g private.messages; begin
     m := private.my_match(me.user_id, p_match);
     p_body := btrim(p_body, E' \n\t');
     if p_body is null or char_length(p_body) not between 1 and 1000 then perform private.fail('bad_message'); end if;
     if (select count(*) from private.messages where sender = me.user_id and created_at > now() - interval '1 minute') >= 30 then
       perform private.fail('rate_limit');
     end if;
     insert into private.messages (match_id, sender, body) values (m.id, me.user_id, p_body) returning * into g;
     return jsonb_build_object('id', g.id, 'mine', true, 'body', g.body, 'at', g.created_at);
   end $$;

create function public.unmatch(p_match uuid) returns void language plpgsql security definer set search_path = '' as
$$ declare u uuid := private.require_user(); begin
     update private.matches set ended_at = now() where id = p_match and u in (a, b) and ended_at is null;
   end $$;

-- ───────────────────────── API: güvenlik (şehir dışında da çalışır) ─────────────────────────

create function public.block_user(p_user uuid) returns void language plpgsql security definer set search_path = '' as
$$ declare u uuid := private.require_user(); begin
     if p_user = u or not exists (select 1 from private.profiles where id = p_user) then perform private.fail('not_found'); end if;
     insert into private.blocks (blocker, blocked) values (u, p_user) on conflict do nothing;
     update private.matches set ended_at = now() where a = least(u, p_user) and b = greatest(u, p_user) and ended_at is null;
   end $$;

create function public.unblock_user(p_user uuid) returns void language plpgsql security definer set search_path = '' as
$$ begin delete from private.blocks where blocker = private.require_user() and blocked = p_user; end $$;

create function public.blocked_users() returns jsonb language plpgsql stable security definer set search_path = '' as
$$ declare u uuid := private.require_user(); begin
     return (select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'name', p.name) order by b.created_at desc), '[]')
       from private.blocks b join private.profiles p on p.id = b.blocked where b.blocker = u);
   end $$;

create function public.report(p_kind text, p_target text, p_reason text, p_details text default null)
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
       end if;
     end if;
   end $$;

-- ───────────────────────── API: moderasyon ─────────────────────────

create function public.is_moderator() returns boolean language sql stable security definer set search_path = '' as
$$ select exists (select 1 from private.moderators where user_id = auth.uid()) $$;

create function public.mod_queue() returns jsonb language plpgsql stable security definer set search_path = '' as
$$ begin
     if not public.is_moderator() then perform private.fail('forbidden'); end if;
     return (select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'kind', r.kind, 'reason', r.reason, 'details', r.details,
         'evidence', r.evidence, 'target_user', r.target_user, 'at', r.created_at,
         'target_name', (select name from private.profiles where id = r.target_user),
         'same_target', (select count(*) from private.reports z where z.kind = r.kind and z.target_id = r.target_id and z.status = 'open'))
         order by (r.reason = 'yas') desc, r.created_at), '[]')
       from (select * from private.reports where status = 'open' order by (reason = 'yas') desc, created_at limit 50) r);
   end $$;

-- p_action: dismiss (sorun yok), remove (içeriği kaldır), ban (hesabı kapat).
-- Depodan silinmesi gereken dosya yollarını döndürür.
create function public.mod_resolve(p_report bigint, p_action text) returns jsonb
language plpgsql security definer set search_path = '' as
$$ declare r private.reports; paths jsonb := '[]'; begin
     if not public.is_moderator() then perform private.fail('forbidden'); end if;
     select * into r from private.reports where id = p_report and status = 'open' for update;
     if not found then perform private.fail('not_found'); end if;
     if p_action = 'dismiss' then
       if r.kind = 'venue' then update private.venues set hidden = false where id = r.target_id::uuid;
       elsif r.kind = 'venue_photo' then update private.venue_photos set hidden = false where id = r.target_id::bigint;
       elsif r.kind = 'comment' then update private.checkins set comment_hidden = false where id = r.target_id::uuid;
       end if;
     elsif p_action = 'remove' then
       if r.kind = 'venue' then update private.venues set hidden = true where id = r.target_id::uuid;
       elsif r.kind = 'venue_photo' then
         update private.venue_photos set hidden = true where id = r.target_id::bigint;
         paths := jsonb_build_array(r.evidence->>'path');
       elsif r.kind = 'comment' then update private.checkins set comment_hidden = true where id = r.target_id::uuid;
       elsif r.kind = 'message' then update private.messages set hidden = true where id = r.target_id::bigint;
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

-- ───────────────────────── Yönetim: şehir verisi yükleme ─────────────────────────
-- Yalnızca service_role anahtarıyla (GitHub Actions) çağrılır.

create function private.ring_from_json(j jsonb) returns polygon language sql immutable as
$$ select ('(' || string_agg('(' || (p->>0)::float8 || ',' || (p->>1)::float8 || ')', ',' order by n) || ')')::polygon
     from jsonb_array_elements(j) with ordinality x(p, n) $$;

create function public.admin_import_city(p jsonb) returns bigint language plpgsql security definer set search_path = '' as
$$ declare cid bigint; begin
     insert into private.cities (name, osm_id, center_lat, center_lon)
       values (p->>'name', (p->>'osm_id')::bigint, (p->>'lat')::float8, (p->>'lon')::float8)
       on conflict (osm_id) do update set name = excluded.name, center_lat = excluded.center_lat, center_lon = excluded.center_lon
       returning id into cid;
     delete from private.rings where city_id = cid;
     insert into private.rings (city_id, ring) select cid, private.ring_from_json(r) from jsonb_array_elements(p->'rings') r;
     return cid;
   end $$;

create function public.admin_import_neighborhoods(p_city bigint, p jsonb) returns int language plpgsql security definer set search_path = '' as
$$ declare n jsonb; nid bigint; k int := 0; begin
     for n in select * from jsonb_array_elements(p) loop
       insert into private.neighborhoods (city_id, name, district, osm_id)
         values (p_city, n->>'name', n->>'district', (n->>'osm_id')::bigint)
         on conflict (osm_id) do update set name = excluded.name, district = excluded.district returning id into nid;
       delete from private.rings where neighborhood_id = nid;
       insert into private.rings (neighborhood_id, ring) select nid, private.ring_from_json(r) from jsonb_array_elements(n->'rings') r;
       k := k + 1;
     end loop;
     return k;
   end $$;

create function public.admin_import_venues(p_city bigint, p jsonb) returns int language plpgsql security definer set search_path = '' as
$$ declare k int; begin
     insert into private.venues (city_id, neighborhood_id, name, category, lat, lon, radius_m, osm_key)
       select p_city, private.neighborhood_at(p_city, (v->>'lat')::float8, (v->>'lon')::float8), left(v->>'name', 80), v->>'category',
              (v->>'lat')::float8, (v->>'lon')::float8, least(600, greatest(60, (v->>'radius_m')::int)), v->>'key'
         from jsonb_array_elements(p) v where char_length(v->>'name') >= 2
       on conflict (osm_key) do update set name = excluded.name, category = excluded.category, lat = excluded.lat,
         lon = excluded.lon, radius_m = excluded.radius_m, neighborhood_id = excluded.neighborhood_id;
     get diagnostics k = row_count;
     return k;
   end $$;

-- ───────────────────────── Yetkiler ─────────────────────────

do $$ declare f record; begin
  for f in select p.oid::regprocedure sig, p.proname from pg_proc p join pg_namespace n on n.oid = p.pronamespace
            where n.nspname = 'public' and p.proname in ('me','save_profile','set_hide_checkins','my_photo_paths','delete_account','ping',
              'nearby_venues','search_venues','venue','check_in_neighborhood','check_in_venue','check_out','add_venue','discover','swipe',
              'matches','messages','send_message','unmatch','block_user','unblock_user','blocked_users','report','is_moderator','mod_queue',
              'mod_resolve','admin_import_city','admin_import_neighborhoods','admin_import_venues') loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
    execute format('grant execute on function %s to %I', f.sig,
                   case when f.proname like 'admin\_%' then 'service_role' else 'authenticated' end);
  end loop;
end $$;

-- ───────────────────────── Fotoğraf deposu ─────────────────────────

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
  values ('photos', 'photos', true, 3145728, array['image/jpeg']) on conflict (id) do nothing;

create policy "kendi klasorune yukle" on storage.objects for insert to authenticated
  with check (bucket_id = 'photos' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "kendi dosyasini gor" on storage.objects for select to authenticated
  using (bucket_id = 'photos' and ((storage.foldername(name))[1] = auth.uid()::text or public.is_moderator()));
create policy "kendi dosyasini sil" on storage.objects for delete to authenticated
  using (bucket_id = 'photos' and ((storage.foldername(name))[1] = auth.uid()::text or public.is_moderator()));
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
-- Keşfet tercihleri: cinsiyet, kimi görmek istediği ve yaş aralığı. 0004'ten sonra çalıştırılır.
-- Tercih kimseye gösterilmez. Cinsiyet, yalnızca kişi isterse profilde görünür.
-- Cinsiyet + tercih birlikte cinsel yönelime işaret edebildiği için (KVKK özel nitelikli veri) açık rıza olmadan kaydedilmez.

alter table private.profiles
  add column gender            text check (gender in ('kadin','erkek','diger')),
  add column show_gender       boolean not null default false,
  add column want              text[] not null default '{}',          -- boş: herkes
  add column age_min           int not null default 18,
  add column age_max           int not null default 99,                -- 99: üst sınır yok
  add column filter_consent_at timestamptz,
  add constraint want_valid check (want <@ array['kadin','erkek','diger']),
  add constraint ages_valid check (age_min >= 18 and age_min <= age_max and age_max <= 99),
  add constraint consent_needed check (filter_consent_at is not null or (gender is null and want = '{}' and not show_gender));

-- a, b'yi görmek ister mi? Cinsiyetini belirtmeyen kişi yalnızca "herkes" diyenlere çıkar.
create function private.fits(a private.profiles, b private.profiles) returns boolean language sql stable as
$$ select (a.want = '{}' or coalesce(b.gender = any (a.want), false))
      and private.age(b.birth_date) >= a.age_min and (a.age_max = 99 or private.age(b.birth_date) <= a.age_max) $$;

create function public.save_filters(p_gender text, p_show_gender boolean, p_want text[], p_age_min int, p_age_max int, p_consent boolean)
returns jsonb language plpgsql security definer set search_path = '' as
$$ declare u uuid := private.require_user(); sensitive boolean; begin
     p_want := coalesce(p_want, '{}');
     if p_gender is not null and p_gender not in ('kadin','erkek','diger') then perform private.fail('bad_details'); end if;
     if not p_want <@ array['kadin','erkek','diger'] or (select count(distinct x) from unnest(p_want) x) <> cardinality(p_want) then perform private.fail('bad_details'); end if;
     -- Üçünü de seçmek, cinsiyetini belirtmeyenleri dışarıda bırakmasın: "herkes" sayılır.
     if cardinality(p_want) = 3 then p_want := '{}'; end if;
     if p_age_min is null or p_age_max is null or p_age_min < 18 or p_age_max > 99 or p_age_min > p_age_max then perform private.fail('bad_ages'); end if;
     sensitive := p_gender is not null or p_want <> '{}';
     if sensitive and p_consent is not true then perform private.fail('consent_required'); end if;
     update private.profiles set gender = p_gender, show_gender = p_gender is not null and coalesce(p_show_gender, false), want = p_want,
            age_min = p_age_min, age_max = p_age_max,
            -- Bilgiler silinince rıza kaydı da silinir.
            filter_consent_at = case when sensitive then coalesce(filter_consent_at, now()) end
      where id = u;
     return public.me();
   end $$;

revoke all on function public.save_filters(text, boolean, text[], int, int, boolean) from public, anon, authenticated;
grant execute on function public.save_filters(text, boolean, text[], int, int, boolean) to authenticated;

-- Önceki fonksiyonların tercihleri de bilen sürümleri.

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
$$ select jsonb_build_object('gender', case when p.show_gender then p.gender end, 'job', p.job, 'intent', p.intent, 'interests', to_jsonb(p.interests), 'prompts', p.prompts,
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
                  -- İki taraf da birbirinin tercihine uymalı.
                  and private.fits(self, p) and private.fits(p, self)
                  -- "Geç" denen kişi 30 gün sonra yeniden çıkabilir.
                  and not exists (select 1 from private.swipes w where w.from_id = me.user_id and w.to_id = p.id
                                   and (w.liked or w.created_at > now() - interval '30 days'))
                order by (exists (select 1 from private.checkins c where c.user_id = p.id and c.expires_at > now()
                                   and c.neighborhood_id = mine.neighborhood_id)) desc, s.updated_at desc
                limit 200) pr
        order by 1, 2 desc limit 20) x);
   end $$;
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
-- Gizlilik metninde yazan saklama süreleri, kimse işlem yapmasa da uygulanır: saat başı çalışan temizlik.
create function private.sweep() returns void language sql set search_path = '' as $$
  update private.messages set unsent_body = null where unsent_body is not null and unsent_at < now() - interval '30 days';
  update private.profiles set status = null, status_until = null where status_until < now();
  delete from private.city_messages g using private.cities c where c.id = g.city_id and not c.is_demo and g.created_at < now() - interval '24 hours';
  delete from private.reports where created_at < now() - interval '12 months';
  -- Son konum da süresiz durmaz: 30 gün uygulamayı açmayanın konumu silinir.
  delete from private.presence where updated_at < now() - interval '30 days' and user_id not in (select p.user_id from private.presence p join private.cities c on c.id = p.city_id where c.is_demo);
$$;
create index on private.messages (unsent_at) where unsent_body is not null;
create index on private.profiles (status_until) where status_until is not null;

-- Zamanlayıcı (pg_cron) Supabase'de vardır; yerel testte yoktur, orada sessizce atlanır.
do $$ begin
  create extension if not exists pg_cron;
  perform cron.schedule('semtdas-temizlik', '17 * * * *', 'select private.sweep()');
exception when others then raise notice 'pg_cron yok, temizlik zamanlanmadı: %', sqlerrm; end $$;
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
     if p_answer is null or char_length(p_answer) not between 1 and 200 then perform private.fail('bad_reply'); end if;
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
     if p_answer is null or char_length(p_answer) not between 1 and 200 then perform private.fail('bad_reply'); end if;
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
-- Uygulama 15 saniyede bir "yeni bir şey var mı" diye sorar. Liste değişmediyse yalnızca özeti döner:
-- 80 eşleşmede 39 KB yerine yaklaşık 0,2 KB. Eşleşmeler ve şehir sohbeti durumu tek istekte gelir.
create function public.pulse(p_tag text default null) returns jsonb language plpgsql stable security definer set search_path = '' as
$$ declare m jsonb := public.matches(); t text := md5(m::text); begin
     return jsonb_build_object('tag', t, 'city', public.city_status()) || case when t = p_tag then '{}' else jsonb_build_object('matches', m) end;
   end $$;
revoke all on function public.pulse(text) from public, anon, authenticated;
grant execute on function public.pulse(text) to authenticated;
-- Bağlantı koparsa mesaj güvenle yeniden denenebilir: her gönderimin kendi numarası (nonce) vardır.
alter table private.messages add column nonce uuid;
alter table private.messages add constraint messages_sender_nonce_key unique (sender, nonce);
drop function public.send_message(uuid, text);
create function public.send_message(p_match uuid, p_body text, p_nonce uuid default null) returns jsonb language plpgsql security definer set search_path = '' as
$$ declare me private.presence := private.require_city(); m private.matches; g private.messages; begin
     m := private.my_match(me.user_id, p_match);
     -- Aynı mesaj yeniden denenirse (yanıt yolda kaybolduysa) ikinci kez yazılmaz.
     if p_nonce is not null then
       select * into g from private.messages where sender = me.user_id and nonce = p_nonce;
       if found then return private.message_json(g, me.user_id); end if;
     end if;
     p_body := btrim(p_body, E' \n\t');
     if p_body is null or char_length(p_body) not between 1 and 1000 then perform private.fail('bad_message'); end if;
     if (select count(*) from private.messages where sender = me.user_id and created_at > now() - interval '1 minute') >= 30 then
       perform private.fail('rate_limit');
     end if;
     insert into private.messages (match_id, sender, body, nonce) values (m.id, me.user_id, p_body, p_nonce)
       on conflict (sender, nonce) do update set nonce = excluded.nonce returning * into g;
     return private.message_json(g, me.user_id);
   end $$;
revoke all on function public.send_message(uuid, text, uuid) from public, anon, authenticated;
grant execute on function public.send_message(uuid, text, uuid) to authenticated;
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
-- Saldırı denemelerinde bulunan açıklar.

-- Yazışma işlemleri kişi başına sıraya girer ve dakikada 30'da durur (mesaj, soru, buluşma önerisi birlikte).
create function private.my_turn_to_write(u uuid) returns void language plpgsql as
$$ begin
     perform pg_advisory_xact_lock(hashtextextended('yaz' || u::text, 0));
     if (select count(*) from private.messages where sender = u and created_at > now() - interval '1 minute') >= 30 then perform private.fail('rate_limit'); end if;
   end $$;

-- Onay pozu artık 16 birleşim: çalıntı bir fotoğrafın istenen poza denk gelmesi çok zor.
alter table private.verifications drop constraint verifications_gesture_check;
alter table private.verifications add constraint verifications_gesture_check check (gesture between 0 and 15);

-- Depoya yükleme: yalnızca kendi klasörü, yalnızca yeni ad. Profilde, onayda ya da açık şikayette geçen bir
-- fotoğrafın dosyası silinip aynı adla başkasıyla değiştirilemez. Günde 200 dosya; yasaklı yükleyemez.
create function public.upload_ok(p_bucket text, p_name text) returns boolean language sql stable security definer set search_path = '' as
$$ select p_name ~ ('^' || auth.uid()::text || '/[A-Za-z0-9_-]{8,64}\.jpg$')
     and not exists (select 1 from private.profiles where id = auth.uid() and banned_at is not null)
     and (select count(*) from storage.objects o where o.bucket_id = p_bucket and o.name like auth.uid()::text || '/%' and o.created_at > now() - interval '24 hours')
         < case p_bucket when 'dogrulama' then 10 else 200 end
     and not exists (select 1 from (select regexp_replace(p_name, '_k\.jpg$', '.jpg') f) x
           where exists (select 1 from private.profile_photos where path = x.f) or exists (select 1 from private.venue_photos where path = x.f)
              or exists (select 1 from private.verifications v where v.user_id = auth.uid() and (v.path = x.f or x.f = any (v.photos)))
              or exists (select 1 from private.reports r where r.target_user = auth.uid() and r.status = 'open' and (r.evidence->>'path' = x.f or r.evidence->'photos' ? x.f))) $$;
revoke all on function public.upload_ok(text, text) from public, anon, authenticated;
grant execute on function public.upload_ok(text, text) to authenticated;
drop policy "kendi klasorune yukle" on storage.objects;
create policy "kendi klasorune yukle" on storage.objects for insert to authenticated with check (bucket_id = 'photos' and public.upload_ok(bucket_id, name));
drop policy "onay cekimini yukle" on storage.objects;
create policy "onay cekimini yukle" on storage.objects for insert to authenticated with check (bucket_id = 'dogrulama' and public.upload_ok(bucket_id, name));

create or replace function public.send_message(p_match uuid, p_body text, p_nonce uuid default null) returns jsonb language plpgsql security definer set search_path = '' as
$$ declare me private.presence := private.require_city(); m private.matches; g private.messages; begin
     m := private.my_match(me.user_id, p_match);
     -- Aynı mesaj yeniden denenirse (yanıt yolda kaybolduysa) ikinci kez yazılmaz.
     if p_nonce is not null then
       select * into g from private.messages where sender = me.user_id and nonce = p_nonce;
       if found then return private.message_json(g, me.user_id); end if;
     end if;
     p_body := btrim(p_body, E' \n\t');
     if p_body is null or char_length(p_body) not between 1 and 1000 then perform private.fail('bad_message'); end if;
     perform private.my_turn_to_write(me.user_id);
     insert into private.messages (match_id, sender, body, nonce) values (m.id, me.user_id, p_body, p_nonce)
       on conflict (sender, nonce) do update set nonce = excluded.nonce returning * into g;
     return private.message_json(g, me.user_id);
   end $$;

create or replace function public.ask_question(p_match uuid, p_question text, p_answer text) returns jsonb language plpgsql security definer set search_path = '' as
$$ declare me private.presence := private.require_city(); m private.matches; g private.messages; begin
     m := private.my_match(me.user_id, p_match);
     perform private.my_turn_to_write(me.user_id);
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

create or replace function public.propose_meetup(p_match uuid, p_venue uuid, p_at timestamptz) returns jsonb language plpgsql security definer set search_path = '' as
$$ declare me private.presence := private.require_city(); m private.matches; v private.venues; g private.messages; begin
     m := private.my_match(me.user_id, p_match);
     perform private.my_turn_to_write(me.user_id);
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
     -- Aynı kişinin eşzamanlı istekleri sıraya girer; günlük sınır böyle aşılamaz.
     perform pg_advisory_xact_lock(hashtextextended('yaz' || me.user_id::text, 0));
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

create or replace function public.person(p_user uuid) returns jsonb language plpgsql stable security definer set search_path = '' as
$$ declare me private.presence := private.require_city(); p private.profiles; o private.presence; m private.matches; prox jsonb; begin
     select * into p from private.profiles where id = p_user and banned_at is null;
     if not found or private.is_blocked(me.user_id, p_user) then perform private.fail('not_found'); end if;
     select * into o from private.presence where user_id = p_user;
     select * into m from private.matches where a = least(me.user_id, p_user) and b = greatest(me.user_id, p_user) and ended_at is null;
     if p_user <> me.user_id and m.id is null and o.city_id is distinct from me.city_id then perform private.fail('not_found'); end if;
     -- Başka şehirdeki eşleşmenin yakınlığı söylenmez.
     -- Mola veren ve gizli gezinen, keşfette görünmediği kişiye uzaklığını da göstermez.
     if p_user <> me.user_id and o.city_id = me.city_id and (p.visibility = 'open' or (p.visibility = 'liked_only'
          and exists (select 1 from private.swipes w where w.from_id = p_user and w.to_id = me.user_id and w.liked))) then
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
            -- Fotoğraf da check-in kuralına uyar: sürerken yalnızca oradakiler görür, gizleyeninki hiç görünmez.
            and (c.user_id = me.user_id or (not pr.hide_checkins and (c.expires_at <= now() or here_now)))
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

create or replace function public.save_profile(p_name text, p_birth_date date, p_bio text, p_photos text[], p_accept_terms boolean)
returns jsonb language plpgsql security definer set search_path = '' as
$$ declare u uuid := auth.uid(); old private.profiles; mail text; begin
     if u is null then perform private.fail('not_signed_in'); end if;
     p_name := btrim(regexp_replace(p_name, '\s+', ' ', 'g')); p_bio := btrim(p_bio);
     if p_name is null or char_length(p_name) not between 2 and 30 then perform private.fail('bad_name'); end if;
     -- Görünmeyen ya da yazı yönünü çeviren karakterle ve yetkiliymiş gibi görünen adla kandırmaca olmasın.
     if p_name ~ E'[\u200B-\u200F\u202A-\u202E\u2060-\u2069\uFEFF]' or regexp_replace(p_name, '[[:space:][:digit:][:punct:]]', '', 'g') = '' then perform private.fail('bad_name'); end if;
     if lower(p_name) ~ '(semtda[sş]|moderat[oö]r|y[oö]netici|destek ekibi|\madmin\M)' then perform private.fail('reserved_name'); end if;
     if private.has_contact(p_name) or private.has_contact(p_bio) then perform private.fail('no_contact_public'); end if;
     if p_bio is null or char_length(p_bio) not between 10 and 300 then perform private.fail('bad_bio'); end if;
     if coalesce(cardinality(p_photos), 0) not between 1 and 6 then perform private.fail('photo_required'); end if;
     if not private.valid_paths(u, p_photos) then perform private.fail('bad_photo'); end if;

     select * into old from private.profiles where id = u for update;
     if found then
       if old.banned_at is not null then perform private.fail('banned'); end if;
       -- Doğum tarihi sonradan değiştirilemez; yaş kuralı böyle aşılamaz.
       update private.profiles set name = p_name, bio = p_bio where id = u;
     else
       if p_accept_terms is not true then perform private.fail('terms_required'); end if;
       if p_birth_date is null or p_birth_date < date '1900-01-01' then perform private.fail('bad_birth_date'); end if;
       if private.age(p_birth_date) < 18 then perform private.fail('underage'); end if;
       select email into mail from auth.users where id = u;
       if exists (select 1 from private.banned_emails where email_hash = private.email_hash(mail)) then perform private.fail('banned'); end if;
       insert into private.profiles (id, name, birth_date, bio) values (u, p_name, p_birth_date, p_bio);
     end if;

     delete from private.reports where created_at < now() - interval '12 months';
     -- Moderatörün kaldırdığı fotoğraf aynı yolla geri gelemez.
     if exists (select 1 from private.profile_photos where user_id = u and hidden and path = any (p_photos)) then
       perform private.fail('bad_photo');
     end if;
     delete from private.profile_photos where user_id = u and not hidden;
     insert into private.profile_photos (user_id, path, position)
       select u, x.path, x.n from unnest(p_photos) with ordinality x(path, n);
     return public.me();
   end $$;

create or replace function public.save_details(p_job text, p_intent text, p_interests text[], p_prompts jsonb, p_venues uuid[]) returns jsonb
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
     if private.has_contact(p_job) or exists (select 1 from jsonb_array_elements(clean) x where private.has_contact(x->>'a')) then perform private.fail('no_contact_public'); end if;
     if cardinality(p_venues) > 3 then perform private.fail('bad_details'); end if;
     update private.profiles set job = p_job, intent = p_intent, interests = p_interests, prompts = clean where id = u;
     delete from private.favorite_venues where user_id = u;
     -- Hiç gitmediği yeri favori gösteremez.
     insert into private.favorite_venues (user_id, venue_id, position)
       select u, x.v, min(x.n) from unnest(coalesce(p_venues, '{}')) with ordinality x(v, n)
        where exists (select 1 from private.checkins c where c.user_id = u and c.venue_id = x.v) group by x.v;
     return public.me();
   end $$;

create or replace function public.check_in_venue(p_venue uuid, p_lat float8, p_lon float8, p_accuracy float8, p_mocked boolean,
                                      p_rating int default null, p_comment text default null, p_photos text[] default '{}')
returns jsonb language plpgsql security definer set search_path = '' as
$$ declare me private.presence; v private.venues; cid uuid; begin
     me := private.locate(p_lat, p_lon, p_accuracy, p_mocked);
     if me.city_id is null then perform private.fail('outside_city'); end if;
     select * into v from private.venues where id = p_venue and city_id = me.city_id and not hidden;
     if not found then perform private.fail('not_found'); end if;
     if private.distance_m(me.lat, me.lon, v.lat, v.lon) > v.radius_m then perform private.fail('not_at_venue'); end if;
     if p_rating is not null and p_rating not between 1 and 5 then perform private.fail('bad_rating'); end if;
     if char_length(p_comment) > 280 then perform private.fail('bad_comment'); end if;
     if private.has_contact(p_comment) then perform private.fail('no_contact_public'); end if;
     if coalesce(cardinality(p_photos), 0) > 3 then perform private.fail('too_many_photos'); end if;
     if not private.valid_paths(me.user_id, p_photos) then perform private.fail('bad_photo'); end if;
     cid := private.new_checkin(me, v.id, v.neighborhood_id, p_rating, p_comment);
     insert into private.venue_photos (checkin_id, path) select cid, x from unnest(p_photos) x;
     return public.me();
   end $$;

create or replace function public.add_venue(p_name text, p_category text, p_lat float8, p_lon float8, p_accuracy float8, p_mocked boolean)
returns jsonb language plpgsql security definer set search_path = '' as
$$ declare me private.presence; v private.venues; begin
     me := private.locate(p_lat, p_lon, p_accuracy, p_mocked);
     if me.city_id is null then perform private.fail('outside_city'); end if;
     p_name := btrim(regexp_replace(p_name, '\s+', ' ', 'g'));
     if p_name is null or char_length(p_name) not between 2 and 80 then perform private.fail('bad_name'); end if;
     if private.has_contact(p_name) then perform private.fail('no_contact_public'); end if;
     -- Okul, hastane, ibadethane, konut bilerek yok: kişilerin hassas bilgisini açığa çıkarır.
     if p_category is null or p_category not in ('kafe','restoran','bar','park','spor','kultur','alisveris','diger') then
       perform private.fail('bad_category');
     end if;
     select * into v from private.venues where city_id = me.city_id and not hidden and lower(name) = lower(p_name)
        and private.distance_m(me.lat, me.lon, lat, lon) < 150 limit 1;
     if not found then
       if (select count(*) from private.venues where created_by = me.user_id and created_at > now() - interval '24 hours') >= 5 then
         perform private.fail('rate_limit');
       end if;
       insert into private.venues (city_id, neighborhood_id, name, category, lat, lon, created_by)
         values (me.city_id, me.neighborhood_id, p_name, p_category, me.lat, me.lon, me.user_id) returning * into v;
     end if;
     return private.venue_json(v, me);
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
       if p_kind = 'venue' then update private.venues set hidden = true where id = p_target::uuid and created_by is not null;   -- haritadan gelen yer topluca şikayetle silinemez, moderatör bakar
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
         update private.profiles set job = null, status = null, status_until = null, prompts = '[]',
              bio = case when bio = r.evidence->>'bio' then 'Tanıtım yazısı kaldırıldı.' else bio end where id = r.target_user;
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

create or replace function public.is_moderator() returns boolean language sql stable security definer set search_path = '' as
$$ select exists (select 1 from private.moderators m join private.profiles p on p.id = m.user_id where m.user_id = auth.uid() and p.banned_at is null) $$;

create or replace function private.message_json(g private.messages, me uuid) returns jsonb language sql stable as
$$ select jsonb_build_object('id', g.id, 'rev', g.rev, 'mine', g.sender = me, 'kind', g.kind, 'at', g.created_at,
     'body', case when g.hidden then 'Mesaj kaldırıldı' else g.body end, 'gone', g.hidden or g.unsent_at is not null,
     'my_reaction', (select emoji from private.message_reactions where message_id = g.id and user_id = me),
     'their_reaction', (select emoji from private.message_reactions where message_id = g.id and user_id <> me),
     'meetup', (select jsonb_build_object('venue_id', v.id, 'venue', v.name, 'category', v.category, 'neighborhood', n.name, 'lat', round(v.lat::numeric, 5), 'lon', round(v.lon::numeric, 5), 'starts_at', t.starts_at, 'status', t.status)
                  from private.meetups t join private.venues v on v.id = t.venue_id left join private.neighborhoods n on n.id = v.neighborhood_id where t.message_id = g.id and not g.hidden),
     'question', case when g.kind = 'question' and not g.hidden then (
        select jsonb_build_object('mine', max(a.body) filter (where a.user_id = me), 'answered', count(*) filter (where a.user_id <> me) > 0,
                                  'theirs', case when count(*) = 2 then max(a.body) filter (where a.user_id <> me) end)
          from private.message_answers a where a.message_id = g.id) end) $$;

create or replace function public.start_verification() returns jsonb language plpgsql security definer set search_path = '' as
$$ declare u uuid := private.require_user(); v private.verifications; begin
     if not exists (select 1 from private.moderators) then perform private.fail('not_found'); end if;
     select * into v from private.verifications where user_id = u for update;
     if v.status = 'pending' or private.is_verified(u) then perform private.fail('not_found'); end if;
     if v.tries >= 5 and v.created_at > now() - interval '24 hours' then perform private.fail('rate_limit'); end if;
     insert into private.verifications (user_id, gesture) values (u, floor(random() * 16))
       on conflict (user_id) do update set status = 'started', gesture = excluded.gesture, photos = '{}', decided_at = null,
         tries = case when private.verifications.created_at > now() - interval '24 hours' then private.verifications.tries + 1 else 1 end, created_at = now()
       returning * into v;
     return jsonb_build_object('gesture', v.gesture);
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
       'yaptigin_sikayetler', (select coalesce(jsonb_agg(jsonb_build_object('tur', kind, 'sebep', reason, 'zaman', created_at)), '[]') from private.reports where reporter = u));
   end $$;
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
-- Google Play incelemecisi için kapalı bir "demo şehri".
-- Buradaki kişiler hayalîdir ve yalnızca inceleme hesabına görünür; gerçek kullanıcılar göremez.
-- Kurulum: bu dosyayı bir kez çalıştır, inceleme hesabını Supabase > Authentication'dan e-posta+şifreyle aç,
-- sonra:  select private.make_reviewer('inceleme@alanadin.com');

do $$
declare cid bigint; nid bigint; u uuid; r record; v uuid; k int := 0;
begin
  if exists (select 1 from private.cities where is_demo) then return; end if;
  insert into private.cities (name, center_lat, center_lon, is_demo) values ('Demo Şehri', 0.05, 0.05, true) returning id into cid;
  insert into private.neighborhoods (city_id, name, district) values (cid, 'Çınaraltı', 'Demo') returning id into nid;
  insert into private.rings (neighborhood_id, ring) values (nid, '((0,0),(0.1,0),(0.1,0.1),(0,0.1))');
  insert into private.venues (city_id, neighborhood_id, name, category, lat, lon, radius_m) values
    (cid, nid, 'Köşe Kahve', 'kafe', 0.0502, 0.0501, 80), (cid, nid, 'Çınar Parkı', 'park', 0.0506, 0.0497, 200),
    (cid, nid, 'Lokanta Yedi', 'restoran', 0.0493, 0.0512, 80), (cid, nid, 'Sahne Sinema', 'kultur', 0.0545, 0.0470, 80);
  for r in select * from (values
      ('Defne', 27, 'Pazar sabahı kahve ve uzun yürüyüş. Mahallenin kedilerini adıyla bilirim.', 'Köşe Kahve', 5, 'Filtre kahvesi çok iyi, sabahları sakin.'),
      ('Emre', 31, 'Bisiklet, eski plak ve iyi bir mercimek çorbası.', 'Köşe Kahve', 4, 'Arka bahçesi güzel.'),
      ('Selin', 25, 'Film sonrası uzun uzun konuşacak biri arıyorum.', 'Sahne Sinema', 5, 'Eski salon, yeni ses sistemi.'),
      ('Kerem', 29, 'Akşamları sahada, hafta sonu mutfakta.', 'Çınar Parkı', 4, null),
      ('Zeynep', 33, 'Seramik atölyem var, ellerim hep çamurlu.', 'Lokanta Yedi', 5, 'Öğle menüsü her gün değişiyor.'),
      ('Can', 28, 'Yeni taşındım, mahalleyi öğreniyorum.', null, null, null)) x(name, age, bio, venue, rating, comment) loop
    k := k + 1;
    insert into auth.users (id, email, aud, role, email_confirmed_at, confirmation_token, recovery_token, email_change_token_new, email_change)
      values (gen_random_uuid(), 'demo' || k || '@demo.invalid', 'authenticated', 'authenticated', now(), '', '', '', '') returning id into u;
    insert into private.profiles (id, name, birth_date, bio) values (u, r.name, (current_date - make_interval(years => r.age, days => 40))::date, r.bio);
    insert into private.profile_photos (user_id, path, position) values (u, 'demo/' || k || '.svg', 1);
    -- Demo kişileri uzak gelecekte "görülmüş" sayılır ki inceleme sırasında listeden düşmesinler.
    insert into private.presence values (u, cid, nid, 0.05 + k * 0.004, 0.05 - k * 0.003, now() + interval '20 years');
    if r.venue is not null then
      select id into v from private.venues where city_id = cid and name = r.venue;
      insert into private.checkins (user_id, city_id, neighborhood_id, venue_id, rating, comment, created_at, expires_at)
        values (u, cid, nid, v, r.rating, r.comment, now() - interval '1 day', case when k = 1 then now() + interval '20 years' else now() - interval '20 hours' end);
    end if;
  end loop;
end $$;

-- Demo şehrinin sohbeti boş görünmesin.
do $$ declare cid bigint; begin
  select id into cid from private.cities where is_demo;
  if exists (select 1 from private.city_messages where city_id = cid) then return; end if;
  insert into private.city_messages (city_id, sender, body)
    select cid, p.id, x.body from (values (1, 'Selin', 'Sahne Sinema bu akşam eski filmler gösteriyormuş, giden var mı?'), (2, 'Emre', 'Ben gidiyorum, 20.30 seansı.'),
      (3, 'Zeynep', 'Çınar Parkı tarafında yağmur başladı, şemsiyesiz çıkmayın.')) x(n, name, body)
    join private.profiles p on p.name = x.name join private.presence s on s.user_id = p.id and s.city_id = cid order by x.n;
end $$;

-- Demo profillerinin ayrıntıları.
update private.profiles p set job = x.job, intent = x.intent, interests = x.interests, prompts = x.prompts::jsonb
  from (values
    ('Defne', 'Veteriner teknikeri', 'arkadas', array['kahve','kedi','yuruyus','kitap'], '[{"q":"pazar","a":"Erken kahve, uzun yürüyüş, eve dönünce kitap."},{"q":"sor","a":"Mahalledeki kedilerin adını."}]'),
    ('Emre', 'Yazılımcı', 'etkinlik', array['bisiklet','plak','konser','yemek'], '[{"q":"onsuz","a":"Bisikletim ve babamın plakları."}]'),
    ('Selin', 'Mimarlık öğrencisi', 'sohbet', array['sinema','fotograf','muze','kahve'], '[{"q":"kesif","a":"Sahne Sinema’nın pazartesi gösterimleri."}]'),
    ('Kerem', 'Aşçı', 'bakalim', array['futbol','yemek','sokak','kopek'], '[{"q":"guldur","a":"Kendi şakasına gülen insanlar."}]'),
    ('Zeynep', 'Seramik sanatçısı', 'iliski', array['seramik','resim','yoga','tatli'], '[{"q":"kose","a":"Çınar Parkı’nda güneş alan son bank."}]'),
    ('Can', 'Öğretmen', 'arkadas', array['kutuoyunu','satranc','kosu','dil'], '[{"q":"sor","a":"Hangi kutu oyununu getireyim diye."}]')
  ) x(name, job, intent, interests, prompts)
 where p.name = x.name and p.interests = '{}' and exists (select 1 from private.presence s join private.cities c on c.id = s.city_id where s.user_id = p.id and c.is_demo);
update private.profiles p set gender = x.g, show_gender = true, filter_consent_at = now()
  from (values ('Defne','kadin'),('Emre','erkek'),('Selin','kadin'),('Kerem','erkek'),('Zeynep','kadin'),('Can','erkek')) x(name, g)
 where p.name = x.name and p.gender is null and exists (select 1 from private.presence s join private.cities c on c.id = s.city_id where s.user_id = p.id and c.is_demo);
insert into private.favorite_venues (user_id, venue_id, position)
  select c.user_id, c.venue_id, 1 from private.checkins c join private.cities t on t.id = c.city_id where t.is_demo and c.venue_id is not null on conflict do nothing;

create or replace function private.make_reviewer(p_email text) returns void language plpgsql as
$$ declare u uuid; cid bigint; begin
     select id into u from auth.users where lower(email) = lower(p_email);
     if u is null then raise exception 'Bu e-postayla hesap yok: %', p_email; end if;
     select id into cid from private.cities where is_demo;
     insert into private.reviewers values (u, cid) on conflict do nothing;
     insert into private.profiles (id, name, birth_date, bio) values (u, 'İnceleme', '1990-01-01', 'Google Play inceleme hesabı.') on conflict do nothing;
     insert into private.profile_photos (user_id, path, position) values (u, 'demo/7.svg', 1) on conflict do nothing;
     -- Demo kişileri incelemeciyi beğenmiş olsun ki eşleşme ve sohbet denenebilsin.
     insert into private.swipes (from_id, to_id, liked)
       select s.user_id, u, true from private.presence s where s.city_id = cid and s.user_id <> u on conflict do nothing;
   end $$;
commit;
