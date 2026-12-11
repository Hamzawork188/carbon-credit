-- Migration: Complete Security, RBAC, House/Tree Workflow, Marketplace & Notification Hardening
-- Repeatable/idempotent migration. Preserves existing data and marks legacy unverified
-- records safely without destructive deletes.

-- ============================================================================
-- 1. HOUSE REGISTRATION, DUPLICATE DETECTION & APPROVAL HARDENING
-- ============================================================================

alter table public.houses
  add column if not exists reviewed_by uuid references public.users(id) on delete set null,
  add column if not exists reviewed_at timestamptz;

-- Prevent duplicate active/pending house applications in the same society+block+house_no
create unique index if not exists idx_houses_unique_unit_per_society
  on public.houses (society_id, upper(trim(block)), upper(trim(house_no)))
  where verification_status in ('pending_verification', 'needs_info', 'approved');

-- Harden create_house RPC: derive society from profile (unless super_admin),
-- force pending_verification for residents, and enforce duplicate check.
create or replace function public.create_house(
  p_society_id uuid,
  p_house_no text,
  p_block text default '',
  p_owner_name text default '',
  p_type text default 'home',
  p_street_no text default '',
  p_property_address text default '',
  p_ownership_status text default 'owner'
)
returns public.houses
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_role text;
  v_user_society uuid;
  v_target_society uuid;
  v_status text;
  v_house public.houses%rowtype;
begin
  if v_uid is null or not public.current_user_is_active() then
    raise exception 'Not authenticated or active';
  end if;

  select role, society_id into v_role, v_user_society
  from public.users
  where id = v_uid;

  if v_role = 'carbon_credit_buyer' or v_role = 'pool_admin' then
    raise exception 'Role % cannot create houses', v_role;
  end if;

  if v_role = 'super_admin' then
    v_target_society := coalesce(p_society_id, v_user_society);
  else
    v_target_society := v_user_society;
    if p_society_id is not null and p_society_id is distinct from v_user_society then
      raise exception 'Not authorized for society';
    end if;
  end if;

  if v_target_society is null then
    raise exception 'User is not assigned to a society';
  end if;

  if exists (
    select 1 from public.houses h
    where h.society_id = v_target_society
      and upper(trim(h.block)) = upper(trim(coalesce(p_block, '')))
      and upper(trim(h.house_no)) = upper(trim(p_house_no))
      and h.verification_status in ('pending_verification', 'needs_info', 'approved')
  ) then
    raise exception 'A unit with this number and block already exists or is pending in this society.';
  end if;

  v_status := case
    when v_role in ('super_admin', 'society_admin') then 'approved'
    else 'pending_verification'
  end;

  insert into public.houses (
    society_id, house_no, block, street_no, property_address,
    owner_name, type, ownership_status, verification_status, created_by
  )
  values (
    v_target_society,
    trim(p_house_no),
    coalesce(trim(p_block), ''),
    coalesce(trim(p_street_no), ''),
    coalesce(trim(p_property_address), ''),
    trim(p_owner_name),
    case when p_type in ('home', 'factory') then p_type else 'home' end,
    case when p_ownership_status in ('owner', 'tenant') then p_ownership_status else 'owner' end,
    v_status,
    v_uid
  )
  returning * into v_house;

  insert into public.house_members (house_id, user_id)
  values (v_house.id, v_uid)
  on conflict do nothing;

  return v_house;
end;
$$;

revoke all on function public.create_house(uuid, text, text, text, text, text, text, text) from public;
grant execute on function public.create_house(uuid, text, text, text, text, text, text, text) to authenticated;

-- Tighten house verification trigger: only society_admin (same society) or super_admin
-- can change verification_status or society_id. Environmental officers cannot approve houses.
create or replace function public.handle_house_verification_security()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_role text := public.current_user_role();
  v_society uuid := public.current_user_society_id();
begin
  if tg_op = 'INSERT' then
    if new.verification_status <> 'pending_verification'
       and v_role not in ('society_admin', 'super_admin') then
      raise exception 'Residents must submit houses with pending_verification status.';
    end if;
    return new;
  end if;

  if new.society_id is distinct from old.society_id and v_role <> 'super_admin' then
    raise exception 'Only Super Admin can move a house between societies.';
  end if;

  if new.verification_status is distinct from old.verification_status then
    if v_role not in ('society_admin', 'super_admin') then
      raise exception 'Only Society Admin or Super Admin can change house verification status.';
    end if;
    if v_role = 'society_admin' and new.society_id is distinct from v_society then
      raise exception 'Society Admin cannot verify houses in another society.';
    end if;
    if new.verification_status = 'rejected' and coalesce(trim(new.rejection_reason), '') = '' then
      raise exception 'Rejection reason is required.';
    end if;
    new.reviewed_by := auth.uid();
    new.reviewed_at := now();
  end if;

  return new;
end;
$$;

drop trigger if exists tr_house_verification_security on public.houses;
create trigger tr_house_verification_security
before insert or update on public.houses
for each row execute function public.handle_house_verification_security();

-- Fix Houses RLS policies
drop policy if exists "houses_insert" on public.houses;
create policy "houses_insert" on public.houses
  for insert to authenticated
  with check (
    public.current_user_is_active()
    and (
      (
        society_id = public.current_user_society_id()
        and public.current_user_role() = 'resident'
        and verification_status = 'pending_verification'
        and created_by = auth.uid()
      )
      or (
        society_id = public.current_user_society_id()
        and public.current_user_role() = 'society_admin'
      )
      or public.current_user_role() = 'super_admin'
    )
  );

drop policy if exists "houses_update" on public.houses;
create policy "houses_update" on public.houses
  for update to authenticated
  using (
    public.current_user_is_active()
    and (
      (public.is_house_member(id) and verification_status in ('pending_verification', 'needs_info', 'rejected'))
      or (society_id = public.current_user_society_id() and public.current_user_role() = 'society_admin')
      or public.current_user_role() = 'super_admin'
    )
  )
  with check (
    public.current_user_is_active()
    and (
      (public.is_house_member(id) and verification_status in ('pending_verification', 'needs_info'))
      or (society_id = public.current_user_society_id() and public.current_user_role() = 'society_admin')
      or public.current_user_role() = 'super_admin'
    )
  );

-- CRITICAL FIX: Residents can NEVER add themselves to an arbitrary house!
drop policy if exists "house_members_insert" on public.house_members;
create policy "house_members_insert" on public.house_members
  for insert to authenticated
  with check (
    public.current_user_is_active()
    and (
      exists (
        select 1 from public.houses h
        where h.id = house_id
          and h.society_id = public.current_user_society_id()
          and public.current_user_role() = 'society_admin'
      )
      or public.current_user_role() = 'super_admin'
    )
  );

-- ============================================================================
-- 2. TREE REQUESTS, TREES & MEASUREMENTS HARDENING
-- ============================================================================

alter table public.trees
  add column if not exists verified_at timestamptz;

create unique index if not exists idx_tree_requests_single_approved_tree
  on public.tree_requests (approved_tree_id)
  where approved_tree_id is not null;

-- Residents cannot insert directly into public.trees; they must use public.tree_requests.
drop policy if exists "trees_insert" on public.trees;
create policy "trees_insert" on public.trees
  for insert to authenticated
  with check (
    public.current_user_is_active()
    and (
      (
        coalesce(society_id, (select h.society_id from public.houses h where h.id = house_id)) = public.current_user_society_id()
        and public.current_user_role() in ('society_admin', 'environmental_officer')
      )
      or public.current_user_role() = 'super_admin'
    )
  );

-- Residents can only submit private tree requests for an APPROVED house they belong to.
drop policy if exists "tree_requests_insert" on public.tree_requests;
create policy "tree_requests_insert" on public.tree_requests
  for insert to authenticated
  with check (
    public.current_user_is_active()
    and society_id = public.current_user_society_id()
    and requested_by = auth.uid()
    and (
      (
        ownership_type = 'private_resident'
        and house_id is not null
        and exists (
          select 1 from public.houses h
          where h.id = house_id
            and h.society_id = public.current_user_society_id()
            and h.verification_status = 'approved'
            and (
              public.is_house_member(h.id)
              or public.current_user_role() in ('society_admin', 'environmental_officer', 'super_admin')
            )
        )
      )
      or (
        ownership_type = 'public_society'
        and public.current_user_role() in ('society_admin', 'environmental_officer', 'super_admin')
      )
    )
  );

-- Residents cannot insert official measurements directly into public.measurements.
drop policy if exists "measurements_insert" on public.measurements;
create policy "measurements_insert" on public.measurements
  for insert to authenticated
  with check (
    public.current_user_is_active()
    and (
      exists (
        select 1 from public.trees t
        left join public.houses h on h.id = t.house_id
        where t.id = tree_id
          and coalesce(t.society_id, h.society_id) = public.current_user_society_id()
          and public.current_user_role() in ('society_admin', 'environmental_officer')
      )
      or public.current_user_role() = 'super_admin'
    )
  );

-- ============================================================================
-- 3. MARKETPLACE, VERIFICATION RECORDS, CREDITS & PURCHASES HARDENING
-- ============================================================================

drop policy if exists "verifications_select" on public.verification_records;
create policy "verifications_select" on public.verification_records
  for select to authenticated
  using (
    public.current_user_role() = 'super_admin'
    or exists (
      select 1 from public.carbon_projects p
      where p.id = project_id
        and (
          p.society_id = public.current_user_society_id()
          or (
            public.current_user_role() = 'carbon_credit_buyer'
            and p.is_officially_verified = true
            and p.status in ('verified', 'listed', 'listed_for_sale', 'credits_issued')
          )
        )
    )
  );

-- Only Super Admin can record official independent verification records
drop policy if exists "verifications_write" on public.verification_records;
create policy "verifications_write" on public.verification_records
  for all to authenticated
  using (public.current_user_role() = 'super_admin')
  with check (public.current_user_role() = 'super_admin');

drop policy if exists "credits_select" on public.carbon_credits;
create policy "credits_select" on public.carbon_credits
  for select to authenticated
  using (
    public.current_user_role() = 'super_admin'
    or exists (
      select 1 from public.carbon_projects p
      where p.id = project_id
        and (
          p.society_id = public.current_user_society_id()
          or (
            public.current_user_role() = 'carbon_credit_buyer'
            and p.is_officially_verified = true
          )
        )
    )
  );

-- Only Super Admin can record official credit issuances
drop policy if exists "credits_write" on public.carbon_credits;
create policy "credits_write" on public.carbon_credits
  for all to authenticated
  using (public.current_user_role() = 'super_admin')
  with check (public.current_user_role() = 'super_admin');

-- Buyers cannot directly UPDATE purchases rows (status/amount/quantity must go through RPCs)
drop policy if exists "purchases_update" on public.purchases;
create policy "purchases_update" on public.purchases
  for update to authenticated
  using (public.current_user_role() = 'super_admin')
  with check (public.current_user_role() = 'super_admin');

-- Scope transactions, retirements, reports, and audit_logs to the user's society
drop policy if exists "transactions_select" on public.credit_transactions;
create policy "transactions_select" on public.credit_transactions
  for select to authenticated
  using (
    to_buyer_id = auth.uid()
    or public.current_user_role() = 'super_admin'
    or (
      public.current_user_role() = 'society_admin'
      and exists (
        select 1 from public.carbon_projects p
        where p.id = project_id and p.society_id = public.current_user_society_id()
      )
    )
  );

drop policy if exists "retirements_select" on public.credit_retirements;
create policy "retirements_select" on public.credit_retirements
  for select to authenticated
  using (
    buyer_id = auth.uid()
    or public.current_user_role() = 'super_admin'
    or (
      public.current_user_role() = 'society_admin'
      and exists (
        select 1 from public.carbon_projects p
        where p.id = project_id and p.society_id = public.current_user_society_id()
      )
    )
  );

drop policy if exists "retirements_insert" on public.credit_retirements;
create policy "retirements_insert" on public.credit_retirements
  for insert to authenticated
  with check (
    public.current_user_role() = 'super_admin'
    or (
      buyer_id = auth.uid()
      and exists (
        select 1 from public.purchases pu
        where pu.id = purchase_id
          and pu.buyer_id = auth.uid()
          and pu.status in ('paid', 'transferred', 'settled')
      )
    )
  );

drop policy if exists "reports_select" on public.reports;
create policy "reports_select" on public.reports
  for select to authenticated
  using (
    created_by = auth.uid()
    or public.current_user_role() = 'super_admin'
    or (
      public.current_user_role() in ('society_admin', 'environmental_officer')
      and (
        (scope = 'society' and scope_id = public.current_user_society_id())
        or exists (
          select 1 from public.users u
          where u.id = created_by and u.society_id = public.current_user_society_id()
        )
      )
    )
  );

drop policy if exists "audit_logs_select" on public.audit_logs;
create policy "audit_logs_select" on public.audit_logs
  for select to authenticated
  using (
    public.current_user_role() = 'super_admin'
    or (
      public.current_user_role() = 'society_admin'
      and exists (
        select 1 from public.users u
        where u.id = audit_logs.user_id
          and u.society_id = public.current_user_society_id()
      )
    )
  );

-- ============================================================================
-- 4. NOTIFICATIONS HARDENING & TRIGGERS
-- ============================================================================

drop policy if exists "notifications_select" on public.notifications;
create policy "notifications_select" on public.notifications
  for select to authenticated
  using (
    user_id = auth.uid()
    or public.current_user_role() = 'super_admin'
  );

drop policy if exists "notifications_write" on public.notifications;
drop policy if exists "notifications_update_own" on public.notifications;
create policy "notifications_update_own" on public.notifications
  for update to authenticated
  using (user_id = auth.uid())
  with check (user_id = auth.uid());

create or replace function public.notify_house_events()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_admin record;
begin
  if tg_op = 'INSERT' and new.verification_status = 'pending_verification' then
    -- Confirmation to the resident who submitted
    if new.created_by is not null then
      insert into public.notifications (user_id, society_id, title, body, category, entity_id)
      values (
        new.created_by,
        new.society_id,
        'Unit Application Submitted',
        'Unit ' || new.house_no || ' has been submitted and is awaiting Group / Estate Admin approval.',
        'house_verification',
        new.id::text
      );
    end if;

    -- Targeted request notification to each Group / Estate Admin in that society
    for v_admin in
      select id from public.users
      where society_id = new.society_id
        and role = 'society_admin'
        and status = 'active'
    loop
      insert into public.notifications (user_id, society_id, title, body, category, entity_id)
      values (
        v_admin.id,
        new.society_id,
        'New Unit Verification Request',
        'Unit ' || new.house_no || ' submitted by ' || new.owner_name || ' awaits your approval.',
        'house_verification',
        new.id::text
      );
    end loop;
  elsif tg_op = 'UPDATE' and new.verification_status is distinct from old.verification_status then
    if new.created_by is not null then
      insert into public.notifications (user_id, society_id, title, body, category, entity_id)
      values (
        new.created_by,
        new.society_id,
        'Unit Status Updated: ' || new.verification_status,
        case
          when coalesce(trim(new.rejection_reason), '') <> '' then
            'Unit ' || new.house_no || ': ' || new.rejection_reason
          else
            'Unit ' || new.house_no || ' is now ' || new.verification_status || '.'
        end,
        'house_verification',
        new.id::text
      );
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists tr_notify_house_events on public.houses;
create trigger tr_notify_house_events
after insert or update on public.houses
for each row execute function public.notify_house_events();

create or replace function public.notify_tree_request_events()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_staff record;
begin
  if tg_op = 'INSERT' then
    -- Confirmation to the resident
    insert into public.notifications (user_id, society_id, title, body, category, entity_id)
    values (
      new.requested_by,
      new.society_id,
      'Tree Request Submitted',
      'Your tree request "' || new.label || '" has been sent for officer verification.',
      'tree_request',
      new.id::text
    );

    -- Targeted notification to Officers and Group Admins in that society
    for v_staff in
      select id from public.users
      where society_id = new.society_id
        and role in ('environmental_officer', 'society_admin')
        and status = 'active'
        and id <> new.requested_by
    loop
      insert into public.notifications (user_id, society_id, title, body, category, entity_id)
      values (
        v_staff.id,
        new.society_id,
        'New Tree Registration Request',
        new.label || ' submitted for officer inspection and approval.',
        'tree_request',
        new.id::text
      );
    end loop;
  elsif tg_op = 'UPDATE' and new.status is distinct from old.status then
    insert into public.notifications (user_id, society_id, title, body, category, entity_id)
    values (
      new.requested_by,
      new.society_id,
      'Tree Request ' || new.status,
      case
        when coalesce(trim(new.officer_notes), '') <> '' then
          new.label || ': ' || new.officer_notes
        else
          new.label || ' is now ' || new.status || '.'
      end,
      'tree_request',
      new.id::text
    );
  end if;
  return new;
end;
$$;

drop trigger if exists tr_notify_tree_request_events on public.tree_requests;
create trigger tr_notify_tree_request_events
after insert or update on public.tree_requests
for each row execute function public.notify_tree_request_events();

-- ============================================================================
-- 5. SAFE ANON USERNAME -> EMAIL RESOLUTION FOR LOGIN
-- ============================================================================

create or replace function public.resolve_login_email(p_identifier text)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select email
  from public.users
  where lower(username) = lower(trim(p_identifier))
    and status = 'active'
    and email is not null
  limit 1;
$$;

revoke all on function public.resolve_login_email(text) from public;
grant execute on function public.resolve_login_email(text) to anon, authenticated;
