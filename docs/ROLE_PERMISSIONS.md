# Role Permissions Matrix

## Approved Roles (6)
1. **Super Admin (`super_admin`)** — Global platform governance, society/pool creation, staff provisioning, independent verification & registry issuance recording, audit logs, global settings.
2. **Society / Group Admin (`society_admin`)** — Scoped to assigned `society_id`. Manages units (`houses`), resident applications, areas, campaigns, complaints, emissions, projects, eligible credit listings, sales, and society reports. Cannot self-verify projects or issue official credits.
3. **Environmental Officer (`environmental_officer`)** — Scoped to assigned `society_id`. Inspects trees, reviews `tree_requests`, records official measurements & inspections, monitors health, records emissions. **Cannot** approve house ownership (`AuthorizationService.canApproveHouse` + DB trigger).
4. **Resident (`resident`)** — Scoped to assigned `society_id` and approved `house_members`. Submits unit applications (always `pending_verification`), submits `tree_requests` (only for approved units), submits complaints, adopts trees. **Cannot** create verified inventory trees, official measurements, or join arbitrary houses.
5. **Carbon Credit Buyer (`carbon_credit_buyer`)** — Global buyer. Views verified projects & active listings, purchases issued credits (requires `buyer_verified = true`), views own orders/invoices/transactions, retires own credits. **Cannot** view houses, resident profiles, private trees, or internal inspections.
6. **Pool Admin (`pool_admin`)** *(Explicitly approved hierarchical role)* — Scoped to assigned `pool_id`. Strictly **read-only** oversight of pool totals and all Groups / Estates (`societies`) and Units (`houses`) within their pool. Zero write/edit/delete permissions in UI, repository, or Supabase RLS.

## Enforcement Layers
1. **Flutter UI & GoRouter** (`lib/domain/services/authorization_service.dart`, `app_router.dart`, `main_shell.dart`): Route guards redirect unauthorized URLs to `'/'`; navigation tabs, FABs, and edit menus are role-gated.
2. **Repository & Business Logic** (`carbon_repository.dart`, `carbon_repository_workflows.dart`): Server-style role/society checks on every mutation (`createHouse`, `reviewHouseVerification`, `addTree`, `addMeasurement`, `submitTreeRequest`, `reviewTreeRequest`, `verifyAndIssueCredits`, `purchaseCredits`).
3. **Supabase PostgreSQL RLS & Triggers** (`supabase/schema.sql`, `supabase/migrations/pool.sql`, `supabase/migrations/20261210_security_and_workflow_hardening.sql`): Authoritative database boundary in cloud mode.
