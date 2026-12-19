-- Admin house controls + officer tree re-verification queue.
-- Additive only: existing rows and balances are not modified.

begin;

-- 1. Allow suspended / removed house states.
alter table public.houses drop constraint if exists houses_verification_status_check;
alter table public.houses
  add constraint houses_verification_status_check
  check (verification_status in (
    'pending_verification', 'needs_info', 'approved', 'rejected',
    'suspended', 'removed'
  ));

-- 2. Re-verification queue table.
create table if not exists public.tree_reverifications (
  id uuid primary key default gen_random_uuid(),
  tree_id uuid not null references public.trees(id) on delete cascade,
  society_id uuid not null references public.societies(id) on delete cascade,
  requested_by uuid references public.users(id) on delete set null,
  reason text not null default '',
  status text not null default 'pending'
    check (status in ('requested', 'pending', 'approved', 'rejected')),
  photo_url text,
  circumference_cm double precision,
  height_m double precision,
  officer_notes text not null default '',
  reviewed_by uuid references public.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists idx_tree_reverifications_society
  on public.tree_reverifications(society_id, status, created_at desc);
create index if not exists idx_tree_reverifications_tree
  on public.tree_reverifications(tree_id);

alter table public.tree_reverifications enable row level security;

drop policy if exists "tree_reverifications_select" on public.tree_reverifications;
create policy "tree_reverifications_select" on public.tree_reverifications
  for select to authenticated
  using (
    (society_id = public.current_user_society_id()
      and public.current_user_role() in (
        'society_admin', 'environmental_officer', 'resident', 'commercial'
      ))
    or public.current_user_role() = 'super_admin'
  );

drop policy if exists "tree_reverifications_insert" on public.tree_reverifications;
create policy "tree_reverifications_insert" on public.tree_reverifications
  for insert to authenticated
  with check (
    public.current_user_is_active()
    and (
      (society_id = public.current_user_society_id()
        and public.current_user_role() in (
          'society_admin', 'environmental_officer'
        ))
      or public.current_user_role() = 'super_admin'
    )
  );

drop policy if exists "tree_reverifications_update" on public.tree_reverifications;
create policy "tree_reverifications_update" on public.tree_reverifications
  for update to authenticated
  using (
    (society_id = public.current_user_society_id()
      and public.current_user_role() = 'environmental_officer')
    or public.current_user_role() = 'super_admin'
  )
  with check (
    (society_id = public.current_user_society_id()
      and public.current_user_role() = 'environmental_officer')
    or public.current_user_role() = 'super_admin'
  );

-- 3. Realtime publication + replica identity.
do $$
begin
  if not exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    create publication supabase_realtime;
  end if;
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public'
      and tablename = 'tree_reverifications'
  ) then
    alter publication supabase_realtime add table public.tree_reverifications;
  end if;
end $$;

alter table public.tree_reverifications replica identity full;

commit;
