-- ============================================================================
-- Phase 2: Enforce separation of duties on marketplace purchases.
--
-- `purchase_marketplace_credits` previously let Super Admin buy credits.
-- A database trigger now guarantees that only a verified Carbon Credit Buyer
-- can create a purchase, even if a future RPC/RLS change forgets the check.
--
-- Apply after 20261212_phase2_admin_user_access.sql.
-- ============================================================================

begin;

create or replace function public.guard_marketplace_purchase_buyer()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_role text;
  v_status text;
  v_verified boolean;
begin
  select role, status, buyer_verified
    into v_role, v_status, v_verified
  from public.users
  where id = new.buyer_id;

  if v_role is null then
    raise exception 'Buyer profile not found';
  end if;
  if v_status <> 'active' then
    raise exception 'Buyer account is suspended or inactive';
  end if;
  if v_role <> 'carbon_credit_buyer' then
    raise exception 'Only Carbon Credit Buyers can purchase credits';
  end if;
  if not coalesce(v_verified, false) then
    raise exception 'Buyer verification is required before purchasing credits';
  end if;

  return new;
end;
$$;

drop trigger if exists trg_guard_marketplace_purchase_buyer on public.purchases;
create trigger trg_guard_marketplace_purchase_buyer
  before insert on public.purchases
  for each row
  execute function public.guard_marketplace_purchase_buyer();

commit;
