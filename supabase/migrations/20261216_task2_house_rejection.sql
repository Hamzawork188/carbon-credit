-- ============================================================================
-- Task 2: Mandatory house rejection reason, owner-only resubmit, no trees until approved
-- ============================================================================

begin;

-- 1. Mandatory rejection reason on houses when rejected or needs_info
create or replace function public.guard_house_rejection_reason()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.verification_status in ('rejected', 'needs_info')
     and length(trim(coalesce(new.rejection_reason, ''))) = 0 then
    raise exception 'A rejection reason is mandatory when rejecting a house';
  end if;
  return new;
end;
$$;

drop trigger if exists trg_guard_house_rejection_reason on public.houses;
create trigger trg_guard_house_rejection_reason
  before insert or update on public.houses
  for each row
  execute function public.guard_house_rejection_reason();

-- 2. Enforce no trees / tree requests until house is approved
create or replace function public.guard_tree_requires_approved_house()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_status text;
begin
  if new.ownership_type = 'private_resident' or new.house_id is not null then
    if new.house_id is null then
      raise exception 'A house must be linked to this tree';
    end if;
    select verification_status into v_status
    from public.houses
    where id = new.house_id and deleted_at is null;
    if v_status is null then
      raise exception 'Linked house not found';
    end if;
    if v_status <> 'approved' then
      raise exception 'House must be approved before adding or requesting trees';
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists trg_guard_tree_request_approved_house on public.tree_requests;
create trigger trg_guard_tree_request_approved_house
  before insert or update on public.tree_requests
  for each row
  execute function public.guard_tree_requires_approved_house();

drop trigger if exists trg_guard_tree_approved_house on public.trees;
create trigger trg_guard_tree_approved_house
  before insert on public.trees
  for each row
  execute function public.guard_tree_requires_approved_house();

commit;
