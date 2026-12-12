-- ============================================================================
-- Phase 3 / A + B: resident & commercial data isolation + permanent houses.
--
-- Apply after 20261212_phase2_purchase_guard.sql.
--
-- A (isolation)
--   * Society totals are restricted to society staff / Super Admin.
--   * Residents & commercial users can only read their own units, trees,
--     measurements, inspections, carbon calculations, documents and
--     notifications. Public society trees stay readable so the community
--     campaign/adoption feature can work, but other residents' private trees
--     are never exposed.
--   * A `my_carbon_summary()` helper returns the caller's own per-unit carbon
--     totals (server-side source of truth).
--
-- B (house permanence)
--   * `create_house_application()` inserts the house AND its `house_members`
--     row in one transaction, with a server-side duplicate check.
--   * Existing houses whose creator never got a membership row are backfilled
--     so they reappear on every device.
--
-- This migration is additive / idempotent: no rows are deleted.
-- ============================================================================

begin;

-- ----------------------------------------------------------------------------
-- 1. HELPER: is the caller active staff (society admin / officer / super)?
-- ----------------------------------------------------------------------------
create or replace function public.current_user_is_staff()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1
    from public.users u
    where u.id = auth.uid()
      and u.status = 'active'
      and u.role in ('society_admin', 'environmental_officer', 'super_admin')
  );
$$;

-- ----------------------------------------------------------------------------
-- 2. B: backfill the creator membership for every existing house
--    (non-destructive, idempotent).
-- ----------------------------------------------------------------------------
insert into public.house_members (house_id, user_id)
select h.id, h.created_by
from public.houses h
where h.created_by is not null
on conflict (house_id, user_id) do nothing;

-- ----------------------------------------------------------------------------
-- 3. B: server-first house application RPC (house + membership atomically)
-- ----------------------------------------------------------------------------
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
  v_verification text;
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

  if v_role not in (
    'resident', 'commercial', 'society_admin', 'environmental_officer', 'super_admin'
  ) then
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

  -- Server-side duplicate protection: same society + block + unit number.
  if exists (
    select 1
    from public.houses h
    where h.society_id = p_society_id
      and upper(trim(h.house_no)) = upper(trim(p_house_no))
      and upper(trim(h.block)) = upper(trim(coalesce(p_block, '')))
      and h.verification_status <> 'rejected'
  ) then
    raise exception 'A unit with this number and block already exists in this society';
  end if;

  -- Only admins may self-approve; residents/commercial always start pending.
  v_verification := case
    when v_role in ('society_admin', 'super_admin') then 'approved'
    else 'pending_verification'
  end;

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
    v_verification,
    coalesce(p_testing_identity_skipped, false),
    v_uid
  )
  returning * into v_house;

  -- Permanence: the creator is linked immediately, not only after approval.
  insert into public.house_members (house_id, user_id)
  values (v_house.id, v_uid)
  on conflict (house_id, user_id) do nothing;

  -- Notify the society admins that a unit is waiting for review.
  insert into public.notifications (society_id, user_id, title, body, category, entity_id)
  select
    p_society_id,
    u.id,
    'New Unit Verification Request',
    'Unit ' || v_house.house_no
      || case when v_house.block <> '' then ' (' || v_house.block || ')' else '' end
      || ' was submitted and awaits approval.',
    'house_verification',
    v_house.id::text
  from public.users u
  where u.society_id = p_society_id
    and u.role = 'society_admin'
    and u.status = 'active'
    and u.id <> v_uid;

  insert into public.audit_logs (user_id, action, entity, entity_id, details)
  values (
    v_uid,
    'create_house',
    'house',
    v_house.id::text,
    jsonb_build_object(
      'house_no', v_house.house_no,
      'block', v_house.block,
      'type', v_house.type,
      'verification_status', v_verification
    )
  );

  return v_house;
end;
$$;

-- Only signed-in users may call it; it validates the caller internally.
revoke all on function public.create_house_application(
  uuid, text, text, text, text, text, text, text, boolean
) from public;
grant execute on function public.create_house_application(
  uuid, text, text, text, text, text, text, text, boolean
) to authenticated;

-- ----------------------------------------------------------------------------
-- 4. A: own carbon summary for the signed-in resident/commercial user.
--    Aggregates every unit the caller belongs to (2, 3, ... units) and returns
--    the per-unit breakdown plus the personal total. No society totals.
-- ----------------------------------------------------------------------------
create or replace function public.my_carbon_summary()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_houses jsonb;
  v_house_count integer := 0;
  v_tree_count integer := 0;
  v_stock double precision := 0;
begin
  if v_uid is null then
    raise exception 'Not authenticated';
  end if;

  with my_houses as (
    select distinct h.id, h.house_no, h.block, h.type
    from public.houses h
    left join public.house_members hm on hm.house_id = h.id
    where hm.user_id = v_uid or h.created_by = v_uid
  ),
  latest as (
    select distinct on (m.tree_id)
      m.tree_id, m.co2e_kg
    from public.measurements m
    where m.flag = 'none'
    order by m.tree_id, m.measured_at desc
  ),
  per_house as (
    select
      mh.id,
      mh.house_no,
      mh.block,
      mh.type,
      count(distinct t.id) as tree_count,
      coalesce(sum(l.co2e_kg), 0) as stock_co2e_kg
    from my_houses mh
    left join public.trees t
      on t.house_id = mh.id
     and t.deleted_at is null
     and t.status = 'alive'
    left join latest l on l.tree_id = t.id
    group by mh.id, mh.house_no, mh.block, mh.type
  )
  select
    coalesce(jsonb_agg(
      jsonb_build_object(
        'house_id', id,
        'house_no', house_no,
        'block', block,
        'type', type,
        'tree_count', tree_count,
        'stock_co2e_kg', stock_co2e_kg,
        'stock_co2e_tonnes', stock_co2e_kg / 1000.0
      ) order by house_no
    ), '[]'::jsonb),
    coalesce(sum(tree_count), 0),
    coalesce(sum(stock_co2e_kg), 0),
    count(*)
  into v_houses, v_tree_count, v_stock, v_house_count
  from per_house;

  return jsonb_build_object(
    'houses', v_houses,
    'house_count', v_house_count,
    'tree_count', v_tree_count,
    'stock_co2e_kg', v_stock,
    'stock_co2e_tonnes', v_stock / 1000.0
  );
end;
$$;

revoke all on function public.my_carbon_summary() from public;
grant execute on function public.my_carbon_summary() to authenticated;

-- ----------------------------------------------------------------------------
-- 5. A: society_summary is staff-only. Keep the identical aggregation but add
--    the role guard so residents/commercial users can never read society totals.
-- ----------------------------------------------------------------------------
create or replace function public.society_summary(p_society_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_house_count integer;
  v_alive_tree_count integer;
  v_stock_co2e_kg double precision;
  v_emissions_kg double precision;
begin
  if public.current_user_role() not in (
    'society_admin', 'environmental_officer', 'super_admin'
  ) then
    raise exception 'Society totals are restricted to society staff';
  end if;

  if p_society_id is distinct from public.current_user_society_id()
     and public.current_user_role() <> 'super_admin' then
    raise exception 'Not authorized for society';
  end if;

  select count(*) into v_house_count
  from public.houses
  where society_id = p_society_id;

  with latest_valid as (
    select distinct on (m.tree_id)
      m.tree_id,
      m.co2e_kg
    from public.measurements m
    join public.trees t on t.id = m.tree_id
    left join public.houses h on h.id = t.house_id
    where coalesce(t.society_id, h.society_id) = p_society_id
      and t.deleted_at is null
      and t.status = 'alive'
      and m.flag = 'none'
    order by m.tree_id, m.measured_at desc
  )
  select
    (select count(*) from public.trees t
     left join public.houses h on h.id = t.house_id
     where coalesce(t.society_id, h.society_id) = p_society_id
       and t.deleted_at is null and t.status = 'alive'),
    coalesce(sum(lv.co2e_kg), 0)
  into v_alive_tree_count, v_stock_co2e_kg
  from latest_valid lv;

  select coalesce(sum(er.co2e_kg), 0) into v_emissions_kg
  from public.emission_records er
  where er.society_id = p_society_id;

  return jsonb_build_object(
    'society_id', p_society_id,
    'house_count', coalesce(v_house_count, 0),
    'alive_tree_count', coalesce(v_alive_tree_count, 0),
    'stock_co2e_kg', coalesce(v_stock_co2e_kg, 0),
    'stock_co2e_tonnes', coalesce(v_stock_co2e_kg, 0) / 1000.0,
    'annual_emissions_kg', coalesce(v_emissions_kg, 0),
    'annual_emissions_tonnes', coalesce(v_emissions_kg, 0) / 1000.0
  );
end;
$$;

-- ----------------------------------------------------------------------------
-- 6. A: tighten row-level security.
-- ----------------------------------------------------------------------------

-- TREES: own private trees + public society trees (community) + staff.
drop policy if exists "trees_select" on public.trees;
create policy "trees_select" on public.trees
  for select to authenticated
  using (
    public.current_user_is_active()
    and (
      (house_id is not null and public.is_house_member(house_id))
      or (
        ownership_type = 'public_society'
        and coalesce(
          society_id,
          (select h.society_id from public.houses h where h.id = house_id)
        ) = public.current_user_society_id()
      )
      or (
        coalesce(
          society_id,
          (select h.society_id from public.houses h where h.id = house_id)
        ) = public.current_user_society_id()
        and public.current_user_role() in ('society_admin', 'environmental_officer')
      )
      or public.current_user_role() = 'super_admin'
    )
  );

-- MEASUREMENTS: own trees, trees the user actively adopted, staff.
-- (The adoption status column is added in the next migration; a plain adoption
--  check is safe here because only adopters can see those trees anyway.)
drop policy if exists "measurements_select" on public.measurements;
create policy "measurements_select" on public.measurements
  for select to authenticated
  using (
    exists (
      select 1 from public.trees t
      left join public.houses h on h.id = t.house_id
      where t.id = tree_id
        and (
          (t.house_id is not null and public.is_house_member(t.house_id))
          or exists (
            select 1 from public.tree_adoptions ta
            where ta.tree_id = t.id and ta.user_id = auth.uid()
          )
          or (
            coalesce(t.society_id, h.society_id) = public.current_user_society_id()
            and public.current_user_role() in ('society_admin', 'environmental_officer')
          )
        )
    )
    or public.current_user_role() = 'super_admin'
  );

-- TREE INSPECTIONS: own trees, adopted trees, staff.
drop policy if exists "tree_inspections_select" on public.tree_inspections;
create policy "tree_inspections_select" on public.tree_inspections
  for select to authenticated
  using (
    exists (
      select 1 from public.trees t
      left join public.houses h on h.id = t.house_id
      where t.id = tree_id
        and (
          (t.house_id is not null and public.is_house_member(t.house_id))
          or exists (
            select 1 from public.tree_adoptions ta
            where ta.tree_id = t.id and ta.user_id = auth.uid()
          )
          or (
            coalesce(t.society_id, h.society_id) = public.current_user_society_id()
            and public.current_user_role() in ('society_admin', 'environmental_officer')
          )
        )
    )
    or public.current_user_role() = 'super_admin'
  );

-- CARBON CALCULATIONS: own trees, adopted trees, staff.
drop policy if exists "carbon_calculations_select" on public.carbon_calculations;
create policy "carbon_calculations_select" on public.carbon_calculations
  for select to authenticated
  using (
    exists (
      select 1 from public.trees t
      left join public.houses h on h.id = t.house_id
      where t.id = tree_id
        and (
          (t.house_id is not null and public.is_house_member(t.house_id))
          or exists (
            select 1 from public.tree_adoptions ta
            where ta.tree_id = t.id and ta.user_id = auth.uid()
          )
          or (
            coalesce(t.society_id, h.society_id) = public.current_user_society_id()
            and public.current_user_role() in ('society_admin', 'environmental_officer')
          )
        )
    )
    or public.current_user_role() = 'super_admin'
  );

-- EMISSIONS: society staff only (residents/commercial have no society footprint).
drop policy if exists "emissions_select" on public.emission_records;
create policy "emissions_select" on public.emission_records
  for select to authenticated
  using (
    (
      society_id = public.current_user_society_id()
      and public.current_user_role() in ('society_admin', 'environmental_officer')
    )
    or public.current_user_role() = 'super_admin'
  );

-- PROJECTS: society staff + verified buyers only.
drop policy if exists "projects_select" on public.carbon_projects;
create policy "projects_select" on public.carbon_projects
  for select to authenticated
  using (
    (
      society_id = public.current_user_society_id()
      and public.current_user_role() in ('society_admin', 'environmental_officer')
    )
    or public.current_user_role() = 'super_admin'
    or (
      public.current_user_role() = 'carbon_credit_buyer'
      and (
        (is_officially_verified = true and status in ('verified', 'listed'))
        or is_demo_data = true
      )
    )
  );

-- PROJECT MONITORINGS: society staff only.
drop policy if exists "monitorings_select" on public.project_monitorings;
create policy "monitorings_select" on public.project_monitorings
  for select to authenticated
  using (
    (
      society_id = public.current_user_society_id()
      and public.current_user_role() in ('society_admin', 'environmental_officer')
    )
    or public.current_user_role() = 'super_admin'
  );

-- DOCUMENTS: society staff + verified buyers (project evidence only).
drop policy if exists "documents_select" on public.documents;
create policy "documents_select" on public.documents
  for select to authenticated
  using (
    (
      society_id = public.current_user_society_id()
      and public.current_user_role() in ('society_admin', 'environmental_officer')
    )
    or public.current_user_role() = 'super_admin'
    or (
      public.current_user_role() = 'carbon_credit_buyer'
      and project_id is not null
      and doc_type in (
        'verification_report', 'monitoring_log', 'methodology', 'project_overview'
      )
    )
  );

-- NOTIFICATIONS: own notifications only; staff may read society broadcasts.
drop policy if exists "notifications_select" on public.notifications;
create policy "notifications_select" on public.notifications
  for select to authenticated
  using (
    user_id = auth.uid()
    or (
      user_id is null
      and society_id = public.current_user_society_id()
      and public.current_user_role() in ('society_admin', 'environmental_officer')
    )
    or public.current_user_role() = 'super_admin'
  );

-- ADOPTIONS: own adoptions + society staff.
drop policy if exists "adoptions_select" on public.tree_adoptions;
create policy "adoptions_select" on public.tree_adoptions
  for select to authenticated
  using (
    user_id = auth.uid()
    or (
      society_id = public.current_user_society_id()
      and public.current_user_role() in ('society_admin', 'environmental_officer')
    )
    or public.current_user_role() = 'super_admin'
  );

commit;
