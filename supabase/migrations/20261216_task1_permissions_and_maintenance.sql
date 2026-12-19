-- ============================================================================
-- Task 1: Strict Role Permissions, Self-Approval Prevention & Maintenance Mode
-- ============================================================================
-- Non-destructive migration: adds platform_settings table, tightens RLS &
-- triggers so:
--   * Officer verifies trees/measurements ONLY (cannot submit/edit requests or
--     approve houses/payments/listings).
--   * Admin verifies houses, credit listings and buyer payments (cannot verify
--     trees or measurements).
--   * Nobody can approve/reject their own request (house, tree_request,
--     measurement, purchase).
--   * Superadmin manages maintenance mode via platform_settings.
-- ============================================================================

begin;

-- 1. Platform Settings (Maintenance Mode)
create table if not exists public.platform_settings (
  key text primary key,
  value jsonb not null default '{}'::jsonb,
  updated_by uuid references public.users(id) on delete set null,
  updated_at timestamptz not null default now()
);

alter table public.platform_settings enable row level security;

drop policy if exists "platform_settings_select" on public.platform_settings;
create policy "platform_settings_select" on public.platform_settings
  for select to authenticated
  using (true);

drop policy if exists "platform_settings_superadmin_write" on public.platform_settings;
create policy "platform_settings_superadmin_write" on public.platform_settings
  for all to authenticated
  using (public.current_user_role() = 'super_admin')
  with check (public.current_user_role() = 'super_admin');

insert into public.platform_settings (key, value)
values ('maintenance_mode', '{"enabled": false, "message": ""}'::jsonb)
on conflict (key) do nothing;

create or replace function public.set_maintenance_mode(
  p_enabled boolean,
  p_message text default ''
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null or public.current_user_role() <> 'super_admin' then
    raise exception 'Only Super Admin can change maintenance mode';
  end if;

  insert into public.platform_settings (key, value, updated_by, updated_at)
  values (
    'maintenance_mode',
    jsonb_build_object('enabled', coalesce(p_enabled, false), 'message', trim(coalesce(p_message, ''))),
    v_uid,
    now()
  )
  on conflict (key) do update set
    value = excluded.value,
    updated_by = excluded.updated_by,
    updated_at = excluded.updated_at;

  insert into public.audit_logs (user_id, action, entity, entity_id, details)
  values (
    v_uid,
    case when coalesce(p_enabled, false) then 'enable_maintenance_mode' else 'disable_maintenance_mode' end,
    'platform_settings',
    'maintenance_mode',
    jsonb_build_object('enabled', coalesce(p_enabled, false), 'message', trim(coalesce(p_message, '')))
  );
end;
$$;

revoke all on function public.set_maintenance_mode(boolean, text) from public;
grant execute on function public.set_maintenance_mode(boolean, text) to authenticated;

-- 2. Prevent officers from creating house applications, and prevent self-approval
create or replace function public.create_house_application(
  p_society_id uuid,
  p_house_no text,
  p_block text default '',
  p_street_no text default '',
  p_property_address text default '',
  p_owner_name text default '',
  p_type text default 'home',
  p_ownership_status text default 'owner',
  p_testing_identity_skipped boolean default false
)
returns public.houses
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_role text;
  v_status text;
  v_house public.houses%rowtype;
begin
  if v_uid is null then
    raise exception 'Not authenticated';
  end if;

  select role, status into v_role, v_status
  from public.users where id = v_uid;

  if v_status is null or v_status <> 'active' then
    raise exception 'Account is not active';
  end if;

  if p_society_id is distinct from public.current_user_society_id()
     and v_role <> 'super_admin' then
    raise exception 'Not authorized for this society';
  end if;

  if v_role not in ('resident', 'commercial', 'society_admin', 'super_admin') then
    raise exception 'This role cannot register a unit';
  end if;

  if p_type not in ('home', 'shop', 'office', 'factory') then
    raise exception 'Invalid unit type';
  end if;

  if p_ownership_status not in ('owner', 'tenant') then
    raise exception 'Invalid ownership status';
  end if;

  if trim(coalesce(p_house_no, '')) = '' then
    raise exception 'Unit number is required';
  end if;

  if exists (
    select 1
    from public.houses h
    where h.society_id = p_society_id
      and upper(trim(h.house_no)) = upper(trim(p_house_no))
      and upper(trim(h.block)) = upper(trim(coalesce(p_block, '')))
      and h.verification_status <> 'rejected'
      and h.deleted_at is null
  ) then
    raise exception 'A unit with this number and block already exists in this society';
  end if;

  -- Nobody approves their own request: all applications start pending.
  insert into public.houses (
    society_id, house_no, block, street_no, property_address, owner_name,
    type, ownership_status, verification_status, testing_identity_skipped, created_by
  ) values (
    p_society_id,
    trim(p_house_no),
    trim(coalesce(p_block, '')),
    trim(coalesce(p_street_no, '')),
    trim(coalesce(p_property_address, '')),
    trim(coalesce(p_owner_name, '')),
    p_type,
    p_ownership_status,
    'pending_verification',
    coalesce(p_testing_identity_skipped, false),
    v_uid
  )
  returning * into v_house;

  insert into public.house_members (house_id, user_id)
  values (v_house.id, v_uid)
  on conflict (house_id, user_id) do nothing;

  insert into public.notifications (society_id, user_id, title, body, category, entity_id)
  select
    p_society_id,
    u.id,
    'New Unit Registration',
    format('Unit %s is waiting for admin verification.', trim(p_house_no)),
    'house_verification',
    v_house.id::text
  from public.users u
  where u.society_id = p_society_id
    and u.role = 'society_admin'
    and u.status = 'active'
    and u.id <> v_uid;

  return v_house;
end;
$$;

-- 3. Prevent self-approval on houses
create or replace function public.guard_house_self_approval()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.verification_status is distinct from old.verification_status
     and new.verification_status = 'approved'
     and new.created_by = auth.uid() then
    raise exception 'Nobody can approve their own house request';
  end if;
  return new;
end;
$$;

drop trigger if exists trg_guard_house_self_approval on public.houses;
create trigger trg_guard_house_self_approval
  before update on public.houses
  for each row
  execute function public.guard_house_self_approval();

-- 4. Tree requests: only resident/commercial can insert/resubmit; ONLY environmental_officer can review; no self-approval
drop policy if exists "tree_requests_insert" on public.tree_requests;
create policy "tree_requests_insert" on public.tree_requests
  for insert to authenticated
  with check (
    public.current_user_is_active()
    and public.current_user_role() in ('resident', 'commercial')
    and society_id = public.current_user_society_id()
    and requested_by = auth.uid()
    and status = 'pending'
    and length(trim(coalesce(photo_url, ''))) > 0
  );

drop policy if exists "tree_requests_update" on public.tree_requests;
create policy "tree_requests_update" on public.tree_requests
  for update to authenticated
  using (
    public.current_user_is_active()
    and (
      (requested_by = auth.uid()
        and public.current_user_role() in ('resident', 'commercial')
        and status in ('pending', 'rejected', 'needs_info'))
      or (society_id = public.current_user_society_id()
        and public.current_user_role() = 'environmental_officer'
        and requested_by <> auth.uid())
    )
  )
  with check (
    public.current_user_is_active()
    and (
      (requested_by = auth.uid()
        and public.current_user_role() in ('resident', 'commercial')
        and status = 'pending'
        and length(trim(coalesce(photo_url, ''))) > 0)
      or (society_id = public.current_user_society_id()
        and public.current_user_role() = 'environmental_officer'
        and requested_by <> auth.uid())
    )
  );

-- 5. Measurements: ONLY environmental_officer can approve/reject; no self-approval
create or replace function public.guard_measurement_review()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_role text := public.current_user_role();
begin
  if new.status is distinct from old.status
     or new.verified_by is distinct from old.verified_by then
    if v_role <> 'environmental_officer' then
      raise exception 'Only Environmental Officers can verify or reject tree measurements';
    end if;
    if new.created_by = auth.uid() then
      raise exception 'Nobody can approve or reject their own measurement';
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists trg_guard_measurement_review on public.measurements;
create trigger trg_guard_measurement_review
  before update on public.measurements
  for each row
  execute function public.guard_measurement_review();

-- 6. Purchases: Admin (same society) or Super Admin can verify buyer payments; no self-approval
drop policy if exists "purchases_admin_verify" on public.purchases;
create policy "purchases_admin_verify" on public.purchases
  for update to authenticated
  using (
    public.current_user_is_active()
    and buyer_id <> auth.uid()
    and (
      (society_id = public.current_user_society_id()
        and public.current_user_role() = 'society_admin')
      or public.current_user_role() = 'super_admin'
    )
  )
  with check (
    public.current_user_is_active()
    and buyer_id <> auth.uid()
    and (
      (society_id = public.current_user_society_id()
        and public.current_user_role() = 'society_admin')
      or public.current_user_role() = 'super_admin'
    )
  );

commit;
