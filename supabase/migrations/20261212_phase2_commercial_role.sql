-- ============================================================================
-- Phase 2: Commercial role, commercial unit types, profile metadata & society
-- discovery for unlinked (newly signed-up) accounts.
--
-- Apply after 20261212_phase1_email_verification.sql.
-- This migration is additive and idempotent: no rows are deleted.
-- ============================================================================

begin;

-- ----------------------------------------------------------------------------
-- 1. ROLE CATALOG: add `commercial`
-- ----------------------------------------------------------------------------

insert into public.roles (id, display_name, description)
values (
  'commercial',
  'Commercial',
  'Commercial unit owner/tenant (shop, office, factory) linked to a society; submits unit applications, tree requests & complaints'
)
on conflict (id) do update
  set display_name = excluded.display_name,
      description = excluded.description;

-- ----------------------------------------------------------------------------
-- 2. USERS: allow the commercial role + store the business type
-- ----------------------------------------------------------------------------

alter table public.users
  add column if not exists business_type text not null default '';

do $$
begin
  alter table public.users drop constraint if exists users_role_check;
  alter table public.users
    add constraint users_role_check
    check (role in (
      'super_admin',
      'society_admin',
      'pool_admin',
      'resident',
      'commercial',
      'environmental_officer',
      'carbon_credit_buyer'
    ));
exception when others then
  raise;
end $$;

-- ----------------------------------------------------------------------------
-- 3. HOUSES: commercial unit types
-- ----------------------------------------------------------------------------

do $$
begin
  alter table public.houses drop constraint if exists houses_type_check;
  alter table public.houses
    add constraint houses_type_check
    check (type in ('home', 'shop', 'office', 'factory'));
exception when others then
  raise;
end $$;

-- ----------------------------------------------------------------------------
-- 4. RLS: self-signup + society-admin role approval for commercial accounts
-- ----------------------------------------------------------------------------

drop policy if exists "users_insert_self" on public.users;
create policy "users_insert_self" on public.users
  for insert to authenticated
  with check (
    id = auth.uid()
    and role in ('resident', 'commercial', 'carbon_credit_buyer')
  );

drop policy if exists "users_update_self" on public.users;
create policy "users_update_self" on public.users
  for update to authenticated
  using (
    id = auth.uid()
    or (society_id = public.current_user_society_id() and public.current_user_role() = 'society_admin')
    or public.current_user_role() = 'super_admin'
  )
  with check (
    id = auth.uid()
    or (
      society_id = public.current_user_society_id()
      and public.current_user_role() = 'society_admin'
      and role in ('resident', 'commercial')
    )
    or public.current_user_role() = 'super_admin'
  );

-- New accounts have no society yet. They must be able to browse approved
-- societies (name + invite code) so they can join from the cloud, not only
-- from a stale local cache. Actual membership is still written by the
-- SECURITY DEFINER join RPC (and will require admin approval in Phase 3).
drop policy if exists "societies_select" on public.societies;
create policy "societies_select" on public.societies
  for select to authenticated
  using (
    id = (select public.current_user_society_id())
    or status = 'approved'
    or (select public.current_user_role()) = 'super_admin'
  );

-- ----------------------------------------------------------------------------
-- 5. AUTH -> PROFILE TRIGGER: accept commercial + copy signup metadata
-- ----------------------------------------------------------------------------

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
begin
  v_role := coalesce(new.raw_user_meta_data->>'role', 'resident');
  if v_role not in ('resident', 'commercial', 'carbon_credit_buyer') then
    v_role := 'resident';
  end if;

  v_buyer_type := coalesce(new.raw_user_meta_data->>'buyer_type', 'individual');
  if v_buyer_type not in ('individual', 'company', 'organization') then
    v_buyer_type := 'individual';
  end if;

  v_name := coalesce(
    nullif(trim(new.raw_user_meta_data->>'name'), ''),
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
    contact_person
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
    coalesce(new.raw_user_meta_data->>'contact_person', '')
  )
  on conflict (id) do nothing;

  return new;
end;
$$;

-- Repair any Auth user that predates the trigger (additive only).
insert into public.users (
  id, name, email, phone, role, status, email_verified, buyer_type
)
select
  u.id,
  coalesce(
    nullif(trim(u.raw_user_meta_data->>'name'), ''),
    split_part(coalesce(u.email, ''), '@', 1)
  ),
  lower(u.email),
  coalesce(nullif(trim(u.raw_user_meta_data->>'phone'), ''), u.phone, ''),
  case
    when u.raw_user_meta_data->>'role' in ('resident', 'commercial', 'carbon_credit_buyer')
      then u.raw_user_meta_data->>'role'
    else 'resident'
  end,
  'active',
  u.email_confirmed_at is not null,
  case
    when u.raw_user_meta_data->>'buyer_type' in ('individual', 'company', 'organization')
      then u.raw_user_meta_data->>'buyer_type'
    else 'individual'
  end
from auth.users u
left join public.users p on p.id = u.id
where p.id is null
on conflict (id) do nothing;

commit;
