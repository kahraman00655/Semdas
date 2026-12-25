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
