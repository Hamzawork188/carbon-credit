# Demo Data Guide

> **Everything in this dataset is synthetic demo data.** All carbon projects,
> credits, purchases, retirements, certificates and registry references are
> simulated. Nothing here is a real Verra or Gold Standard project, a real
> verification, a real credit issuance, or a real payment.

---

## 1. Two interchangeable datasets

The project ships an offline-first local dataset and a cloud dataset with the
same narrative. Use whichever is appropriate for the demo.

| | Local (Drift / SQLite) | Cloud (Supabase Postgres) |
|---|---|---|
| Purpose | Zero-network demo, fast reset | Real Auth + RLS + shared data |
| Seeder | `lib/data/seed/demo_seed_service.dart` | `supabase/seed_full_demo.sql` |
| Societies | 3 | 3 |
| Accounts | 51 local accounts | 38 Supabase Auth + profile rows |
| Residents | 31 (30 generated + primary resident) | 30 |
| Houses | 31 | 30 |
| Trees | 105 | 108 |
| Species | 10 Pakistani species | 10 Pakistani species |
| Carbon projects | 6 | 6 |
| Marketplace listings | 3 | 3 |
| Purchases | 1 simulated request | 6 simulated (3 requested, 3 retired) |
| Emission records | 12 | 36 |
| Tree requests | 12 | 12 |
| Inspections | Included per society | 36 |
| Campaigns / adoptions | 3 / included | 3 / 12 |
| Notifications / reports | Per role | 9 / 6 |
| Audit log entries | Included | 9 |

---

## 2. Societies and headline numbers (cloud dataset)

| Society | City | Invite code | Houses | Trees | Verified trees | Alive trees | Carbon stock (tCO₂e) | Annual sequestration (tCO₂e/yr) | Emissions (tCO₂e) |
|---------|------|-------------|-------:|------:|---------------:|------------:|---------------------:|--------------------------------:|------------------:|
| Model Green Society | Lahore | `GREEN-LHR1` | 10 | 36 | 24 | 34 | 68.20 | 4.56 | 78.58 |
| Margalla Eco Heights | Islamabad | `ECOS-ISB2` | 10 | 36 | 25 | 34 | 84.04 | 5.53 | 75.28 |
| Clifton Canopy Enclave | Karachi | `CANP-KHI3` | 10 | 36 | 27 | 34 | 104.75 | 5.94 | 68.34 |
| **Total** | | | **30** | **108** | **76** | **102** | **256.99** | **16.03** | **222.20** |

These distinctions are kept separate throughout the app:

- **Carbon stock** — standing CO₂e stored in living biomass.
- **Annual sequestration** — measured or modelled yearly CO₂e uptake.
- **Gross potential** — project estimate before buffers and uncertainty.
- **Verified removals** — only what an authorised officer has verified.
- **Issued credits** — zero in this demo; no registry issuance occurs.
- **Available / reserved / sold / retired credits** — simulated marketplace
  states only.

---

## 3. Tree dataset

### Cloud (108 trees)

- 36 trees per society: **12 public society trees** (parks / green belts) and
  **24 private resident trees** (linked to houses).
- 76 `verified`, 17 `pending_verification`, 15 `rejected`.
- 102 alive; 6 dead or removed.
- Health mix includes healthy, stressed, diseased and damaged records.
- 251 measurement rows across the trees, including multiple measurement points
  per tree and deliberately flagged/rejected outliers.
- Photo URLs are `placehold.co` placeholders labelled **DEMO**.
- Every tree is tagged `is_demo_data = true` and carries a DEMO note.

### Local (105 trees)

- 35 trees per society, 10 species, public and private ownership.
- Mixed verification states: verified, pending, rejected.
- Dead, removed, damaged and stressed trees are included.
- Multiple measurement dates, flags, and modelled increments.
- Photo URLs and notes are explicitly marked `[DEMO DATA]`.

### Species

| Species ID | Common name | Scientific name | Wood density (g/cm³) |
|------------|-------------|-----------------|---------------------:|
| `neem` | Neem | *Azadirachta indica* | 0.69 |
| `mango` | Mango | *Mangifera indica* | 0.59 |
| `banyan` | Banyan | *Ficus benghalensis* | 0.52 |
| `peepal` | Peepal | *Ficus religiosa* | 0.50 |
| `shisham` | Shisham | *Dalbergia sissoo* | 0.75 |
| `eucalyptus` | Eucalyptus | *Eucalyptus camaldulensis* | 0.65 |
| `jamun` | Jamun | *Syzygium cumini* | 0.65 |
| `amaltas` | Amaltas | *Cassia fistula* | 0.72 |
| `gulmohar` | Gulmohar | *Delonix regia* | 0.56 |
| `kachnar` | Kachnar | *Bauhinia variegata* | 0.63 |

Wood densities are development assumptions and are labelled as replaceable
placeholders in the species reference table.

---

## 4. Carbon methodology

Each measurement is calculated with the same deterministic pipeline as the app
(`CarbonCalculator`), version `chave_2014_v1`:

```
AGB   = 0.0673 × (ρ × DBH² × H)^0.976        (kg above-ground biomass)
BGB   = 0.24 × AGB                            (below-ground biomass)
Biomass = AGB + BGB
Carbon  = 0.47 × Biomass
CO₂e    = Carbon × 3.6666666667
```

Parameters stored with each measurement (`params_json`):

- root-to-shoot ratio: `0.24`
- carbon fraction: `0.47`
- CO₂e conversion factor: `3.6666666667`
- uncertainty: `20%`
- non-permanence buffer: `20%`
- formula version: `chave_2014_v1`

Annual sequestration uses the difference between the latest two valid
measurements normalised to one year. If only one valid measurement exists, the
app uses a modelled species growth increment and marks the value as modelled.
Flagged and rejected measurements are excluded from totals.

These are development assumptions, not a certified methodology. The app does
not claim Verra, Gold Standard, or any other registry approval.

---

## 5. Projects, marketplace, and simulated transactions

- 6 carbon projects: 2 per society. One per society is `under_verification`;
  one is `verified` in the app workflow.
- `is_officially_verified` is **false** for every project. Project titles,
  registry names and registry IDs all include `DEMO` / `NOT-REGISTERED`.
- 3 active marketplace listings with `standard_name` containing
  `DEMO — Simulated marketplace`.
- 6 purchases: 3 `requested` and 3 `retired`, all with
  `payment_reference = 'SIMULATED — no payment was taken'`.
- 3 retirement records with `DEMO-CERT-...` certificate codes. They are not
  valid for real offset claims.
- Credit transaction references start with `DEMO-TX-`.
- No credits are issued against a registry and no money moves.

---

## 6. Applying the cloud dataset

### Prerequisites

1. A Supabase project with `supabase/schema.sql` applied.
2. The 38 demo Auth users created. The primary five are the only accounts needed
   for a normal demo; the supporting accounts are optional.
3. The Supabase SQL Editor, CLI, or a Postgres connection with permission to
   write the `public` schema.

### Apply the schema

Run `supabase/schema.sql` in the SQL Editor. It is re-runnable:

- it creates tables/functions/policies if missing;
- it drops and recreates policies safely;
- it grants table privileges to `authenticated` and `service_role`;
- it seeds reference species, growth rates and settings.

### Apply the demo data

Run `supabase/seed_full_demo.sql` in the SQL Editor.

The script:

- inserts only deterministic demo UUIDs and `@carbonplatform.test` profiles;
- tags rows with `is_demo_data = true` where the column exists;
- uses `on conflict ... do update` so it can be re-run;
- never deletes rows and never truncates tables;
- ends with a summary count query.

Re-running it is idempotent: counts and carbon totals stay the same.

### Verify the cloud dataset

```sql
select
  (select count(*) from public.societies where is_demo_data) as societies,
  (select count(*) from public.users where is_demo_data) as users,
  (select count(*) from public.houses where is_demo_data) as houses,
  (select count(*) from public.trees where is_demo_data) as trees,
  (select count(*) from public.measurements) as measurements,
  (select count(*) from public.carbon_projects where is_demo_data) as projects,
  (select count(*) from public.marketplace_listings where is_demo_data) as listings,
  (select count(*) from public.purchases where is_demo_data) as purchases,
  (select count(*) from public.emission_records where is_demo_data) as emissions;
```

Expected: `3, 38, 30, 108, 251, 6, 3, 6, 36`.

### Pushing live edits to Supabase

When signed in with a cloud account, local edits are written to Drift first and
marked unsynced. Tap **Sync Now** on the Home screen or in Settings to push them
to Supabase. The sync uses the signed-in user's token, so RLS and triggers still
apply. The sync also pulls the latest cloud rows for the user's society (or the
global marketplace for a buyer).

Pushed tables: societies, users, houses, house members, trees, measurements,
tree requests, tree inspections, emissions, carbon projects, plantation
campaigns, tree adoptions, complaints, notifications, reports, audit logs,
species, growth rates and settings.

Marketplace listings can be created locally by a Society Admin, but the
simulated purchase/retirement flow is intentionally local-only: it is a
demonstration, not a payment integration. The cloud seed contains its own
simulated purchases and retirements. Buyers should demo checkout against the
cloud seed data, and the app labels every transaction as simulated.

The local demo seed rows are marked as already synced, so loading the offline
demo dataset never accidentally writes `seed-*` rows into the cloud project.

---

## 7. Local seeding and reset (development only)

### Seed

- Login screen → **Seed Demo Dataset (105+ Trees)**.
- Landing screen → **Load Demo Dataset**.
- These call `DemoSeedService.seedAll()` and are idempotent.

### Reset and reseed

- Login screen → **Reset & Reseed Demo Data**.
- This calls `DemoSeedService.resetAndReseed()`.
- It is guarded by `AppConstants.enableTestingSeed` and `kReleaseMode`. The
  buttons do not work in release builds.

> The local reset deletes local demo tables only. It never touches Supabase.

### Cloud reset

There is intentionally no destructive cloud reset script in the repository.
To reset the cloud demo safely, use a development project and either:

1. re-run `seed_full_demo.sql` (idempotent, non-destructive), or
2. delete only rows with `is_demo_data = true` in a development project after
   taking a backup, respecting foreign-key order.

Never run demo reset or delete statements against a production project.

---

## 8. Suggested demo narrative

1. **Super Admin** — platform KPIs, 3 societies, cross-society totals, audit log.
   Create a society; show that only Super Admin can create staff.
2. **Society Admin** — Model Green Society dashboard, houses pending approval,
   approve/reject a house, view emissions and projects.
3. **Environmental Officer** — inspect a tree, approve a resident tree request,
   record a verified DBH/height measurement, show the updated stock/sequestration.
4. **Resident** — own house and trees, submit a tree request, show that verified
   measurements are read-only and the resident cannot verify trees.
5. **Buyer** — marketplace listings, project metadata, simulated purchase and
   retirement certificate clearly marked DEMO. Show that buyers see no resident
   houses or private trees.

The datasets are designed so each role has something meaningful to show without
creating data live.
