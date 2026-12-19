begin;

-- The lookup normalizes both the search parameters and stored location fields.
-- Index the same expressions so the approved-location filter can use a btree
-- index instead of scanning every society row.
create index if not exists idx_societies_signup_location_normalized
  on public.societies (
    lower(trim(country)),
    lower(trim(region)),
    lower(trim(district)),
    lower(trim(city))
  )
  where status = 'approved'
    and deleted_at is null
    and is_government_region = false;

create or replace function public.list_signup_societies(
  p_country text,
  p_region text,
  p_district text default '',
  p_city text default ''
)
returns table(id uuid, name text, city text, region text, district text)
language sql
stable
security definer
set search_path = public
as $$
  with matches as (
    -- Normal rows: the selected district wins, so a city/neighbourhood value
    -- cannot hide other societies in the same district.
    select s.id, s.name, s.city, s.region, s.district
    from public.societies s
    where s.status = 'approved'
      and s.deleted_at is null
      and not s.is_government_region
      and lower(trim(s.country)) = lower(trim(p_country))
      and lower(trim(s.region)) = lower(trim(p_region))
      and nullif(trim(p_district), '') is not null
      and (
        lower(trim(s.district)) = lower(trim(p_district))
        or (
          nullif(trim(s.district), '') is null
          and lower(trim(s.city)) = lower(trim(p_district))
        )
      )

    union all

    -- Legacy rows may have the city saved but no region or district.
    select s.id, s.name, s.city, s.region, s.district
    from public.societies s
    where s.status = 'approved'
      and s.deleted_at is null
      and not s.is_government_region
      and lower(trim(s.country)) = lower(trim(p_country))
      and nullif(trim(s.region), '') is null
      and nullif(trim(p_district), '') is not null
      and (
        lower(trim(s.district)) = lower(trim(p_district))
        or (
          nullif(trim(s.district), '') is null
          and lower(trim(s.city)) = lower(trim(p_district))
        )
      )

    union all

    -- City search is only needed for countries/locations without a selected
    -- district. Keep it scoped to the chosen region (or legacy empty region).
    select s.id, s.name, s.city, s.region, s.district
    from public.societies s
    where s.status = 'approved'
      and s.deleted_at is null
      and not s.is_government_region
      and lower(trim(s.country)) = lower(trim(p_country))
      and lower(trim(s.region)) = lower(trim(p_region))
      and nullif(trim(p_district), '') is null
      and nullif(trim(p_city), '') is not null
      and strpos(lower(s.city), lower(trim(p_city))) > 0

    union all

    select s.id, s.name, s.city, s.region, s.district
    from public.societies s
    where s.status = 'approved'
      and s.deleted_at is null
      and not s.is_government_region
      and lower(trim(s.country)) = lower(trim(p_country))
      and nullif(trim(s.region), '') is null
      and nullif(trim(p_district), '') is null
      and nullif(trim(p_city), '') is not null
      and strpos(lower(s.city), lower(trim(p_city))) > 0
  )
  select distinct m.id, m.name, m.city, m.region, m.district
  from matches m
  order by m.name
  limit 1000;
$$;
revoke all on function public.list_signup_societies(text, text, text, text) from public;
grant execute on function public.list_signup_societies(text, text, text, text) to anon, authenticated;

commit;
