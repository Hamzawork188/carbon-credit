# Testing Accounts & Seed Dataset

> **TESTING ONLY.** Do not enable `AppConstants.enableTestingSeed` or retain
> `@carbonplatform.test` accounts in a production deployment.

This page is a quick reference. The full documentation is:

- [Demo Accounts](DEMO_ACCOUNTS.md)
- [Demo Data Guide](DEMO_DATA_GUIDE.md)
- [Role Permissions](ROLE_PERMISSIONS.md)
- [Testing Report](TESTING_REPORT.md)

---

## 1. Five primary demo accounts

| Role | Username | Email | Password |
|------|----------|-------|----------|
| Super Admin | `superadmin` | `superadmin@carbonplatform.test` | `superadmin@123` |
| Society Admin | `admin` | `admin@carbonplatform.test` | `admin@123` |
| Environmental Officer | `officer` | `officer@carbonplatform.test` | `officer@123` |
| Resident | `resident` | `resident@carbonplatform.test` | `resident@123` |
| Carbon Credit Buyer | `buyer` | `buyer@carbonplatform.test` | `buyer@123` |

These work in **Cloud Email** mode (real Supabase Auth) and in **Offline**
mode after the local demo dataset has been loaded.

The app maps the five usernames to their demo emails automatically, so the
presenter can type `superadmin` rather than the full address.

---

## 2. Loading the local demo dataset

1. Open the login screen.
2. Tap **Seed Demo Dataset (105+ Trees)**.
3. Optionally switch to **Offline** and sign in with a primary account, or use
   the one-tap role buttons.

The local `DemoSeedService` creates, idempotently:

- 3 societies: Model Green Society (Lahore), Margalla Eco Heights (Islamabad),
  Clifton Canopy Enclave (Karachi)
- 3 societies with invite codes `GREEN-LHR1`, `ECOS-ISB2`, `CANP-KHI3`
- 51 local accounts across all roles
- 31 houses with approved, pending and rejected states
- 105 trees across 10 Pakistani species
- public and private ownership, verified/pending/rejected states
- dead, removed, damaged and stressed trees
- measurement history with flags and outliers
- 6 carbon projects marked `[DEMO DATA]`
- 3 marketplace listings
- a simulated purchase request (not paid)
- emissions, campaigns, requests, inspections, notifications, reports and
  audit logs

Tap **Reset & Reseed Demo Data** to clear local demo tables and recreate them.
This is disabled in release builds.

---

## 3. Loading the cloud dataset

1. Apply [`supabase/schema.sql`](../supabase/schema.sql) in the Supabase SQL
   Editor.
2. Apply [`supabase/seed_full_demo.sql`](../supabase/seed_full_demo.sql).
3. Sign in with a primary account in **Cloud Email** mode.

The cloud dataset contains 3 societies, 38 demo users, 30 houses, 108 trees,
251 measurements, 6 projects, 3 listings, 6 simulated purchases, 36 emission
records and the supporting workflow tables. It is deterministic and
idempotent. See [Demo Data Guide](DEMO_DATA_GUIDE.md) for the full counts.

The supporting society staff and resident accounts, plus their passwords, are
listed in [Demo Accounts](DEMO_ACCOUNTS.md).

---

## 4. Security notes

- Public self-registration is restricted to **Resident** and **Carbon Credit
  Buyer**.
- Only a **Super Admin** can create a society, Society Admin, or Environmental
  Officer.
- Only a Super Admin can mark a project officially verified or write registry
  identifiers.
- Residents cannot verify trees or modify verified measurements.
- Buyers cannot read houses, private trees or private measurements.
- The Supabase secret/service-role key is never used in the Flutter app. Only
  the publishable key is read from `.env`.
