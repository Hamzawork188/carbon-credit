-- ============================================================================
-- Phase 4c: make approved-measurement status authoritative in summaries
-- ============================================================================
-- Phase 3 filtered on the legacy `flag = 'none'`. Phase 4 introduced the
-- explicit `status` lifecycle, and the repository keeps `flag` in sync for
-- backwards compatibility. These summaries now read `status` directly so an
-- approved reading is the single source of truth and pending/rejected rows can
-- never leak into a total, even if a legacy client writes flag alone.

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
    where m.status = 'approved'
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
      and m.status = 'approved'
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
