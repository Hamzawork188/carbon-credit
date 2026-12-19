-- ============================================================================
-- Task 5: Buyer Purchase Integrity (credits only after verified payment, never twice)
-- ============================================================================

begin;

create unique index if not exists credit_transactions_purchase_id_uidx
  on public.credit_transactions (purchase_id)
  where purchase_id is not null;

create or replace function public.guard_credit_transaction_paid_purchase()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_status text;
begin
  if new.purchase_id is not null then
    select status into v_status
    from public.purchases
    where id = new.purchase_id;

    if v_status is null then
      raise exception 'Linked purchase not found';
    end if;
    if v_status not in ('paid', 'transferred', 'retired') then
      raise exception 'Credits can only be issued after verified payment';
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists trg_guard_credit_transaction_paid_purchase on public.credit_transactions;
create trigger trg_guard_credit_transaction_paid_purchase
  before insert on public.credit_transactions
  for each row
  execute function public.guard_credit_transaction_paid_purchase();

commit;
