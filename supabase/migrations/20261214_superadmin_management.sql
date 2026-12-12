-- ============================================================================
-- Super Admin management (requirement C) — 2026-12-14
--
-- * houses.deleted_at / societies.deleted_at: soft delete so carbon,
--   measurement and transaction history is never cascade-destroyed.
-- * is_house_member / houses / trees / societies policies hide deleted rows.
-- * admin_delete_tree / admin_delete_house / admin_delete_society RPCs:
--   server-side only, super_admin guarded, audit-logged.
-- * admin_delete_user: anonymizes identity when financial history references
--   the user (purchases/transactions/retirements are RESTRICT-protected),
--   otherwise keeps the existing hard delete.
--
-- Non-destructive: only adds columns/indexes/functions/policies. No row is
-- deleted by this migration itself.
-- ============================================================================

begin;

-- ----------------------------------------------------------------------------
-- 1. Soft-delete columns
-- ----------------------------------------------------------------------------
alter table public.houses
  add column if not exists deleted_at timestamptz;
alter table public.societies
  add column if not exists deleted_at timestamptz;

create index if not exists houses_deleted_at_idx
  on public.houses (deleted_at) where deleted_at is not null;
create index if not exists societies_deleted_at_idx
  on public.societies (deleted_at) where deleted_at is not null;

-- ----------------------------------------------------------------------------
-- 2. is_house_member: creator counts as member AND deleted houses do not.
-- ----------------------------------------------------------------------------
create or replace function public.is_house_member(target_house_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1
    from public.house_members hm
    join public.houses h on h.id = hm.house_id
    where hm.house_id = target_house_id
      and hm.user_id = auth.uid()
      and h.deleted_at is null
  )
  or exists (
    select 1
    from public.houses h
    where h.id = target_house_id
      and h.created_by = auth.uid()
      and h.deleted_at is null
  );
$$;

-- ----------------------------------------------------------------------------
-- 3. Policies: hide soft-deleted rows.
-- ----------------------------------------------------------------------------

-- societies
drop policy if exists "societies_select" on public.societies;
create policy "societies_select" on public.societies
  for select to authenticated
  using (
    deleted_at is null
    and (
      id = public.current_user_society_id()
      or status = 'approved'
      or public.current_user_role() = 'super_admin'
    )
  );

drop policy if exists "societies_pool_admin_select" on public.societies;
create policy "societies_pool_admin_select" on public.societies
  for select to authenticated
  using (
    deleted_at is null
    and public.current_user_role() = 'pool_admin'
    and public.current_user_is_active()
    and pool_id = public.current_user_pool_id()
  );

drop policy if exists "societies_update" on public.societies;
create policy "societies_update" on public.societies
  for update to authenticated
  using (
    deleted_at is null
    and (
      (id = public.current_user_society_id()
        and public.current_user_role() = 'society_admin'
        and public.current_user_is_active())
      or public.current_user_role() = 'super_admin'
    )
  );

-- houses
drop policy if exists "houses_select" on public.houses;
create policy "houses_select" on public.houses
  for select to authenticated
  using (
    deleted_at is null
    and (
      (public.is_house_member(id) and public.current_user_is_active())
      or (
        society_id = public.current_user_society_id()
        and public.current_user_role() in ('society_admin', 'environmental_officer')
        and public.current_user_is_active()
      )
      or public.current_user_role() = 'super_admin'
    )
  );

drop policy if exists "houses_pool_admin_select" on public.houses;
create policy "houses_pool_admin_select" on public.houses
  for select to authenticated
  using (
    deleted_at is null
    and public.current_user_role() = 'pool_admin'
    and public.current_user_is_active()
    and exists (
      select 1 from public.societies s
      where s.id = houses.society_id
        and s.pool_id = public.current_user_pool_id()
        and s.deleted_at is null
    )
  );

drop policy if exists "houses_update" on public.houses;
create policy "houses_update" on public.houses
  for update to authenticated
  using (
    deleted_at is null
    and public.current_user_is_active()
    and (
      (public.is_house_member(id)
        and verification_status in ('pending_verification', 'needs_info', 'rejected'))
      or (society_id = public.current_user_society_id()
        and public.current_user_role() = 'society_admin')
      or public.current_user_role() = 'super_admin'
    )
  )
  with check (
    deleted_at is null
    and public.current_user_is_active()
    and (
      (public.is_house_member(id)
        and verification_status in ('pending_verification', 'needs_info'))
      or (society_id = public.current_user_society_id()
        and public.current_user_role() = 'society_admin')
      or public.current_user_role() = 'super_admin'
    )
  );

-- trees: hide soft-deleted trees everywhere they are read.
drop policy if exists "trees_select" on public.trees;
create policy "trees_select" on public.trees
  for select to authenticated
  using (
    deleted_at is null
    and public.current_user_is_active()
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

drop policy if exists "trees_pool_admin_select" on public.trees;
create policy "trees_pool_admin_select" on public.trees
  for select to authenticated
  using (
    deleted_at is null
    and public.current_user_role() = 'pool_admin'
    and public.current_user_is_active()
    and exists (
      select 1 from public.societies s
      where s.id = coalesce(
        trees.society_id,
        (select h.society_id from public.houses h where h.id = trees.house_id)
      )
        and s.pool_id = public.current_user_pool_id()
        and s.deleted_at is null
    )
  );

-- measurements / inspections / calculations: exclude deleted trees.
drop policy if exists "measurements_select" on public.measurements;
create policy "measurements_select" on public.measurements
  for select to authenticated
  using (
    exists (
      select 1 from public.trees t
      left join public.houses h on h.id = t.house_id
      where t.id = measurements.tree_id
        and t.deleted_at is null
        and (
          (t.house_id is not null and public.is_house_member(t.house_id))
          or exists (
            select 1 from public.tree_adoptions ta
            where ta.tree_id = t.id
              and ta.user_id = auth.uid()
              and ta.status in ('approved', 'active')
          )
          or (
            coalesce(t.society_id, h.society_id) = public.current_user_society_id()
            and public.current_user_role() in ('society_admin', 'environmental_officer')
          )
        )
    )
    or public.current_user_role() = 'super_admin'
  );

drop policy if exists "tree_inspections_select" on public.tree_inspections;
create policy "tree_inspections_select" on public.tree_inspections
  for select to authenticated
  using (
    exists (
      select 1 from public.trees t
      left join public.houses h on h.id = t.house_id
      where t.id = tree_inspections.tree_id
        and t.deleted_at is null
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

drop policy if exists "carbon_calculations_select" on public.carbon_calculations;
create policy "carbon_calculations_select" on public.carbon_calculations
  for select to authenticated
  using (
    exists (
      select 1 from public.trees t
      left join public.houses h on h.id = t.house_id
      where t.id = carbon_calculations.tree_id
        and t.deleted_at is null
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

-- ----------------------------------------------------------------------------
-- 4. admin_delete_tree — soft delete, history preserved.
-- ----------------------------------------------------------------------------
create or replace function public.admin_delete_tree(p_tree_id uuid)
returns public.trees
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_tree public.trees%rowtype;
begin
  if v_uid is null or public.current_user_role() <> 'super_admin' then
    raise exception 'Only Super Admin can delete trees';
  end if;

  update public.trees
  set deleted_at = now(), status = 'removed', updated_at = now()
  where id = p_tree_id and deleted_at is null
  returning * into v_tree;

  if v_tree.id is null then
    raise exception 'Tree not found or already deleted';
  end if;

  insert into public.audit_logs (user_id, action, entity, entity_id, details)
  values (
    v_uid, 'delete_tree', 'tree', p_tree_id::text,
    jsonb_build_object('label', v_tree.label, 'society_id', v_tree.society_id)
  );

  return v_tree;
end;
$$;

revoke all on function public.admin_delete_tree(uuid) from public;
grant execute on function public.admin_delete_tree(uuid) to authenticated;

-- ----------------------------------------------------------------------------
-- 5. admin_delete_house — soft delete house + archive its live trees.
--    Measurements / carbon calculations stay in the database.
-- ----------------------------------------------------------------------------
create or replace function public.admin_delete_house(p_house_id uuid)
returns public.houses
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_house public.houses%rowtype;
  v_trees integer := 0;
begin
  if v_uid is null or public.current_user_role() <> 'super_admin' then
    raise exception 'Only Super Admin can delete houses';
  end if;

  update public.houses
  set deleted_at = now(), updated_at = now()
  where id = p_house_id and deleted_at is null
  returning * into v_house;

  if v_house.id is null then
    raise exception 'House not found or already deleted';
  end if;

  update public.trees
  set deleted_at = now(), status = 'removed', updated_at = now()
  where house_id = p_house_id and deleted_at is null;
  get diagnostics v_trees = row_count;

  insert into public.audit_logs (user_id, action, entity, entity_id, details)
  values (
    v_uid, 'delete_house', 'house', p_house_id::text,
    jsonb_build_object(
      'house_no', v_house.house_no,
      'society_id', v_house.society_id,
      'trees_archived', v_trees
    )
  );

  return v_house;
end;
$$;

revoke all on function public.admin_delete_house(uuid) from public;
grant execute on function public.admin_delete_house(uuid) to authenticated;

-- ----------------------------------------------------------------------------
-- 6. admin_delete_society — soft delete. Requires typing the society name.
--    Refuses when purchase/transaction history exists (RESTRICT-protected);
--    the admin should suspend the society instead. Member profiles are
--    detached (society_id -> null) so nobody keeps access.
-- ----------------------------------------------------------------------------
create or replace function public.admin_delete_society(
  p_society_id uuid,
  p_confirm_name text
)
returns public.societies
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_society public.societies%rowtype;
  v_members integer := 0;
begin
  if v_uid is null or public.current_user_role() <> 'super_admin' then
    raise exception 'Only Super Admin can delete societies';
  end if;

  select * into v_society
  from public.societies
  where id = p_society_id;

  if v_society.id is null then
    raise exception 'Society not found';
  end if;
  if v_society.deleted_at is not null then
    raise exception 'Society is already deleted';
  end if;
  if lower(trim(coalesce(p_confirm_name, ''))) <> lower(trim(v_society.name)) then
    raise exception 'Confirmation name does not match the society name';
  end if;
  if exists (select 1 from public.purchases where society_id = p_society_id) then
    raise exception 'This society has purchase history and cannot be deleted. Suspend it instead to preserve financial records.';
  end if;

  update public.users
  set society_id = null, updated_at = now()
  where society_id = p_society_id;
  get diagnostics v_members = row_count;

  update public.societies
  set deleted_at = now(), status = 'suspended', updated_at = now()
  where id = p_society_id;

  insert into public.audit_logs (user_id, action, entity, entity_id, details)
  values (
    v_uid, 'delete_society', 'society', p_society_id::text,
    jsonb_build_object(
      'name', v_society.name,
      'members_detached', v_members
    )
  );

  return v_society;
end;
$$;

revoke all on function public.admin_delete_society(uuid, text) from public;
grant execute on function public.admin_delete_society(uuid, text) to authenticated;

-- ----------------------------------------------------------------------------
-- 7. admin_delete_user v2 — anonymize when financial history references the
--    user; hard delete otherwise. Purchases/transactions/retirements are
--    ON DELETE RESTRICT, so a hard delete would fail anyway.
-- ----------------------------------------------------------------------------
create or replace function public.admin_delete_user(p_target_user_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_target_role text;
  v_has_history boolean;
begin
  if auth.uid() is null or public.current_user_role() <> 'super_admin' then
    raise exception 'Only Super Admin can delete user accounts';
  end if;
  if p_target_user_id = auth.uid() then
    raise exception 'Super Admin cannot delete their own account from the app';
  end if;

  select role into v_target_role
  from public.users where id = p_target_user_id;
  if v_target_role is null then
    return;
  end if;
  if v_target_role = 'super_admin' then
    raise exception 'Cannot delete another Super Admin';
  end if;

  select exists (
    select 1 from public.purchases where buyer_id = p_target_user_id
    union all
    select 1 from public.credit_transactions where to_buyer_id = p_target_user_id
    union all
    select 1 from public.credit_retirements where buyer_id = p_target_user_id
  ) into v_has_history;

  if v_has_history then
    -- Keep the row for FK integrity, strip every piece of identity, ban login.
    update public.users set
      name = 'Deleted User',
      username = 'deleted-' || left(p_target_user_id::text, 8),
      email = 'deleted-' || left(p_target_user_id::text, 8) || '@deleted.local',
      phone = '',
      organization_name = '',
      business_type = '',
      country = '',
      address = '',
      contact_person = '',
      buyer_verified = false,
      status = 'suspended',
      updated_at = now()
    where id = p_target_user_id;

    update auth.users
    set banned_until = '9999-12-31'::timestamptz
    where id = p_target_user_id;

    insert into public.audit_logs (user_id, action, entity, entity_id, details)
    values (
      auth.uid(), 'anonymize_user', 'user', p_target_user_id::text,
      jsonb_build_object('reason', 'financial_history_preserved')
    );
  else
    delete from public.users where id = p_target_user_id;
    delete from auth.users where id = p_target_user_id;

    insert into public.audit_logs (user_id, action, entity, entity_id, details)
    values (
      auth.uid(), 'delete_user', 'user', p_target_user_id::text, '{}'::jsonb
    );
  end if;
end;
$$;

revoke all on function public.admin_delete_user(uuid) from public;
grant execute on function public.admin_delete_user(uuid) to authenticated;

commit;
