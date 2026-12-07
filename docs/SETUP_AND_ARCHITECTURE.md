# Housing Society Carbon Management System — Setup & Architecture Guide

## 1. Overview
A multi-tenant **Housing Society Carbon Management & Verified Credit Marketplace** built with Flutter, Riverpod, Drift (SQLite + WebAssembly IndexedDB), and Supabase (PostgreSQL + RLS + Auth).

## 2. Environment Configuration
1. Create a `.env` file in `c:\carbon_credit\.env` (excluded from Git via `.gitignore`):
   ```env
   SUPABASE_URL=https://zegvgjphmbualvseubwa.supabase.co
   SUPABASE_PUBLISHABLE_KEY=sb_publishable_KIgM20aOqsgsVMyh9miwJw_bMouKJrF
   ```
2. Apply [`supabase/schema.sql`](file:///c:/carbon_credit/supabase/schema.sql) in the Supabase SQL Editor to create all normalized tables, role permissions, house/tree verification constraints, atomic marketplace purchase RPC (`purchase_marketplace_credits`), explicit table grants, and strict Row-Level Security policies.
3. Apply the deterministic demo dataset with [`supabase/seed_full_demo.sql`](file:///c:/carbon_credit/supabase/seed_full_demo.sql) (or load the local equivalent in one tap via `DemoSeedService`). The cloud seed is idempotent and can be re-run safely.

## 3. Account Creation Hierarchy & Roles
| Role | Provisioning Rule | Core Capabilities |
| :--- | :--- | :--- |
| **Super Admin** | Seeded / Platform Admin | Platform KPIs, create/approve/suspend societies, **exclusive creation of Society Admins & Environmental Officers**, buyer verification, marketplace & audit governance |
| **Society Admin** | Created by Super Admin | Manage assigned society, verify/reject resident house registrations, parks/areas, view officers/trees, emissions, carbon projects & reports |
| **Environmental Officer** | Created by Super Admin | Manage public trees & parks, inspect & approve/reject resident tree requests, log verified DBH/height measurements & inspections, record society emissions |
| **Resident** | Public Sign Up + Society Verification | Register house (supports Testing Mode "Skip CNIC for Testing"), submit tree requests, report damaged/dead trees & complaints, adopt trees (blocked from modifying verified calculations) |
| **Carbon Credit Buyer** | Public Sign Up | Register as Individual/Company/Organization, filter verified marketplace projects, simulate payments (`success`/`pending`/`failed`), view invoices, retire credits & issue certificates |

## 4. Database Schema & Migrations
- Local SQLite / WebAssembly database: [`lib/data/local/app_database.dart`](file:///c:/carbon_credit/lib/data/local/app_database.dart) (`schemaVersion = 3` with incremental migrations `from < 2` and `from < 3`).
- PostgreSQL + RLS schema: [`supabase/schema.sql`](file:///c:/carbon_credit/supabase/schema.sql).

## 5. Testing Accounts & Running the App
See [`docs/DEMO_ACCOUNTS.md`](file:///c:/carbon_credit/docs/DEMO_ACCOUNTS.md) for the five primary demo accounts and supporting cloud accounts, and [`docs/DEMO_DATA_GUIDE.md`](file:///c:/carbon_credit/docs/DEMO_DATA_GUIDE.md) for the dataset and reset instructions.

```powershell
flutter pub get
dart run build_runner build --delete-conflicting-outputs
flutter analyze
flutter test
flutter run -d chrome
```
