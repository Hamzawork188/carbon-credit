# Role Permissions & Security Model

The system has five roles and enforces permissions twice:

1. **Application layer** — Riverpod session state and repository methods reject
   unauthorised actions and throw `StateError`/`ArgumentError`.
2. **Database layer** — Supabase Row-Level Security (RLS), triggers and
   `SECURITY DEFINER` RPCs are the source of truth for cloud data.

A user cannot gain a higher role by editing their own profile, creating a
society, or calling a client-side method.

---

## 1. Permission matrix

Legend: ✅ allowed  •  ⛔ denied  •  ◐ allowed only for the same society

| Capability | Super Admin | Society Admin | Environmental Officer | Resident | Buyer |
|------------|:-----------:|:-------------:|:---------------------:|:--------:|:-----:|
| View platform-wide KPIs / audit log | ✅ | ⛔ | ⛔ | ⛔ | ⛔ |
| Create a society | ✅ | ⛔ | ⛔ | ⛔ | ⛔ |
| Create Society Admin / Officer | ✅ | ⛔ | ⛔ | ⛔ | ⛔ |
| Suspend / delete accounts | ✅ | ⛔ | ⛔ | ⛔ | ⛔ |
| Verify a buyer account | ✅ | ◐ | ⛔ | ⛔ | ⛔ |
| View society dashboard | ✅ | ◐ | ◐ | ◐ | ⛔ |
| Approve / reject houses | ✅ | ◐ | ⛔ | ⛔ | ⛔ |
| Resubmit own house application | ⛔ | ⛔ | ⛔ | ✅ | ⛔ |
| Create / edit society areas | ✅ | ◐ | ◐ | ⛔ | ⛔ |
| Register a public tree | ✅ | ◐ | ◐ | ⛔ | ⛔ |
| Register a private tree | ✅ | ◐ | ◐ | ✅ (own house) | ⛔ |
| Submit a tree request | ⛔ | ⛔ | ⛔ | ✅ | ⛔ |
| Approve / reject a tree request | ✅ | ◐ | ◐ | ⛔ | ⛔ |
| Verify a tree | ✅ | ◐ | ◐ | ⛔ | ⛔ |
| Log an inspection | ✅ | ◐ | ◐ | ⛔ | ⛔ |
| Record a verified measurement | ✅ | ◐ | ◐ | ⛔ | ⛔ |
| Read own / household trees | ✅ | ✅ | ✅ | ✅ | ⛔ |
| Read public society trees | ✅ | ✅ | ✅ | ✅ | ⛔ |
| Read another resident's private tree | ✅ | ◐ | ◐ | ⛔ | ⛔ |
| Read another resident's private measurements | ✅ | ◐ | ◐ | ⛔ | ⛔ |
| Record / edit emissions | ✅ | ◐ | ◐ | ⛔ | ⛔ |
| Create / edit carbon projects | ✅ | ◐ | ⛔ | ⛔ | ⛔ |
| Mark a project "officially verified" | ✅ (real registry only) | ⛔ | ⛔ | ⛔ | ⛔ |
| Write registry IDs / issued credits | ✅ (Super Admin only) | ⛔ | ⛔ | ⛔ | ⛔ |
| List credits on the marketplace | ✅ | ◐ | ⛔ | ⛔ | ⛔ |
| Browse marketplace listings | ✅ | ◐ | ◐ | ⛔ | ✅ |
| Purchase credits | ⛔ | ⛔ | ⛔ | ⛔ | ✅ (verified buyer) |
| Retire own purchased credits | ⛔ | ⛔ | ⛔ | ⛔ | ✅ (own purchases) |
| View invoices / retirement certificates | ✅ | ◐ | ⛔ | ⛔ | ✅ (own) |
| Generate society / platform reports | ✅ | ◐ | ◐ | ⛔ | ⛔ |
| Submit a complaint | ⛔ | ⛔ | ⛔ | ✅ | ⛔ |

`◐` means the action is limited to the user's own society. Cross-society reads
and writes are denied.

---

## 2. Provisioning rules

| Account type | Who creates it | Notes |
|--------------|----------------|-------|
| Super Admin | Seeded / platform owner | Only one in the demo dataset |
| Society Admin | **Super Admin only** | Created with username, email, password, society. In cloud mode this creates a real Supabase Auth user through the `create_staff_account_with_password` RPC. |
| Environmental Officer | **Super Admin only** | Same flow as Society Admin. |
| Resident | Public self-registration | Must join a society and get the house approved |
| Carbon Credit Buyer | Public self-registration | Must complete buyer verification before purchase |

Self-registration is blocked for `society_admin`, `environmental_officer` and
`super_admin` in `UserRole.canPublicSelfRegister` and in the Supabase RPCs.

The staff-creation RPC is `SECURITY DEFINER`, but it first checks
`public.current_user_role() = 'super_admin'` and rejects every other role. It
inserts into `auth.users` with `extensions.crypt(password, gen_salt('bf'))`,
adds the email identity, and upserts the `public.users` profile with the same
UUID. The Flutter client never receives the service-role key.

---

## 3. Cloud enforcement (Supabase)

### 3.1 Privilege-escalation trigger

`public.prevent_user_privilege_escalation()` blocks any user from changing their
own `role`, `society_id`, `status` or verification flags. The original schema
contained a critical bypass:

```sql
-- REMOVED: SECURITY DEFINER made this condition true for every API call
if current_user in ('postgres', 'supabase_admin') then
  return new;
end if;
```

That bypass has been deleted. Every authenticated update is now checked against
the caller's actual role and the `auth.uid()`.

### 3.2 Society creation

`public.create_society(...)` now begins with:

```sql
if public.current_user_role() <> 'super_admin' then
  raise exception 'Only a Super Admin can create a society';
end if;
```

A resident can no longer create a society and be promoted to Society Admin.

### 3.3 Project verification

`public.prevent_project_verification_escalation()` is a `BEFORE UPDATE` trigger
on `carbon_projects`. It rejects any change to:

- `is_officially_verified`
- `registry_name`
- `registry_project_id`
- `verified_tonnes`
- `issued_credits`

unless the caller is a Super Admin. A Society Admin cannot mark a demo project
as "officially verified" or write a fake Verra/Gold Standard ID.

### 3.4 Tree verification

`public.handle_tree_verification_security()` is a `BEFORE UPDATE` trigger on
`trees`. Residents cannot change:

- `verification_status`
- `verified_by`
- core verified metadata (`species_id`, `planted_year`, `label`,
  `ownership_type`, `house_id`, `area_id`)

They must submit a tree request or complaint instead.

### 3.5 House and measurement privacy

After the hardening pass:

- `houses_select` — a resident sees only houses they are a member of. Admins and
  officers see houses in their own society. Super Admin sees everything.
- `trees_select` — a resident sees public society trees and trees attached to
  their own house. Other residents' private trees are hidden.
- `measurements_select` — a resident sees measurements for public society trees
  and their own house trees only.
- `tree_inspections_select` — the same public/own-house rule; other residents'
  private inspection details are hidden.
- `tree_requests_select` — residents see only their own requests; staff see the
  society's requests.
- `users` — a resident sees only their own profile; staff see their society.

### 3.6 Marketplace privacy

- Buyers can read demo project metadata and active listings so the marketplace
  works.
- Buyers cannot read `houses`, `house_members`, private `trees`, private
  `measurements` or resident profiles. The RBAC probe confirms **0 houses and 0
  trees** for the buyer account.
- Buyers can read only their own purchases, transactions, retirements and
  notifications.

### 3.7 Table privileges

RLS policies restrict rows, but PostgreSQL also requires table privileges. The
schema now grants:

```sql
grant select, insert, update, delete on all tables in schema public to authenticated;
grant all on all tables in schema public to service_role;
```

This is why an earlier build returned `permission denied for table users` even
for a valid Super Admin. The grants are now applied and re-runnable.

---

## 4. Local enforcement (offline demo)

The local Drift database is the source of truth while offline. The following
rules are enforced in repository code, not only in the UI:

| Rule | Location |
|------|----------|
| Only Super Admin creates a society | `CarbonRepository.createSociety` |
| Only Super Admin creates Society Admin / Officer | `CarbonRepositoryWorkflows.createStaffAccountBySuperAdmin` |
| Only Society Admin / Super Admin approves houses | `reviewHouseVerification` |
| Only Officer / Admin reviews tree requests | `reviewTreeRequest` |
| Only Officer / Admin logs official inspections | `logTreeInspection` |
| Residents' new trees are forced to `pending_verification` | `addTree` |
| Residents cannot edit verified tree metadata | `updateTree` |
| Buyers must be verified before purchase | `purchaseCredits` |
| Anti-double-sale and credit balance checks | `purchaseCredits` |
| Own-purchase-only retirement | `retirePurchasedCredits` |
| Demo seed/reset disabled in release | `AppConstants.enableTestingSeed` + `kReleaseMode` |

The Society onboarding screen only shows the **Create a New Society** card to a
Super Admin. Residents and buyers see join/apply controls only.

---

## 5. Attack scenarios tested against Supabase

These were executed with real Supabase Auth tokens through the REST API, not by
calling Dart methods.

| Scenario | Account | Result |
|----------|---------|--------|
| `PATCH users { role: 'super_admin' }` on self | Resident | **Blocked** — "Privilege escalation blocked: users cannot modify their own role" |
| Call `create_society` | Resident | **Blocked** — "Only a Super Admin can create a society" |
| `PATCH trees { verification_status: 'verified' }` | Resident | **Blocked** — 0 rows updated by RLS |
| `PATCH carbon_projects { is_officially_verified: true }` | Society Admin | **Blocked** — "Only a Super Admin can mark a carbon project as officially verified" |
| `PATCH carbon_projects { registry_project_id: 'FAKE-VERRA-ID' }` | Society Admin | **Blocked** — "Registry identifiers can only be edited by a Super Admin" |
| Call `create_staff_account` for another society | Society Admin | **Blocked** — "Only Super Admin can create Society Admin or Environmental Officer accounts" |
| Read `houses` | Buyer | **0 rows** |
| Read `trees` | Buyer | **0 rows** |
| Read `users` | Buyer | **1 row** (own profile only) |
| Read neighbouring private houses | Resident | **1 row** (own house only) |
| Read society trees | Resident | Public trees + own house trees only |

Full results are in [Testing Report](TESTING_REPORT.md).

---

## 6. Residual limitations

- The local Drift database is a client-side store. A determined user with
  physical access to an unencrypted device could edit the SQLite file directly.
  Cloud mode with RLS is the authoritative security boundary.
- RLS is only as strong as the policies on every table. New tables must add
  policies and grants together.
- The demo accounts use weak passwords by design. They must never be used for a
  real deployment.
- `service_role` and the Supabase secret key are not used by the app. If a
  future integration needs them, they belong in a server-side function, never in
  Flutter.
