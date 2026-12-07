-- ============================================================================
-- Staff provisioning rollback + login performance
-- Project: zegvgjphmbualvseubwa (applied 2026-12-07)
-- Idempotent. Safe to re-run.
-- ============================================================================

-- 1) Rollback / account deletion RPC.
--    The Flutter app calls this only after a partial staff-provisioning failure
--    (local mirror failed after the cloud account was created) or when a Super
--    Admin deletes an account. Requires a genuine Super Admin JWT.
create or replace function public.admin_delete_user(p_target_user_id uuid)
returns void
language plpgsql
security definer
set search_path = public, auth
as $$
declare
  v_target_role text;
begin
  if auth.uid() is null or public.current_user_role() <> 'super_admin' then
    raise exception 'Only Super Admin can delete user accounts';
  end if;
  if p_target_user_id = auth.uid() then
    raise exception 'Super Admin cannot delete their own account from the app';
  end if;

  select role into v_target_role from public.users where id = p_target_user_id;
  if v_target_role is null then
    return; -- idempotent: allows a retried rollback
  end if;
  if v_target_role = 'super_admin' then
    raise exception 'Cannot delete another Super Admin';
  end if;

  delete from public.users where id = p_target_user_id;
  delete from auth.users where id = p_target_user_id;
end;
$$;

revoke all on function public.admin_delete_user(uuid) from public, anon;
grant execute on function public.admin_delete_user(uuid) to authenticated;

-- 2) Indexes for the login / staff-provisioning lookup paths.
create index if not exists idx_users_lower_email on public.users (lower(email));
create index if not exists idx_users_lower_username on public.users (lower(username));
create index if not exists idx_users_status_role on public.users (status, role);
create index if not exists idx_societies_upper_invite on public.societies (upper(invite_code));

-- 3) RLS: evaluate the helper functions once per query (InitPlan) instead of
--    once per candidate row. Only the policies on the login hot path change.
drop policy if exists "users_select" on public.users;
create policy "users_select" on public.users
  for select to authenticated
  using (
    id = (select auth.uid())
    or (
      society_id = (select public.current_user_society_id())
      and (select public.current_user_role()) in ('society_admin', 'environmental_officer')
    )
    or (select public.current_user_role()) = 'super_admin'
  );

drop policy if exists "societies_select" on public.societies;
create policy "societies_select" on public.societies
  for select to authenticated
  using (
    id = (select public.current_user_society_id())
    or (select public.current_user_role()) = 'super_admin'
    or ((select public.current_user_role()) = 'carbon_credit_buyer' and status = 'approved')
  );
