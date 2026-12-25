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
