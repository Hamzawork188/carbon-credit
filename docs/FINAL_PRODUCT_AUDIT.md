# FINAL PRODUCT AUDIT: Housing Society Carbon Management System

**Status**: IN PROGRESS
**Date**: October 2023
**Auditor**: Senior Software Architect / AI Assistant

---

## 1. Executive Summary
The Housing Society Carbon Management System is a robust prototype utilizing Flutter, Riverpod, Drift (SQLite), and Supabase. While the foundational architecture is solid, there are significant gaps in security (RLS enforcement), commercial-grade workflows (staff provisioning, house verification), scientific rigor (methodology flexibility), and data synchronization. This audit identifies critical paths to transform this into a market-ready SaaS product.

---

## 2. Module Audit

### 2.1 Authentication & RBAC
- **Current Implementation**: 5-role hierarchy (Super Admin, Society Admin, Environmental Officer, Resident, Carbon Credit Buyer) defined in `UserRole` enum and Postgres `roles` table.
- **What Works**: Basic login (Email/Phone/Offline), Role-based UI branching.
- **Incomplete/Missing**: Secure staff provisioning (currently local or simple RPC).
- **Security Risks**: `SessionNotifier.switchRole()` allows any user to elevate their role locally. RLS `users_update_self` allows users to change their own `role` and `society_id`.
- **Status**: SECURITY ISSUE
- **Priority**: CRITICAL
- **Relevant Files**: `lib/features/providers/app_providers.dart`, `supabase/schema.sql`

### 2.2 Society & House Management
- **Current Implementation**: Societies are created by admins; residents register houses.
- **What Works**: Society creation, house registration.
- **Incomplete/Missing**: Formal verification workflow for houses (reviewing documents, approval/rejection cycle). Duplicate house detection is missing.
- **Bugs**: Residents can effectively bypass verification in some local paths.
- **Status**: PARTIAL
- **Priority**: HIGH
- **Relevant Files**: `lib/data/repositories/carbon_repository.dart`, `lib/features/house/`

### 2.3 Tree Management & Inventory
- **Current Implementation**: Trees are linked to houses.
- **What Works**: Adding trees, basic measurements.
- **Broken/Missing**: `trees.house_id` is mandatory in schema, preventing "Public Trees" from being truly independent of a residential unit. Map-based inventory is basic or missing advanced GIS filtering.
- **Status**: BROKEN (Schema Limitation)
- **Priority**: HIGH
- **Relevant Files**: `supabase/schema.sql`, `lib/data/local/app_database.dart`

### 2.4 Scientific Carbon Engine
- **Current Implementation**: Chave et al. (2014) equation hardcoded in `CarbonCalculator`.
- **What Works**: Basic AGB/BGB/CO2e calculation.
- **Commercial Limitations**: Lacks a "Methodology Architecture" where different species or regions can use specific verified equations. Annual flux calculation is simplistic.
- **Status**: PARTIAL
- **Priority**: MEDIUM
- **Relevant Files**: `lib/domain/services/carbon_calculator.dart`

### 2.5 Monitoring, Reporting & Verification (MRV)
- **Current Implementation**: `carbon_projects` table exists.
- **Incomplete/Missing**: Additionality assessments, leakage assessment, permanence risk buffers, and a formal project lifecycle (Draft -> Validated -> Verified).
- **Status**: MISSING (Workflow logic)
- **Priority**: HIGH
- **Relevant Files**: `supabase/schema.sql`, `lib/features/marketplace/`

### 2.6 Carbon Credit Marketplace
- **Current Implementation**: Listings and Purchases.
- **Bugs**: `purchase_marketplace_credits` RPC marks status as 'paid' without real payment. Fake serial numbers/references are generated.
- **Security Risks**: Double-selling is partially prevented by `FOR UPDATE` but ledger logic is thin.
- **Status**: PARTIAL
- **Priority**: HIGH
- **Relevant Files**: `supabase/schema.sql`

### 2.7 Database & Cloud Synchronization
- **Current Implementation**: `SupabaseSyncService` handles push/pull.
- **Incomplete/Missing**: Many auxiliary tables (GrowthRates, Settings, Reports, AuditLogs) are not synced. Conflict resolution is "last write wins" or non-existent.
- **Status**: PARTIAL
- **Priority**: HIGH
- **Relevant Files**: `lib/data/sync/supabase_sync_service.dart`

### 2.8 Security & RLS
- **Current Implementation**: RLS policies exist in `schema.sql`.
- **Security Risks**: Cross-society data exposure in certain views. Residents can insert trees directly via RLS without pending verification status being enforced at DB level.
- **Status**: SECURITY ISSUE
- **Priority**: CRITICAL
- **Relevant Files**: `supabase/schema.sql`

---

## 3. Commercial Readiness Checklist

| Feature | Status | Requirement for Launch |
| --- | --- | --- |
| Multi-tenant Isolation | PARTIAL | Strict RLS for all tables |
| Subscription Billing | MISSING | Stripe/Paddle integration |
| Professional Reports | PARTIAL | Urdu support in PDF, persistence to DB |
| Audit Trail | PARTIAL | Comprehensive logging of all state changes |
| KYC/Verification | MISSING | Resident/Buyer document verification |
| Scientific Accuracy | PARTIAL | Species-specific allometric models |

---

## 4. Recommended Immediate Actions (Phase 1 & 2)
1. **Fix RLS**: Restrict `users_update_self` to exclude `role` and `society_id`.
2. **Remove Role Switcher**: Remove `switchRole` from production and hide demo buttons behind a `kDebugMode` or feature flag.
3. **Refactor Tree Schema**: Make `house_id` nullable and ensure `area_id` is used for public trees.
4. **Implement Staff Provisioning**: Create an Edge Function or secure RPC for Super Admin to create `auth.users`.
5. **Enforce House Verification**: Logic to prevent residents from acting until their house is approved.
