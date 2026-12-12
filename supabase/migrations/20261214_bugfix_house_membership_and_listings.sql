-- ============================================================================
-- Bug fix A+B (2026-12-14)
--
-- A. Resident isolation follow-up
--    * marketplace_listings_select leaked every society listing to ANY society
--      member (including residents/commercial). Restrict society listings to
--      society staff; buyers and super admin keep marketplace-wide read.
--
-- B. Houses disappearing
--    * is_house_member() only checked house_members. Houses created through
--      the local path (society onboarding) never got a membership row, so the
--      remote RLS hid them after the next login/device sync even though the
--      creator was allowed to see them locally via created_by.
--    * The creator of a house is by definition its first member: include
--      houses.created_by in is_house_member() so orphaned houses (and their
--      trees/measurements) become visible again without deleting anything.
--
-- Idempotent / non-destructive: no rows are deleted or modified.
-- ============================================================================

begin;

-- ----------------------------------------------------------------------------
-- B: house creator counts as a member (read path only; writes unchanged).
-- ----------------------------------------------------------------------------
create or replace function public.is_house_member(target_house_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1
    from public.house_members hm
    where hm.house_id = target_house_id
      and hm.user_id = auth.uid()
  )
  or exists (
    select 1
    from public.houses h
    where h.id = target_house_id
      and h.created_by = auth.uid()
  );
$$;

-- ----------------------------------------------------------------------------
-- B (cont.): backfill creator membership for houses created through the old
-- local path after the Phase 3 migration ran (idempotent, no deletes).
-- ----------------------------------------------------------------------------
insert into public.house_members (house_id, user_id)
select h.id, h.created_by
from public.houses h
where h.created_by is not null
on conflict (house_id, user_id) do nothing;

-- ----------------------------------------------------------------------------
-- B (cont.): DB-level duplicate protection so the generic sync upsert can
-- never create a second unit with the same society + number + block.
-- Rejected applications are excluded so a resident can re-apply.
-- ----------------------------------------------------------------------------
create unique index if not exists houses_society_unit_unique
  on public.houses (
    society_id,
    upper(trim(house_no)),
    upper(trim(coalesce(block, '')))
  )
  where verification_status <> 'rejected';

-- ----------------------------------------------------------------------------
-- A: tighten marketplace listings read.
-- ----------------------------------------------------------------------------
drop policy if exists "listings_select" on public.marketplace_listings;
create policy "listings_select" on public.marketplace_listings
  for select to authenticated
  using (
    (
      society_id = public.current_user_society_id()
      and public.current_user_role() in ('society_admin', 'environmental_officer')
    )
    or public.current_user_role() = 'super_admin'
    or public.current_user_role() = 'carbon_credit_buyer'
  );

commit;
