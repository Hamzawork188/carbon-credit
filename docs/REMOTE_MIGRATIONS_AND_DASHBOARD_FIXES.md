# Remote schema sync, username login, Super Admin data, and pools

Date: 2026-12-11

## Symptoms

1. The first sign-in attempt with a username failed with an email/username
   lookup error. A second attempt sometimes worked.
2. A Super Admin saw no societies or users until a Society Admin signed in.
   After that only the Society Admin's society appeared.
3. A carbon pool created in the Super Admin console was not visible or did not
   survive a reload.

## Root causes

### 1. Hosted project was missing the pool and login migrations

The hosted Supabase project had not been migrated. It was missing:

- `public.pools`
- `public.users.pool_id`
- `public.societies.pool_id`
- `public.resolve_login_email(text)`
- the pool RPCs and pool RLS policies
- the workflow hardening columns, triggers, and policies from
  `20261210_security_and_workflow_hardening.sql`

`resolve_login_email` is the safe, anonymous username-to-email lookup used by
the login screen. Without it, a username that was not already cached in the
device database could not be resolved on the first attempt.

### 2. The society fallback was unreachable

`SupabaseSyncService.pullSocieties()` selected `societies.pool_id` and expected
an exception before retrying without that column. However, `_fetchRows()`
swallowed request errors and returned an empty list. The fallback therefore
never ran, so a missing `pool_id` column silently produced **zero societies**.
That is why the Super Admin overview looked empty while a Society Admin login
still added that one society through `pullUserProfileAndSociety()`.

Fix: `_fetchRows()` accepts `throwOnError`, and `pullSocieties()` uses it so the
base-column query actually runs when the pool migration has not been applied.

### 3. Pools were local-only

Pools were created in the local Drift cache and then pushed to `public.pools`.
Because the remote table and its insert policy did not exist, every push failed
silently and the pool never reached the cloud. The pool remained visible only
in that browser's local database.

Fix: apply the pool migration, then let the normal dirty-row push and pool pull
round-trip persist and reload the pool.

## Database changes applied

Applied to the hosted project in this order:

1. `supabase/migrations/pool.sql`
2. `supabase/migrations/20261210_security_and_workflow_hardening.sql`

The hardening migration needed two compatibility fixes before it could run
against the real hosted schema:

- `reports.scope_id` is `uuid`; comparing it with
  `public.current_user_society_id()::text` failed with
  `operator does not exist: uuid = text`. The cast was removed.
- `audit_logs` has no `society_id` column. Its Society Admin policy now scopes
  through the acting user:
  `exists (select 1 from public.users u where u.id = audit_logs.user_id and u.society_id = public.current_user_society_id())`.

Both fixes are in the committed migration, so re-running it is safe and
idempotent.

## Application changes

- `lib/data/sync/supabase_sync_service.dart`
  - Added `throwOnError` to `_fetchRows()`.
  - `pullSocieties()` now retries with base columns when `pool_id` is missing.
- `lib/features/admin/super_admin_dashboard_screen.dart`
  - The console runs one foreground `syncAll()` after the first frame. This
    removes the race where the fire-and-forget login warm-up had not populated
    the cache yet. Existing dirty pools from older sessions are also pushed by
    that sync.
- `test/supabase_migration_test.dart`
  - Guards the pool/login migration dependencies and the two SQL compatibility
    fixes above.

## Verification

- Hosted RPC checks:
  - `resolve_login_email('superadmin')` -> `superadmin@carbonplatform.test`
  - `resolve_login_email('admin')` -> `admin@carbonplatform.test`
  - `resolve_login_email('admin11')` -> `admin11@gmail.com`
- Hosted authenticated checks as Super Admin:
  - 3 societies returned with `pool_id` present.
  - Pool insert, select, and delete succeeded through RLS.
- Fresh browser storage test:
  - First username sign-in (`superadmin` + password) succeeded immediately.
  - Platform Console showed 3 societies, 41 users, and 108 trees without any
    other role signing in.
- Pool round-trip test:
  - Created `TestPoolDec11` in the console.
  - Pool Overview opened immediately with the correct name/region.
  - The pool appeared in the console list after navigating back and after a
    full page reload.
  - The row was present in hosted `public.pools`.
- `flutter analyze --no-pub`: clean.
- `flutter test --no-pub`: 50/50 passed.
- `flutter build web --no-pub`: succeeded.

## Re-applying on another Supabase project

Run these in the SQL Editor (or with the Supabase CLI) in order:

```text
supabase/migrations/pool.sql
supabase/migrations/20261210_security_and_workflow_hardening.sql
supabase/ops/2026-12-07_staff_rollback_and_login_perf.sql
supabase/ops/2026-12-08_signup_profile_trigger.sql
```

A fresh project can use `supabase/schema.sql`, but the hosted project was
migrated incrementally and must not be re-initialized.

## CI deploy workflow fix

The GitHub Actions deploy on `main` failed before any job started with:

```text
Invalid workflow file: .github/workflows/firebase-hosting-merge.yml#L1
(Line: 30, Col: 13): Unrecognized named-value: 'secrets'
```

GitHub does not allow the `secrets` context inside a step-level `if:`. The
workflow now copies the two Supabase values into job-level `env` and the deploy
step checks `env.SUPABASE_URL` / `env.SUPABASE_PUBLISHABLE_KEY` instead. The
build step still receives the same values, so no secret is exposed in logs and
the workflow remains valid YAML for GitHub Actions.

