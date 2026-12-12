-- ============================================================================
-- Phase 3 / C-feature: complete Campaigns & Tree Adoption workflow.
--
-- Apply after 20261213_phase3_resident_isolation_and_houses.sql.
--
-- A tree adoption is a *stewardship* record, not a transfer of ownership:
--   * the tree owner / society keeps the carbon and any credits;
--   * the adopter requests adoption of a public society tree (or their own
--     private tree), a Society Admin / Environmental Officer approves it;
--   * once approved the adopter logs care activities (watering, fertilising,
--     pruning, health check, ...) with an optional photo;
--   * an Environmental Officer verifies or rejects each care log;
--   * the adopter (or staff) can release the adoption at any time.
--
-- This migration is additive / idempotent: no rows are deleted.
-- ============================================================================

begin;

-- ----------------------------------------------------------------------------
-- 1. ADOPTION STATUS / APPROVAL / CARE SCHEDULE
-- ----------------------------------------------------------------------------
alter table public.tree_adoptions
  add column if not exists status text not null default 'pending',
  add column if not exists approved_by uuid references public.users(id) on delete set null,
  add column if not exists approved_at timestamptz,
  add column if not exists rejection_reason text,
  add column if not exists care_start_date date,
  add column if not exists next_care_due date,
  add column if not exists last_care_at timestamptz,
  add column if not exists updated_at timestamptz not null default now();

do $$
begin
  alter table public.tree_adoptions drop constraint if exists tree_adoptions_status_check;
  alter table public.tree_adoptions
    add constraint tree_adoptions_status_check
    check (status in ('pending', 'approved', 'active', 'rejected', 'completed', 'cancelled'));
exception when others then
  null;
end $$;

-- One live adoption per tree per user.
create unique index if not exists tree_adoptions_live_unique
  on public.tree_adoptions (tree_id, user_id)
  where status in ('pending', 'approved', 'active');

create index if not exists tree_adoptions_society_status_idx
  on public.tree_adoptions (society_id, status, adopted_at desc);

-- ----------------------------------------------------------------------------
-- 2. CARE LOGS
-- ----------------------------------------------------------------------------
create table if not exists public.tree_care_logs (
  id uuid primary key default gen_random_uuid(),
  adoption_id uuid not null references public.tree_adoptions(id) on delete cascade,
  tree_id uuid not null references public.trees(id) on delete cascade,
  performed_by uuid not null references public.users(id) on delete cascade,
  care_type text not null default 'watering'
    check (care_type in (
      'watering', 'fertilizing', 'pruning', 'pest_control',
      'mulching', 'health_check', 'photo_update', 'other'
    )),
  notes text not null default '',
  photo_url text,
  performed_at timestamptz not null default now(),
  status text not null default 'logged'
    check (status in ('logged', 'verified', 'rejected')),
  verified_by uuid references public.users(id) on delete set null,
  verified_at timestamptz,
  created_at timestamptz not null default now()
);

create index if not exists tree_care_logs_adoption_idx
  on public.tree_care_logs (adoption_id, performed_at desc);
create index if not exists tree_care_logs_society_idx
  on public.tree_care_logs (performed_by, status);

alter table public.tree_care_logs enable row level security;

-- ----------------------------------------------------------------------------
-- 3. RPC: request an adoption
-- ----------------------------------------------------------------------------
create or replace function public.request_tree_adoption(
  p_tree_id uuid,
  p_campaign_id uuid default null,
  p_notes text default ''
)
returns public.tree_adoptions
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_role text;
  v_status text;
  v_tree public.trees%rowtype;
  v_society uuid;
  v_adoption public.tree_adoptions%rowtype;
begin
  if v_uid is null then
    raise exception 'Not authenticated';
  end if;

  select role, status into v_role, v_status
  from public.users where id = v_uid;

  if v_status is null or v_status <> 'active' then
    raise exception 'Account is not active';
  end if;

  if v_role not in ('resident', 'commercial') then
    raise exception 'Only residents and commercial members can adopt a tree';
  end if;

  select * into v_tree from public.trees where id = p_tree_id;
  if v_tree.id is null or v_tree.deleted_at is not null then
    raise exception 'Tree not found';
  end if;

  v_society := coalesce(
    v_tree.society_id,
    (select h.society_id from public.houses h where h.id = v_tree.house_id)
  );

  if v_society is distinct from public.current_user_society_id() then
    raise exception 'Tree does not belong to your society';
  end if;

  -- The adopter may only adopt a public society tree or their own private tree.
  if not (
    v_tree.ownership_type = 'public_society'
    or (
      v_tree.ownership_type = 'private_resident'
      and v_tree.house_id is not null
      and public.is_house_member(v_tree.house_id)
    )
  ) then
    raise exception 'You can only adopt a public society tree or your own tree';
  end if;

  if p_campaign_id is not null and not exists (
    select 1 from public.plantation_campaigns c
    where c.id = p_campaign_id and c.society_id = v_society
  ) then
    raise exception 'Campaign does not belong to your society';
  end if;

  if exists (
    select 1 from public.tree_adoptions a
    where a.tree_id = p_tree_id
      and a.user_id = v_uid
      and a.status in ('pending', 'approved', 'active')
  ) then
    raise exception 'You already have a live adoption for this tree';
  end if;

  insert into public.tree_adoptions (
    campaign_id, tree_id, society_id, user_id, notes, adopted_at, status
  ) values (
    p_campaign_id, p_tree_id, v_society, v_uid, coalesce(trim(p_notes), ''), now(), 'pending'
  )
  returning * into v_adoption;

  insert into public.notifications (society_id, user_id, title, body, category, entity_id)
  select
    v_society,
    u.id,
    'New Tree Adoption Request',
    'A member requested to adopt tree ' || v_tree.label || '.',
    'tree_adoption',
    v_adoption.id::text
  from public.users u
  where u.society_id = v_society
    and u.role in ('society_admin', 'environmental_officer')
    and u.status = 'active';

  insert into public.audit_logs (user_id, action, entity, entity_id, details)
  values (
    v_uid,
    'request_tree_adoption',
    'tree_adoption',
    v_adoption.id::text,
    jsonb_build_object('tree_id', p_tree_id, 'campaign_id', p_campaign_id)
  );

  return v_adoption;
end;
$$;

revoke all on function public.request_tree_adoption(uuid, uuid, text) from public;
grant execute on function public.request_tree_adoption(uuid, uuid, text) to authenticated;

-- ----------------------------------------------------------------------------
-- 4. RPC: approve / reject an adoption
-- ----------------------------------------------------------------------------
create or replace function public.review_tree_adoption(
  p_adoption_id uuid,
  p_approve boolean,
  p_reason text default null
)
returns public.tree_adoptions
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_role text;
  v_adoption public.tree_adoptions%rowtype;
begin
  if v_uid is null then
    raise exception 'Not authenticated';
  end if;

  select role into v_role from public.users where id = v_uid;
  if v_role not in ('society_admin', 'environmental_officer', 'super_admin') then
    raise exception 'Only society staff can review adoption requests';
  end if;

  select * into v_adoption from public.tree_adoptions where id = p_adoption_id;
  if v_adoption.id is null then
    raise exception 'Adoption request not found';
  end if;

  if v_role <> 'super_admin'
     and v_adoption.society_id is distinct from public.current_user_society_id() then
    raise exception 'Not authorized for this society';
  end if;

  if v_adoption.status not in ('pending', 'rejected') then
    raise exception 'This adoption has already been reviewed';
  end if;

  update public.tree_adoptions
  set status = case when p_approve then 'approved' else 'rejected' end,
      approved_by = v_uid,
      approved_at = now(),
      rejection_reason = case when p_approve then null else coalesce(nullif(trim(p_reason), ''), 'Not approved') end,
      care_start_date = case when p_approve then current_date else care_start_date end,
      next_care_due = case when p_approve then current_date + 7 else next_care_due end,
      updated_at = now()
  where id = p_adoption_id
  returning * into v_adoption;

  insert into public.notifications (society_id, user_id, title, body, category, entity_id)
  values (
    v_adoption.society_id,
    v_adoption.user_id,
    case when p_approve then 'Adoption Approved' else 'Adoption Request Declined' end,
    case when p_approve
      then 'Your tree adoption was approved. Start logging care activities.'
      else 'Your tree adoption request was declined: ' || coalesce(v_adoption.rejection_reason, '')
    end,
    'tree_adoption',
    v_adoption.id::text
  );

  insert into public.audit_logs (user_id, action, entity, entity_id, details)
  values (
    v_uid,
    case when p_approve then 'approve_tree_adoption' else 'reject_tree_adoption' end,
    'tree_adoption',
    v_adoption.id::text,
    jsonb_build_object('approved', p_approve, 'reason', p_reason)
  );

  return v_adoption;
end;
$$;

revoke all on function public.review_tree_adoption(uuid, boolean, text) from public;
grant execute on function public.review_tree_adoption(uuid, boolean, text) to authenticated;

-- ----------------------------------------------------------------------------
-- 5. RPC: log a care activity (the adopter)
-- ----------------------------------------------------------------------------
create or replace function public.log_tree_care(
  p_adoption_id uuid,
  p_care_type text,
  p_notes text default '',
  p_photo_url text default null
)
returns public.tree_care_logs
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_adoption public.tree_adoptions%rowtype;
  v_log public.tree_care_logs%rowtype;
begin
  if v_uid is null then
    raise exception 'Not authenticated';
  end if;

  if p_care_type not in (
    'watering', 'fertilizing', 'pruning', 'pest_control',
    'mulching', 'health_check', 'photo_update', 'other'
  ) then
    raise exception 'Invalid care type';
  end if;

  select * into v_adoption from public.tree_adoptions where id = p_adoption_id;
  if v_adoption.id is null then
    raise exception 'Adoption not found';
  end if;

  if v_adoption.user_id <> v_uid then
    raise exception 'You can only log care for your own adoption';
  end if;

  if v_adoption.status not in ('approved', 'active') then
    raise exception 'Care can only be logged for an approved adoption';
  end if;

  insert into public.tree_care_logs (
    adoption_id, tree_id, performed_by, care_type, notes, photo_url, performed_at, status
  ) values (
    p_adoption_id,
    v_adoption.tree_id,
    v_uid,
    p_care_type,
    coalesce(trim(p_notes), ''),
    p_photo_url,
    now(),
    'logged'
  )
  returning * into v_log;

  update public.tree_adoptions
  set status = 'active',
      last_care_at = now(),
      next_care_due = current_date + 7,
      updated_at = now()
  where id = p_adoption_id;

  insert into public.audit_logs (user_id, action, entity, entity_id, details)
  values (
    v_uid,
    'log_tree_care',
    'tree_care_log',
    v_log.id::text,
    jsonb_build_object('adoption_id', p_adoption_id, 'care_type', p_care_type)
  );

  return v_log;
end;
$$;

revoke all on function public.log_tree_care(uuid, text, text, text) from public;
grant execute on function public.log_tree_care(uuid, text, text, text) to authenticated;

-- ----------------------------------------------------------------------------
-- 6. RPC: verify / reject a care log (officer / admin)
-- ----------------------------------------------------------------------------
create or replace function public.verify_tree_care(
  p_log_id uuid,
  p_approve boolean,
  p_reason text default null
)
returns public.tree_care_logs
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_role text;
  v_log public.tree_care_logs%rowtype;
  v_adoption public.tree_adoptions%rowtype;
begin
  if v_uid is null then
    raise exception 'Not authenticated';
  end if;

  select role into v_role from public.users where id = v_uid;
  if v_role not in ('society_admin', 'environmental_officer', 'super_admin') then
    raise exception 'Only society staff can verify care logs';
  end if;

  select * into v_log from public.tree_care_logs where id = p_log_id;
  if v_log.id is null then
    raise exception 'Care log not found';
  end if;

  select * into v_adoption from public.tree_adoptions where id = v_log.adoption_id;
  if v_role <> 'super_admin'
     and v_adoption.society_id is distinct from public.current_user_society_id() then
    raise exception 'Not authorized for this society';
  end if;

  update public.tree_care_logs
  set status = case when p_approve then 'verified' else 'rejected' end,
      verified_by = v_uid,
      verified_at = now(),
      notes = case
        when p_approve then notes
        else notes || case
          when coalesce(trim(p_reason), '') = '' then ''
          else ' | Rejected: ' || trim(p_reason)
        end
      end
  where id = p_log_id
  returning * into v_log;

  insert into public.notifications (society_id, user_id, title, body, category, entity_id)
  values (
    v_adoption.society_id,
    v_adoption.user_id,
    case when p_approve then 'Care Activity Verified' else 'Care Activity Rejected' end,
    case when p_approve
      then 'Your ' || v_log.care_type || ' care activity was verified.'
      else 'Your ' || v_log.care_type || ' care activity was rejected: ' || coalesce(p_reason, '')
    end,
    'tree_care',
    v_log.id::text
  );

  insert into public.audit_logs (user_id, action, entity, entity_id, details)
  values (
    v_uid,
    case when p_approve then 'verify_tree_care' else 'reject_tree_care' end,
    'tree_care_log',
    v_log.id::text,
    jsonb_build_object('approved', p_approve, 'reason', p_reason)
  );

  return v_log;
end;
$$;

revoke all on function public.verify_tree_care(uuid, boolean, text) from public;
grant execute on function public.verify_tree_care(uuid, boolean, text) to authenticated;

-- ----------------------------------------------------------------------------
-- 7. RPC: release / cancel an adoption
-- ----------------------------------------------------------------------------
create or replace function public.release_tree_adoption(p_adoption_id uuid)
returns public.tree_adoptions
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_role text;
  v_adoption public.tree_adoptions%rowtype;
begin
  if v_uid is null then
    raise exception 'Not authenticated';
  end if;

  select role into v_role from public.users where id = v_uid;
  select * into v_adoption from public.tree_adoptions where id = p_adoption_id;
  if v_adoption.id is null then
    raise exception 'Adoption not found';
  end if;

  if v_adoption.user_id <> v_uid
     and v_role not in ('society_admin', 'environmental_officer', 'super_admin') then
    raise exception 'Not authorized to release this adoption';
  end if;

  if v_role <> 'super_admin'
     and v_role <> 'resident'
     and v_adoption.society_id is distinct from public.current_user_society_id() then
    raise exception 'Not authorized for this society';
  end if;

  update public.tree_adoptions
  set status = 'cancelled',
      updated_at = now()
  where id = p_adoption_id
  returning * into v_adoption;

  insert into public.audit_logs (user_id, action, entity, entity_id, details)
  values (v_uid, 'release_tree_adoption', 'tree_adoption', v_adoption.id::text, '{}'::jsonb);

  return v_adoption;
end;
$$;

revoke all on function public.release_tree_adoption(uuid) from public;
grant execute on function public.release_tree_adoption(uuid) to authenticated;

-- ----------------------------------------------------------------------------
-- 8. RLS for adoptions & care logs
-- ----------------------------------------------------------------------------

drop policy if exists "adoptions_insert" on public.tree_adoptions;
create policy "adoptions_insert" on public.tree_adoptions
  for insert to authenticated
  with check (
    user_id = auth.uid()
    and status = 'pending'
    and society_id = public.current_user_society_id()
  );

drop policy if exists "adoptions_update" on public.tree_adoptions;
create policy "adoptions_update" on public.tree_adoptions
  for update to authenticated
  using (
    (
      society_id = public.current_user_society_id()
      and public.current_user_role() in ('society_admin', 'environmental_officer')
    )
    or public.current_user_role() = 'super_admin'
  )
  with check (
    (
      society_id = public.current_user_society_id()
      and public.current_user_role() in ('society_admin', 'environmental_officer')
    )
    or public.current_user_role() = 'super_admin'
  );

drop policy if exists "adoptions_delete" on public.tree_adoptions;
create policy "adoptions_delete" on public.tree_adoptions
  for delete to authenticated
  using (
    user_id = auth.uid() and status in ('pending', 'rejected', 'cancelled')
  );

drop policy if exists "care_logs_select" on public.tree_care_logs;
create policy "care_logs_select" on public.tree_care_logs
  for select to authenticated
  using (
    performed_by = auth.uid()
    or exists (
      select 1 from public.tree_adoptions a
      where a.id = adoption_id
        and a.society_id = public.current_user_society_id()
        and public.current_user_role() in ('society_admin', 'environmental_officer')
    )
    or public.current_user_role() = 'super_admin'
  );

drop policy if exists "care_logs_insert" on public.tree_care_logs;
create policy "care_logs_insert" on public.tree_care_logs
  for insert to authenticated
  with check (
    performed_by = auth.uid()
    and exists (
      select 1 from public.tree_adoptions a
      where a.id = adoption_id
        and a.user_id = auth.uid()
        and a.status in ('approved', 'active')
    )
  );

drop policy if exists "care_logs_update" on public.tree_care_logs;
create policy "care_logs_update" on public.tree_care_logs
  for update to authenticated
  using (
    (
      exists (
        select 1 from public.tree_adoptions a
        where a.id = adoption_id
          and a.society_id = public.current_user_society_id()
          and public.current_user_role() in ('society_admin', 'environmental_officer')
      )
    )
    or public.current_user_role() = 'super_admin'
  );

-- ----------------------------------------------------------------------------
-- 9. Refresh measurement visibility now that adoption status exists:
--    own trees + *approved/active* adopted trees + staff.
-- ----------------------------------------------------------------------------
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

commit;
