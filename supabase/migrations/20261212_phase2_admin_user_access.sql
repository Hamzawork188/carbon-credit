-- ============================================================================
-- Phase 2: Server-authoritative user access changes (role / status / buyer
-- verification) with audit logging.
--
-- Previously the app edited the local cache only, so the next sync silently
-- reverted every role change or account block. This RPC is the single secure
-- path for those actions.
--
-- Apply after 20261212_phase2_commercial_role.sql.
-- ============================================================================

begin;

create or replace function public.admin_update_user_access(
  p_target_user_id uuid,
  p_role text default null,
  p_status text default null,
  p_buyer_verified boolean default null
)
returns public.users
language plpgsql
security definer
set search_path = public
as $$
declare
  v_actor public.users%rowtype;
  v_target public.users%rowtype;
begin
  if auth.uid() is null then
    raise exception 'Not authenticated';
  end if;

  select * into v_actor from public.users where id = auth.uid();
  if v_actor.id is null or v_actor.status <> 'active' then
    raise exception 'An active account is required';
  end if;

  select * into v_target from public.users where id = p_target_user_id;
  if v_target.id is null then
    raise exception 'User not found';
  end if;

  -- Never allow self-lockout or self-promotion through this path.
  if v_target.id = auth.uid() then
    raise exception 'You cannot change your own role or status';
  end if;

  if v_actor.role = 'super_admin' then
    null;
  elsif v_actor.role = 'society_admin' then
    if v_target.society_id is distinct from v_actor.society_id then
      raise exception 'You can only manage users in your own society';
    end if;
    if p_role is not null and p_role not in ('resident', 'commercial') then
      raise exception 'Society Admin can only assign Resident or Commercial roles';
    end if;
    if p_buyer_verified is not null then
      raise exception 'Only Super Admin can verify buyers';
    end if;
  else
    raise exception 'Only Admin can manage user access';
  end if;

  if p_role is not null then
    if not exists (select 1 from public.roles where id = p_role) then
      raise exception 'Unknown role: %', p_role;
    end if;
    if p_role = 'super_admin' and v_actor.role <> 'super_admin' then
      raise exception 'Only Super Admin can assign the Super Admin role';
    end if;
  end if;

  if p_status is not null
      and p_status not in ('active', 'suspended', 'pending_verification') then
    raise exception 'Unknown status: %', p_status;
  end if;

  if p_role is null and p_status is null and p_buyer_verified is null then
    return v_target;
  end if;

  perform set_config('app.bypass_privilege_check', 'true', true);

  update public.users
  set role = coalesce(p_role, role),
      status = coalesce(p_status, status),
      buyer_verified = coalesce(p_buyer_verified, buyer_verified),
      updated_at = now()
  where id = p_target_user_id
  returning * into v_target;

  perform set_config('app.bypass_privilege_check', 'false', true);

  insert into public.audit_logs (user_id, action, entity, entity_id, details)
  values (
    auth.uid(),
    'admin_update_user_access',
    'user',
    p_target_user_id::text,
    jsonb_strip_nulls(jsonb_build_object(
      'role', p_role,
      'status', p_status,
      'buyer_verified', p_buyer_verified
    ))
  );

  return v_target;
end;
$$;

revoke all on function public.admin_update_user_access(uuid, text, text, boolean)
  from public, anon;
grant execute on function public.admin_update_user_access(uuid, text, text, boolean)
  to authenticated;

commit;
