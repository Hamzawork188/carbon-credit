begin;

-- Google registration asks for the user's location after OAuth. Let the
-- picker show approved societies as soon as country and region are known,
-- including older rows whose region/district columns were never populated.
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
  with location_matches as (
    select
      s.id,
      s.name,
      s.city,
      s.region,
      s.district,
      (nullif(trim(s.region), '') is null) as is_legacy_location
    from public.societies s
    where s.status = 'approved'
      and s.deleted_at is null
      and not s.is_government_region
      and lower(trim(s.country)) = lower(trim(coalesce(p_country, '')))
      and (
        lower(trim(s.region)) = lower(trim(coalesce(p_region, '')))
        or nullif(trim(s.region), '') is null
      )
      and (
        (
          nullif(trim(p_district), '') is null
          and nullif(trim(p_city), '') is null
        )
        or (
          nullif(trim(p_district), '') is not null
          and (
            lower(trim(s.district)) = lower(trim(p_district))
            or (
              nullif(trim(s.district), '') is null
              and lower(trim(s.city)) = lower(trim(p_district))
            )
            or (
              nullif(trim(p_city), '') is not null
              and lower(trim(s.city)) = lower(trim(p_city))
            )
          )
        )
        or (
          nullif(trim(p_district), '') is null
          and nullif(trim(p_city), '') is not null
          and lower(trim(s.city)) = lower(trim(p_city))
        )
      )
  )
  select m.id, m.name, m.city, m.region, m.district
  from location_matches m
  order by m.is_legacy_location, m.name
  limit 1000;
$$;
revoke all on function public.list_signup_societies(text, text, text, text) from public;
grant execute on function public.list_signup_societies(text, text, text, text)
  to anon, authenticated;

-- Keep the server-side selector check consistent with the picker. Legacy
-- approved societies without a region can be selected in the chosen country;
-- when district/city is supplied, it must still match the stored location.
create or replace function public.set_registration_society(
  p_society_id uuid,
  p_role text,
  p_country text,
  p_region text,
  p_district text,
  p_city text
)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if auth.uid() is null then
    raise exception 'Not authenticated';
  end if;
  if p_role not in ('resident', 'commercial') then
    raise exception 'This account type does not use a society';
  end if;
  if nullif(trim(coalesce(p_country, '')), '') is null
     or nullif(trim(coalesce(p_region, '')), '') is null then
    raise exception 'Choose your country and region before selecting a society';
  end if;
  if not exists (
    select 1
    from public.societies s
    where s.id = p_society_id
      and s.status = 'approved'
      and s.deleted_at is null
      and not s.is_government_region
      and lower(trim(s.country)) = lower(trim(p_country))
      and (
        lower(trim(s.region)) = lower(trim(p_region))
        or nullif(trim(s.region), '') is null
      )
      and (
        (
          nullif(trim(p_district), '') is null
          and nullif(trim(p_city), '') is null
        )
        or (
          nullif(trim(p_district), '') is not null
          and (
            lower(trim(s.district)) = lower(trim(p_district))
            or (
              nullif(trim(s.district), '') is null
              and lower(trim(s.city)) = lower(trim(p_district))
            )
            or (
              nullif(trim(p_city), '') is not null
              and lower(trim(s.city)) = lower(trim(p_city))
            )
          )
        )
        or (
          nullif(trim(p_district), '') is null
          and nullif(trim(p_city), '') is not null
          and lower(trim(s.city)) = lower(trim(p_city))
        )
      )
  ) then
    raise exception 'The selected society does not match your location. Search and select it again.';
  end if;
  -- This SECURITY DEFINER RPC has already checked the caller, pending
  -- registration, approved society, country and selected location. Allow the
  -- users-table guard to accept this one validated signup assignment.
  perform set_config('app.bypass_privilege_check', 'true', true);
  update public.users
  set society_id = p_society_id,
      country = trim(p_country),
      region = trim(p_region),
      district = trim(coalesce(p_district, '')),
      city = trim(coalesce(p_city, '')),
      jurisdiction_type = 'society',
      updated_at = now()
  where id = auth.uid() and registration_completed = false;
  if not found then
    raise exception 'Registration is already complete or profile is unavailable';
  end if;
  perform set_config('app.bypass_privilege_check', 'false', true);
end;
$$;
revoke all on function public.set_registration_society(uuid, text, text, text, text, text)
  from public;
grant execute on function public.set_registration_society(uuid, text, text, text, text, text)
  to authenticated;

commit;
