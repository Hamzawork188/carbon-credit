begin;

-- Pool removal from the active interface is always an archive operation;
-- retain the pool and all of its society, tree, and credit history.
drop policy if exists "pools_delete" on public.pools;
create policy "pools_delete" on public.pools
  for delete to authenticated
  using (false);

create or replace function public.update_pool(
  p_pool_id uuid,
  p_name text,
  p_region text,
  p_country text
)
returns public.pools
language plpgsql
security definer
set search_path = public
as $$
declare
  v_pool public.pools%rowtype;
  v_old_name text;
  v_old_region text;
  v_old_country text;
begin
  if auth.uid() is null
     or public.current_user_role() <> 'super_admin'
     or not public.current_user_is_active() then
    raise exception 'Super Admin access required';
  end if;
  if nullif(trim(coalesce(p_name, '')), '') is null then
    raise exception 'Pool name is required';
  end if;
  if nullif(trim(coalesce(p_country, '')), '') is null then
    raise exception 'Pool country is required';
  end if;

  select name, region, country into v_old_name, v_old_region, v_old_country
  from public.pools
  where id = p_pool_id and archived_at is null;
  if not found then
    raise exception 'Pool not found or already archived';
  end if;

  update public.pools
  set name = trim(p_name),
      region = coalesce(trim(p_region), ''),
      country = trim(p_country),
      updated_at = now()
  where id = p_pool_id
  returning * into v_pool;

  insert into public.audit_logs(user_id, action, entity, entity_id, details)
  values (
    auth.uid(),
    'update_pool',
    'pool',
    p_pool_id::text,
    jsonb_build_object(
      'before', jsonb_build_object(
        'name', v_old_name, 'region', v_old_region, 'country', v_old_country
      ),
      'after', jsonb_build_object(
        'name', v_pool.name, 'region', v_pool.region, 'country', v_pool.country
      )
    )
  );
  return v_pool;
end;
$$;
revoke all on function public.update_pool(uuid, text, text, text) from public, anon;
grant execute on function public.update_pool(uuid, text, text, text) to authenticated;

commit;
