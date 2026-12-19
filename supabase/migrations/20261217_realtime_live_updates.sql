-- Live updates: publish the tables the app listens to on Supabase Realtime.
-- Additive only: no data is modified or removed.

do $$
declare
  tbl text;
  tables text[] := array[
    'societies',
    'users',
    'houses',
    'house_members',
    'society_areas',
    'trees',
    'tree_requests',
    'tree_reverifications',
    'tree_inspections',
    'measurements',
    'tree_credit_ledger',
    'tree_adoptions',
    'tree_care_logs',
    'plantation_campaigns',
    'carbon_projects',
    'marketplace_listings',
    'purchases',
    'notifications',
    'complaints',
    'platform_settings'
  ];
begin
  if not exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    create publication supabase_realtime;
  end if;

  foreach tbl in array tables loop
    if to_regclass('public.' || tbl) is null then
      continue;
    end if;
    if not exists (
      select 1
      from pg_publication_tables
      where pubname = 'supabase_realtime'
        and schemaname = 'public'
        and tablename = tbl
    ) then
      execute format('alter publication supabase_realtime add table public.%I', tbl);
    end if;
  end loop;
end $$;

-- Filters on UPDATE/DELETE need the full old row for RLS/filter evaluation.
do $$
declare
  tbl text;
  tables text[] := array[
    'houses',
    'trees',
    'tree_requests',
    'tree_reverifications',
    'measurements',
    'tree_credit_ledger',
    'tree_adoptions',
    'plantation_campaigns',
    'carbon_projects',
    'marketplace_listings',
    'purchases',
    'notifications',
    'complaints'
  ];
begin
  foreach tbl in array tables loop
    if to_regclass('public.' || tbl) is not null then
      execute format('alter table public.%I replica identity full', tbl);
    end if;
  end loop;
end $$;
