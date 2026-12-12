-- Google / OAuth sign-up support: users who register through an OAuth
-- provider (Google) do not send a `role` in auth metadata, so the
-- handle_new_auth_user trigger cannot know their intended role. This
-- migration adds a `registration_completed` flag: it is true for classic
-- email sign-ups (role is always in metadata) and false for OAuth sign-ups
-- until the user picks a role through complete_my_registration().

begin;

alter table public.users
  add column if not exists registration_completed boolean not null default true;

-- Every existing account already went through role selection at sign-up.
update public.users set registration_completed = true
  where registration_completed is distinct from true;

-- Re-create the sign-up trigger so OAuth users (no `role` in metadata)
-- land as uncompleted registrations instead of silently becoming residents.
create or replace function public.handle_new_auth_user()
 returns trigger
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
declare
  v_role text;
  v_name text;
  v_username text;
  v_buyer_type text;
  v_completed boolean;
begin
  v_role := coalesce(new.raw_user_meta_data->>'role', 'resident');
  if v_role not in ('resident', 'commercial', 'carbon_credit_buyer') then
    v_role := 'resident';
  end if;

  v_buyer_type := coalesce(new.raw_user_meta_data->>'buyer_type', 'individual');
  if v_buyer_type not in ('individual', 'company', 'organization') then
    v_buyer_type := 'individual';
  end if;

  -- Registration is only "completed" when the client explicitly chose a
  -- role (email sign-up form). OAuth providers never send `role`.
  v_completed := new.raw_user_meta_data ? 'role';

  v_name := coalesce(
    nullif(trim(new.raw_user_meta_data->>'name'), ''),
    nullif(trim(new.raw_user_meta_data->>'full_name'), ''),
    nullif(trim(new.raw_user_meta_data->>'user_name'), ''),
    split_part(coalesce(new.email, ''), '@', 1)
  );
  v_username := nullif(trim(new.raw_user_meta_data->>'username'), '');
  if v_username is null then
    v_username := nullif(split_part(coalesce(new.email, ''), '@', 1), '');
  end if;
  if v_username is not null and exists (
    select 1 from public.users
    where lower(username) = lower(v_username) and id <> new.id
  ) then
    v_username := v_username || '_' || substr(new.id::text, 1, 6);
  end if;

  insert into public.users (
    id, username, name, email, phone, role, status, email_verified,
    organization_name, business_type, buyer_type, country, address,
    contact_person, registration_completed
  ) values (
    new.id,
    v_username,
    v_name,
    lower(new.email),
    coalesce(
      nullif(trim(new.raw_user_meta_data->>'phone'), ''),
      new.phone,
      ''
    ),
    v_role,
    'active',
    new.email_confirmed_at is not null,
    coalesce(new.raw_user_meta_data->>'organization_name', ''),
    coalesce(new.raw_user_meta_data->>'business_type', ''),
    v_buyer_type,
    coalesce(nullif(new.raw_user_meta_data->>'country', ''), 'Pakistan'),
    coalesce(new.raw_user_meta_data->>'address', ''),
    coalesce(new.raw_user_meta_data->>'contact_person', ''),
    v_completed
  )
  on conflict (id) do nothing;

  return new;
end;
$function$;

-- Lets an authenticated user finish an OAuth registration by choosing
-- their role and profile details. Server-side only: the caller can only
-- update their own row, only among self-register roles, and only while the
-- registration is still incomplete.
create or replace function public.complete_my_registration(
  p_name text,
  p_phone text default '',
  p_role text default 'resident',
  p_buyer_type text default 'individual',
  p_organization_name text default '',
  p_business_type text default '',
  p_country text default 'Pakistan',
  p_address text default '',
  p_contact_person text default ''
)
 returns public.users
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
declare
  v_row public.users%rowtype;
begin
  if auth.uid() is null then
    raise exception 'Not authenticated';
  end if;
  if p_role not in ('resident', 'commercial', 'carbon_credit_buyer') then
    raise exception 'Invalid role';
  end if;
  if p_buyer_type not in ('individual', 'company', 'organization') then
    p_buyer_type := 'individual';
  end if;

  select * into v_row from public.users where id = auth.uid();
  if v_row.id is null then
    raise exception 'Profile not found';
  end if;
  if v_row.registration_completed then
    raise exception 'Registration already completed';
  end if;

  perform set_config('app.bypass_privilege_check', 'true', true);
  update public.users set
    name = nullif(trim(p_name), '') ,
    phone = coalesce(nullif(trim(p_phone), ''), phone),
    role = p_role,
    buyer_type = p_buyer_type,
    organization_name = coalesce(nullif(trim(p_organization_name), ''), organization_name),
    business_type = coalesce(nullif(trim(p_business_type), ''), business_type),
    country = coalesce(nullif(trim(p_country), ''), country),
    address = coalesce(nullif(trim(p_address), ''), address),
    contact_person = coalesce(nullif(trim(p_contact_person), ''), contact_person),
    registration_completed = true,
    updated_at = now()
  where id = auth.uid()
  returning * into v_row;
  perform set_config('app.bypass_privilege_check', 'false', true);

  return v_row;
end;
$function$;

revoke all on function public.complete_my_registration(text, text, text, text, text, text, text, text, text) from public;
grant execute on function public.complete_my_registration(text, text, text, text, text, text, text, text, text) to authenticated;

commit;
