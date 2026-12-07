# Codebase & Schema Audit (`docs/AUDIT.md`)

Generated during **Step A (Audit)** without modifying application code.

---

## 1. Missing Reference Documents (Blockers for Full Spec/Progress Audit)

The following files referenced in the audit instructions were **not found** in `c:\carbon_credit`:

- `.cursor/rules/project.mdc` — Missing (`.cursor/` directory does not exist).
- `docs/SPEC.md` — Missing (`docs/` directory did not exist prior to this audit).
- `docs/PROGRESS.md` — Missing.

Because `docs/SPEC.md`, `docs/PROGRESS.md`, and `.cursor/rules/project.mdc` are absent, a step-by-step `Done` / `Partial` / `Missing` mapping against `PROGRESS.md` and rule compliance check against `project.mdc` cannot be completed until those files are restored or provided.

Below is the observed inventory of the existing `lib/` and `test/` modules for reference:

| Area | Status Observed | Evidence |
| --- | --- | --- |
| App bootstrap, theme, localization (EN/UR), formatters | Implemented | `lib/main.dart`, `lib/core/theme/app_theme.dart`, `lib/core/localization/app_localizations.dart`, `lib/core/utils/formatters.dart`, `lib/core/constants/app_constants.dart` |
| Carbon calculation engine & models | Implemented (under `lib/domain/services/`) | `lib/domain/services/carbon_calculator.dart`, `lib/domain/models/allometric_model.dart`, `lib/domain/models/carbon_calculation.dart`, `lib/domain/models/seed_species.dart`, `lib/domain/models/domain_enums.dart`, `lib/domain/models/tree_summary.dart` |
| Measurement validation | Implemented | `lib/domain/services/measurement_validator.dart` |
| Local SQLite database (Drift) & repository | Implemented | `lib/data/local/app_database.dart`, `lib/data/local/app_database.g.dart`, `lib/data/local/database_connection.dart`, `lib/data/repositories/carbon_repository.dart` |
| Supabase sync service | Partial (see Section 4) | `lib/data/sync/supabase_sync_service.dart`, `lib/core/constants/supabase_config.dart` |
| Auth & Society onboarding | Implemented (local + Supabase email/phone) | `lib/features/auth/login_screen.dart`, `lib/features/society/society_onboarding_screen.dart`, `lib/features/providers/app_providers.dart` |
| Navigation & Shell | Implemented | `lib/features/navigation/app_router.dart`, `lib/features/navigation/main_shell.dart` |
| Home, House, Tree, Measure, Calculator, Dashboard, Info, Settings screens | Implemented | `lib/features/home/home_screen.dart`, `lib/features/house/house_detail_screen.dart`, `lib/features/tree/add_edit_tree_screen.dart`, `lib/features/tree/tree_detail_screen.dart`, `lib/features/measurement/measure_tree_screen.dart`, `lib/features/calculator/calculator_screen.dart`, `lib/features/dashboard/society_dashboard_screen.dart`, `lib/features/reports/estimated_credits_info_screen.dart`, `lib/features/settings/settings_screen.dart`, `lib/features/widgets/carbon_cards.dart` |
| PDF & CSV reports | Implemented (not persisted to `reports` table) | `lib/features/reports/report_service.dart` |

---

## 2. Hard-Coded Values & Env Configuration Issues

1. **Hard-coded Supabase URL & publishable key** in `lib/core/constants/supabase_config.dart`:
   - Line 8: `defaultValue: 'https://zegvgjphmbualvseubwa.supabase.co'` (via `String.fromEnvironment('SUPABASE_URL', ...)`).
   - Line 13: `defaultValue: 'sb_publishable_KIgM20aOqsgsVMyh9miwJw_bMouKJrF'` (via `String.fromEnvironment('SUPABASE_ANON_KEY', ...)`).
   - `.env` does not exist, `.gitignore` has no `.env` entry, and `flutter_dotenv` is not in `pubspec.yaml`.
   - Note: `SupabaseConfig` reads `'SUPABASE_ANON_KEY'`, whereas the requested `.env` key name is `SUPABASE_PUBLISHABLE_KEY`.
2. **Duplicated validation bounds**:
   - `lib/core/constants/app_constants.dart` (lines 17–23) defines `minCircumferenceCm`, `maxCircumferenceCm`, `minHeightM`, `maxHeightM`, `maxHeightToDbhRatio` (with unresolved comment on line 21: `// height_m / dbh_cm > 150? wait: check spec wording carefully!`), `maxPlausibleAnnualDbhGrowthCm`, `maxPlausibleAnnualHeightGrowthM`.
   - `lib/domain/services/measurement_validator.dart` (lines 54–60) re-declares the same 7 constants locally instead of referencing `AppConstants`.
3. **Hard-coded fallback growth rate (`0.6` / `0.8`) and wood density (`0.60`)**:
   - `0.6` / `0.8`: `lib/features/navigation/main_shell.dart` (line 39 hard-codes `dbhIncrementCmPerYear: 0.8` and `growthSource: 'DB'` for all DB species passed to `CalculatorScreen`), `lib/domain/services/carbon_calculator.dart` (lines 155, 210), `lib/data/repositories/carbon_repository.dart` (line 676), `lib/features/dashboard/society_dashboard_screen.dart` (lines 98, 114, 200).
   - `0.60`: `lib/core/constants/app_constants.dart` (line 9), `lib/domain/models/carbon_calculation.dart` (line 9), `lib/features/dashboard/society_dashboard_screen.dart` (lines 134, 199).
4. **Hard-coded English strings**:
   - Most feature screens use literal English strings instead of `AppLocalizations` (`lib/core/localization/app_localizations.dart` covers only 35 keys), so switching to Urdu (`ur`) leaves most UI labels in English.

---

## 3. Carbon Formula Placement Check

The prompt references `lib/domain/carbon_calculator.dart`. In the current repository, the calculator lives at `lib/domain/services/carbon_calculator.dart` (paired with `lib/domain/models/allometric_model.dart` and `lib/domain/models/carbon_calculation.dart`).

- **All biomass / carbon / CO₂e / flux / credit calculations** are centralized in `CarbonCalculator` and `Chave2014AllometricModel` (`AGB = 0.0673 * (rho * DBH^2 * H)^0.976`, `BGB = AGB * 0.24`, `C = Total * 0.47`, `CO2e = C * 44 / 12`).
- For the reference case (`circumferenceCm = 94.25`, `heightM = 12.0`, `woodDensityGPerCm3 = 0.60`), `CarbonCalculator` produces ~`755.03 kg CO2e`, which matches the ~`755 kg` reference value (currently asserted in `test/domain/carbon_calculator_test.dart` line 41 with `closeTo(755.0, 2.0)` instead of `1.5`).
- **Formula text / geometry outside `CarbonCalculator`**:
  - `lib/features/reports/report_service.dart` (lines 108–109): Hard-codes the methodology equation string (`0.24`, `0.47`, `44/12`) in the PDF output rather than reflecting customized `CarbonParameters`.
  - `lib/features/measurement/measure_tree_screen.dart` (lines 423–429): `_HeightAngleDialogState._computedHeight` computes `d * math.tan(rad) + eye` inline inside the UI widget.

---

## 4. Database Calls vs. `supabase/schema.sql`

### 4.1 Requested RPCs (`create_society`, `join_society`, `create_house`, `society_summary`)

- **None of `create_society`, `join_society`, `create_house`, or `society_summary` exist in `supabase/schema.sql`**, and none of those 4 RPC names are called in `lib/`.
- `supabase/schema.sql` (lines 259–283) instead defines **`join_society_by_invite_code(p_invite_code text)`**, which is called by `SupabaseSyncService.lookupAndJoinSocietyRemote` (`lib/data/sync/supabase_sync_service.dart` lines 48–51).
- `create_society`, `join_society`, `create_house`, and `getSocietySummary` are currently implemented as local Drift operations in `lib/data/repositories/carbon_repository.dart`, with raw table upserts/selects in `SupabaseSyncService`.

### 4.2 Table, Column, Sync & RLS Mismatches

1. **`measurements.params_json` dropped during sync**:
   - `supabase/schema.sql` (line 98) defines `params_json jsonb not null default '{}'::jsonb`.
   - `app_database.dart` (line 118) stores `paramsJson` and `CarbonRepository.addMeasurement` populates it, but `SupabaseSyncService.syncAll` omits `params_json` on both push (lines 287–309) and pull (lines 430–458).
2. **`species.is_unsupported_form` missing locally**:
   - `supabase/schema.sql` (line 56) defines `is_unsupported_form boolean not null default false` on `public.species`.
   - `app_database.dart` (`SpeciesTable`, lines 62–76) and `SupabaseSyncService` (lines 316–339) do not include this column.
3. **Tables never pushed or pulled by `SupabaseSyncService.syncAll`**:
   - `species_table` (local edits by admin set `synced = false`, counted by `countUnsyncedChanges()` on line 38, but never pushed).
   - `growth_rates`, `settings`, `reports`, and `audit_logs` are never pushed or pulled (and `house_members` is pushed on lines 242–253 without incrementing `pushed` and never pulled).
4. **`house_members` upsert vs. RLS**:
   - `supabase/schema.sql` defines `house_members_select` and `house_members_insert`, with no `UPDATE` policy. Calling `.upsert(...)` in `SupabaseSyncService` (line 243) on an existing `(house_id, user_id)` pair can fail under RLS on conflict update.
5. **`users.email` / `users.phone` split vs. `emailOrPhone`**:
   - `supabase/schema.sql` (lines 23–24) has separate `email` and `phone` columns; `app_database.dart` (line 25) stores a single `emailOrPhone` string. `syncAll` (lines 186–191) writes any string lacking `@` (including `''`) into `phone`.
6. **`users_update_self` RLS allows self role escalation**:
   - `supabase/schema.sql` (lines 298–300) allows `users` to update their own row without restricting changes to `role` or `society_id`.
7. **Nullable `created_by` in Postgres vs. non-null in Drift**:
   - `supabase/schema.sql` allows `created_by` to be `NULL` (`on delete set null`) on `trees` and `measurements`; `app_database.dart` requires non-null `text()`. `SupabaseSyncService` works around this on pull using `?? authUser.id`.

---

## 5. Bugs & Code Quality Issues

1. **`LoginScreen` offline mode mismatch** (`lib/features/auth/login_screen.dart` lines 176–185): When `hasSupabase == false`, `SegmentedButton.selected` displays `_AuthMode.offlineLocal`, but `_mode` state stays `_AuthMode.cloudEmail`, causing `_submit()` to execute the cloud email path instead of `signInLocal`.
2. **`MainShell` hard-codes species growth rate** (`lib/features/navigation/main_shell.dart` lines 39–40): Passes `dbhIncrementCmPerYear: 0.8` for every species to `CalculatorScreen` instead of loading `growth_rates` from the repository.
3. **Silent exception swallowing in sync** (`lib/data/sync/supabase_sync_service.dart` lines 72, 127): `lookupAndJoinSocietyRemote` and `pullUserProfileAndSociety` catch all errors with `catch (_) {}`, hiding network/RLS/RPC failures.
4. **Undisposed `TextEditingController`s**:
   - `lib/features/home/home_screen.dart` (lines 19–21): `houseNoCtrl`, `blockCtrl`, `ownerCtrl` in `_showAddHouseDialog`.
   - `lib/features/dashboard/society_dashboard_screen.dart` (lines 138–143): 6 controllers in `_editSingleSpeciesDialog`.
   - `lib/features/settings/settings_screen.dart` (line 23): `ctrl` in `_editSettingDialog`.
5. **Client-side role switcher in Settings** (`lib/features/settings/settings_screen.dart` lines 78–90): Any user can switch their own role to `Society Admin` or `Super Admin` from Settings.
6. **`reports` table unused**: Defined in `app_database.dart` and `supabase/schema.sql`, but `ReportService` exports are never logged/saved to `reports`.
7. **PDF Unicode font warnings**: `ReportService` uses default `Helvetica`, emitting `Helvetica has no Unicode support` warnings (e.g., for `CO₂e` or Urdu text) when generating PDFs.

---

## 6. Tool Verification Results (Baseline)

- **`flutter analyze`**:
  - Command: `flutter analyze`
  - Exit code: `0`
  - Output: `No issues found! (ran in 70.9s)`
- **`flutter test`**:
  - Command: `flutter test`
  - Exit code: `0`
  - Output: `00:16 +22: All tests passed!` (covering `test/data/carbon_repository_test.dart`, `test/domain/carbon_calculator_test.dart`, `test/domain/measurement_validator_test.dart`, `test/features/calculator_screen_test.dart`, `test/features/measure_tree_screen_test.dart`, `test/widget_test.dart`).
