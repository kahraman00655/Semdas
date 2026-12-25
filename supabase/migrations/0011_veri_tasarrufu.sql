-- Uygulama 15 saniyede bir "yeni bir şey var mı" diye sorar. Liste değişmediyse yalnızca özeti döner:
-- 80 eşleşmede 39 KB yerine yaklaşık 0,2 KB. Eşleşmeler ve şehir sohbeti durumu tek istekte gelir.
create function public.pulse(p_tag text default null) returns jsonb language plpgsql stable security definer set search_path = '' as
$$ declare m jsonb := public.matches(); t text := md5(m::text); begin
     return jsonb_build_object('tag', t, 'city', public.city_status()) || case when t = p_tag then '{}' else jsonb_build_object('matches', m) end;
   end $$;
revoke all on function public.pulse(text) from public, anon, authenticated;
grant execute on function public.pulse(text) to authenticated;
