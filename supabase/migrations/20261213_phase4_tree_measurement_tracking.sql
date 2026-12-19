-- ============================================================================
-- Phase 4: per-tree growth tracking, measurement approval and credit ledger
-- ============================================================================
-- Existing installs already have public.measurements with an exclusion-oriented
-- "flag" column. This migration adds an explicit lifecycle:
--   status = pending | approved | rejected
-- and a per-tree credit ledger so the same growth can never be credited twice.
-- All statements are idempotent.

-- 1. Measurement lifecycle ---------------------------------------------------
alter table public.measurements
  add column if not exists status text;
alter table public.measurements
  add column if not exists submitted_by uuid;

-- Backfill from the legacy flag: none = counted, flagged/rejected = not counted.
update public.measurements
set status = case
  when flag = 'none' then 'approved'
  when flag = 'rejected' then 'rejected'
  else 'pending'
end
where status is null;

update public.measurements
set submitted_by = created_by
where submitted_by is null;

alter table public.measurements
  alter column status set default 'approved';
alter table public.measurements
  alter column status set not null;

alter table public.measurements
  drop constraint if exists measurements_status_check;
alter table public.measurements
  add constraint measurements_status_check
  check (status in ('pending', 'approved', 'rejected'));

alter table public.measurements
  drop constraint if exists measurements_flag_check;
alter table public.measurements
  add constraint measurements_flag_check
  check (flag in ('none', 'pending', 'flagged', 'rejected'));

alter table public.measurements
  drop constraint if exists measurements_method_check;
alter table public.measurements
  add constraint measurements_method_check
  check (method in ('manual', 'tape', 'angle', 'guided', 'ar', 'ai'));

do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conname = 'measurements_submitted_by_fkey'
  ) then
    alter table public.measurements
      add constraint measurements_submitted_by_fkey
      foreign key (submitted_by) references public.users(id) on delete set null;
  end if;
end $$;

-- 2. Append-only guard -------------------------------------------------------
-- Historical field values may never be overwritten. Only the review fields
-- (status, flag, flag_reason, verified_by, updated_at, submitted_by) may change.
create or replace function public.prevent_measurement_value_edit()
returns trigger
language plpgsql
as $$
begin
  if new.tree_id is distinct from old.tree_id
     or new.measured_at is distinct from old.measured_at
     or new.circumference_cm is distinct from old.circumference_cm
     or new.dbh_cm is distinct from old.dbh_cm
     or new.height_m is distinct from old.height_m
     or new.photo_url is distinct from old.photo_url
     or new.lat is distinct from old.lat
     or new.lng is distinct from old.lng
     or new.agb_kg is distinct from old.agb_kg
     or new.bgb_kg is distinct from old.bgb_kg
     or new.biomass_kg is distinct from old.biomass_kg
     or new.carbon_kg is distinct from old.carbon_kg
     or new.co2e_kg is distinct from old.co2e_kg
     or new.formula_version is distinct from old.formula_version
     or new.params_json is distinct from old.params_json
     or new.created_by is distinct from old.created_by
     or new.created_at is distinct from old.created_at
  then
    raise exception
      'Measurements are append-only: add a new measurement instead of editing history.';
  end if;
  return new;
end $$;

drop trigger if exists trg_measurements_append_only on public.measurements;
create trigger trg_measurements_append_only
before update on public.measurements
for each row execute function public.prevent_measurement_value_edit();

-- 3. Review RPC --------------------------------------------------------------
create or replace function public.review_tree_measurement(
  p_measurement_id uuid,
  p_status text,
  p_reason text default null
)
returns public.measurements
language plpgsql
security definer
set search_path = public
as $$
declare
  v_actor uuid := auth.uid();
  v_role text := public.current_user_role();
  v_row public.measurements;
begin
  if v_role not in ('environmental_officer', 'society_admin', 'super_admin') then
    raise exception 'Only Environmental Officers or Society Admins can review measurements.';
  end if;
  if p_status not in ('pending', 'approved', 'rejected') then
    raise exception 'Invalid measurement status: %', p_status;
  end if;
  if p_status = 'rejected' and coalesce(btrim(p_reason), '') = '' then
    raise exception 'A rejection reason is required.';
  end if;

  select * into v_row from public.measurements where id = p_measurement_id;
  if not found then
    raise exception 'Measurement not found.';
  end if;

  if v_role <> 'super_admin' and not exists (
    select 1
    from public.trees t
    left join public.houses h on h.id = t.house_id
    where t.id = v_row.tree_id
      and coalesce(t.society_id, h.society_id) = public.current_user_society_id()
  ) then
    raise exception 'Measurement is outside your society.';
  end if;

  update public.measurements
  set status = p_status,
      flag = case p_status
        when 'approved' then 'none'
        when 'pending' then 'pending'
        else 'rejected'
      end,
      flag_reason = case when p_status = 'approved' then null else p_reason end,
      verified_by = case when p_status = 'approved' then v_actor else null end,
      updated_at = now()
  where id = p_measurement_id
  returning * into v_row;

  return v_row;
end $$;

-- 4. Per-tree credit ledger --------------------------------------------------
create table if not exists public.tree_credit_ledger (
  id uuid primary key default gen_random_uuid(),
  tree_id uuid not null references public.trees(id) on delete cascade,
  society_id uuid references public.societies(id) on delete set null,
  measurement_id uuid references public.measurements(id) on delete set null,
  credited_co2e_kg double precision not null check (credited_co2e_kg >= 0),
  cumulative_co2e_kg double precision not null check (cumulative_co2e_kg >= 0),
  issued_by uuid references public.users(id) on delete set null,
  notes text not null default '',
  issued_at timestamptz not null default now(),
  created_at timestamptz not null default now()
);

create index if not exists idx_tree_credit_ledger_tree
  on public.tree_credit_ledger(tree_id, cumulative_co2e_kg desc);

-- The ledger is the single source of truth for "highest CO2e already
-- credited". Enforce non-decreasing cumulative values and exact credited
-- growth so stale/duplicate rows from sync cannot double count.
create or replace function public.enforce_tree_credit_ledger_increase()
returns trigger
language plpgsql
as $$
declare
  v_prev double precision;
begin
  select coalesce(max(cumulative_co2e_kg), 0)
    into v_prev
  from public.tree_credit_ledger
  where tree_id = new.tree_id
    and id <> new.id;

  if new.cumulative_co2e_kg < v_prev then
    raise exception
      'Credit ledger is non-decreasing: highest credited CO2e is % kg.', v_prev;
  end if;

  if abs(new.credited_co2e_kg - (new.cumulative_co2e_kg - v_prev)) > 0.000001 then
    raise exception
      'Credited CO2e must equal growth above the highest credited value (% kg).',
      v_prev;
  end if;

  return new;
end $$;

drop trigger if exists trg_tree_credit_ledger_increase
  on public.tree_credit_ledger;
create trigger trg_tree_credit_ledger_increase
before insert on public.tree_credit_ledger
for each row execute function public.enforce_tree_credit_ledger_increase();

create or replace function public.prevent_tree_credit_ledger_edit()
returns trigger
language plpgsql
as $$
begin
  if new.tree_id is distinct from old.tree_id
     or new.credited_co2e_kg is distinct from old.credited_co2e_kg
     or new.cumulative_co2e_kg is distinct from old.cumulative_co2e_kg
     or new.measurement_id is distinct from old.measurement_id
     or new.issued_by is distinct from old.issued_by
     or new.issued_at is distinct from old.issued_at
  then
    raise exception 'Credit ledger rows are immutable.';
  end if;
  return new;
end $$;

drop trigger if exists trg_tree_credit_ledger_immutable
  on public.tree_credit_ledger;
create trigger trg_tree_credit_ledger_immutable
before update on public.tree_credit_ledger
for each row execute function public.prevent_tree_credit_ledger_edit();

alter table public.tree_credit_ledger enable row level security;

drop policy if exists "tree_credit_ledger_select" on public.tree_credit_ledger;
create policy "tree_credit_ledger_select" on public.tree_credit_ledger
  for select to authenticated
  using (
    public.current_user_role() = 'super_admin'
    or exists (
      select 1 from public.trees t
      left join public.houses h on h.id = t.house_id
      where t.id = tree_id
        and (
          public.is_house_member(t.house_id)
          or coalesce(t.society_id, h.society_id) = public.current_user_society_id()
        )
    )
  );

drop policy if exists "tree_credit_ledger_write" on public.tree_credit_ledger;
create policy "tree_credit_ledger_write" on public.tree_credit_ledger
  for all to authenticated
  using (
    public.current_user_role() = 'super_admin'
    or exists (
      select 1 from public.trees t
      left join public.houses h on h.id = t.house_id
      where t.id = tree_id
        and coalesce(t.society_id, h.society_id) = public.current_user_society_id()
        and public.current_user_role() in ('society_admin', 'environmental_officer')
    )
  )
  with check (
    public.current_user_role() = 'super_admin'
    or exists (
      select 1 from public.trees t
      left join public.houses h on h.id = t.house_id
      where t.id = tree_id
        and coalesce(t.society_id, h.society_id) = public.current_user_society_id()
        and public.current_user_role() in ('society_admin', 'environmental_officer')
    )
  );

-- 5. Residents may only submit pending, photo-backed readings -----------------
drop policy if exists "measurements_insert" on public.measurements;
create policy "measurements_insert" on public.measurements
  for insert to authenticated
  with check (
    public.current_user_is_active()
    and (
      (
        exists (
          select 1 from public.trees t
          where t.id = tree_id
            and t.house_id is not null
            and public.is_house_member(t.house_id)
        )
        and status = 'pending'
        and verified_by is null
        and created_by = auth.uid()
        and submitted_by = auth.uid()
        and photo_url is not null
        and length(btrim(photo_url)) > 0
      )
      or (
        exists (
          select 1 from public.trees t
          left join public.houses h on h.id = t.house_id
          where t.id = tree_id
            and coalesce(t.society_id, h.society_id) = public.current_user_society_id()
            and public.current_user_role() in ('society_admin', 'environmental_officer')
        )
        and created_by = auth.uid()
        and submitted_by = auth.uid()
        and (
          (status = 'approved' and verified_by is not null)
          or status = 'pending'
          or status = 'rejected'
        )
      )
      or public.current_user_role() = 'super_admin'
    )
  );

-- 6. Atomic per-tree credit issuance -----------------------------------------
create or replace function public.issue_tree_credits(
  p_tree_id uuid,
  p_notes text default null
)
returns table (
  issued_co2e_kg double precision,
  cumulative_co2e_kg double precision,
  measurement_id uuid,
  ledger_id uuid
)
language plpgsql
security definer
set search_path = public
as $$
declare
  v_actor uuid := auth.uid();
  v_role text := public.current_user_role();
  v_current double precision;
  v_measurement uuid;
  v_highest double precision;
  v_issue double precision;
  v_ledger uuid;
begin
  if v_role not in ('environmental_officer', 'society_admin', 'super_admin') then
    raise exception 'Only Environmental Officers or Society Admins can issue tree credits.';
  end if;

  if v_role <> 'super_admin' and not exists (
    select 1
    from public.trees t
    left join public.houses h on h.id = t.house_id
    where t.id = p_tree_id
      and coalesce(t.society_id, h.society_id) = public.current_user_society_id()
  ) then
    raise exception 'Tree is outside your society.';
  end if;

  select m.id, m.co2e_kg
    into v_measurement, v_current
  from public.measurements m
  where m.tree_id = p_tree_id
    and m.status = 'approved'
  order by m.measured_at desc
  limit 1;

  if v_measurement is null then
    raise exception 'Approve a measurement before issuing credits.';
  end if;

  select coalesce(max(l.cumulative_co2e_kg), 0)
    into v_highest
  from public.tree_credit_ledger l
  where l.tree_id = p_tree_id;

  v_issue := greatest(0, v_current - v_highest);
  if v_issue <= 0 then
    return query select 0::double precision, v_highest, v_measurement, null::uuid;
    return;
  end if;

  insert into public.tree_credit_ledger (
    tree_id, society_id, measurement_id, credited_co2e_kg,
    cumulative_co2e_kg, issued_by, notes
  )
  select
    p_tree_id,
    coalesce(t.society_id, h.society_id),
    v_measurement,
    v_issue,
    v_current,
    v_actor,
    coalesce(p_notes, '')
  from public.trees t
  left join public.houses h on h.id = t.house_id
  where t.id = p_tree_id
  returning id into v_ledger;

  return query select v_issue, v_current, v_measurement, v_ledger;
end $$;

