-- Housing Society Carbon Management System - Supabase PostgreSQL Schema & Row-Level Security (RLS)
-- Multi-tenant, 5-role RBAC, append-only measurements, anti-double-sale marketplace, and society isolation.

create extension if not exists "pgcrypto";

-- ============================================================================
-- 1. ROLES & CORE TENANCY TABLES
-- ============================================================================

create table if not exists public.roles (
  id text primary key,
  display_name text not null,
  description text not null
);

insert into public.roles (id, display_name, description)
values
  ('super_admin', 'Super Admin', 'Full platform oversight, society approvals, users, marketplace & audit governance'),
  ('society_admin', 'Society Admin', 'Manages assigned society, residents, officers, areas, emissions, projects & listings'),
  ('resident', 'Resident', 'Views personal/society dashboards, submits tree requests, adopts trees & files complaints'),
  ('commercial', 'Commercial', 'Commercial unit owner/tenant (shop, office, factory) linked to a society; submits unit applications, tree requests & complaints'),
  ('environmental_officer', 'Environmental Officer', 'Manages areas, verifies tree requests, inspects trees & records emissions'),
  ('carbon_credit_buyer', 'Carbon Credit Buyer', 'Browses verified marketplace listings, purchases credits, views invoices & retirements')
on conflict (id) do nothing;

create table if not exists public.societies (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  city text not null,
  region text not null default '',
  district text not null default '',
  country text not null default 'Pakistan',
  invite_code text not null unique,
  status text not null default 'approved' check (status in ('pending', 'approved', 'suspended')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.societies
  add column if not exists status text not null default 'approved',
  add column if not exists region text not null default '',
  add column if not exists district text not null default '';

create table if not exists public.users (
  id uuid primary key references auth.users(id) on delete cascade,
  username text unique,
  name text not null,
  email text,
  phone text,
  role text not null default 'resident' references public.roles(id),
  society_id uuid references public.societies(id) on delete set null,
  status text not null default 'active' check (status in ('active', 'suspended', 'pending_verification')),
  email_verified boolean not null default false,
  email_reverified_at timestamptz,
  organization_name text not null default '',
  buyer_verified boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.users
  add column if not exists username text,
  add column if not exists status text not null default 'active',
  add column if not exists email_verified boolean not null default false,
  add column if not exists email_reverified_at timestamptz,
  add column if not exists organization_name text not null default '',
  add column if not exists business_type text not null default '',
  add column if not exists buyer_type text not null default 'individual',
  add column if not exists country text not null default 'Pakistan',
  add column if not exists address text not null default '',
  add column if not exists contact_person text not null default '',
  add column if not exists buyer_verified boolean not null default false,
  add column if not exists testing_identity_unverified boolean not null default false;

do $$
begin
  alter table public.users drop constraint if exists users_role_check;
  alter table public.users
    add constraint users_role_check
    check (role in ('super_admin', 'society_admin', 'pool_admin', 'resident', 'commercial', 'environmental_officer', 'carbon_credit_buyer'));
exception when others then
  null;
end $$;

create table if not exists public.houses (
  id uuid primary key default gen_random_uuid(),
  society_id uuid not null references public.societies(id) on delete cascade,
  house_no text not null,
  block text not null default '',
  street_no text not null default '',
  property_address text not null default '',
  owner_name text not null,
  ownership_status text not null default 'owner' check (ownership_status in ('owner', 'tenant')),
  verification_status text not null default 'approved' check (verification_status in ('pending_verification', 'needs_info', 'approved', 'rejected')),
  rejection_reason text,
  testing_identity_skipped boolean not null default false,
  created_by uuid references public.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.houses
  add column if not exists street_no text not null default '',
  add column if not exists property_address text not null default '',
  add column if not exists ownership_status text not null default 'owner',
  add column if not exists verification_status text not null default 'approved',
  add column if not exists rejection_reason text,
  add column if not exists testing_identity_skipped boolean not null default false,
  add column if not exists created_by uuid references public.users(id) on delete set null;

alter table public.houses
  add column if not exists type text not null default 'home';

do $$
begin
  alter table public.houses drop constraint if exists houses_type_check;
  alter table public.houses
    add constraint houses_type_check
    check (type in ('home', 'shop', 'office', 'factory'));
exception when others then
  null;
end $$;

create table if not exists public.house_members (
  house_id uuid not null references public.houses(id) on delete cascade,
  user_id uuid not null references public.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (house_id, user_id)
);

create table if not exists public.resident_profiles (
  user_id uuid primary key references public.users(id) on delete cascade,
  society_id uuid not null references public.societies(id) on delete cascade,
  house_id uuid references public.houses(id) on delete set null,
  national_id_ref text not null default '',
  verification_status text not null default 'verified',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.society_areas (
  id uuid primary key default gen_random_uuid(),
  society_id uuid not null references public.societies(id) on delete cascade,
  name text not null,
  area_type text not null default 'park' check (area_type in ('park', 'roadside', 'green_belt', 'median', 'community_plot')),
  area_hectares double precision not null default 0,
  description text not null default '',
  assigned_officer_id uuid references public.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- ============================================================================
-- 2. SPECIES, TREES, WORKFLOW & APPEND-ONLY MEASUREMENTS
-- ============================================================================

create table if not exists public.species (
  id text primary key,
  common_name text not null,
  local_name text not null default '',
  scientific_name text not null default 'N/A',
  wood_density numeric(6,4) not null default 0.60,
  source text not null default 'Development placeholder - replace with Global Wood Density Database',
  is_unsupported_form boolean not null default false,
  active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.trees (
  id uuid primary key default gen_random_uuid(),
  society_id uuid references public.societies(id) on delete cascade,
  house_id uuid references public.houses(id) on delete cascade,
  area_id uuid references public.society_areas(id) on delete set null,
  species_id text not null references public.species(id),
  label text not null,
  ownership_type text not null default 'private_resident' check (ownership_type in ('public_society', 'private_resident')),
  planted_year integer,
  estimated_age_years integer,
  lat double precision,
  lng double precision,
  photo_url text,
  notes text not null default '',
  status text not null default 'alive' check (status in ('alive', 'dead', 'removed')),
  health_status text not null default 'healthy' check (health_status in ('healthy', 'stressed', 'diseased', 'damaged', 'dead')),
  verification_status text not null default 'pending_verification' check (verification_status in ('pending_verification', 'verified', 'rejected')),
  verified_by uuid references public.users(id) on delete set null,
  is_unsupported_form boolean not null default false,
  is_demo_data boolean not null default false,
  deleted_at timestamptz,
  created_by uuid references public.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint trees_ownership_link_chk check (
    (ownership_type = 'public_society' and house_id is null)
    or (ownership_type = 'private_resident' and house_id is not null)
  )
);

alter table public.trees
  alter column house_id drop not null,
  add column if not exists society_id uuid references public.societies(id) on delete cascade,
  add column if not exists area_id uuid references public.society_areas(id) on delete set null,
  add column if not exists ownership_type text not null default 'private_resident',
  add column if not exists estimated_age_years integer,
  add column if not exists health_status text not null default 'healthy',
  add column if not exists verification_status text not null default 'pending_verification',
  add column if not exists verified_by uuid references public.users(id) on delete set null,
  add column if not exists is_demo_data boolean not null default false;

create table if not exists public.tree_requests (
  id uuid primary key default gen_random_uuid(),
  society_id uuid not null references public.societies(id) on delete cascade,
  house_id uuid references public.houses(id) on delete set null,
  area_id uuid references public.society_areas(id) on delete set null,
  requested_by uuid not null references public.users(id) on delete cascade,
  species_id text not null references public.species(id),
  label text not null,
  ownership_type text not null default 'private_resident' check (ownership_type in ('public_society', 'private_resident')),
  planted_year integer,
  estimated_circumference_cm double precision not null check (estimated_circumference_cm > 0),
  estimated_height_m double precision not null check (estimated_height_m > 0),
  lat double precision,
  lng double precision,
  photo_url text,
  notes text not null default '',
  status text not null default 'pending' check (status in ('pending', 'needs_info', 'inspection_scheduled', 'approved', 'rejected')),
  officer_notes text not null default '',
  inspection_date timestamptz,
  reviewed_by uuid references public.users(id) on delete set null,
  approved_tree_id uuid references public.trees(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.trees
  add column if not exists source_request_id uuid
    references public.tree_requests(id) on delete set null;

create table if not exists public.tree_inspections (
  id uuid primary key default gen_random_uuid(),
  tree_id uuid not null references public.trees(id) on delete cascade,
  society_id uuid not null references public.societies(id) on delete cascade,
  inspector_id uuid not null references public.users(id) on delete cascade,
  inspected_at timestamptz not null default now(),
  health_status text not null default 'healthy' check (health_status in ('healthy', 'stressed', 'diseased', 'damaged', 'dead')),
  observed_circumference_cm double precision,
  observed_height_m double precision,
  notes text not null default '',
  photo_url text,
  follow_up_required boolean not null default false,
  created_at timestamptz not null default now()
);

-- Measurements are append-only by design.
create table if not exists public.measurements (
  id uuid primary key default gen_random_uuid(),
  tree_id uuid not null references public.trees(id) on delete cascade,
  measured_at timestamptz not null,
  circumference_cm double precision not null check (circumference_cm > 0),
  dbh_cm double precision not null check (dbh_cm > 0),
  height_m double precision not null check (height_m > 0),
  method text not null default 'tape' check (method in ('manual', 'tape', 'angle', 'ar', 'ai')),
  photo_url text,
  lat double precision,
  lng double precision,
  agb_kg double precision not null,
  bgb_kg double precision not null,
  biomass_kg double precision not null,
  carbon_kg double precision not null,
  co2e_kg double precision not null,
  formula_version text not null,
  params_json jsonb not null default '{}'::jsonb,
  flag text not null default 'none' check (flag in ('none', 'pending', 'flagged', 'rejected')),
  flag_reason text,
  status text not null default 'approved' check (status in ('pending', 'approved', 'rejected')),
  submitted_by uuid references public.users(id) on delete set null,
  verified_by uuid references public.users(id) on delete set null,
  created_by uuid references public.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.measurements
  add column if not exists verified_by uuid references public.users(id) on delete set null;

-- Per-tree credit ledger: each issuance remembers the cumulative approved
-- CO2e, so later readings can only credit growth above the highest value.
create table if not exists public.tree_credit_ledger (
  id uuid primary key default gen_random_uuid(),
  tree_id uuid not null references public.trees(id) on delete cascade,
  society_id uuid references public.societies(id) on delete set null,
  measurement_id uuid references public.measurements(id) on delete set null,
  credited_co2e_kg double precision not null check (credited_co2e_kg >= 0),
  cumulative_co2e_kg double precision not null check (cumulative_co2e_kg >= 0),
  issued_by uuid references public.users(id) on delete set null,
  notes text not null default '',
  issued_at timestamptz not null default now(),
  created_at timestamptz not null default now()
);

create index if not exists idx_tree_credit_ledger_tree
  on public.tree_credit_ledger(tree_id, cumulative_co2e_kg desc);

-- Enforce non-decreasing, exact growth at the database level.
create or replace function public.enforce_tree_credit_ledger_increase()
returns trigger
language plpgsql
as $$
declare
  v_prev double precision;
begin
  select coalesce(max(cumulative_co2e_kg), 0)
    into v_prev
  from public.tree_credit_ledger
  where tree_id = new.tree_id
    and id <> new.id;

  if new.cumulative_co2e_kg < v_prev then
    raise exception
      'Credit ledger is non-decreasing: highest credited CO2e is % kg.', v_prev;
  end if;

  if abs(new.credited_co2e_kg - (new.cumulative_co2e_kg - v_prev)) > 0.000001 then
    raise exception
      'Credited CO2e must equal growth above the highest credited value (% kg).',
      v_prev;
  end if;

  return new;
end $$;

create trigger trg_tree_credit_ledger_increase
before insert on public.tree_credit_ledger
for each row execute function public.enforce_tree_credit_ledger_increase();

create or replace function public.prevent_tree_credit_ledger_edit()
returns trigger
language plpgsql
as $$
begin
  if new.tree_id is distinct from old.tree_id
     or new.credited_co2e_kg is distinct from old.credited_co2e_kg
     or new.cumulative_co2e_kg is distinct from old.cumulative_co2e_kg
     or new.measurement_id is distinct from old.measurement_id
     or new.issued_by is distinct from old.issued_by
     or new.issued_at is distinct from old.issued_at
  then
    raise exception 'Credit ledger rows are immutable.';
  end if;
  return new;
end $$;

create trigger trg_tree_credit_ledger_immutable
before update on public.tree_credit_ledger
for each row execute function public.prevent_tree_credit_ledger_edit();

create table if not exists public.carbon_calculations (
  id uuid primary key default gen_random_uuid(),
  society_id uuid not null references public.societies(id) on delete cascade,
  tree_id uuid not null references public.trees(id) on delete cascade,
  measurement_id uuid not null references public.measurements(id) on delete cascade,
  stock_co2e_kg double precision not null,
  annual_flux_kg double precision not null,
  methodology_version text not null,
  uncertainty_percent double precision not null default 20.0,
  is_verified_removal boolean not null default false,
  calculated_at timestamptz not null default now()
);

-- ============================================================================
-- 3. CAMPAIGNS, ADOPTIONS, EMISSIONS, CARBON PROJECTS & MARKETPLACE
-- ============================================================================

create table if not exists public.plantation_campaigns (
  id uuid primary key default gen_random_uuid(),
  society_id uuid not null references public.societies(id) on delete cascade,
  area_id uuid references public.society_areas(id) on delete set null,
  title text not null,
  description text not null default '',
  photo_url text,
  location_text text not null default '',
  target_trees integer not null default 50,
  planted_trees integer not null default 0,
  start_date timestamptz not null,
  end_date timestamptz not null,
  status text not null default 'active' check (status in ('planned', 'active', 'completed', 'cancelled')),
  created_by uuid not null references public.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.tree_adoptions (
  id uuid primary key default gen_random_uuid(),
  campaign_id uuid references public.plantation_campaigns(id) on delete set null,
  tree_id uuid not null references public.trees(id) on delete cascade,
  society_id uuid not null references public.societies(id) on delete cascade,
  user_id uuid not null references public.users(id) on delete cascade,
  notes text not null default '',
  adopted_at timestamptz not null default now()
);

create table if not exists public.emission_records (
  id uuid primary key default gen_random_uuid(),
  society_id uuid not null references public.societies(id) on delete cascade,
  period_year integer not null,
  period_month integer not null check (period_month between 1 and 12),
  category text not null check (category in ('electricity', 'grid_electricity', 'diesel_generator', 'natural_gas', 'vehicles', 'waste', 'solid_waste', 'water_pumping', 'maintenance_fleet', 'other')),
  activity_amount double precision not null check (activity_amount >= 0),
  activity_unit text not null,
  emission_factor double precision not null check (emission_factor >= 0),
  co2e_kg double precision not null check (co2e_kg >= 0),
  notes text not null default '',
  recorded_by uuid not null references public.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.carbon_projects (
  id uuid primary key default gen_random_uuid(),
  society_id uuid not null references public.societies(id) on delete cascade,
  title text not null,
  description text not null default '',
  category text not null default 'urban_forestry',
  location_boundary text not null default '',
  ownership_doc_url text,
  baseline_summary text not null default '',
  additionality_notes text not null default '',
  methodology text not null default 'Chave et al. (2014) + IPCC',
  monitoring_plan text not null default '',
  permanence_leakage_notes text not null default '',
  registry_name text not null default '',
  registry_project_id text not null default '',
  vintage_year integer not null,
  estimated_tonnes double precision not null default 0,
  verified_tonnes double precision not null default 0,
  issued_credits double precision not null default 0,
  available_credits double precision not null default 0,
  price_per_credit_usd double precision not null default 15.0,
  status text not null default 'draft' check (status in ('draft', 'under_review', 'documentation_required', 'submitted_for_validation', 'submitted', 'validated', 'under_verification', 'verified', 'credits_issued', 'listed_for_sale', 'listed', 'completed', 'rejected')),
  is_officially_verified boolean not null default false,
  is_demo_data boolean not null default false,
  created_by uuid not null references public.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.project_monitorings (
  id uuid primary key default gen_random_uuid(),
  project_id uuid not null references public.carbon_projects(id) on delete cascade,
  society_id uuid not null references public.societies(id) on delete cascade,
  monitored_at timestamptz not null default now(),
  monitored_by uuid not null references public.users(id) on delete cascade,
  observed_stock_tonnes double precision not null,
  observed_sequestration_tonnes double precision not null,
  notes text not null default '',
  document_url text,
  created_at timestamptz not null default now()
);

create table if not exists public.verification_records (
  id uuid primary key default gen_random_uuid(),
  project_id uuid not null references public.carbon_projects(id) on delete cascade,
  verifier_name text not null,
  standard_name text not null,
  report_url text,
  verified_tonnes double precision not null check (verified_tonnes >= 0),
  status text not null default 'pending',
  verified_at timestamptz not null default now(),
  notes text not null default '',
  created_at timestamptz not null default now()
);

create table if not exists public.carbon_credits (
  id uuid primary key default gen_random_uuid(),
  project_id uuid not null references public.carbon_projects(id) on delete cascade,
  serial_prefix text not null,
  vintage_year integer not null,
  total_credits double precision not null check (total_credits >= 0),
  available_credits double precision not null check (available_credits >= 0),
  retired_credits double precision not null default 0 check (retired_credits >= 0),
  status text not null default 'issued',
  created_at timestamptz not null default now()
);

create table if not exists public.marketplace_listings (
  id uuid primary key default gen_random_uuid(),
  project_id uuid not null references public.carbon_projects(id) on delete cascade,
  society_id uuid not null references public.societies(id) on delete cascade,
  vintage_year integer not null,
  standard_name text not null,
  available_credits double precision not null check (available_credits >= 0),
  price_per_credit_usd double precision not null check (price_per_credit_usd > 0),
  currency text not null default 'USD',
  status text not null default 'active' check (status in ('active', 'paused', 'sold_out', 'closed', 'frozen', 'removed')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.purchases (
  id uuid primary key default gen_random_uuid(),
  listing_id uuid not null references public.marketplace_listings(id) on delete restrict,
  project_id uuid not null references public.carbon_projects(id) on delete restrict,
  society_id uuid not null references public.societies(id) on delete restrict,
  buyer_id uuid not null references public.users(id) on delete restrict,
  quantity double precision not null check (quantity > 0),
  unit_price_usd double precision not null check (unit_price_usd > 0),
  total_amount_usd double precision not null check (total_amount_usd >= 0),
  status text not null default 'requested' check (status in ('requested', 'approved', 'paid', 'transferred', 'settled', 'retired', 'disputed', 'cancelled', 'failed')),
  invoice_number text not null unique,
  payment_reference text,
  beneficiary_name text not null default '',
  retirement_reason text not null default '',
  dispute_notes text,
  is_demo_data boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.credit_transactions (
  id uuid primary key default gen_random_uuid(),
  purchase_id uuid not null references public.purchases(id) on delete cascade,
  project_id uuid not null references public.carbon_projects(id) on delete cascade,
  from_entity text not null,
  to_buyer_id uuid not null references public.users(id) on delete cascade,
  quantity double precision not null check (quantity > 0),
  tx_type text not null,
  reference_code text not null,
  created_at timestamptz not null default now()
);

create table if not exists public.credit_retirements (
  id uuid primary key default gen_random_uuid(),
  purchase_id uuid not null references public.purchases(id) on delete cascade,
  project_id uuid not null references public.carbon_projects(id) on delete cascade,
  buyer_id uuid not null references public.users(id) on delete cascade,
  quantity double precision not null check (quantity > 0),
  serial_range text not null,
  beneficiary text not null,
  reason text not null default '',
  certificate_code text not null unique,
  retired_at timestamptz not null default now()
);

-- ============================================================================
-- 4. NOTIFICATIONS, DOCUMENTS, COMPLAINTS, CONFIG, REPORTS & AUDIT LOGS
-- ============================================================================

create table if not exists public.notifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references public.users(id) on delete cascade,
  society_id uuid references public.societies(id) on delete cascade,
  title text not null,
  body text not null,
  category text not null default 'general',
  entity_id text,
  is_read boolean not null default false,
  created_at timestamptz not null default now()
);

create table if not exists public.documents (
  id uuid primary key default gen_random_uuid(),
  society_id uuid references public.societies(id) on delete cascade,
  project_id uuid references public.carbon_projects(id) on delete cascade,
  title text not null,
  doc_type text not null default 'general',
  file_url text not null,
  uploaded_by uuid not null references public.users(id) on delete cascade,
  created_at timestamptz not null default now()
);

create table if not exists public.complaints (
  id uuid primary key default gen_random_uuid(),
  society_id uuid not null references public.societies(id) on delete cascade,
  submitted_by uuid not null references public.users(id) on delete cascade,
  tree_id uuid references public.trees(id) on delete set null,
  area_id uuid references public.society_areas(id) on delete set null,
  title text not null,
  description text not null,
  category text not null default 'tree_damage',
  status text not null default 'open' check (status in ('open', 'in_review', 'resolved', 'dismissed')),
  resolution_notes text,
  resolved_by uuid references public.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.growth_rates (
  species_id text primary key references public.species(id) on delete cascade,
  dbh_increment_cm_per_year double precision not null check (dbh_increment_cm_per_year >= 0),
  source text not null default 'Assumption - replace with local forestry data',
  is_assumption boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.settings (
  key text primary key,
  value text not null,
  updated_at timestamptz not null default now()
);

create table if not exists public.reports (
  id uuid primary key default gen_random_uuid(),
  scope text not null check (scope in ('house', 'society', 'platform', 'buyer')),
  scope_id uuid not null,
  generated_at timestamptz not null default now(),
  file_url text not null,
  created_by uuid references public.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.audit_logs (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references public.users(id) on delete set null,
  action text not null,
  entity text not null,
  entity_id text not null,
  details jsonb not null default '{}'::jsonb,
  "timestamp" timestamptz not null default now()
);

-- Demo-data markers. These let a development seeder reset exactly what it
-- created without touching real records. They default to false for all app inserts.
alter table public.users add column if not exists is_demo_data boolean not null default false;
alter table public.societies add column if not exists is_demo_data boolean not null default false;
alter table public.houses add column if not exists is_demo_data boolean not null default false;
alter table public.tree_requests add column if not exists is_demo_data boolean not null default false;
alter table public.tree_inspections add column if not exists is_demo_data boolean not null default false;
alter table public.emission_records add column if not exists is_demo_data boolean not null default false;
alter table public.marketplace_listings add column if not exists is_demo_data boolean not null default false;
alter table public.credit_transactions add column if not exists is_demo_data boolean not null default false;
alter table public.credit_retirements add column if not exists is_demo_data boolean not null default false;
alter table public.notifications add column if not exists is_demo_data boolean not null default false;
alter table public.reports add column if not exists is_demo_data boolean not null default false;

-- ============================================================================
-- 5. INDEXES
-- ============================================================================

create index if not exists idx_users_society_role on public.users(society_id, role);
create index if not exists idx_houses_society on public.houses(society_id);
create index if not exists idx_society_areas_society on public.society_areas(society_id);
create index if not exists idx_trees_house on public.trees(house_id);
create index if not exists idx_trees_society_status on public.trees(society_id, status, verification_status);
create index if not exists idx_tree_requests_society_status on public.tree_requests(society_id, status);
create unique index if not exists idx_trees_one_verified_tree_per_request
  on public.trees (source_request_id)
  where source_request_id is not null;
create index if not exists idx_tree_inspections_tree on public.tree_inspections(tree_id, inspected_at desc);
create index if not exists idx_measurements_tree_measured_at on public.measurements(tree_id, measured_at desc);
create index if not exists idx_carbon_calc_society on public.carbon_calculations(society_id, calculated_at desc);
create index if not exists idx_emissions_society_period on public.emission_records(society_id, period_year, period_month);
create index if not exists idx_projects_society_status on public.carbon_projects(society_id, status);
create index if not exists idx_listings_status_vintage on public.marketplace_listings(status, vintage_year);
create index if not exists idx_purchases_buyer on public.purchases(buyer_id, created_at desc);
create index if not exists idx_notifications_user_society on public.notifications(user_id, society_id, is_read, created_at desc);
create index if not exists idx_complaints_society_status on public.complaints(society_id, status);
create index if not exists idx_audit_logs_entity on public.audit_logs(entity, entity_id);
-- Login / staff-provisioning lookup paths (case-insensitive identifiers).
create index if not exists idx_users_lower_email on public.users (lower(email));
create index if not exists idx_users_lower_username on public.users (lower(username));
create index if not exists idx_users_status_role on public.users (status, role);
create index if not exists idx_societies_upper_invite on public.societies (upper(invite_code));

-- ============================================================================
-- 6. SEED REFERENCE DATA
-- ============================================================================

insert into public.species (id, common_name, local_name, scientific_name, wood_density, source, active)
values
  ('shisham', 'Shisham', 'شیشم', 'Dalbergia sissoo', 0.75, 'Placeholder - replace with GWDD', true),
  ('neem', 'Neem', 'نیم', 'Azadirachta indica', 0.69, 'Placeholder - replace with GWDD', true),
  ('kikar', 'Kikar / Babul', 'کیکر / ببول', 'Vachellia nilotica', 0.75, 'Placeholder - replace with GWDD', true),
  ('eucalyptus', 'Eucalyptus (Sufaida)', 'سفیدہ', 'Eucalyptus camaldulensis', 0.65, 'Placeholder - replace with GWDD', true),
  ('peepal', 'Peepal', 'پیپل', 'Ficus religiosa', 0.50, 'Placeholder - replace with GWDD', true),
  ('mulberry', 'Mulberry (Toot)', 'شہتوت', 'Morus alba', 0.60, 'Placeholder - replace with GWDD', true),
  ('sirin', 'Sirin', 'سرس / سرین', 'Albizia lebbeck', 0.60, 'Placeholder - replace with GWDD', true),
  ('jamun', 'Jamun', 'جامن', 'Syzygium cumini', 0.65, 'Placeholder - replace with GWDD', true),
  ('poplar', 'Poplar', 'پاپلر', 'Populus spp.', 0.40, 'Placeholder - replace with GWDD', true),
  ('mango', 'Mango', 'آم', 'Mangifera indica', 0.59, 'Placeholder - replace with GWDD', true),
  ('banyan', 'Banyan', 'برگد', 'Ficus benghalensis', 0.52, 'Placeholder - replace with GWDD', true),
  ('amaltas', 'Amaltas (Golden Shower)', 'املتاس', 'Cassia fistula', 0.72, 'Placeholder - replace with GWDD', true),
  ('gulmohar', 'Gulmohar', 'گل مہر', 'Delonix regia', 0.56, 'Placeholder - replace with GWDD', true),
  ('kachnar', 'Kachnar', 'کچنار', 'Bauhinia variegata', 0.63, 'Placeholder - replace with GWDD', true),
  ('other', 'Other / Unknown', 'دیگر / نامعلوم', 'N/A', 0.60, 'Default fallback', true)
on conflict (id) do nothing;

insert into public.growth_rates (species_id, dbh_increment_cm_per_year, source, is_assumption)
values
  ('shisham', 0.8, 'Development assumption (0.3-1.5 cm/yr range)', true),
  ('neem', 0.9, 'Development assumption (0.3-1.5 cm/yr range)', true),
  ('kikar', 0.7, 'Development assumption (0.3-1.5 cm/yr range)', true),
  ('eucalyptus', 1.4, 'Development assumption (0.3-1.5 cm/yr range)', true),
  ('peepal', 1.0, 'Development assumption (0.3-1.5 cm/yr range)', true),
  ('mulberry', 0.9, 'Development assumption (0.3-1.5 cm/yr range)', true),
  ('sirin', 0.8, 'Development assumption (0.3-1.5 cm/yr range)', true),
  ('jamun', 0.7, 'Development assumption (0.3-1.5 cm/yr range)', true),
  ('poplar', 1.5, 'Development assumption (0.3-1.5 cm/yr range)', true),
  ('mango', 0.9, 'Development assumption (0.3-1.5 cm/yr range)', true),
  ('banyan', 1.1, 'Development assumption (0.3-1.5 cm/yr range)', true),
  ('amaltas', 0.8, 'Development assumption (0.3-1.5 cm/yr range)', true),
  ('gulmohar', 1.2, 'Development assumption (0.3-1.5 cm/yr range)', true),
  ('kachnar', 0.7, 'Development assumption (0.3-1.5 cm/yr range)', true),
  ('other', 0.6, 'Development assumption (0.3-1.5 cm/yr range)', true)
on conflict (species_id) do nothing;

insert into public.settings (key, value)
values
  ('root_shoot_ratio', '0.24'),
  ('carbon_fraction', '0.47'),
  ('co2_factor', '3.6666666667'),
  ('uncertainty_percent', '20'),
  ('buffer_percent', '20'),
  ('formula_version', 'chave_2014_v1')
on conflict (key) do nothing;

-- ============================================================================
-- 7. HELPER FUNCTIONS FOR RLS & RPCS
-- ============================================================================

create or replace function public.current_user_role()
returns text
language sql
stable
security definer
as $$
  select role from public.users where id = auth.uid();
$$;

create or replace function public.current_user_society_id()
returns uuid
language sql
stable
security definer
as $$
  select society_id from public.users where id = auth.uid();
$$;

create or replace function public.current_user_is_active()
returns boolean
language sql
stable
security definer
as $$
  select coalesce((select status = 'active' from public.users where id = auth.uid()), false);
$$;

create or replace function public.is_house_member(target_house_id uuid)
returns boolean
language sql
stable
security definer
as $$
  select exists (
    select 1 from public.house_members hm
    where hm.house_id = target_house_id and hm.user_id = auth.uid()
  );
$$;

-- Secure invite-code lookup + join RPC
create or replace function public.join_society_by_invite_code(p_invite_code text)
returns setof public.societies
language plpgsql
security definer
as $$
declare
  v_society public.societies%rowtype;
begin
  if not public.current_user_is_active() then
    raise exception 'User account is not active';
  end if;

  select * into v_society
  from public.societies
  where upper(invite_code) = upper(trim(p_invite_code))
    and status = 'approved'
  limit 1;

  if v_society.id is null then
    return;
  end if;

  perform set_config('app.bypass_privilege_check', 'true', true);
  update public.users
  set society_id = v_society.id,
      updated_at = now()
  where id = auth.uid();

  return next v_society;
end;
$$;

create or replace function public.join_society(p_invite_code text)
returns setof public.societies
language sql
security definer
as $$
  select * from public.join_society_by_invite_code(p_invite_code);
$$;

create or replace function public.create_society(
  p_name text,
  p_city text,
  p_country text default 'Pakistan',
  p_invite_code text default null
)
returns public.societies
language plpgsql
security definer
as $$
declare
  v_society public.societies%rowtype;
  v_code text;
begin
  if auth.uid() is null or not public.current_user_is_active() then
    raise exception 'Not authenticated or active';
  end if;

  -- Strict RBAC: only a Super Admin may create a society / assign a Society Admin.
  -- Self-service onboarding must go through the Super Admin approval workflow.
  if public.current_user_role() <> 'super_admin' then
    raise exception 'Only a Super Admin can create a society';
  end if;

  v_code := coalesce(
    nullif(upper(trim(p_invite_code)), ''),
    upper(substr(regexp_replace(p_name, '[^A-Za-z0-9]', '', 'g'), 1, 4))
      || '-' || upper(substr(gen_random_uuid()::text, 1, 4))
  );

  insert into public.societies (name, city, country, invite_code, status)
  values (trim(p_name), trim(p_city), coalesce(nullif(trim(p_country), ''), 'Pakistan'), v_code, 'approved')
  returning * into v_society;

  perform set_config('app.bypass_privilege_check', 'true', true);
  update public.users
  set society_id = v_society.id,
      role = case when role = 'super_admin' then 'super_admin' else 'society_admin' end,
      updated_at = now()
  where id = auth.uid();

  return v_society;
end;
$$;

create or replace function public.create_house(
  p_society_id uuid,
  p_house_no text,
  p_block text default '',
  p_owner_name text default ''
)
returns public.houses
language plpgsql
security definer
as $$
declare
  v_house public.houses%rowtype;
begin
  if auth.uid() is null or not public.current_user_is_active() then
    raise exception 'Not authenticated or active';
  end if;

  if p_society_id is distinct from public.current_user_society_id()
     and public.current_user_role() <> 'super_admin' then
    raise exception 'Not authorized for society';
  end if;

  insert into public.houses (society_id, house_no, block, owner_name)
  values (p_society_id, trim(p_house_no), coalesce(trim(p_block), ''), trim(p_owner_name))
  returning * into v_house;

  insert into public.house_members (house_id, user_id)
  values (v_house.id, auth.uid())
  on conflict do nothing;

  return v_house;
end;
$$;

create or replace function public.society_summary(p_society_id uuid)
returns jsonb
language plpgsql
stable
security definer
as $$
declare
  v_house_count integer;
  v_alive_tree_count integer;
  v_stock_co2e_kg double precision;
  v_emissions_kg double precision;
begin
  if p_society_id is distinct from public.current_user_society_id()
     and public.current_user_role() <> 'super_admin' then
    raise exception 'Not authorized for society';
  end if;

  select count(*) into v_house_count
  from public.houses
  where society_id = p_society_id;

  with latest_valid as (
    select distinct on (m.tree_id)
      m.tree_id,
      m.co2e_kg
    from public.measurements m
    join public.trees t on t.id = m.tree_id
    left join public.houses h on h.id = t.house_id
    where coalesce(t.society_id, h.society_id) = p_society_id
      and t.deleted_at is null
      and t.status = 'alive'
      and m.status = 'approved'
    order by m.tree_id, m.measured_at desc
  )
  select
    (select count(*) from public.trees t
     left join public.houses h on h.id = t.house_id
     where coalesce(t.society_id, h.society_id) = p_society_id
       and t.deleted_at is null and t.status = 'alive'),
    coalesce(sum(lv.co2e_kg), 0)
  into v_alive_tree_count, v_stock_co2e_kg
  from latest_valid lv;

  select coalesce(sum(er.co2e_kg), 0) into v_emissions_kg
  from public.emission_records er
  where er.society_id = p_society_id;

  return jsonb_build_object(
    'society_id', p_society_id,
    'house_count', coalesce(v_house_count, 0),
    'alive_tree_count', coalesce(v_alive_tree_count, 0),
    'stock_co2e_kg', coalesce(v_stock_co2e_kg, 0),
    'stock_co2e_tonnes', coalesce(v_stock_co2e_kg, 0) / 1000.0,
    'annual_emissions_kg', coalesce(v_emissions_kg, 0),
    'annual_emissions_tonnes', coalesce(v_emissions_kg, 0) / 1000.0
  );
end;
$$;

-- Atomic marketplace credit purchase RPC (prevents concurrent over-selling)
create or replace function public.purchase_marketplace_credits(
  p_listing_id uuid,
  p_quantity double precision,
  p_beneficiary_name text default '',
  p_retirement_reason text default ''
)
returns public.purchases
language plpgsql
security definer
as $$
declare
  v_listing public.marketplace_listings%rowtype;
  v_project public.carbon_projects%rowtype;
  v_buyer public.users%rowtype;
  v_purchase public.purchases%rowtype;
  v_invoice text;
  v_now timestamptz := now();
begin
  if auth.uid() is null then
    raise exception 'Not authenticated';
  end if;

  select * into v_buyer from public.users where id = auth.uid();
  if v_buyer.id is null or v_buyer.status <> 'active' then
    raise exception 'User account is suspended or inactive';
  end if;

  if v_buyer.role <> 'carbon_credit_buyer' then
    raise exception 'Only verified buyers can purchase credits';
  end if;

  if not v_buyer.buyer_verified then
    raise exception 'Buyer verification is required before purchasing credits';
  end if;

  if p_quantity is null or p_quantity <= 0 then
    raise exception 'Quantity must be positive';
  end if;

  select * into v_listing
  from public.marketplace_listings
  where id = p_listing_id
  for update;

  if v_listing.id is null or v_listing.status <> 'active' then
    raise exception 'Listing is not available';
  end if;

  select * into v_project
  from public.carbon_projects
  where id = v_listing.project_id
  for update;

  if v_project.id is null or not v_project.is_officially_verified then
    raise exception 'Credits can only be purchased from officially verified projects';
  end if;

  if v_listing.available_credits < p_quantity or v_project.available_credits < p_quantity then
    raise exception 'Insufficient credits available (requested %, available %)', p_quantity, v_listing.available_credits;
  end if;

  v_invoice := 'INV-' || to_char(v_now, 'YYYYMMDD') || '-' || upper(substr(gen_random_uuid()::text, 1, 6));

  update public.marketplace_listings
  set available_credits = available_credits - p_quantity,
      status = case when available_credits - p_quantity <= 0 then 'sold_out' else 'active' end,
      updated_at = v_now
  where id = v_listing.id;

  update public.carbon_projects
  set available_credits = available_credits - p_quantity,
      updated_at = v_now
  where id = v_project.id;

  insert into public.purchases (
    listing_id, project_id, society_id, buyer_id, quantity,
    unit_price_usd, total_amount_usd, status, invoice_number,
    payment_reference, beneficiary_name, retirement_reason, created_at, updated_at
  )
  values (
    v_listing.id, v_project.id, v_listing.society_id, auth.uid(), p_quantity,
    v_listing.price_per_credit_usd, p_quantity * v_listing.price_per_credit_usd,
    'paid', v_invoice, 'PAY-' || upper(substr(gen_random_uuid()::text, 1, 8)),
    coalesce(nullif(trim(p_beneficiary_name), ''), v_buyer.name),
    coalesce(trim(p_retirement_reason), ''), v_now, v_now
  )
  returning * into v_purchase;

  insert into public.credit_transactions (
    purchase_id, project_id, from_entity, to_buyer_id, quantity, tx_type, reference_code, created_at
  )
  values (
    v_purchase.id, v_project.id, 'society:' || v_listing.society_id::text,
    auth.uid(), p_quantity, 'transfer', v_invoice, v_now
  );

  insert into public.audit_logs (user_id, action, entity, entity_id, details, "timestamp")
  values (
    auth.uid(), 'PURCHASE_CREDITS', 'purchase', v_purchase.id::text,
    jsonb_build_object('listing_id', v_listing.id, 'quantity', p_quantity, 'invoice', v_invoice),
    v_now
  );

  return v_purchase;
end;
$$;

-- Separation of duties: only a verified Carbon Credit Buyer may create a
-- purchase. Guards against any RPC/RLS path that forgets the role check.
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

-- ============================================================================
-- 8. ROW-LEVEL SECURITY (RLS) POLICIES
-- ============================================================================

alter table public.roles enable row level security;
alter table public.societies enable row level security;
alter table public.users enable row level security;
alter table public.houses enable row level security;
alter table public.house_members enable row level security;
alter table public.resident_profiles enable row level security;
alter table public.society_areas enable row level security;
alter table public.species enable row level security;
alter table public.trees enable row level security;
alter table public.tree_requests enable row level security;
alter table public.tree_inspections enable row level security;
alter table public.measurements enable row level security;
alter table public.carbon_calculations enable row level security;
alter table public.plantation_campaigns enable row level security;
alter table public.tree_adoptions enable row level security;
alter table public.emission_records enable row level security;
alter table public.carbon_projects enable row level security;
alter table public.project_monitorings enable row level security;
alter table public.verification_records enable row level security;
alter table public.carbon_credits enable row level security;
alter table public.marketplace_listings enable row level security;
alter table public.purchases enable row level security;
alter table public.credit_transactions enable row level security;
alter table public.credit_retirements enable row level security;
alter table public.notifications enable row level security;
alter table public.documents enable row level security;
alter table public.complaints enable row level security;
alter table public.growth_rates enable row level security;
alter table public.settings enable row level security;
alter table public.reports enable row level security;
alter table public.audit_logs enable row level security;

-- Make this file safely re-runnable in development: drop existing public policies
-- before recreating them. Data is never dropped here.
do $$
declare
  p record;
begin
  for p in
    select policyname, tablename
    from pg_policies
    where schemaname = 'public'
  loop
    execute format('drop policy if exists %I on public.%I', p.policyname, p.tablename);
  end loop;
end $$;

create policy "roles_select" on public.roles for select to authenticated using (true);


create policy "societies_select" on public.societies
  for select to authenticated
  using (
    id = (select public.current_user_society_id())
    or status = 'approved'
    or (select public.current_user_role()) = 'super_admin'
  );

create policy "societies_insert" on public.societies
  for insert to authenticated
  with check (public.current_user_is_active());

create policy "societies_update" on public.societies
  for update to authenticated
  using (
    (id = public.current_user_society_id() and public.current_user_role() = 'society_admin' and public.current_user_is_active())
    or public.current_user_role() = 'super_admin'
  );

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

create policy "users_insert_self" on public.users
  for insert to authenticated
  with check (
    id = auth.uid()
    and role in ('resident', 'commercial', 'carbon_credit_buyer')
  );

-- Every Supabase Auth sign-up must get a public.users profile, otherwise the
-- app cannot resolve a role/society after login and staff provisioning leaves
-- orphaned Auth users. This trigger is the single place that guarantees it.
create or replace function public.handle_new_auth_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_role text;
  v_name text;
  v_username text;
  v_buyer_type text;
begin
  v_role := coalesce(new.raw_user_meta_data->>'role', 'resident');
  if v_role not in ('resident', 'commercial', 'carbon_credit_buyer') then
    v_role := 'resident';
  end if;

  v_buyer_type := coalesce(new.raw_user_meta_data->>'buyer_type', 'individual');
  if v_buyer_type not in ('individual', 'company', 'organization') then
    v_buyer_type := 'individual';
  end if;

  v_name := coalesce(
    nullif(trim(new.raw_user_meta_data->>'name'), ''),
    split_part(coalesce(new.email, ''), '@', 1)
  );
  v_username := nullif(trim(new.raw_user_meta_data->>'username'), '');
  if v_username is null then
    v_username := nullif(split_part(coalesce(new.email, ''), '@', 1), '');
  end if;
  if v_username is not null and exists (
    select 1 from public.users
    where lower(username) = lower(v_username) and id <> new.id
  ) then
    v_username := v_username || '_' || substr(new.id::text, 1, 6);
  end if;

  insert into public.users (
    id, username, name, email, phone, role, status, email_verified,
    organization_name, business_type, buyer_type, country, address,
    contact_person
  ) values (
    new.id,
    v_username,
    v_name,
    lower(new.email),
    coalesce(
      nullif(trim(new.raw_user_meta_data->>'phone'), ''),
      new.phone,
      ''
    ),
    v_role,
    'active',
    new.email_confirmed_at is not null,
    coalesce(new.raw_user_meta_data->>'organization_name', ''),
    coalesce(new.raw_user_meta_data->>'business_type', ''),
    v_buyer_type,
    coalesce(nullif(new.raw_user_meta_data->>'country', ''), 'Pakistan'),
    coalesce(new.raw_user_meta_data->>'address', ''),
    coalesce(new.raw_user_meta_data->>'contact_person', '')
  )
  on conflict (id) do nothing;

  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
after insert on auth.users
for each row execute function public.handle_new_auth_user();

create or replace function public.handle_auth_user_confirmed()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  perform set_config('app.bypass_privilege_check', 'true', true);

  update public.users
  set email_verified = new.email_confirmed_at is not null,
      email_reverified_at = case
        when new.email_confirmed_at is not null
          then coalesce(email_reverified_at, now())
        else email_reverified_at
      end,
      updated_at = now()
  where id = new.id;

  perform set_config('app.bypass_privilege_check', 'false', true);
  return new;
end;
$$;

drop trigger if exists on_auth_user_confirmed on auth.users;
create trigger on_auth_user_confirmed
after update of email_confirmed_at on auth.users
for each row execute function public.handle_auth_user_confirmed();

-- Marks the current user's email as verified after a successful email OTP.
-- `amr` proves the current session was created by an OTP, not just a password.
create or replace function public.mark_my_email_verified()
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_otp boolean := false;
  v_amr jsonb;
  v_session_id uuid;
begin
  if auth.uid() is null then
    raise exception 'Not authenticated';
  end if;

  -- Supabase versions differ: `amr` may be a single object or an array.
  v_amr := auth.jwt() -> 'amr';
  if jsonb_typeof(v_amr) = 'array' then
    select exists (
      select 1
      from jsonb_array_elements(v_amr) as e
      where e ->> 'method' = 'otp'
    ) into v_otp;
  elsif jsonb_typeof(v_amr) = 'object' then
    v_otp := (v_amr ->> 'method') = 'otp';
  end if;

  if not v_otp then
    begin
      v_session_id := nullif(auth.jwt() ->> 'session_id', '')::uuid;
    exception when others then
      v_session_id := null;
    end;

    if v_session_id is not null then
      select exists (
        select 1
        from auth.mfa_amr_claims c
        where c.session_id = v_session_id
          and c.authentication_method = 'otp'
      ) into v_otp;
    end if;
  end if;

  if not v_otp then
    raise exception 'Email OTP verification is required before marking the email verified';
  end if;

  perform set_config('app.bypass_privilege_check', 'true', true);

  update public.users
  set email_verified = true,
      email_reverified_at = now(),
      updated_at = now()
  where id = auth.uid();

  if not found then
    raise exception 'User profile not found';
  end if;

  perform set_config('app.bypass_privilege_check', 'false', true);
end;
$$;

revoke all on function public.mark_my_email_verified() from public, anon;
grant execute on function public.mark_my_email_verified() to authenticated;

-- Repair any Auth user that predates the trigger.
insert into public.users (
  id, name, email, phone, role, status, email_verified, buyer_type
)
select
  u.id,
  coalesce(
    nullif(trim(u.raw_user_meta_data->>'name'), ''),
    split_part(coalesce(u.email, ''), '@', 1)
  ),
  lower(u.email),
  coalesce(nullif(trim(u.raw_user_meta_data->>'phone'), ''), u.phone, ''),
  case
    when u.raw_user_meta_data->>'role' in ('resident', 'commercial', 'carbon_credit_buyer')
      then u.raw_user_meta_data->>'role'
    else 'resident'
  end,
  'active',
  u.email_confirmed_at is not null,
  case
    when u.raw_user_meta_data->>'buyer_type' in ('individual', 'company', 'organization')
      then u.raw_user_meta_data->>'buyer_type'
    else 'individual'
  end
from auth.users u
left join public.users p on p.id = u.id
where p.id is null
on conflict (id) do nothing;

create or replace function public.create_staff_account(
  p_user_id uuid,
  p_name text,
  p_email text,
  p_phone text default '',
  p_role text default 'environmental_officer',
  p_society_id uuid default null
)
returns public.users
language plpgsql
security definer
as $$
declare
  v_user public.users%rowtype;
begin
  if public.current_user_role() <> 'super_admin' then
    raise exception 'Only Super Admin can create Society Admin or Environmental Officer accounts';
  end if;
  if p_role not in ('society_admin', 'environmental_officer') then
    raise exception 'Invalid staff role: %', p_role;
  end if;

  insert into public.users (id, name, email, phone, role, society_id, status, email_verified)
  values (p_user_id, trim(p_name), trim(p_email), coalesce(trim(p_phone), ''), p_role, p_society_id, 'active', true)
  on conflict (id) do update
    set name = excluded.name,
        email = excluded.email,
        phone = excluded.phone,
        role = excluded.role,
        society_id = excluded.society_id,
        updated_at = now()
  returning * into v_user;

  return v_user;
end;
$$;

-- Creates a real Supabase Auth user (email + password) for a staff account and
-- its public profile in one transaction. Called only by a Super Admin from the
-- app; the Supabase secret/service-role key is never shipped to the client.
-- This is what makes newly created Society Admin / Environmental Officer
-- accounts able to sign in through Supabase Auth immediately.
create or replace function public.create_staff_account_with_password(
  p_user_id uuid,
  p_name text,
  p_username text,
  p_email text,
  p_phone text,
  p_role text,
  p_society_id uuid,
  p_password text
)
returns public.users
language plpgsql
security definer
set search_path = public, auth, extensions
as $$
declare
  v_user public.users%rowtype;
  v_email text := lower(trim(p_email));
  v_username text := lower(trim(p_username));
  v_instance_id uuid;
begin
  if auth.uid() is null or public.current_user_role() <> 'super_admin' then
    raise exception 'Only Super Admin can create Society Admin or Environmental Officer accounts';
  end if;
  if p_role not in ('society_admin', 'environmental_officer') then
    raise exception 'Invalid staff role: %', p_role;
  end if;
  if p_password is null or length(p_password) < 8 then
    raise exception 'Initial password must be at least 8 characters';
  end if;
  if v_email = '' or v_username = '' or length(trim(p_name)) = 0 then
    raise exception 'Name, username, email and password are required';
  end if;
  if not exists (select 1 from public.societies where id = p_society_id) then
    raise exception 'Society not found';
  end if;
  if exists (
    select 1 from public.users
    where id <> p_user_id
      and (lower(email) = v_email or lower(username) = v_username)
  ) then
    raise exception 'A user with this email or username already exists';
  end if;
  if exists (
    select 1 from auth.users
    where id <> p_user_id and lower(email) = v_email
  ) then
    raise exception 'An auth account with this email already exists';
  end if;
  if exists (
    select 1 from public.users
    where id = p_user_id
      and (lower(email) is distinct from v_email or lower(username) is distinct from v_username)
  ) then
    raise exception 'User id already belongs to another account';
  end if;
  if exists (
    select 1 from auth.users
    where id = p_user_id and lower(email) is distinct from v_email
  ) then
    raise exception 'User id already belongs to another auth account';
  end if;

  select instance_id into v_instance_id
  from auth.users
  where instance_id is not null
  limit 1;
  v_instance_id := coalesce(
    v_instance_id,
    '00000000-0000-0000-0000-000000000000'::uuid
  );

  insert into auth.users (
    id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, created_at, updated_at,
    raw_app_meta_data, raw_user_meta_data,
    confirmation_token, recovery_token, email_change_token_new, email_change,
    email_change_token_current, phone_change, phone_change_token,
    reauthentication_token
  ) values (
    p_user_id,
    v_instance_id,
    'authenticated',
    'authenticated',
    v_email,
    extensions.crypt(p_password, extensions.gen_salt('bf')),
    now(), now(), now(),
    jsonb_build_object('provider', 'email', 'providers', jsonb_build_array('email')),
    jsonb_build_object('name', trim(p_name), 'role', p_role),
    '', '', '', '', '', '', '', ''
  )
  on conflict (id) do update
    set email = excluded.email,
        encrypted_password = excluded.encrypted_password,
        email_confirmed_at = now(),
        updated_at = now(),
        raw_user_meta_data = excluded.raw_user_meta_data;

  insert into auth.identities (
    id, provider_id, user_id, identity_data, provider,
    last_sign_in_at, created_at, updated_at
  ) values (
    gen_random_uuid(),
    p_user_id::text,
    p_user_id,
    jsonb_build_object(
      'sub', p_user_id::text,
      'email', v_email,
      'email_verified', true,
      'phone_verified', false
    ),
    'email',
    now(), now(), now()
  )
  on conflict (provider_id, provider) do update
    set identity_data = excluded.identity_data,
        updated_at = now();

  insert into public.users (
    id, username, name, email, phone, role, society_id,
    status, email_verified, is_demo_data
  ) values (
    p_user_id, v_username, trim(p_name), v_email,
    coalesce(trim(p_phone), ''), p_role, p_society_id,
    'active', true, false
  )
  on conflict (id) do update
    set username = excluded.username,
        name = excluded.name,
        email = excluded.email,
        phone = excluded.phone,
        role = excluded.role,
        society_id = excluded.society_id,
        status = 'active',
        email_verified = true,
        updated_at = now()
  returning * into v_user;

  return v_user;
end;
$$;

revoke all on function public.create_staff_account_with_password(
  uuid, text, text, text, text, text, uuid, text
) from public, anon;
grant execute on function public.create_staff_account_with_password(
  uuid, text, text, text, text, text, uuid, text
) to authenticated;

-- Server-authoritative role / status / buyer-verification changes.
-- The local cache previously accepted these edits and the next sync silently
-- reverted them; this RPC is now the only durable path, with an audit trail.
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

-- Rollback / account deletion used when staff provisioning partially fails or a
-- Super Admin removes an account. Deletes both the Auth identity and profile so
-- no orphaned Auth user is left behind.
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
    return; -- already gone; idempotent rollback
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

create or replace function public.prevent_user_privilege_escalation()
returns trigger
language plpgsql
security definer
as $$
begin
  -- Only an explicit, transaction-local seed flag or a genuine Super Admin may
  -- change privileged columns. Do NOT use current_user here: this function is
  -- SECURITY DEFINER and therefore always runs as its owner (postgres), which
  -- would make the check below a permanent no-op.
  if coalesce(current_setting('app.bypass_privilege_check', true), 'false') = 'true'
     or public.current_user_role() = 'super_admin' then
    return new;
  end if;

  if new.role is distinct from old.role then
    raise exception 'Privilege escalation blocked: users cannot modify their own role';
  end if;
  if new.status is distinct from old.status then
    raise exception 'Privilege escalation blocked: users cannot modify account status';
  end if;
  if new.buyer_verified is distinct from old.buyer_verified then
    raise exception 'Privilege escalation blocked: users cannot self-verify buyer status';
  end if;
  if new.email_verified is distinct from old.email_verified then
    raise exception 'Privilege escalation blocked: email verification is server-controlled';
  end if;
  if new.email_reverified_at is distinct from old.email_reverified_at then
    raise exception 'Privilege escalation blocked: email verification is server-controlled';
  end if;
  if new.society_id is distinct from old.society_id and public.current_user_role() <> 'society_admin' then
    raise exception 'Society reassignment requires an authorized invite code or Super Admin';
  end if;

  return new;
end;
$$;

drop trigger if exists trg_prevent_privilege_escalation on public.users;
create trigger trg_prevent_privilege_escalation
  before update on public.users
  for each row
  execute function public.prevent_user_privilege_escalation();

-- Official verification / registry / issuance columns are governance data:
-- a Society Admin may prepare and submit a project, but only a Super Admin may
-- mark it officially verified, write a registry id, or issue credits.
create or replace function public.prevent_project_verification_escalation()
returns trigger
language plpgsql
security definer
as $$
begin
  if coalesce(current_setting('app.bypass_privilege_check', true), 'false') = 'true'
     or public.current_user_role() = 'super_admin' then
    return new;
  end if;

  if new.is_officially_verified is distinct from old.is_officially_verified then
    raise exception 'Only a Super Admin can mark a carbon project as officially verified';
  end if;
  if new.registry_name is distinct from old.registry_name
     or new.registry_project_id is distinct from old.registry_project_id then
    raise exception 'Registry identifiers can only be edited by a Super Admin';
  end if;
  if new.verified_tonnes is distinct from old.verified_tonnes
     or new.issued_credits is distinct from old.issued_credits then
    raise exception 'Verified tonnage and issued credits can only be set by a Super Admin';
  end if;

  return new;
end;
$$;

drop trigger if exists trg_prevent_project_verification_escalation on public.carbon_projects;
create trigger trg_prevent_project_verification_escalation
  before update on public.carbon_projects
  for each row
  execute function public.prevent_project_verification_escalation();

-- Trees: a resident may edit an unverified tree they own, but only Society Admin,
-- Environmental Officer or Super Admin may transition a tree to 'verified'.
create or replace function public.handle_tree_verification_security()
returns trigger
language plpgsql
security definer
as $$
begin
  if new.verification_status = 'verified'
     and (old.verification_status is distinct from 'verified') then
    if public.current_user_role() not in ('society_admin', 'environmental_officer', 'super_admin')
       and coalesce(current_setting('app.bypass_privilege_check', true), 'false') <> 'true' then
      raise exception 'Only admins or officers can verify trees';
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists trg_tree_verification_security on public.trees;
create trigger trg_tree_verification_security
  before update on public.trees
  for each row
  execute function public.handle_tree_verification_security();

create policy "users_update_self" on public.users
  for update to authenticated
  using (
    id = auth.uid()
    or (society_id = public.current_user_society_id() and public.current_user_role() = 'society_admin')
    or public.current_user_role() = 'super_admin'
  )
  with check (
    id = auth.uid()
    or (
      society_id = public.current_user_society_id()
      and public.current_user_role() = 'society_admin'
      and role in ('resident', 'commercial')
    )
    or public.current_user_role() = 'super_admin'
  );

create policy "houses_select" on public.houses
  for select to authenticated
  using (
    (public.is_house_member(id) and public.current_user_is_active())
    or (
      society_id = public.current_user_society_id()
      and public.current_user_role() in ('society_admin', 'environmental_officer')
      and public.current_user_is_active()
    )
    or public.current_user_role() = 'super_admin'
  );

create policy "houses_insert" on public.houses
  for insert to authenticated
  with check (society_id = public.current_user_society_id() and public.current_user_is_active());

create policy "houses_update" on public.houses
  for update to authenticated
  using (
    public.is_house_member(id)
    or (society_id = public.current_user_society_id() and public.current_user_role() in ('society_admin', 'environmental_officer'))
    or public.current_user_role() = 'super_admin'
  );

create policy "house_members_select" on public.house_members
  for select to authenticated
  using (
    user_id = auth.uid()
    or exists (
      select 1 from public.houses h
      where h.id = house_id
        and h.society_id = public.current_user_society_id()
        and public.current_user_role() in ('society_admin', 'environmental_officer')
    )
    or public.current_user_role() = 'super_admin'
  );

create policy "house_members_insert" on public.house_members
  for insert to authenticated
  with check (
    user_id = auth.uid()
    or exists (
      select 1 from public.houses h
      where h.id = house_id
        and h.society_id = public.current_user_society_id()
        and public.current_user_role() = 'society_admin'
    )
  );

create policy "resident_profiles_rw" on public.resident_profiles
  for all to authenticated
  using (
    user_id = auth.uid()
    or (society_id = public.current_user_society_id() and public.current_user_role() in ('society_admin', 'environmental_officer'))
    or public.current_user_role() = 'super_admin'
  )
  with check (
    user_id = auth.uid()
    or (society_id = public.current_user_society_id() and public.current_user_role() = 'society_admin')
    or public.current_user_role() = 'super_admin'
  );

create policy "society_areas_select" on public.society_areas
  for select to authenticated
  using (society_id = public.current_user_society_id() or public.current_user_role() = 'super_admin');

create policy "society_areas_write" on public.society_areas
  for all to authenticated
  using (
    (society_id = public.current_user_society_id() and public.current_user_role() in ('society_admin', 'environmental_officer'))
    or public.current_user_role() = 'super_admin'
  )
  with check (
    (society_id = public.current_user_society_id() and public.current_user_role() in ('society_admin', 'environmental_officer'))
    or public.current_user_role() = 'super_admin'
  );

create policy "species_select" on public.species for select to authenticated using (true);
create policy "species_write" on public.species
  for all to authenticated
  using (public.current_user_role() in ('society_admin', 'super_admin'))
  with check (public.current_user_role() in ('society_admin', 'super_admin'));

create policy "growth_rates_select" on public.growth_rates for select to authenticated using (true);
create policy "growth_rates_write" on public.growth_rates
  for all to authenticated
  using (public.current_user_role() in ('society_admin', 'super_admin'))
  with check (public.current_user_role() in ('society_admin', 'super_admin'));

create policy "settings_select" on public.settings for select to authenticated using (true);
create policy "settings_write" on public.settings
  for all to authenticated
  using (public.current_user_role() = 'super_admin')
  with check (public.current_user_role() = 'super_admin');

create policy "trees_select" on public.trees
  for select to authenticated
  using (
    (house_id is not null and public.is_house_member(house_id) and public.current_user_is_active())
    or (
      ownership_type = 'public_society'
      and coalesce(society_id, (select h.society_id from public.houses h where h.id = house_id)) = public.current_user_society_id()
      and public.current_user_is_active()
    )
    or (
      coalesce(society_id, (select h.society_id from public.houses h where h.id = house_id)) = public.current_user_society_id()
      and public.current_user_role() in ('society_admin', 'environmental_officer')
      and public.current_user_is_active()
    )
    or public.current_user_role() = 'super_admin'
  );

create policy "trees_insert" on public.trees
  for insert to authenticated
  with check (
    public.current_user_is_active()
    and (
      (
        ownership_type = 'private_resident'
        and house_id is not null
        and public.is_house_member(house_id)
        and verification_status = 'pending_verification'
        and verified_by is null
      )
      or (
        coalesce(society_id, (select h.society_id from public.houses h where h.id = house_id)) = public.current_user_society_id()
        and public.current_user_role() in ('society_admin', 'environmental_officer')
      )
      or public.current_user_role() = 'super_admin'
    )
  );

-- Residents cannot edit verified trees
create policy "trees_update" on public.trees
  for update to authenticated
  using (
    public.current_user_is_active()
    and (
      (public.is_house_member(house_id) and verification_status <> 'verified')
      or (
        coalesce(society_id, (select h.society_id from public.houses h where h.id = house_id)) = public.current_user_society_id()
        and public.current_user_role() in ('society_admin', 'environmental_officer')
      )
      or public.current_user_role() = 'super_admin'
    )
  );

create policy "tree_requests_select" on public.tree_requests
  for select to authenticated
  using (
    requested_by = auth.uid()
    or (society_id = public.current_user_society_id() and public.current_user_role() in ('society_admin', 'environmental_officer'))
    or public.current_user_role() = 'super_admin'
  );

create policy "tree_requests_insert" on public.tree_requests
  for insert to authenticated
  with check (
    society_id = public.current_user_society_id()
    and requested_by = auth.uid()
    and public.current_user_is_active()
  );

create policy "tree_requests_update" on public.tree_requests
  for update to authenticated
  using (
    (requested_by = auth.uid() and status in ('pending', 'needs_info'))
    or (society_id = public.current_user_society_id() and public.current_user_role() in ('society_admin', 'environmental_officer'))
    or public.current_user_role() = 'super_admin'
  );

create policy "tree_inspections_select" on public.tree_inspections
  for select to authenticated
  using (
    exists (
      select 1 from public.trees t
      left join public.houses h on h.id = t.house_id
      where t.id = tree_id
        and (
          (t.house_id is not null and public.is_house_member(t.house_id))
          or (t.ownership_type = 'public_society'
              and coalesce(t.society_id, h.society_id) = public.current_user_society_id())
          or (
            coalesce(t.society_id, h.society_id) = public.current_user_society_id()
            and public.current_user_role() in ('society_admin', 'environmental_officer')
          )
        )
    )
    or public.current_user_role() = 'super_admin'
  );

create policy "tree_inspections_insert" on public.tree_inspections
  for insert to authenticated
  with check (
    (society_id = public.current_user_society_id() and public.current_user_role() in ('society_admin', 'environmental_officer'))
    or public.current_user_role() = 'super_admin'
  );

create policy "measurements_select" on public.measurements
  for select to authenticated
  using (
    exists (
      select 1 from public.trees t
      left join public.houses h on h.id = t.house_id
      where t.id = tree_id
        and (
          (t.house_id is not null and public.is_house_member(t.house_id))
          or (t.ownership_type = 'public_society'
              and coalesce(t.society_id, h.society_id) = public.current_user_society_id())
          or (
            coalesce(t.society_id, h.society_id) = public.current_user_society_id()
            and public.current_user_role() in ('society_admin', 'environmental_officer')
          )
        )
    )
    or public.current_user_role() = 'super_admin'
  );

create policy "measurements_insert" on public.measurements
  for insert to authenticated
  with check (
    public.current_user_is_active()
    and (
      (
        exists (
          select 1 from public.trees t
          where t.id = tree_id
            and t.house_id is not null
            and public.is_house_member(t.house_id)
        )
        and status = 'pending'
        and verified_by is null
        and created_by = auth.uid()
        and submitted_by = auth.uid()
        and photo_url is not null
        and length(btrim(photo_url)) > 0
      )
      or (
        exists (
          select 1 from public.trees t
          left join public.houses h on h.id = t.house_id
          where t.id = tree_id
            and coalesce(t.society_id, h.society_id) = public.current_user_society_id()
            and public.current_user_role() in ('society_admin', 'environmental_officer')
        )
        and created_by = auth.uid()
        and submitted_by = auth.uid()
        and (
          (status = 'approved' and verified_by is not null)
          or status = 'pending'
          or status = 'rejected'
        )
      )
      or public.current_user_role() = 'super_admin'
    )
  );

-- Residents can NEVER update/modify measurements; only officers/admins flag or verify
create policy "measurements_flag_update" on public.measurements
  for update to authenticated
  using (
    exists (
      select 1 from public.trees t
      left join public.houses h on h.id = t.house_id
      where t.id = tree_id
        and coalesce(t.society_id, h.society_id) = public.current_user_society_id()
        and public.current_user_role() in ('society_admin', 'environmental_officer')
    )
    or public.current_user_role() = 'super_admin'
  );

-- Per-tree credit ledger policies
alter table public.tree_credit_ledger enable row level security;

create policy "tree_credit_ledger_select" on public.tree_credit_ledger
  for select to authenticated
  using (
    public.current_user_role() = 'super_admin'
    or exists (
      select 1 from public.trees t
      left join public.houses h on h.id = t.house_id
      where t.id = tree_id
        and (
          public.is_house_member(t.house_id)
          or coalesce(t.society_id, h.society_id) = public.current_user_society_id()
        )
    )
  );

create policy "tree_credit_ledger_write" on public.tree_credit_ledger
  for all to authenticated
  using (
    public.current_user_role() = 'super_admin'
    or exists (
      select 1 from public.trees t
      left join public.houses h on h.id = t.house_id
      where t.id = tree_id
        and coalesce(t.society_id, h.society_id) = public.current_user_society_id()
        and public.current_user_role() in ('society_admin', 'environmental_officer')
    )
  )
  with check (
    public.current_user_role() = 'super_admin'
    or exists (
      select 1 from public.trees t
      left join public.houses h on h.id = t.house_id
      where t.id = tree_id
        and coalesce(t.society_id, h.society_id) = public.current_user_society_id()
        and public.current_user_role() in ('society_admin', 'environmental_officer')
    )
  );

create policy "carbon_calculations_select" on public.carbon_calculations
  for select to authenticated
  using (society_id = public.current_user_society_id() or public.current_user_role() = 'super_admin');

create policy "carbon_calculations_write" on public.carbon_calculations
  for insert to authenticated
  with check (
    (society_id = public.current_user_society_id() and public.current_user_role() in ('society_admin', 'environmental_officer'))
    or public.current_user_role() = 'super_admin'
  );

create policy "campaigns_select" on public.plantation_campaigns
  for select to authenticated
  using (society_id = public.current_user_society_id() or public.current_user_role() = 'super_admin');

create policy "campaigns_write" on public.plantation_campaigns
  for all to authenticated
  using (
    (society_id = public.current_user_society_id() and public.current_user_role() in ('society_admin', 'environmental_officer'))
    or public.current_user_role() = 'super_admin'
  );

create policy "adoptions_select" on public.tree_adoptions
  for select to authenticated
  using (society_id = public.current_user_society_id() or public.current_user_role() = 'super_admin');

create policy "adoptions_insert" on public.tree_adoptions
  for insert to authenticated
  with check (society_id = public.current_user_society_id() and user_id = auth.uid());

create policy "emissions_select" on public.emission_records
  for select to authenticated
  using (society_id = public.current_user_society_id() or public.current_user_role() = 'super_admin');

create policy "emissions_write" on public.emission_records
  for all to authenticated
  using (
    (society_id = public.current_user_society_id() and public.current_user_role() in ('society_admin', 'environmental_officer'))
    or public.current_user_role() = 'super_admin'
  );

create policy "projects_select" on public.carbon_projects
  for select to authenticated
  using (
    society_id = public.current_user_society_id()
    or public.current_user_role() = 'super_admin'
    or (
      public.current_user_role() = 'carbon_credit_buyer'
      and (
        (is_officially_verified = true and status in ('verified', 'listed'))
        or is_demo_data = true
      )
    )
  );

create policy "projects_write" on public.carbon_projects
  for all to authenticated
  using (
    (society_id = public.current_user_society_id() and public.current_user_role() in ('society_admin', 'environmental_officer'))
    or public.current_user_role() = 'super_admin'
  );

create policy "monitorings_select" on public.project_monitorings
  for select to authenticated
  using (society_id = public.current_user_society_id() or public.current_user_role() = 'super_admin');

create policy "monitorings_write" on public.project_monitorings
  for insert to authenticated
  with check (
    (society_id = public.current_user_society_id() and public.current_user_role() in ('society_admin', 'environmental_officer'))
    or public.current_user_role() = 'super_admin'
  );

create policy "verifications_select" on public.verification_records
  for select to authenticated
  using (true);

create policy "verifications_write" on public.verification_records
  for all to authenticated
  using (public.current_user_role() in ('society_admin', 'super_admin'));

create policy "credits_select" on public.carbon_credits
  for select to authenticated
  using (true);

create policy "credits_write" on public.carbon_credits
  for all to authenticated
  using (public.current_user_role() in ('society_admin', 'super_admin'));

create policy "listings_select" on public.marketplace_listings
  for select to authenticated
  using (
    society_id = public.current_user_society_id()
    or public.current_user_role() in ('super_admin', 'carbon_credit_buyer')
  );

create policy "listings_write" on public.marketplace_listings
  for all to authenticated
  using (
    (society_id = public.current_user_society_id() and public.current_user_role() = 'society_admin')
    or public.current_user_role() = 'super_admin'
  );

create policy "purchases_select" on public.purchases
  for select to authenticated
  using (
    buyer_id = auth.uid()
    or (society_id = public.current_user_society_id() and public.current_user_role() = 'society_admin')
    or public.current_user_role() = 'super_admin'
  );

create policy "purchases_update" on public.purchases
  for update to authenticated
  using (
    buyer_id = auth.uid()
    or public.current_user_role() = 'super_admin'
  );

create policy "transactions_select" on public.credit_transactions
  for select to authenticated
  using (
    to_buyer_id = auth.uid()
    or public.current_user_role() in ('society_admin', 'super_admin')
  );

create policy "retirements_select" on public.credit_retirements
  for select to authenticated
  using (
    buyer_id = auth.uid()
    or public.current_user_role() in ('society_admin', 'super_admin')
  );

create policy "retirements_insert" on public.credit_retirements
  for insert to authenticated
  with check (buyer_id = auth.uid() or public.current_user_role() = 'super_admin');

create policy "notifications_select" on public.notifications
  for select to authenticated
  using (
    user_id = auth.uid()
    or (user_id is null and society_id = public.current_user_society_id())
    or public.current_user_role() = 'super_admin'
  );

create policy "notifications_write" on public.notifications
  for all to authenticated
  using (
    user_id = auth.uid()
    or (society_id = public.current_user_society_id() and public.current_user_role() in ('society_admin', 'environmental_officer'))
    or public.current_user_role() = 'super_admin'
  );

create policy "documents_select" on public.documents
  for select to authenticated
  using (
    society_id = public.current_user_society_id()
    or public.current_user_role() = 'super_admin'
    or (
      public.current_user_role() = 'carbon_credit_buyer'
      and project_id is not null
      and doc_type in ('verification_report', 'monitoring_log', 'methodology', 'project_overview')
    )
  );

create policy "documents_write" on public.documents
  for insert to authenticated
  with check (
    (society_id = public.current_user_society_id() and public.current_user_role() in ('society_admin', 'environmental_officer'))
    or public.current_user_role() = 'super_admin'
  );

create policy "complaints_select" on public.complaints
  for select to authenticated
  using (
    submitted_by = auth.uid()
    or (society_id = public.current_user_society_id() and public.current_user_role() in ('society_admin', 'environmental_officer'))
    or public.current_user_role() = 'super_admin'
  );

create policy "complaints_insert" on public.complaints
  for insert to authenticated
  with check (society_id = public.current_user_society_id() and submitted_by = auth.uid());

create policy "complaints_update" on public.complaints
  for update to authenticated
  using (
    (society_id = public.current_user_society_id() and public.current_user_role() in ('society_admin', 'environmental_officer'))
    or public.current_user_role() = 'super_admin'
  );

create policy "reports_select" on public.reports
  for select to authenticated
  using (created_by = auth.uid() or public.current_user_role() in ('society_admin', 'environmental_officer', 'super_admin'));

create policy "reports_insert" on public.reports
  for insert to authenticated
  with check (created_by = auth.uid());

create policy "audit_logs_select" on public.audit_logs
  for select to authenticated
  using (public.current_user_role() in ('society_admin', 'super_admin'));

create policy "audit_logs_insert" on public.audit_logs
  for insert to authenticated
  with check (user_id = auth.uid());

-- ============================================================================
-- 9. TABLE PRIVILEGES
-- ============================================================================
-- RLS policies restrict rows, but the API roles still need table privileges.
-- Grant only to authenticated/service_role; anon gets no data access.
grant usage on schema public to authenticated, service_role;
grant select, insert, update, delete on all tables in schema public to authenticated;
grant all on all tables in schema public to service_role;
grant usage, select on all sequences in schema public to authenticated, service_role;

alter default privileges in schema public
  grant select, insert, update, delete on tables to authenticated;
alter default privileges in schema public
  grant all on tables to service_role;
alter default privileges in schema public
  grant usage, select on sequences to authenticated, service_role;

-- Signup username checks expose availability only, never the matching account.
create or replace function public.is_username_available(p_username text)
returns boolean
language sql stable security definer set search_path = public
as $$
  select trim(coalesce(p_username, '')) ~ '^[A-Za-z0-9._]{3,30}$'
    and not exists (
      select 1 from public.users u
      where lower(u.username) = lower(trim(p_username))
        and (auth.uid() is null or u.id <> auth.uid())
    );
$$;
revoke all on function public.is_username_available(text) from public;
grant execute on function public.is_username_available(text) to anon, authenticated;

-- OAuth users can set their username while completing initial registration.
create or replace function public.set_registration_username(p_username text)
returns void
language plpgsql security definer set search_path = public
as $$
begin
  if auth.uid() is null then raise exception 'Not authenticated'; end if;
  if trim(coalesce(p_username, '')) !~ '^[A-Za-z0-9._]{3,30}$' then
    raise exception 'Invalid username';
  end if;
  if exists (
    select 1 from public.users u
    where lower(u.username) = lower(trim(p_username)) and u.id <> auth.uid()
  ) then raise exception 'That username is already taken'; end if;
  update public.users
    set username = trim(p_username), updated_at = now()
    where id = auth.uid() and registration_completed = false;
  if not found then raise exception 'Registration is already complete'; end if;
end;
$$;
revoke all on function public.set_registration_username(text) from public;
grant execute on function public.set_registration_username(text) to authenticated;

