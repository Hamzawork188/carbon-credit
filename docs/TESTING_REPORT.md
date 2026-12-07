# Testing Report

**Date:** 7 December 2026  
**Project:** Housing Society Carbon Management System (`C:\carbon_credit`)  
**Flutter target:** Windows desktop / web  
**Backend:** Supabase project `zegvgjphmbualvseubwa`

---

## 1. Static analysis

```powershell
flutter analyze
```

Result:

```
Analyzing carbon_credit...
No issues found! (ran in 16.7s)
```

No errors, warnings, or lints.

---

## 2. Automated tests

```powershell
flutter test
```

Result:

```
00:39 +38: All tests passed!
```

**38 / 38 tests passed.**

Coverage areas:

| Test file | What it verifies |
|-----------|------------------|
| `test/core/supabase_config_test.dart` | No hard-coded keys; config comes from `.env` |
| `test/data/carbon_repository_test.dart` | Species/growth/parameter seed; stock and flux roll-up; excluded dead/deleted/flagged trees; report PDF/CSV; unsynced tracking; offline sync |
| `test/data/multi_role_workflows_test.dart` | House approval/rejection, testing-mode CNIC skip, officer inspection, resident locks, cross-society isolation, 11-stage project flow, simulated payments, anti-double-sale, Excel/PDF, local demo seed counts, exact passwords for the five primary accounts |
| `test/domain/carbon_calculator_test.dart` | Chave 2014 reference case, small/large trees, density fallback, swappable model, invalid input, annual flux, modelled fallback, flagged exclusion, credit buffer, DBH/circumference equivalence, height estimation |
| `test/domain/measurement_validator_test.dart` | FR-14 validation: normal tree, boundary values, out-of-range warnings, slenderness, growth/shrinkage warnings, palm/bamboo warnings, blocking errors |
| `test/features/calculator_screen_test.dart` | Calculator screen renders reference values and warnings |
| `test/features/login_screen_test.dart` | Login screen opens in Sign In mode (not Sign Up); offline sign-up still works |
| `test/features/measure_tree_screen_test.dart` | Live preview and FR-14 warning |
| `test/features/staff_login_test.dart` | Staff created by Super Admin can sign in offline with a username, is assigned the correct role/society, and rejects a wrong password; two local accounts that share a username (offline seed + cloud) still resolve to the correct login |
| `test/widget_test.dart` | App boots to login; buyer demo routes directly to marketplace |

### Warnings observed (non-failing)

```
Helvetica-Bold has no Unicode support see https://github.com/DavBfr/dart_pdf/wiki/Fonts-Management
Helvetica has no Unicode support see https://github.com/DavBfr/dart_pdf/wiki/Fonts-Management
```

The PDF service uses Helvetica, which cannot render Urdu/Arabic local species
names. PDFs still build and tests pass; a Unicode-capable font should be added
for production-quality PDFs.

---

## 3. Local demo seed verification

`DemoSeedService.seedAll()` is asserted by
`test/data/multi_role_workflows_test.dart`:

| Item | Count |
|------|------:|
| Societies | 3 |
| Accounts | 51 |
| Houses | 31 |
| Trees | 105 |
| Carbon projects | 6 |

Additional checks in that test:

- `superadmin@carbonplatform.test` exists with role `super_admin`.
- Model Green Society summary has more than 25 alive trees.
- Carbon stock is greater than 500 kg CO₂e.
- Annual emissions are greater than 1,000 kg CO₂e.

The seed is idempotent: calling `seedAll()` again returns the existing counts
instead of duplicating rows.

---

## 4. Cloud schema and seed verification

### 4.1 Schema

`schema.sql` was applied to Supabase and re-applied after the security fixes.
Result:

- 31 public tables
- 66 RLS policies
- 10 species rows
- 5 roles
- 6 settings
- Explicit table grants for `authenticated` and `service_role`

### 4.2 Seed counts

`seed_full_demo.sql` applied successfully and was re-applied a second time to
confirm idempotency. Counts were identical both times:

| Table | Count |
|-------|------:|
| `societies` (demo) | 3 |
| `users` (demo) | 38 |
| `resident_profiles` | 30 |
| `houses` (demo) | 30 |
| `trees` (demo) | 108 |
| `measurements` | 251 |
| `carbon_calculations` | 108 |
| `carbon_projects` (demo) | 6 |
| `marketplace_listings` (demo) | 3 |
| `purchases` (demo) | 6 |
| `emission_records` (demo) | 36 |
| `tree_requests` (demo) | 12 |
| `tree_inspections` (demo) | 36 |
| `plantation_campaigns` | 3 |
| `tree_adoptions` | 12 |
| `notifications` (demo) | 9 |
| `reports` (demo) | 6 |
| `audit_logs` | 9 |

Role distribution:

```
environmental_officer : 3
society_admin         : 3
resident              : 30
super_admin           : 1
carbon_credit_buyer   : 1
```

### 4.3 Per-society carbon totals

| Society | Trees | Verified | Alive | Stock tCO₂e | Annual tCO₂e | Emissions tCO₂e |
|---------|------:|---------:|------:|------------:|-------------:|----------------:|
| Model Green Society | 36 | 24 | 34 | 68.20 | 4.56 | 78.58 |
| Margalla Eco Heights | 36 | 25 | 34 | 84.04 | 5.53 | 75.28 |
| Clifton Canopy Enclave | 36 | 27 | 34 | 104.75 | 5.94 | 68.34 |
| **Total** | **108** | **76** | **102** | **256.99** | **16.03** | **222.20** |

Tree verification mix: 76 verified, 17 pending, 15 rejected, 6 dead/removed.

### 4.4 Cloud pull coverage after login

- **Super Admin** — pulls all visible societies, then loops each society's
  houses, trees, measurements, emissions, projects, listings, requests,
  inspections, campaigns, adoptions, purchases and reports.
- **Society Admin / Officer / Resident** — pulls their own society's core and
  module data, filtered by RLS.
- **Buyer** — pulls global marketplace projects, listings, purchases,
  transactions and retirements, filtered to the buyer's own orders by RLS.

This means a cloud login can populate the dashboards without first loading the
local seed. The local seed remains the recommended zero-network fallback.

---

## 5. Authentication probes

All five primary accounts signed in through the real Supabase Auth password
grant:

| Username | Email | Login | UID |
|----------|-------|:-----:|-----|
| `superadmin` | `superadmin@carbonplatform.test` | OK | `46690758-ad5e-4521-a3b0-d3506c181f07` |
| `admin` | `admin@carbonplatform.test` | OK | `2ecc4bea-694c-499f-8c3d-889ca49eaff9` |
| `officer` | `officer@carbonplatform.test` | OK | `d7d51e59-7c58-4eb9-9599-3e805b2b38d6` |
| `resident` | `resident@carbonplatform.test` | OK | `a60ac489-a841-40af-9f1f-9bc8ece3264c` |
| `buyer` | `buyer@carbonplatform.test` | OK | `403d722e-5aab-4df7-a90a-c890efe26ff3` |

The app resolves usernames to these emails in
`SessionNotifier.resolveDemoEmail`, so presenters can type `superadmin` instead
of the full address.

---

## 6. Row-Level Security probes

These probes used real access tokens and the Supabase REST API.

| Account | Users visible | Houses | Trees | Projects | Listings | Own purchases |
|---------|--------------:|-------:|------:|---------:|---------:|--------------:|
| Super Admin | 38 | 30 | 108 | 6 | 3 | 6 |
| Society Admin | 12 | 10 | 36 | 2 | 1 | 2 |
| Environmental Officer | 12 | 10 | 36 | 2 | 1 | 0 |
| Resident | 1 | 1 | 15 | 2 | 1 | 0 |
| Buyer | 1 | 0 | 0 | 6 | 3 | 6 |

The resident sees public society trees plus trees attached to their own house.
They no longer see other residents' private trees or houses.

### 6.1 Privilege-escalation attempts

| Attempt | Account | HTTP | Result |
|---------|---------|-----:|--------|
| Change own role to `super_admin` | Resident | 400 | Blocked: "users cannot modify their own role" |
| Call `create_society` | Resident | 400 | Blocked: "Only a Super Admin can create a society" |
| Verify a tree | Resident | 200, `[]` | 0 rows updated by RLS; tree unchanged |
| Mark project officially verified | Society Admin | 400 | Blocked: "Only a Super Admin can mark a carbon project as officially verified" |
| Write a registry project ID | Society Admin | 400 | Blocked: "Registry identifiers can only be edited by a Super Admin" |
| Create a staff account | Society Admin | 400 | Blocked: "Only Super Admin can create Society Admin or Environmental Officer accounts" |

> A `200` response with an empty array means the `PATCH` matched no rows because
> the `USING` clause of the update policy rejected them. The data was not
> changed.

### 6.2 Write-path probes

These probes attempted real `POST` writes with real access tokens.

| Attempt | Account | HTTP | Result |
|---------|---------|-----:|--------|
| Insert a measurement on an officer-visible tree | Environmental Officer | 201 | 1 row created; probe row deleted afterwards (251 measurements restored) |
| Insert a measurement on a public society tree | Resident | 403 | `new row violates row-level security policy for table "measurements"` |
| Insert a purchase directly with `status = 'paid'` | Buyer | 403 | `new row violates row-level security policy for table "purchases"` |

Purchases must go through the `purchase_marketplace_credits` RPC, which checks
buyer verification, listing status, available credits, and prevents
double-selling. A buyer cannot forge a paid order by inserting into the table
directly.

### 6.3 Staff provisioning probe

A probe staff account (`probe.staff@carbonplatform.test`) was created through
`create_staff_account_with_password` with a real Super Admin token:

| Step | Result |
|------|--------|
| RPC call | `200`, returned the new `public.users` profile |
| Sign in with the new email + password | `200`, access token issued |
| Read own profile with the new token | `200`, role `society_admin`, correct society |
| Same RPC as Society Admin / Officer / Resident / Buyer | `400` — "Only Super Admin can create Society Admin or Environmental Officer accounts" |

The probe auth user and profile were deleted afterwards. Cloud counts returned to
38 demo users and the 251-measurement dataset.

---

## 7. Fixes confirmed during this test pass

1. **RLS grants** — tables were created without the standard Supabase grants, so
   valid users received `permission denied for table ...`. Explicit grants were
   added for `authenticated` and `service_role`.
2. **Privilege-escalation bypass removed** — the `current_user in
   ('postgres','supabase_admin')` shortcut in the `SECURITY DEFINER` trigger is
   gone.
3. **`create_society` restricted** to Super Admin in both cloud and local code.
4. **Project-verification trigger** added for registry IDs, verified tonnes and
   issued credits.
5. **Tree-verification trigger** added so residents cannot verify trees.
6. **House / tree / measurement / inspection privacy tightened** for residents.
7. **Buyer isolation** verified: 0 houses, 0 trees, own purchases only.
8. **No hard-coded Supabase fallback keys** in `SupabaseConfig`; configuration
   comes from `.env`.
9. **Local demo rows marked synced** so a cloud login cannot push `seed-*` demo
   rows into the Supabase dataset.
10. **Onboarding create-society card** hidden from non-Super-Admins.
11. **Staff creation provisions real cloud auth** — the Super Admin console now calls a Super Admin-only RPC that creates the Supabase Auth user and profile with the same UUID; username or email login resolves correctly for these accounts.
12. **Login screen defaults to Sign In** — previously it opened in Sign Up mode, so existing credentials were sent to `signUp` instead of `signInWithPassword`. The toggle still allows resident/buyer sign-up.
13. **Duplicate username no longer breaks login** — a local offline seed account and its cloud counterpart can share a username. The old `getSingleOrNull()` lookup threw `Bad state: Too many elements`, so the login button silently did nothing. The lookup now returns all matches and sign-in picks the account whose stored password verifies.

---

## 8. Reproducing the results

```powershell
cd C:\carbon_credit
flutter pub get
flutter analyze
flutter test
```

Cloud checks:

```powershell
# Apply schema (re-runnable)
# Run supabase/schema.sql in the Supabase SQL Editor

# Apply the demo dataset (idempotent)
# Run supabase/seed_full_demo.sql in the Supabase SQL Editor
```

Then sign in with the five accounts from
[Demo Accounts](DEMO_ACCOUNTS.md).

---

## 9. Known limitations / remaining work

| Item | Impact | Recommendation |
|------|--------|----------------|
| No automated UI test for cloud login | Cloud auth and pulls are verified via API probes, not widget tests | Add an integration test against a staging project |
| Simulated purchases stay local | Checkout/retirement is a demo and is not pushed to the cloud purchases table; cloud purchases come from the seed | Add a checkout RPC integration if a real payment provider is ever introduced |
| PDF fonts use Helvetica | Urdu/Arabic species names do not render in PDFs | Bundle a Unicode font (e.g. Noto Sans) for PDF output |
| Demo accounts use weak passwords | Not production-safe | Rotate/disable before any real deployment |
| Some demo rows use placeholder photo URLs | Photos are not real tree images | Replace with real field photos for a production inventory |
| Project verification is honest by design | No credits are issued and registry IDs are `DEMO-NOT-REGISTERED-*` | Keep it that way until a real registry workflow exists |

The demo is intentionally honest: it never claims real Verra/Gold Standard
registration, real credit issuance, real payment capture, or real third-party
verification.
