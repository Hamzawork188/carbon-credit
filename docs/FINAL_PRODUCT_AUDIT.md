# Final Product Audit & Security Remediation Summary

## 1. Critical Issues Identified & Remediated
| Area | Issue Found | Remediation Implemented |
| :--- | :--- | :--- |
| **House Membership** | `house_members_insert` allowed `user_id = auth.uid()` for any `house_id`. | Removed self-insertion; `house_members` can only be inserted by `society_admin`, `super_admin`, or `create_house` RPC. |
| **House Approval** | `houses_update` and `reviewHouseVerification` allowed `environmental_officer` to approve houses; `create_house` did not enforce `pending_verification` and lacked duplicate detection. | Restricted house approval strictly to `society_admin` / `super_admin` in Dart & SQL; forced `pending_verification` for residents; added unique partial index `idx_houses_unique_unit_per_society` and Dart duplicate check. |
| **Resident Tree Entry** | `AddEditTreeScreen` called `repo.addTree()` directly and routed to `MeasureTreeScreen`; `trees_insert` & `measurements_insert` allowed resident inserts. | Residents now route through `submitTreeRequest()` (requiring an `approved` unit); `addTree` and `addMeasurement` reject residents; `trees_insert` and `measurements_insert` RLS restricted to staff/admin; idempotent `reviewTreeRequest` prevents duplicate tree creation. |
| **Marketplace & Credits** | `verifications_select` / `credits_select` used `USING (true)`; `verifications_write` / `credits_write` lacked society/role isolation; `purchases_update` allowed `buyer_id = auth.uid()`; `retirements_insert` lacked paid-purchase check. | Scoped `SELECT` policies to society/verified projects; restricted `verification_records` and `carbon_credits` writes to `super_admin`; removed buyer `UPDATE` on `purchases`; enforced paid-purchase ownership on `credit_retirements`; `verifyAndIssueCredits` restricted to `super_admin`. |
| **Notifications & Audit** | `notifications_write` allowed `user_id = auth.uid()` `FOR ALL`; `audit_logs_select` / `reports_select` / `transactions_select` lacked `society_id` isolation. | Restricted `notifications` client updates to `is_read` on own rows; added DB triggers `tr_notify_house_events` and `tr_notify_tree_request_events`; scoped `society_admin` reads to their own `society_id`. |
| **Auth Mode** | Demo accounts and offline local login were enabled in UI. | Disabled `AppConstants.enableTestingSeed`, removed offline/demo login UI from `LoginScreen`, enforced Cloud-only auth. |
| **Hierarchy** | Added 3-level **Unit (`home` \| `factory`) → Group / Estate → Pool** hierarchy and `pool_admin` role. | Implemented `supabase/migrations/pool.sql`, `lib/domain/aggregation.dart`, `PoolDashboardScreen`, and `SuperAdminDashboardScreen` Pool management. |

## 2. Remaining Production Blockers / Limitations
- **Real Payment Gateway Webhook**: Marketplace purchases use an explicitly labelled `SimulatedPaymentOutcome` (`SIM-*`) for demo/testing; a live Stripe/PayFast webhook Edge Function is required before processing real money.
- **Private Storage Signed URLs**: Document uploads store file references/paths; production deployment should configure private Supabase Storage buckets with short-lived signed URLs.
- **SQL Migration Execution**: `supabase/migrations/pool.sql` and `supabase/migrations/20261210_security_and_workflow_hardening.sql` must be applied to the target Supabase project.
