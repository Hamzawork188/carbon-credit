# Carbon Credit Platform

Flutter app for society tree-carbon measurement, verification, and carbon-credit
marketplace workflows. Offline-first (Drift/SQLite) with optional Supabase
Auth + Postgres sync.

## Features

- Role-based dashboards: Super Admin, Society Admin, Environmental Officer,
  Resident/Owner, Carbon Credit Buyer, and Pool Admin.
- Three-level hierarchy: Unit (house) -> Group / Estate (society) -> Pool,
  with read-only pool oversight and Super Admin pool assignment.
- Tree measurement and carbon calculation, house/area verification workflows,
  campaigns, emissions, projects, and a carbon-credit marketplace.
- Offline demo data plus live Supabase sync (narrow pulls, background warm-up).
- Super Admin staff provisioning through a `SECURITY DEFINER` RPC (no
  service-role key in the Flutter client) with automatic rollback.
- Reusable password field with visibility toggle everywhere.
- Self sign-up creates the Auth user and its `public.users` profile via trigger.

## Setup

1. Install Flutter (stable) and run `flutter pub get`.
2. Copy `.env.example` to `.env` and fill in your Supabase project URL and
   publishable key. Never commit `.env`.
3. Apply the database schema:
   - `supabase/schema.sql` for a fresh project, or
   - the files under `supabase/migrations/` and `supabase/ops/` in date order
     for an existing project.
   - At minimum, existing projects need `pool.sql` and
     `20261210_security_and_workflow_hardening.sql` before username login,
     pools, and the full Super Admin console work.
4. For self sign-up, disable **Authentication → Sign In / Providers →
   Confirm email** in the Supabase dashboard (the app signs users in
   immediately after sign-up).
5. Run:
   ```powershell
   flutter run -d chrome
   ```
   or build web:
   ```powershell
   flutter build web
   ```

## Deployment (GitHub Actions -> Firebase Hosting)

Pushing to `main` runs `.github/workflows/firebase-hosting-merge.yml`. The
workflow builds the web app and deploys `build/web` to the live Firebase
Hosting site when these repository secrets exist:

- `SUPABASE_URL`
- `SUPABASE_PUBLISHABLE_KEY`
- `FIREBASE_SERVICE_ACCOUNT_CARBON_CREDIT_4958E`

If the two Supabase secrets are missing, the workflow still builds but skips
the deploy step. Add them under **GitHub -> Settings -> Secrets and variables
-> Actions** before relying on automatic deploys, or run:

```powershell
flutter build web
firebase deploy --only hosting --project carbon-credit-4958e
```

## Verification

```powershell
flutter analyze --no-pub
flutter test --no-pub
```

Latest results: analyzer clean, 50 tests passing.

## Documentation

- `docs/STAFF_PROVISIONING_AND_LOGIN_PERFORMANCE.md` — staff provisioning,
  password visibility, login timing, sign-up repair, and the seed-society /
  cloud-UUID fix.
- `docs/REMOTE_MIGRATIONS_AND_DASHBOARD_FIXES.md` — hosted migration order,
  username login, Super Admin data refresh, and pool round-trip fixes.

## Security

- The Supabase **secret/service-role** key is never used by the client.
- Staff accounts are created only by a Super Admin through a server-side RPC.
- Row Level Security limits every society to its own data.
