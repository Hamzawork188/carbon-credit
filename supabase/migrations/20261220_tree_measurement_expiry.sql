-- 90-day validity window for officer-approved tree measurements.
-- Additive and data preserving: measurement history and issued credits remain intact.

begin;

alter table public.trees
  add column if not exists last_measured_at timestamptz,
  add column if not exists next_due_at timestamptz;

-- Existing approved measurements start their 90-day window from the last
-- approval/update recorded by the server, falling back to the measured time.
with latest_approved as (
  select distinct on (m.tree_id)
    m.tree_id,
    coalesce(m.updated_at, m.measured_at, m.created_at) as approved_at
  from public.measurements m
  where m.status = 'approved'
    and m.verified_by is not null
  order by m.tree_id, m.measured_at desc, m.updated_at desc
)
update public.trees t
set last_measured_at = a.approved_at,
    next_due_at = a.approved_at + interval '90 days'
from latest_approved a
where a.tree_id = t.id
  and t.last_measured_at is null;

create index if not exists idx_trees_measurement_due
  on public.trees(next_due_at)
  where status = 'alive' and deleted_at is null;

-- Support the membership and society-scoped RLS predicates used by first-load
-- syncs, and the pending measurement queue used by officer review.
create index if not exists idx_house_members_user_house
  on public.house_members(user_id, house_id);
create index if not exists idx_measurements_tree_status_measured
  on public.measurements(tree_id, status, measured_at desc);
create index if not exists idx_notifications_society_created
  on public.notifications(society_id, created_at desc)
  where user_id is null;

create or replace function public.tree_measurement_is_current(p_tree_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select coalesce((
    select t.next_due_at > statement_timestamp()
    from public.trees t
    where t.id = p_tree_id and t.status = 'alive' and t.deleted_at is null
  ), false)
$$;

grant execute on function public.tree_measurement_is_current(uuid) to authenticated;

create or replace function public.tree_measurement_is_expired(p_tree_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.trees t
    where t.id = p_tree_id
      and t.status = 'alive' and t.deleted_at is null
      and t.next_due_at is not null
      and t.next_due_at <= statement_timestamp()
  )
$$;

grant execute on function public.tree_measurement_is_expired(uuid) to authenticated;

-- Expired trees can remain visible as locked cards, but cannot be edited.
-- The only exception is the approval trigger that refreshes the server dates.
create or replace function public.prevent_expired_tree_edit()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if (old.next_due_at is not null and old.next_due_at <= statement_timestamp())
     and current_setting('app.approved_tree_measurement', true)
         is distinct from old.id::text
     and (to_jsonb(new) - 'updated_at' - 'deleted_at' - 'status')
         is distinct from (to_jsonb(old) - 'updated_at' - 'deleted_at' - 'status') then
    raise exception 'This tree is locked until a new measurement is approved.';
  end if;
  return new;
end $$;

drop trigger if exists trg_prevent_expired_tree_edit on public.trees;
create trigger trg_prevent_expired_tree_edit
before update on public.trees
for each row execute function public.prevent_expired_tree_edit();

-- Only an approved, officer-verified measurement restarts the validity window.
create or replace function public.refresh_tree_measurement_due_date()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_now timestamptz := statement_timestamp();
begin
  if new.status = 'approved'
     and new.verified_by is not null
     and (tg_op = 'INSERT'
          or old.status is distinct from new.status
          or old.verified_by is distinct from new.verified_by) then
    perform set_config('app.approved_tree_measurement', new.tree_id::text, true);
    update public.trees
    set last_measured_at = v_now,
        next_due_at = v_now + interval '90 days',
        updated_at = v_now
    where id = new.tree_id;
    perform set_config('app.approved_tree_measurement', '', true);
  end if;
  return new;
end $$;

drop trigger if exists trg_refresh_tree_measurement_due_date on public.measurements;
create trigger trg_refresh_tree_measurement_due_date
after insert or update of status, verified_by on public.measurements
for each row execute function public.refresh_tree_measurement_due_date();

create or replace function public.prevent_unverified_expiry_reset()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.status = 'approved'
     and old.status is distinct from 'approved'
     and public.tree_measurement_is_expired(new.tree_id)
     and (coalesce(public.current_user_role(), '') <> 'environmental_officer'
          or new.verified_by is distinct from auth.uid()) then
    raise exception 'An Environmental Officer must approve a re-measurement.';
  end if;
  return new;
end $$;

drop trigger if exists trg_prevent_unverified_expiry_reset on public.measurements;
create trigger trg_prevent_unverified_expiry_reset
before update of status, verified_by on public.measurements
for each row execute function public.prevent_unverified_expiry_reset();

-- A stale tree's new readings must enter officer review as pending, with a photo.
create or replace function public.guard_expired_tree_measurement_insert()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if public.tree_measurement_is_expired(new.tree_id)
     and (new.status <> 'pending'
          or new.verified_by is not null
          or new.photo_url is null
          or length(btrim(new.photo_url)) = 0) then
    raise exception 'A locked tree requires a photo-backed pending measurement.';
  end if;
  return new;
end $$;

drop trigger if exists trg_guard_expired_tree_measurement_insert on public.measurements;
create trigger trg_guard_expired_tree_measurement_insert
before insert on public.measurements
for each row execute function public.guard_expired_tree_measurement_insert();

-- Tighten the existing insert policy so an expired tree cannot bypass review
-- through a direct client write, even for staff or super-admin accounts.
drop policy if exists "measurements_insert" on public.measurements;
create policy "measurements_insert" on public.measurements
  for insert to authenticated
  with check (
    public.current_user_is_active()
    and (
      (
        exists (
          select 1 from public.trees t
          where t.id = tree_id and t.house_id is not null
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
          status = 'pending'
          or (
            not public.tree_measurement_is_expired(tree_id)
            and ((status = 'approved' and verified_by is not null) or status = 'rejected')
          )
        )
      )
      or (
        public.current_user_role() = 'super_admin'
        and created_by = auth.uid()
        and submitted_by = auth.uid()
        and (status = 'pending' or not public.tree_measurement_is_expired(tree_id))
      )
    )
  );

-- A due tree can only be re-opened by an Environmental Officer reviewing a
-- pending submission. Existing non-expiry review permissions stay unchanged.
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

  select * into v_row from public.measurements where id = p_measurement_id for update;
  if not found then raise exception 'Measurement not found.'; end if;
  if v_row.created_by = v_actor then
    raise exception 'You cannot approve or reject your own measurement.';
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
  if p_status = 'approved'
     and public.tree_measurement_is_expired(v_row.tree_id)
     and v_role <> 'environmental_officer' then
    raise exception 'An Environmental Officer must approve a re-measurement.';
  end if;

  update public.measurements
  set status = p_status,
      flag = case p_status when 'approved' then 'none' when 'pending' then 'pending' else 'rejected' end,
      flag_reason = case when p_status = 'approved' then null else p_reason end,
      verified_by = case when p_status = 'approved' then v_actor else null end,
      updated_at = statement_timestamp()
  where id = p_measurement_id
  returning * into v_row;
  return v_row;
end $$;

grant execute on function public.review_tree_measurement(uuid, text, text)
  to authenticated;

-- Database guard for every credit path, including direct ledger writes and RPCs.
create or replace function public.prevent_expired_tree_credits()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if not public.tree_measurement_is_current(new.tree_id) then
    raise exception 'This tree is locked until a new measurement is approved.';
  end if;
  return new;
end $$;

drop trigger if exists trg_prevent_expired_tree_credits on public.tree_credit_ledger;
create trigger trg_prevent_expired_tree_credits
before insert on public.tree_credit_ledger
for each row execute function public.prevent_expired_tree_credits();

create or replace function public.prevent_expired_tree_carbon_calculation()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if not public.tree_measurement_is_current(new.tree_id) then
    raise exception 'This tree is locked until a new measurement is approved.';
  end if;
  return new;
end $$;

drop trigger if exists trg_prevent_expired_tree_carbon_calculation
  on public.carbon_calculations;
create trigger trg_prevent_expired_tree_carbon_calculation
before insert or update on public.carbon_calculations
for each row execute function public.prevent_expired_tree_carbon_calculation();

-- Do not add new adoption listings for expired trees. Existing adoption and
-- credit history is preserved.
create or replace function public.prevent_expired_tree_adoption()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if not public.tree_measurement_is_current(new.tree_id) then
    raise exception 'This tree is locked until a new measurement is approved.';
  end if;
  return new;
end $$;

drop trigger if exists trg_prevent_expired_tree_adoption on public.tree_adoptions;
create trigger trg_prevent_expired_tree_adoption
before insert on public.tree_adoptions
for each row execute function public.prevent_expired_tree_adoption();

-- Scheduled notifications are idempotent per due-date cycle.
create or replace function public.notify_tree_measurement_expiry()
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_now timestamptz := statement_timestamp();
  v_count integer := 0;
  v_rows integer := 0;
begin
  insert into public.notifications(user_id, society_id, title, body, category, entity_id)
  select case when t.ownership_type = 'private_resident' then t.created_by else null end,
         t.society_id,
         'Tree measurement due in 7 days',
         format('The verified measurement for "%s" expires on %s. Please measure it again.',
                t.label, to_char(t.next_due_at at time zone 'UTC', 'YYYY-MM-DD HH24:MI UTC')),
         'tree_measurement_due_7d', t.id::text
  from public.trees t
  where t.status = 'alive' and t.deleted_at is null
    and (t.ownership_type = 'public_society' or t.created_by is not null)
    and t.next_due_at > v_now
    and t.next_due_at <= v_now + interval '7 days'
    and not exists (
      select 1 from public.notifications n
      where n.user_id is not distinct from
              (case when t.ownership_type = 'private_resident' then t.created_by else null end)
        and n.society_id is not distinct from t.society_id
        and n.category = 'tree_measurement_due_7d'
        and n.entity_id = t.id::text
        and n.created_at >= t.next_due_at - interval '7 days'
        and n.created_at < t.next_due_at
    );
  get diagnostics v_count = row_count;

  insert into public.notifications(user_id, society_id, title, body, category, entity_id)
  select case when t.ownership_type = 'private_resident' then t.created_by else null end,
         t.society_id,
         'Tree measurement expired',
         format('The verified measurement for "%s" has expired. The tree is locked until an officer approves a new measurement.', t.label),
         'tree_measurement_expired', t.id::text
  from public.trees t
  where t.status = 'alive' and t.deleted_at is null
    and (t.ownership_type = 'public_society' or t.created_by is not null)
    and t.next_due_at <= v_now
    and not exists (
      select 1 from public.notifications n
      where n.user_id is not distinct from
              (case when t.ownership_type = 'private_resident' then t.created_by else null end)
        and n.society_id is not distinct from t.society_id
        and n.category = 'tree_measurement_expired'
        and n.entity_id = t.id::text
        and n.created_at >= t.next_due_at
    );
  get diagnostics v_rows = row_count;
  v_count := v_count + v_rows;
  return v_count;
end $$;

do $$
begin
  if not exists (select 1 from pg_extension where extname = 'pg_cron') then
    execute 'create extension if not exists pg_cron';
  end if;
  perform cron.unschedule(jobid)
  from cron.job
  where jobname = 'tree-measurement-expiry-notices';
  perform cron.schedule(
    'tree-measurement-expiry-notices',
    '0 * * * *',
    'select public.notify_tree_measurement_expiry()'
  );
exception when others then
  raise notice 'Could not schedule tree measurement notifications: %', sqlerrm;
end $$;

commit;
