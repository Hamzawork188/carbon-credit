# Testing Report

## Automated Checks Executed
1. **Static Analysis (`flutter analyze`)**:
   - Result: **Passed (0 issues)**
2. **Full Automated Test Suite (`flutter test`)**:
   - Result: **47 / 47 tests passed**
   - Suites covered:
     - `test/core/supabase_config_test.dart` (2 tests)
     - `test/data/carbon_repository_test.dart` (2 tests)
     - `test/data/multi_role_workflows_test.dart` (6 tests: house verification, tree requests/inspection, cross-society isolation, marketplace/anti-double-sale, demo seed schema)
     - `test/domain/aggregation_test.dart` (3 tests: Unit, Group/Estate, Pool aggregation & buffered credits)
     - `test/domain/carbon_calculator_test.dart` (12 tests)
     - `test/domain/measurement_validator_test.dart` (7 tests)
     - `test/domain/security_and_workflows_test.dart` (3 tests: `AuthorizationService` role/route boundaries, forced-pending house & duplicate unit blocking, officer house-approval rejection, pending-house tree-request blocking, idempotent tree approval, society admin official-issuance blocking, unverified buyer blocking)
     - `test/features/calculator_screen_test.dart` (1 test)
     - `test/features/login_screen_test.dart` (2 tests: cloud-only Sign In mode, offline blocking when Supabase absent)
     - `test/features/measure_tree_screen_test.dart` (1 test)
     - `test/features/password_field_test.dart` (1 test)
     - `test/features/society_id_test.dart` (1 test)
     - `test/features/staff_login_test.dart` (3 tests)
     - `test/features/staff_provisioning_ui_test.dart` (1 test)
     - `test/widget_test.dart` (2 tests: cloud-only `LoginScreen`, `PoolAdmin` routing to `Pool Overview`)
