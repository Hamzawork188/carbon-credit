# Setup and Architecture

## Architecture Overview
- **Presentation (`lib/features/`)**: Riverpod + GoRouter with centralized route guards (`AuthorizationService.canAccessRoute`) and role-scoped navigation (`MainShell`).
- **Domain (`lib/domain/`)**:
  - `services/carbon_calculator.dart`: Chave et al. (2014) AGB + IPCC root-shoot, carbon fraction, CO2e, annual flux, and buffered credit estimation.
  - `aggregation.dart`: Pure 3-level aggregation (`aggregateUnit`, `aggregateGroup`, `aggregatePool`).
  - `services/authorization_service.dart`: Centralized RBAC rules for all 6 roles.
- **Data (`lib/data/`)**:
  - Local Drift/SQLite (`app_database.dart`, `schemaVersion = 6`) for caching and offline-resilient reads.
  - Cloud Supabase PostgreSQL + RLS (`supabase/schema.sql`, `supabase/migrations/pool.sql`, `supabase/migrations/20261210_security_and_workflow_hardening.sql`).

## Database Migrations Order
1. `supabase/schema.sql`
2. `supabase/migrations/20231027_security_and_schema_fixes.sql`
3. `supabase/migrations/20231028_admin_management.sql`
4. `supabase/migrations/pool.sql`
5. `supabase/migrations/20261210_security_and_workflow_hardening.sql`
