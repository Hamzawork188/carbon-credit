-- Testing & Demo Dataset Seed Script for Supabase PostgreSQL
-- NOTE: TESTING / DEMO ONLY. Disable or clean before production launch.
-- Seeds extra tree species, 3 housing societies, parks/areas, and DEMO carbon projects.
-- Auth accounts (auth.users) should be created via Supabase Auth Admin API or Dashboard
-- using the emails listed in docs/TESTING_AND_ACCOUNTS.md, and linked to public.users.

insert into public.species (id, common_name, local_name, scientific_name, wood_density, source, active)
values
  ('mango', 'Mango', 'آم', 'Mangifera indica', 0.59, 'Demo Forestry GWDD', true),
  ('banyan', 'Banyan', 'برگد', 'Ficus benghalensis', 0.52, 'Demo Forestry GWDD', true),
  ('amaltas', 'Amaltas (Golden Shower)', 'املتاس', 'Cassia fistula', 0.72, 'Demo Forestry GWDD', true),
  ('gulmohar', 'Gulmohar', 'گل مہر', 'Delonix regia', 0.56, 'Demo Forestry GWDD', true),
  ('kachnar', 'Kachnar', 'کچنار', 'Bauhinia variegata', 0.63, 'Demo Forestry GWDD', true)
on conflict (id) do nothing;

insert into public.growth_rates (species_id, dbh_increment_cm_per_year, source, is_assumption)
values
  ('mango', 0.9, 'Development assumption (0.3-1.5 cm/yr range)', true),
  ('banyan', 1.1, 'Development assumption (0.3-1.5 cm/yr range)', true),
  ('amaltas', 0.8, 'Development assumption (0.3-1.5 cm/yr range)', true),
  ('gulmohar', 1.2, 'Development assumption (0.3-1.5 cm/yr range)', true),
  ('kachnar', 0.7, 'Development assumption (0.3-1.5 cm/yr range)', true)
on conflict (species_id) do nothing;

insert into public.societies (id, name, city, country, invite_code, status)
values
  ('11111111-1111-4111-8111-111111111101', 'Model Green Society', 'Lahore', 'Pakistan', 'GREEN-LHR1', 'approved'),
  ('11111111-1111-4111-8111-111111111102', 'Margalla Eco Heights', 'Islamabad', 'Pakistan', 'ECOS-ISB2', 'approved'),
  ('11111111-1111-4111-8111-111111111103', 'Clifton Canopy Enclave', 'Karachi', 'Pakistan', 'CANP-KHI3', 'approved')
on conflict (id) do nothing;

insert into public.society_areas (id, society_id, name, area_type, area_hectares, description)
values
  ('22222222-2222-4222-8222-222222222101', '11111111-1111-4111-8111-111111111101', 'Lahore Central Botanical Park', 'park', 4.2, 'Primary recreational green zone & canopy'),
  ('22222222-2222-4222-8222-222222222102', '11111111-1111-4111-8111-111111111102', 'Islamabad Central Botanical Park', 'park', 4.2, 'Primary recreational green zone & canopy'),
  ('22222222-2222-4222-8222-222222222103', '11111111-1111-4111-8111-111111111103', 'Karachi Central Botanical Park', 'park', 4.2, 'Primary recreational green zone & canopy')
on conflict (id) do nothing;

-- Sample Houses in Model Green Society (Lahore)
insert into public.houses (id, society_id, house_no, block, street_no, property_address, owner_name, ownership_status, verification_status, testing_identity_skipped)
values
  ('33333333-3333-4333-8333-333333333101', '11111111-1111-4111-8111-111111111101', '11-B', 'Sector A', 'Street 1', 'Plot 11, Sector A, Model Green Society', 'Resident 1 (Lahore)', 'owner', 'approved', false),
  ('33333333-3333-4333-8333-333333333102', '11111111-1111-4111-8111-111111111101', '18-C', 'Sector A', 'Street 3', 'Plot 18, Sector A, Model Green Society', 'Resident 8 (Lahore)', 'tenant', 'pending_verification', true),
  ('33333333-3333-4333-8333-333333333103', '11111111-1111-4111-8111-111111111101', '20-A', 'Sector A', 'Street 5', 'Plot 20, Sector A, Model Green Society', 'Resident 10 (Lahore)', 'owner', 'rejected', true)
on conflict (id) do nothing;
