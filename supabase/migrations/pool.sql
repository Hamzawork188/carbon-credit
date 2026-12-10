-- Migration: Three-level hierarchy (Unit -> Group/Estate -> Pool) & pool_admin role
-- Note: Do not edit schema.sql; this migration adds pools, societies.pool_id,
-- houses.type, pool_admin role + read-only RLS policies, and pool_summary(p_pool uuid).

-- ============================================================================
-- 1. POOLS TABLE
-- ============================================================================

create table if not exists public.pools (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  region text not null default '',
  country text not null default 'Pakistan',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- ============================================================================
-- 2. SOCIETIES.POOL_ID (Group / Estate -> Pool)
-- ============================================================================

alter table public.societies
  add column if not exists pool_id uuid references public.pools(id) on delete set null;

create index if not exists idx_societies_pool_id on public.societies(pool_id);

-- ============================================================================
-- 3. HOUSES.TYPE (Unit: 'home' | 'factory', default 'home')
-- ============================================================================

alter table public.houses
  add column if not exists type text not null default 'home';

do $$
begin
  alter table public.houses drop constraint if exists houses_type_check;
  alter table public.houses
    add constraint houses_type_check
    check (type in ('home', 'factory'));
exception when others then
  null;
end $$;

-- ============================================================================
-- 4. POOL_ADMIN ROLE, USER ASSIGNMENT & READ-ONLY POLICIES
-- ============================================================================

insert into public.roles (id, display_name, description)
values (
  'pool_admin',
  'Pool Admin',
  'Read-only oversight of all groups and units belonging to their assigned pool'
)
on conflict (id) do nothing;

alter table public.users
  add column if not exists pool_id uuid references public.pools(id) on delete set null;

create index if not exists idx_users_pool_id on public.users(pool_id);

do $$
begin
  alter table public.users drop constraint if exists users_role_check;
  alter table public.users
    add constraint users_role_check
    check (role in (
      'super_admin',
      'society_admin',
      'resident',
      'environmental_officer',
      'carbon_credit_buyer',
      'pool_admin'
    ));
exception when others then
  null;
end $$;

create or replace function public.current_user_pool_id()
returns uuid
language sql
stable
security definer
as $$
  select pool_id from public.users where id = auth.uid();
$$;

alter table public.pools enable row level security;

drop policy if exists "pools_select" on public.pools;
create policy "pools_select" on public.pools
  for select to authenticated
  using (
    (
      id = (select public.current_user_pool_id())
      and (select public.current_user_is_active())
    )
    or (select public.current_user_role()) = 'super_admin'
  );

drop policy if exists "pools_insert" on public.pools;
create policy "pools_insert" on public.pools
  for insert to authenticated
  with check ((select public.current_user_role()) = 'super_admin');

drop policy if exists "pools_update" on public.pools;
create policy "pools_update" on public.pools
  for update to authenticated
  using ((select public.current_user_role()) = 'super_admin')
  with check ((select public.current_user_role()) = 'super_admin');

drop policy if exists "pools_delete" on public.pools;
create policy "pools_delete" on public.pools
  for delete to authenticated
  using ((select public.current_user_role()) = 'super_admin');

-- Read-only (SELECT) policies for pool_admin across groups (societies), units (houses),
-- trees, and measurements in their assigned pool. No INSERT/UPDATE/DELETE granted.

drop policy if exists "societies_pool_admin_select" on public.societies;
create policy "societies_pool_admin_select" on public.societies
  for select to authenticated
  using (
    (select public.current_user_role()) = 'pool_admin'
    and (select public.current_user_is_active())
    and pool_id = (select public.current_user_pool_id())
  );

drop policy if exists "houses_pool_admin_select" on public.houses;
create policy "houses_pool_admin_select" on public.houses
  for select to authenticated
  using (
    (select public.current_user_role()) = 'pool_admin'
    and (select public.current_user_is_active())
    and exists (
      select 1
      from public.societies s
      where s.id = houses.society_id
        and s.pool_id = (select public.current_user_pool_id())
    )
  );

drop policy if exists "trees_pool_admin_select" on public.trees;
create policy "trees_pool_admin_select" on public.trees
  for select to authenticated
  using (
    (select public.current_user_role()) = 'pool_admin'
    and (select public.current_user_is_active())
    and exists (
      select 1
      from public.societies s
      where s.id = coalesce(
        trees.society_id,
        (select h.society_id from public.houses h where h.id = trees.house_id)
      )
      and s.pool_id = (select public.current_user_pool_id())
    )
  );

drop policy if exists "measurements_pool_admin_select" on public.measurements;
create policy "measurements_pool_admin_select" on public.measurements
  for select to authenticated
  using (
    (select public.current_user_role()) = 'pool_admin'
    and (select public.current_user_is_active())
    and exists (
      select 1
      from public.trees t
      left join public.houses h on h.id = t.house_id
      join public.societies s on s.id = coalesce(t.society_id, h.society_id)
      where t.id = measurements.tree_id
        and s.pool_id = (select public.current_user_pool_id())
    )
  );

-- ============================================================================
-- 5. RPC: pool_summary(p_pool uuid)
-- ============================================================================
-- Returns group_count, unit_count, tree_count, stock_co2e_kg, and group_summary
-- list per group (society_id, name, unit_count, tree_count, stock_co2e_kg,
-- annual_capture_kg, estimated_credits).
-- Uses only the latest valid measurement (flag = 'none') of alive trees,
-- matching society_summary() and the Chave (2014) + IPCC carbon parameters.

create or replace function public.pool_summary(p_pool uuid)
returns jsonb
language plpgsql
stable
security definer
as $$
declare
  v_buffer_percent double precision;
  v_root_shoot_ratio double precision;
  v_carbon_fraction double precision;
  v_co2_factor double precision;
  v_group_count integer;
  v_unit_count integer;
  v_tree_count integer;
  v_stock_co2e_kg double precision;
  v_annual_capture_kg double precision;
  v_estimated_credits double precision;
  v_group_summary jsonb;
begin
  if auth.uid() is null or not public.current_user_is_active() then
    raise exception 'Not authenticated or active';
  end if;

  if public.current_user_role() <> 'super_admin'
     and not (
       public.current_user_role() = 'pool_admin'
       and p_pool is not distinct from public.current_user_pool_id()
     ) then
    raise exception 'Not authorized for pool';
  end if;

  select coalesce((select value::double precision from public.settings where key = 'buffer_percent'), 20.0)
    into v_buffer_percent;
  select coalesce((select value::double precision from public.settings where key = 'root_shoot_ratio'), 0.24)
    into v_root_shoot_ratio;
  select coalesce((select value::double precision from public.settings where key = 'carbon_fraction'), 0.47)
    into v_carbon_fraction;
  select coalesce((select value::double precision from public.settings where key = 'co2_factor'), 44.0 / 12.0)
    into v_co2_factor;

  v_buffer_percent := least(greatest(v_buffer_percent, 0.0), 95.0);

  with pool_groups as (
    select s.id, s.name
    from public.societies s
    where s.pool_id = p_pool
  ),
  group_units as (
    select h.id, h.society_id
    from public.houses h
    join pool_groups pg on pg.id = h.society_id
  ),
  alive_trees as (
    select
      t.id as tree_id,
      coalesce(t.society_id, h.society_id) as society_id,
      coalesce(sp.wood_density::double precision, 0.60) as wood_density,
      coalesce(gr.dbh_increment_cm_per_year, 0.6) as dbh_inc
    from public.trees t
    left join public.houses h on h.id = t.house_id
    left join public.species sp on sp.id = t.species_id
    left join public.growth_rates gr on gr.species_id = t.species_id
    where coalesce(t.society_id, h.society_id) in (select id from pool_groups)
      and t.deleted_at is null
      and t.status = 'alive'
  ),
  latest_valid as (
    select distinct on (m.tree_id)
      m.tree_id,
      m.measured_at,
      m.dbh_cm,
      m.height_m,
      m.co2e_kg
    from public.measurements m
    join alive_trees at on at.tree_id = m.tree_id
    where m.flag = 'none'
    order by m.tree_id, m.measured_at desc
  ),
  prior_valid as (
    select distinct on (m.tree_id)
      m.tree_id,
      m.measured_at,
      m.co2e_kg
    from public.measurements m
    join latest_valid lv on lv.tree_id = m.tree_id
    where m.flag = 'none'
      and extract(epoch from (lv.measured_at - m.measured_at)) >= 86400.0
    order by
      m.tree_id,
      abs(extract(epoch from (m.measured_at - (lv.measured_at - interval '365 days')))) asc
  ),
  tree_metrics as (
    select
      at.tree_id,
      at.society_id,
      coalesce(lv.co2e_kg, 0.0) as stock_co2e_kg,
      case
        when lv.tree_id is null then 0.0
        when pv.tree_id is not null then
          (lv.co2e_kg - pv.co2e_kg) * (365.25 / (extract(epoch from (lv.measured_at - pv.measured_at)) / 86400.0))
        else
          greatest(
            0.0,
            (
              (0.0673 * power(at.wood_density * power(lv.dbh_cm + (case when at.dbh_inc > 0 then at.dbh_inc else 0.6 end), 2) * lv.height_m, 0.976))
              - (0.0673 * power(at.wood_density * power(lv.dbh_cm, 2) * lv.height_m, 0.976))
            ) * (1.0 + v_root_shoot_ratio) * v_carbon_fraction * v_co2_factor
          )
      end as annual_capture_kg
    from alive_trees at
    left join latest_valid lv on lv.tree_id = at.tree_id
    left join prior_valid pv on pv.tree_id = at.tree_id
  ),
  per_group as (
    select
      pg.id as society_id,
      pg.name,
      (select count(*) from group_units gu where gu.society_id = pg.id)::integer as unit_count,
      count(tm.tree_id)::integer as tree_count,
      coalesce(sum(tm.stock_co2e_kg), 0.0) as stock_co2e_kg,
      coalesce(sum(tm.annual_capture_kg), 0.0) as annual_capture_kg,
      greatest(
        0.0,
        (coalesce(sum(tm.annual_capture_kg), 0.0) / 1000.0) * (1.0 - v_buffer_percent / 100.0)
      ) as estimated_credits
    from pool_groups pg
    left join tree_metrics tm on tm.society_id = pg.id
    group by pg.id, pg.name
    order by coalesce(sum(tm.stock_co2e_kg), 0.0) desc, pg.name asc
  )
  select
    (select count(*)::integer from pool_groups),
    (select count(*)::integer from group_units),
    coalesce(sum(tree_count), 0)::integer,
    coalesce(sum(stock_co2e_kg), 0.0),
    coalesce(sum(annual_capture_kg), 0.0),
    greatest(
      0.0,
      (coalesce(sum(annual_capture_kg), 0.0) / 1000.0) * (1.0 - v_buffer_percent / 100.0)
    ),
    coalesce(
      jsonb_agg(
        jsonb_build_object(
          'society_id', society_id,
          'name', name,
          'unit_count', unit_count,
          'tree_count', tree_count,
          'stock_co2e_kg', stock_co2e_kg,
          'stock', stock_co2e_kg,
          'annual_capture', annual_capture_kg,
          'annual_capture_kg', annual_capture_kg,
          'estimated_credits', estimated_credits
        )
      ),
      '[]'::jsonb
    )
  into
    v_group_count,
    v_unit_count,
    v_tree_count,
    v_stock_co2e_kg,
    v_annual_capture_kg,
    v_estimated_credits,
    v_group_summary
  from per_group;

  return jsonb_build_object(
    'pool_id', p_pool,
    'group_count', coalesce(v_group_count, 0),
    'unit_count', coalesce(v_unit_count, 0),
    'tree_count', coalesce(v_tree_count, 0),
    'stock_co2e_kg', coalesce(v_stock_co2e_kg, 0.0),
    'annual_capture_kg', coalesce(v_annual_capture_kg, 0.0),
    'estimated_credits', coalesce(v_estimated_credits, 0.0),
    'group_summary', coalesce(v_group_summary, '[]'::jsonb)
  );
end;
$$;

-- ============================================================================
-- 6. CLOUD RPCS FOR SUPER ADMIN POOL & POOL_ADMIN MANAGEMENT
-- ============================================================================

create or replace function public.create_pool(
  p_name text,
  p_region text default '',
  p_country text default 'Pakistan'
)
returns public.pools
language plpgsql
security definer
as $$
declare
  v_pool public.pools%rowtype;
begin
  if auth.uid() is null or not public.current_user_is_active() then
    raise exception 'Not authenticated or active';
  end if;

  if public.current_user_role() <> 'super_admin' then
    raise exception 'Only Super Admin can create a pool';
  end if;

  insert into public.pools (name, region, country)
  values (
    trim(p_name),
    coalesce(trim(p_region), ''),
    coalesce(nullif(trim(p_country), ''), 'Pakistan')
  )
  returning * into v_pool;

  return v_pool;
end;
$$;

create or replace function public.assign_society_to_pool(
  p_society_id uuid,
  p_pool_id uuid
)
returns public.societies
language plpgsql
security definer
as $$
declare
  v_society public.societies%rowtype;
begin
  if auth.uid() is null or not public.current_user_is_active() then
    raise exception 'Not authenticated or active';
  end if;

  if public.current_user_role() <> 'super_admin' then
    raise exception 'Only Super Admin can assign groups to pools';
  end if;

  update public.societies
  set pool_id = p_pool_id,
      updated_at = now()
  where id = p_society_id
  returning * into v_society;

  return v_society;
end;
$$;

create or replace function public.provision_pool_admin(
  p_user_id uuid,
  p_name text,
  p_email text,
  p_pool_id uuid
)
returns public.users
language plpgsql
security definer
as $$
declare
  v_user public.users%rowtype;
begin
  if auth.uid() is null or not public.current_user_is_active() then
    raise exception 'Not authenticated or active';
  end if;

  if public.current_user_role() <> 'super_admin' then
    raise exception 'Only Super Admin can provision a Pool Admin';
  end if;

  perform set_config('app.bypass_privilege_check', 'true', true);
  insert into public.users (id, name, email, role, pool_id, status, email_verified)
  values (p_user_id, trim(p_name), trim(p_email), 'pool_admin', p_pool_id, 'active', true)
  on conflict (id) do update
    set role = 'pool_admin',
        pool_id = EXCLUDED.pool_id,
        status = 'active',
        updated_at = now()
  returning * into v_user;

  return v_user;
end;
$$;
