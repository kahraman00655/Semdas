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
