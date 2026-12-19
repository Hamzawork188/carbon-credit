begin;

-- Signup society discovery uses only public-facing, approved society details.
alter table public.societies
  add column if not exists district text not null default '';

do $$
begin
  if exists (
    select 1
    from public.users
    where nullif(trim(username), '') is not null
    group by lower(trim(username))
    having count(*) > 1
  ) then
    raise exception 'Cannot enforce unique usernames: existing case-insensitive duplicates need review';
  end if;
end;
$$;

create unique index if not exists users_username_case_insensitive_unique
  on public.users (lower(trim(username)))
  where nullif(trim(username), '') is not null;

create index if not exists idx_societies_signup_location
  on public.societies(country, region, city, district)
  where status = 'approved' and deleted_at is null and is_government_region = false;

create or replace function public.is_username_available(p_username text)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select trim(coalesce(p_username, '')) ~ '^[A-Za-z0-9._]{6,30}$'
    and not exists (
      select 1
      from public.users u
      where lower(trim(u.username)) = lower(trim(p_username))
        and (auth.uid() is null or u.id <> auth.uid())
    );
$$;
revoke all on function public.is_username_available(text) from public;
grant execute on function public.is_username_available(text) to anon, authenticated;

create or replace function public.set_registration_username(p_username text)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if auth.uid() is null then
    raise exception 'Not authenticated';
  end if;
  if trim(coalesce(p_username, '')) !~ '^[A-Za-z0-9._]{6,30}$' then
    raise exception 'Username must contain 6 to 30 letters, numbers, dots or underscores';
  end if;
  perform pg_advisory_xact_lock(hashtextextended(lower(trim(p_username)), 0));
  if exists (
    select 1 from public.users u
    where lower(trim(u.username)) = lower(trim(p_username))
      and u.id <> auth.uid()
  ) then
    raise exception 'That username is already taken. Try a unique username.';
  end if;
  update public.users
  set username = lower(trim(p_username)), updated_at = now()
  where id = auth.uid() and registration_completed = false;
  if not found then
    raise exception 'Registration is already complete or profile is unavailable';
  end if;
end;
$$;
revoke all on function public.set_registration_username(text) from public;
grant execute on function public.set_registration_username(text) to authenticated;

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
  select s.id, s.name, s.city, s.region, s.district
  from public.societies s
  where s.status = 'approved'
    and s.deleted_at is null
    and not s.is_government_region
    and lower(trim(s.country)) = lower(trim(p_country))
    and lower(trim(s.region)) = lower(trim(p_region))
    and (
      nullif(trim(p_district), '') is null
      or nullif(trim(s.district), '') is null
      or lower(trim(s.district)) = lower(trim(p_district))
    )
    and (
      nullif(trim(p_city), '') is null
      or strpos(lower(s.city), lower(trim(p_city))) > 0
    )
  order by s.name
  limit 100;
$$;
revoke all on function public.list_signup_societies(text, text, text, text) from public;
grant execute on function public.list_signup_societies(text, text, text, text) to anon, authenticated;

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
  if not exists (
    select 1 from public.societies s
    where s.id = p_society_id
      and s.status = 'approved'
      and s.deleted_at is null
      and not s.is_government_region
      and lower(trim(s.country)) = lower(trim(p_country))
      and lower(trim(s.region)) = lower(trim(p_region))
      and (
        nullif(trim(p_district), '') is null
        or nullif(trim(s.district), '') is null
        or lower(trim(s.district)) = lower(trim(p_district))
      )
      and strpos(lower(s.city), lower(trim(p_city))) > 0
  ) then
    raise exception 'The selected society does not match your location. Search and select it again.';
  end if;
  update public.users
  set society_id = p_society_id,
      country = trim(p_country),
      region = trim(p_region),
      district = trim(p_district),
      city = trim(p_city),
      jurisdiction_type = 'society',
      updated_at = now()
  where id = auth.uid() and registration_completed = false;
  if not found then
    raise exception 'Registration is already complete or profile is unavailable';
  end if;
end;
$$;
revoke all on function public.set_registration_society(uuid, text, text, text, text, text) from public;
grant execute on function public.set_registration_society(uuid, text, text, text, text, text) to authenticated;

create or replace function public.handle_new_auth_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_role text;
  v_name text;
  v_username text;
  v_buyer_type text;
  v_completed boolean;
  v_society uuid;
begin
  v_role := coalesce(new.raw_user_meta_data->>'role', 'resident');
  if v_role not in ('resident', 'commercial', 'carbon_credit_buyer') then
    v_role := 'resident';
  end if;
  v_buyer_type := coalesce(new.raw_user_meta_data->>'buyer_type', 'individual');
  if v_buyer_type not in ('individual', 'company', 'organization') then
    v_buyer_type := 'individual';
  end if;
  v_completed := new.raw_user_meta_data ? 'role';
  v_name := coalesce(
    nullif(trim(new.raw_user_meta_data->>'name'), ''),
    nullif(trim(new.raw_user_meta_data->>'full_name'), ''),
    split_part(coalesce(new.email, ''), '@', 1)
  );
  v_username := coalesce(
    nullif(trim(new.raw_user_meta_data->>'username'), ''),
    nullif(split_part(coalesce(new.email, ''), '@', 1), '')
  );

  -- OAuth accounts are completed on the next screen. Give their temporary
  -- profile username a unique placeholder until they choose their own.
  if not v_completed then
    v_username := left(coalesce(v_username, 'member'), 20) || '_' || substr(new.id::text, 1, 6);
  end if;
  if v_completed and v_username !~ '^[A-Za-z0-9._]{6,30}$' then
    raise exception 'Username must contain 6 to 30 letters, numbers, dots or underscores';
  end if;
  if v_completed and exists (
    select 1 from public.users u
    where lower(trim(u.username)) = lower(trim(v_username)) and u.id <> new.id
  ) then
    raise exception 'That username is already taken. Try a unique username.';
  end if;

  if v_role in ('resident', 'commercial') then
    if new.raw_user_meta_data->>'jurisdiction_type' = 'government' then
      v_society := public.get_or_create_government_region(
        coalesce(new.raw_user_meta_data->>'country', 'Pakistan'),
        new.raw_user_meta_data->>'region'
      );
    elsif v_completed then
      if nullif(new.raw_user_meta_data->>'society_id', '') is null then
        raise exception 'Choose a society or select the government / public area option';
      end if;
      select s.id into v_society
      from public.societies s
      where s.id = (new.raw_user_meta_data->>'society_id')::uuid
        and s.status = 'approved'
        and s.deleted_at is null
        and not s.is_government_region
        and lower(trim(s.country)) = lower(trim(new.raw_user_meta_data->>'country'))
        and lower(trim(s.region)) = lower(trim(new.raw_user_meta_data->>'region'))
        and (
          nullif(trim(s.district), '') is null
          or lower(trim(s.district)) = lower(trim(new.raw_user_meta_data->>'district'))
        )
        and strpos(
          lower(s.city),
          lower(trim(coalesce(new.raw_user_meta_data->>'city', '')))
        ) > 0;
      if v_society is null then
        raise exception 'The selected society does not match your location. Search and select it again.';
      end if;
    end if;
  end if;

  insert into public.users(
    id, username, name, email, phone, role, status, email_verified,
    organization_name, business_type, buyer_type, country, region, district,
    city, jurisdiction_type, society_id, address, contact_person,
    registration_completed
  ) values (
    new.id, v_username, v_name, lower(new.email),
    coalesce(nullif(trim(new.raw_user_meta_data->>'phone'), ''), new.phone, ''),
    v_role, 'active', new.email_confirmed_at is not null,
    coalesce(new.raw_user_meta_data->>'organization_name', ''),
    coalesce(new.raw_user_meta_data->>'business_type', ''), v_buyer_type,
    coalesce(nullif(new.raw_user_meta_data->>'country', ''), 'Pakistan'),
    coalesce(new.raw_user_meta_data->>'region', ''),
    coalesce(new.raw_user_meta_data->>'district', ''),
    coalesce(new.raw_user_meta_data->>'city', ''),
    coalesce(new.raw_user_meta_data->>'jurisdiction_type', 'society'),
    v_society, coalesce(new.raw_user_meta_data->>'address', ''),
    coalesce(new.raw_user_meta_data->>'contact_person', ''), v_completed
  ) on conflict (id) do nothing;
  return new;
end;
$$;

commit;
