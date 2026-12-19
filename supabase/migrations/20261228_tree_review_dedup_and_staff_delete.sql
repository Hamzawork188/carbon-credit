-- Keep each reviewed tree request attached to at most one verified tree.
-- Reconcile legacy pending rows that already have an officer-approved tree;
-- duplicate trees are soft archived and all measurement/credit history stays.
-- Also allow in-society officers/admins to remove trees through a guarded RPC.
begin;

alter table public.trees
  add column if not exists source_request_id uuid
    references public.tree_requests(id) on delete set null;

-- Preserve the established relation for requests that were already approved.
update public.trees t
set source_request_id = r.id
from public.tree_requests r
where r.status = 'approved'
  and r.approved_tree_id = t.id
  and t.source_request_id is null;

-- A legacy review could create a verified tree while leaving its request
-- pending. Match only same-society, same-house/area, same-label/species trees
-- created after the request and backed by an officer-approved reading.
create temporary table _tree_request_review_repair on commit drop as
with eligible as (
  select
    r.id as request_id,
    t.id as tree_id,
    t.verified_by,
    row_number() over (
      partition by r.id
      order by t.created_at, t.id
    ) as match_number
  from public.tree_requests r
  join public.trees t
    on t.deleted_at is null
   and t.source_request_id is null
   and t.created_at >= r.created_at
   and t.verification_status in ('verified', 'approved')
   and t.verified_by is not null
   and lower(trim(t.label)) = lower(trim(r.label))
   and t.species_id = r.species_id
   and coalesce(
         t.society_id,
         (select h.society_id from public.houses h where h.id = t.house_id)
       ) = r.society_id
   and (
     (r.house_id is not null and t.house_id = r.house_id)
     or (r.house_id is null and r.area_id is not null and t.area_id = r.area_id)
   )
   and exists (
     select 1
     from public.measurements m
     where m.tree_id = t.id
       and m.status = 'approved'
       and m.verified_by is not null
   )
  where r.status = 'pending'
)
select request_id, tree_id, verified_by, match_number
from eligible;

-- Link the first valid tree and move its request out of the review queue.
with repaired as (
  update public.tree_requests r
  set status = 'approved',
      approved_tree_id = m.tree_id,
      reviewed_by = m.verified_by,
      updated_at = statement_timestamp()
  from _tree_request_review_repair m
  where m.match_number = 1
    and r.id = m.request_id
    and r.status = 'pending'
  returning r.id, r.reviewed_by, r.approved_tree_id
)
insert into public.audit_logs (user_id, action, entity, entity_id, details)
select
  reviewed_by,
  'reconcile_tree_request_review',
  'tree_request',
  id::text,
  jsonb_build_object('approved_tree_id', approved_tree_id)
from repaired;

update public.trees t
set source_request_id = m.request_id
from _tree_request_review_repair m
where m.match_number = 1
  and t.id = m.tree_id
  and t.source_request_id is null;

-- Keep duplicate records and every attached history row, but mark redundant
-- trees as removed so they no longer appear in inventory or carbon totals.
with archived as (
  update public.trees t
  set deleted_at = coalesce(t.deleted_at, statement_timestamp()),
      status = 'removed',
      updated_at = statement_timestamp()
  from _tree_request_review_repair m
  where m.match_number > 1
    and t.id = m.tree_id
    and t.deleted_at is null
  returning t.id, t.verified_by, t.source_request_id
)
insert into public.audit_logs (user_id, action, entity, entity_id, details)
select
  verified_by,
  'archive_duplicate_tree_review',
  'tree',
  id::text,
  jsonb_build_object('source_request_id', source_request_id, 'reason', 'duplicate approval')
from archived;

create unique index if not exists idx_trees_one_verified_tree_per_request
  on public.trees (source_request_id)
  where source_request_id is not null;

create or replace function public.guard_tree_request_tree_link()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_request public.tree_requests%rowtype;
  v_actor uuid := auth.uid();
  v_role text := public.current_user_role();
begin
  if new.source_request_id is null then
    return new;
  end if;

  if tg_op = 'UPDATE' and old.source_request_id is not null then
    if new.source_request_id is distinct from old.source_request_id then
      raise exception 'A verified tree cannot be moved to another request';
    end if;
    return new;
  end if;

  select * into v_request
  from public.tree_requests
  where id = new.source_request_id;
  if not found then
    raise exception 'Tree request not found';
  end if;
  if v_actor is null
     or v_role not in ('environmental_officer', 'super_admin') then
    raise exception 'Only an Environmental Officer can link a verified tree to a request';
  end if;
  if v_request.requested_by = v_actor then
    raise exception 'You cannot approve your own tree request';
  end if;
  if v_request.status not in ('pending', 'needs_info', 'inspection_scheduled', 'approved') then
    raise exception 'This tree request is no longer reviewable';
  end if;
  if v_request.status = 'approved'
     and v_request.approved_tree_id is distinct from new.id then
    raise exception 'This request already has an approved tree';
  end if;
  if new.species_id is distinct from v_request.species_id
     or lower(trim(new.label)) is distinct from lower(trim(v_request.label))
     or new.house_id is distinct from v_request.house_id
     or new.area_id is distinct from v_request.area_id
     or coalesce(
          new.society_id,
          (select h.society_id from public.houses h where h.id = new.house_id)
        ) is distinct from v_request.society_id
     or new.verification_status <> 'verified'
     or new.verified_by is distinct from v_actor
     or new.created_by is distinct from v_actor then
    raise exception 'Verified tree details do not match this request';
  end if;
  return new;
end;
$$;

drop trigger if exists trg_guard_tree_request_tree_link on public.trees;
create trigger trg_guard_tree_request_tree_link
before insert or update of source_request_id on public.trees
for each row execute function public.guard_tree_request_tree_link();

-- An approved request is terminal. A stale/offline client must never move it
-- back to pending after the officer has finished review.
create or replace function public.prevent_approved_tree_request_reopen()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if old.status = 'approved'
     and (new.status is distinct from old.status
          or new.approved_tree_id is distinct from old.approved_tree_id) then
    raise exception 'An approved tree request cannot be reopened or relinked';
  end if;
  return new;
end;
$$;

drop trigger if exists trg_prevent_approved_tree_request_reopen on public.tree_requests;
create trigger trg_prevent_approved_tree_request_reopen
before update on public.tree_requests
for each row execute function public.prevent_approved_tree_request_reopen();

create or replace function public.staff_remove_tree(
  p_tree_id uuid,
  p_reason text
)
returns public.trees
language plpgsql
security definer
set search_path = public
as $$
declare
  v_actor uuid := auth.uid();
  v_role text := public.current_user_role();
  v_tree public.trees%rowtype;
  v_society_id uuid;
  v_owner_id uuid;
begin
  if v_actor is null
     or v_role not in ('environmental_officer', 'society_admin', 'super_admin') then
    raise exception 'Only an officer or administrator can remove a tree';
  end if;
  if coalesce(btrim(p_reason), '') = '' then
    raise exception 'A reason is required';
  end if;

  select * into v_tree
  from public.trees
  where id = p_tree_id
  for update;
  if not found or v_tree.deleted_at is not null then
    raise exception 'Tree not found or already removed';
  end if;

  select coalesce(v_tree.society_id, h.society_id)
  into v_society_id
  from (select 1) seed
  left join public.houses h on h.id = v_tree.house_id;
  if v_role <> 'super_admin'
     and v_society_id is distinct from public.current_user_society_id() then
    raise exception 'You can only remove trees in your society';
  end if;

  update public.trees
  set deleted_at = statement_timestamp(),
      status = 'removed',
      updated_at = statement_timestamp()
  where id = p_tree_id
  returning * into v_tree;

  select coalesce(r.requested_by, h.created_by, v_tree.created_by)
  into v_owner_id
  from (select 1) seed
  left join public.tree_requests r on r.id = v_tree.source_request_id
  left join public.houses h on h.id = v_tree.house_id;

  insert into public.audit_logs (user_id, action, entity, entity_id, details)
  values (
    v_actor,
    'remove_tree',
    'tree',
    p_tree_id::text,
    jsonb_build_object('reason', btrim(p_reason), 'society_id', v_society_id)
  );

  if v_owner_id is not null and v_owner_id <> v_actor then
    insert into public.notifications (user_id, society_id, title, body, category, entity_id)
    values (
      v_owner_id,
      v_society_id,
      'Tree Removed',
      'Tree "' || v_tree.label || '" was removed. Reason: ' || btrim(p_reason),
      'tree_admin_action',
      p_tree_id::text
    );
  end if;

  return v_tree;
end;
$$;

revoke all on function public.staff_remove_tree(uuid, text) from public;
grant execute on function public.staff_remove_tree(uuid, text) to authenticated;

-- Review and materialize a tree request in one server transaction. This is
-- idempotent: repeated taps, relogins, or simultaneous devices return the
-- already-approved tree instead of creating another one.
create or replace function public.review_tree_registration_request(
  p_request_id uuid,
  p_status text,
  p_officer_notes text default '',
  p_inspection_date timestamptz default null,
  p_circumference_cm double precision default null,
  p_height_m double precision default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_actor uuid := auth.uid();
  v_request public.tree_requests%rowtype;
  v_tree_id uuid;
  v_density double precision;
  v_root_shoot double precision;
  v_carbon_fraction double precision;
  v_co2_factor double precision;
  v_formula text;
  v_dbh double precision;
  v_agb double precision;
  v_bgb double precision;
  v_biomass double precision;
  v_carbon double precision;
  v_co2e double precision;
  v_now timestamptz := statement_timestamp();
  v_status text := p_status;
  v_notes text := btrim(coalesce(p_officer_notes, ''));
begin
  if v_actor is null
     or public.current_user_role() <> 'environmental_officer'
     or not public.current_user_is_active() then
    raise exception 'Only an active Environmental Officer can review tree requests';
  end if;
  if v_status is null
     or v_status not in ('approved', 'rejected', 'needs_info', 'inspection_scheduled') then
    raise exception 'Invalid tree review status';
  end if;

  select * into v_request
  from public.tree_requests
  where id = p_request_id
  for update;
  if not found then raise exception 'Tree request not found'; end if;
  if v_request.society_id is distinct from public.current_user_society_id() then
    raise exception 'Tree request is outside your society';
  end if;
  if v_request.requested_by = v_actor then
    raise exception 'You cannot approve or reject your own tree request';
  end if;

  if v_request.status = 'approved' and v_request.approved_tree_id is not null then
    return jsonb_build_object(
      'request_id', v_request.id,
      'status', 'approved',
      'approved_tree_id', v_request.approved_tree_id,
      'already_processed', true
    );
  end if;
  if v_request.status not in ('pending', 'needs_info', 'inspection_scheduled') then
    raise exception 'This request is no longer awaiting review';
  end if;
  if v_status in ('rejected', 'needs_info') and v_notes = '' then
    raise exception 'Officer notes / reason are required';
  end if;

  if v_status = 'approved' then
    if p_circumference_cm is null or p_circumference_cm <= 0
       or p_circumference_cm::text in ('NaN', 'Infinity', '-Infinity')
       or p_height_m is null or p_height_m <= 0
       or p_height_m::text in ('NaN', 'Infinity', '-Infinity') then
      raise exception 'Verified girth and height are required to approve a tree';
    end if;

    select coalesce(nullif(s.wood_density, 0), 0.60)::double precision
    into v_density
    from public.species s
    where s.id = v_request.species_id;
    if v_density is null or v_density <= 0 then v_density := 0.60; end if;

    select coalesce((select value::double precision from public.settings where key = 'root_shoot_ratio'), 0.26)
      into v_root_shoot;
    select coalesce((select value::double precision from public.settings where key = 'carbon_fraction'), 0.47)
      into v_carbon_fraction;
    select coalesce((select value::double precision from public.settings where key = 'co2_factor'), 3.6666666667)
      into v_co2_factor;
    select coalesce((select value from public.settings where key = 'formula_version'), 'chave_2014_v1')
      into v_formula;

    v_dbh := p_circumference_cm / pi();
    v_agb := 0.0673 * power(v_density * v_dbh * v_dbh * p_height_m, 0.976);
    v_bgb := v_agb * v_root_shoot;
    v_biomass := v_agb + v_bgb;
    v_carbon := v_biomass * v_carbon_fraction;
    v_co2e := v_carbon * v_co2_factor;
    v_tree_id := gen_random_uuid();

    insert into public.trees (
      id, society_id, house_id, area_id, species_id, label,
      ownership_type, planted_year, lat, lng, photo_url, notes,
      status, health_status, verification_status, verified_by,
      created_by, source_request_id, created_at, updated_at
    ) values (
      v_tree_id, v_request.society_id, v_request.house_id, v_request.area_id,
      v_request.species_id, v_request.label, v_request.ownership_type,
      v_request.planted_year, v_request.lat, v_request.lng,
      v_request.photo_url, v_request.notes, 'alive', 'healthy', 'verified',
      v_actor, v_actor, v_request.id, v_now, v_now
    );

    insert into public.measurements (
      id, tree_id, measured_at, circumference_cm, dbh_cm, height_m,
      method, photo_url, lat, lng, agb_kg, bgb_kg, biomass_kg,
      carbon_kg, co2e_kg, formula_version, params_json,
      flag, status, submitted_by, verified_by, created_by, created_at, updated_at
    ) values (
      gen_random_uuid(), v_tree_id, v_now, p_circumference_cm, v_dbh,
      p_height_m, 'tape', v_request.photo_url, v_request.lat, v_request.lng,
      v_agb, v_bgb, v_biomass, v_carbon, v_co2e, v_formula,
      jsonb_build_object(
        'root_shoot_ratio', v_root_shoot,
        'carbon_fraction', v_carbon_fraction,
        'co2_factor', v_co2_factor,
        'uncertainty_percent', coalesce((select value::double precision from public.settings where key = 'uncertainty_percent'), 20),
        'buffer_percent', coalesce((select value::double precision from public.settings where key = 'buffer_percent'), 20),
        'default_wood_density', 0.60,
        'formula_version', v_formula
      ),
      'none', 'approved', v_actor, v_actor, v_actor, v_now, v_now
    );
  end if;

  update public.tree_requests
  set status = v_status,
      officer_notes = v_notes,
      inspection_date = p_inspection_date,
      reviewed_by = v_actor,
      approved_tree_id = v_tree_id,
      updated_at = v_now
  where id = v_request.id
  returning * into v_request;

  return jsonb_build_object(
    'request_id', v_request.id,
    'status', v_request.status,
    'approved_tree_id', v_request.approved_tree_id,
    'already_processed', false
  );
end;
$$;

revoke all on function public.review_tree_registration_request(uuid, text, text, timestamptz, double precision, double precision) from public;
grant execute on function public.review_tree_registration_request(uuid, text, text, timestamptz, double precision, double precision) to authenticated;

commit;
