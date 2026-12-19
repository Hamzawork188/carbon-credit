-- ============================================================================
-- Task 3: Mandatory photo and anti-double-submission on tree_requests
-- ============================================================================

begin;

create or replace function public.guard_tree_request_integrity()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if length(trim(coalesce(new.photo_url, ''))) = 0 then
    raise exception 'A photo of the tree is mandatory';
  end if;

  if tg_op = 'INSERT' and new.house_id is not null then
    if exists (
      select 1 from public.tree_requests r
      where r.house_id = new.house_id
        and lower(trim(r.label)) = lower(trim(new.label))
        and r.status in ('pending', 'approved')
    ) then
      raise exception 'A tree with this label is already pending or approved for this house';
    end if;
  end if;

  return new;
end;
$$;

drop trigger if exists trg_guard_tree_request_integrity on public.tree_requests;
create trigger trg_guard_tree_request_integrity
  before insert or update on public.tree_requests
  for each row
  execute function public.guard_tree_request_integrity();

commit;
