# Tree Growth & Carbon Tracking — Manual Test Checklist

> Feature: per-tree growth tracking, measurement approval, and no-double-count
> credit issuance. All code/database changes are **uncommitted** and **not
> deployed**; this checklist is for the test pass before any push or deploy.

---

## 1. What was built

| Area | Behaviour |
|---|---|
| Tree identity | Permanent tree ID, species, society/unit, optional planting year, owner |
| Measurements | Append-only; a new reading never overwrites an old one |
| Fields | `measured_on`, height (m), girth (cm) → DBH = girth / 3.1416, **mandatory photo**, submitter, status, verifier |
| Status | `pending` → `approved` / `rejected` |
| Formula | AGB = `0.0673 × (ρ × DBH² × H)^0.976`; total = AGB × 1.26; carbon = total × 0.47; CO₂e = carbon × 44/12; ρ defaults to 0.60 |
| Totals | Only **approved** measurements count |
| Growth | Increase = current approved CO₂e − previous approved CO₂e |
| Credits | Only growth above the **highest CO₂e already credited** is issuable (per-tree ledger). When signed in to the cloud, issuance is computed atomically on the server, so two devices cannot credit the same growth twice |
| Drop handling | Any lower DBH, height, or CO₂e forces `pending` and a drop reason for the officer |
| UI | Tree detail shows total CO₂e, change since last reading, growth chart, history with status/photo, pending approve/reject |
| Scope | Residents/commercial: own units only. Society totals: Society Admin / Environmental Officer / Super Admin only |

### Database changes applied (live project `zegvgjphmbualvseubwa`)

- `measurements.status` (`pending`/`approved`/`rejected`) + `submitted_by`, with
  legacy `flag` backfill.
- Append-only trigger `trg_measurements_append_only` (historical values cannot
  be edited; review fields may change).
- `review_tree_measurement(...)` and `issue_tree_credits(...)` RPCs.
- `tree_credit_ledger` table + RLS (no double counting), plus database
  triggers that reject non-increasing or mis-stated credit rows and make
  ledger rows immutable.
- Resident insert policy: own-unit tree, `pending`, photo required.
- `tree-photos` private storage bucket + policies.
- `my_carbon_summary()` / `society_summary()` now filter on `status = 'approved'`.

Migration files:
`supabase/migrations/20261213_phase4_tree_measurement_tracking.sql`,
`...phase4b_measurement_photo_storage.sql`,
`...phase4c_summary_uses_status.sql`.

---

## 2. Automated baseline (run first)

```powershell
flutter analyze          # expect: No issues found
flutter test             # expect: All tests passed (69)
flutter build web        # expect: ✓ Built build\web
```

New tests that must pass:

- `test/domain/tree_carbon_rules_test.dart` — formula, approved-only totals,
  increase, no double counting, drop flagging, staff auto-approval.
- `test/data/tree_measurement_workflow_test.dart` — pending → approve → totals,
  photo requirement, credit idempotency, drop/reject.

---

## 3. Test accounts

Cloud mode (real Supabase Auth):

| Role | Email | Password | Scope |
|---|---|---|---|
| Super Admin | `superadmin@carbonplatform.test` | `superadmin@123` | Whole platform |
| Society Admin | `admin@carbonplatform.test` | `admin@123` | Model Green (Lahore) |
| Environmental Officer | `officer@carbonplatform.test` | `officer@123` | Model Green (Lahore) |
| Resident | `resident@carbonplatform.test` | `resident@123` | House 14-B, Model Green |
| Buyer | `buyer@carbonplatform.test` | `buyer@123` | Marketplace only |

Best pairing for this feature: **resident** (submit) ↔ **officer** (approve).

---

## 4. Manual scenarios

### T1 — Resident submits a reading (pending)

1. Sign in as `resident@carbonplatform.test`.
2. Open **Home → My Units → House 14-B (Block A) → PVT-GRE-013 → Add Measurement**.
   - Seeded baseline for PVT-GRE-013: latest approved CO₂e **484.3 kg**
     (2026-08-07); previous approved **434.8 kg**, so the existing change is
     **+49.5 kg**.
3. Enter girth `94.25`, height `12.0`, attach a photo, tap **Save Measurement**.
4. Open the tree detail again.

**Expected**
- History shows the new row as **Pending** with a camera icon.
- Total CO₂e and change-since-last-reading are **unchanged** (pending never counts).
- A `N pending review` chip is shown.

### T2 — Photo is mandatory

1. As the resident, open Add Measurement.
2. Enter valid girth/height but do **not** add a photo.

**Expected**
- Red text: “A photo is mandatory for every measurement.”
- **Save Measurement** is disabled.
- If the repository is called without a photo programmatically, it throws
  `A photo of the tree is required for every measurement.`

### T3 — Officer approves the reading

1. Sign in as `officer@carbonplatform.test` (or `admin@...`).
2. Open the same tree. Under **Pending Approval**, tap **Approve**.

**Expected**
- Row becomes **Approved**.
- Total CO₂e equals the new reading’s CO₂e.
- Change since last reading shows the increase over the previous approved
  reading (positive, green).
- Growth chart appears once two approved readings exist (PVT-GRE-013 already
  has three).
- There is also a pre-seeded pending reading on **PVT-GRE-033** (2026-07-22,
  272.5 kg) if you want to test Approve/Reject without submitting a new one.

### T4 — First credit issuance, then idempotency

1. Still as the officer, tap **Issue … of new credits** on the tree.
2. Tap the same button again.

**Expected**
- First tap: issues the full approved CO₂e (e.g. 767.1 kg).
- Second tap: “No new growth above the highest credited CO₂e” and issues **0**.
- `tree_credit_ledger` has exactly one row for that tree.
- While online, the amount is computed by the server-side
  `issue_tree_credits` RPC and mirrored locally; repeating the tap from a
  second device still issues **0**.
- If issuance was made offline and the same device later issues again online,
  the server remains authoritative and the stale unsynced local row is
  discarded (no double count). Do not issue offline for the same tree on two
  different devices before they sync.

### T5 — Higher reading credits only the increase

1. Resident submits a larger reading (e.g. girth `110`, height `13.5`) with a photo.
2. Officer approves it.
3. Officer issues credits.

**Expected**
- Total CO₂e updates to the new approved value.
- Change since last reading = new − previous (positive, green).
- Credits issued = **new − highest already credited**, not the whole stock.

### T6 — Value drop is flagged for the officer

1. Resident submits a smaller reading (e.g. girth `95`, height `12.0`) with a photo.

**Expected**
- Row is **Pending**, not auto-approved.
- Reason shown: “Value dropped … DBH …” (or the decreased value).
- Totals stay at the previous approved value until the officer decides.

### T7 — Reject keeps history, never counts

1. Officer taps **Reject**, enters a reason, confirms.

**Expected**
- Row becomes **Rejected** with the reason.
- Totals are unchanged.
- The row remains in history (append-only; nothing is deleted).

### T8 — Drop on a staff reading

1. As the officer, record a reading that is lower than the last approved one.

**Expected**
- It is **not** auto-approved; it is forced to `pending` with a drop reason.
- A different officer/admin can review it.

### T9 — Totals per unit and society

1. As the resident: Home shows **personal** totals across all owned units.
2. As the officer/admin: society dashboard shows **society** aggregate totals.
3. As the buyer or pool admin: society totals are not exposed.

**Expected**
- Resident/commercial totals include only their approved trees.
- Staff totals include all approved trees in their society.
- Buyer/pool admin see no society total.

### T10 — Cross-device consistency

1. Submit a reading on device/browser A as the resident.
2. Sign in on device/browser B as the officer, sync, and approve.
3. Return to A and sync (pull-to-refresh / reopen).

**Expected**
- A shows the same approved status and total.
- No duplicate rows; the measurement exists once.

### T11 — Append-only enforcement (database)

Run in the SQL editor (as a privileged role):

```sql
update public.measurements
set co2e_kg = co2e_kg + 1
where id = (select id from public.measurements limit 1);
```

**Expected**
- Error: `Measurements are append-only: add a new measurement instead of editing history.`
- Updating only `status` / `flag` / `verified_by` is still allowed.

Also verify the credit ledger cannot be double-counted:

```sql
-- Replace with a real tree id that already has a credited row.
begin;
insert into public.tree_credit_ledger
  (tree_id, credited_co2e_kg, cumulative_co2e_kg)
values ('<tree-id>', 200, 200);
insert into public.tree_credit_ledger
  (tree_id, credited_co2e_kg, cumulative_co2e_kg)
values ('<tree-id>', 50, 150);
rollback;
```

**Expected**
- Error: `Credit ledger is non-decreasing: highest credited CO2e is 200 kg.`
- Updating a ledger row’s amount is rejected with `Credit ledger rows are immutable.`

### T12 — Scope and role isolation

- `resident` opening `/tree/<id>/measure` for **another** house’s tree → save
  fails with “You can only measure trees in your own unit.”
- `resident` cannot approve/reject (no Approve/Reject buttons).
- `buyer` and `pool_admin` have no Add Measurement action.
- Officer of Society A cannot review a tree in Society B.

---

## 5. Formula spot-check (reference case)

Inputs: girth **94.25 cm**, height **12.0 m**, ρ **0.60** (species “Other”).

| Quantity | Expected |
|---|---|
| DBH | 30.00 cm |
| AGB | 353.29 kg |
| BGB (26%) | 91.86 kg |
| Total biomass | 445.15 kg |
| Carbon (47%) | 209.22 kg |
| **CO₂e** | **767.14 kg** (0.7671 t) |

Any UI value should match within rounding (±0.1 kg).

---

## 6. Regression checks

- [ ] Login/OTP/forgot-password still work for all five accounts.
- [ ] House application, approval, and re-login visibility still work.
- [ ] Tree request → approval → tree creation still works (internal
      measurement creates without the photo prompt).
- [ ] Advertisement/campaign and adoption/care flows still work.
- [ ] Marketplace purchase still works for the buyer.
- [ ] Logout clears cached operational data; reference lists remain.
- [ ] `pool_admin` is unchanged and still routes to the Pool Overview.

---

## 7. Sign-off

| Check | Result | Notes |
|---|---|---|
| `flutter analyze` | ☐ | |
| `flutter test` | ☐ | 69 expected |
| `flutter build web` | ☐ | |
| T1–T12 passed | ☐ | |
| Formula spot-check | ☐ | |
| Regressions | ☐ | |

> Do **not** push to GitHub or deploy to Firebase until this checklist is
> signed off and the user explicitly asks for it.
