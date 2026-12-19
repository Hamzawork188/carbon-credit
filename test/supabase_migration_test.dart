import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Guards the SQL that must be applied to the hosted Supabase project. These
/// regressions previously broke username login and the Super Admin overview.
void main() {
  group('Supabase migrations', () {
    test('pool migration creates the hierarchy and login dependencies', () {
      final poolSql = File('supabase/migrations/pool.sql').readAsStringSync();

      expect(poolSql, contains('create table if not exists public.pools'));
      expect(poolSql, contains('add column if not exists pool_id uuid'));
      expect(
        poolSql,
        contains('create or replace function public.pool_summary'),
      );
      expect(
        poolSql,
        contains('create or replace function public.create_pool'),
      );
    });

    test('hardening migration matches the real uuid column types', () {
      final sql = File(
        'supabase/migrations/20261210_security_and_workflow_hardening.sql',
      ).readAsStringSync();

      // reports.scope_id is uuid; casting the profile society id to text made
      // Postgres fail with "operator does not exist: uuid = text".
      expect(
        sql,
        isNot(contains('scope_id = public.current_user_society_id()::text')),
      );
      expect(sql, contains('scope_id = public.current_user_society_id()'));

      // audit_logs has no society_id column. Scope it through the acting user.
      final auditStart = sql.indexOf('create policy "audit_logs_select"');
      expect(auditStart, greaterThanOrEqualTo(0));
      final auditEnd = sql.indexOf(');', auditStart);
      final auditPolicy = sql.substring(auditStart, auditEnd);
      expect(
        auditPolicy,
        contains('u.society_id = public.current_user_society_id()'),
      );
      expect(auditPolicy, isNot(contains('and society_id =')));

      expect(
        sql,
        contains('create or replace function public.resolve_login_email'),
      );
      expect(
        sql,
        contains(
          'grant execute on function public.resolve_login_email(text) to anon, authenticated',
        ),
      );
    });

    test('signup migration links societies and enforces unique usernames', () {
      final sql = File(
        'supabase/migrations/20261224_signup_society_selection.sql',
      ).readAsStringSync();

      expect(sql, contains('users_username_case_insensitive_unique'));
      expect(sql, contains('[A-Za-z0-9._]{6,30}'));
      expect(sql, contains('public.list_signup_societies'));
      expect(
        sql,
        contains('grant execute on function public.list_signup_societies'),
      );
      expect(sql, contains('public.set_registration_society'));
      expect(sql, contains('public.handle_new_auth_user'));
      expect(sql, contains("s.status = 'approved'"));
      expect(sql, contains("lower(trim(s.region)) = lower(trim(p_region))"));
      expect(sql, isNot(contains('disable row level security')));
      expect(sql.toLowerCase(), isNot(contains('delete from')));
      expect(sql.toLowerCase(), isNot(contains('truncate ')));
    });

    test('district selection includes every society in the district', () {
      final sql = File(
        'supabase/migrations/20261225_signup_district_society_matching.sql',
      ).readAsStringSync();

      expect(sql, contains('public.list_signup_societies'));
      expect(
        sql,
        contains('lower(trim(s.district)) = lower(trim(p_district))'),
      );
      expect(sql, contains('lower(trim(s.city)) = lower(trim(p_district))'));
      expect(sql, contains("nullif(trim(s.region), '') is null"));
      expect(sql, contains('public.set_registration_society'));
      expect(sql, contains('public.handle_new_auth_user'));
    });

    test('pool admin controls edit pools and retain history on removal', () {
      final sql = File(
        'supabase/migrations/20261226_pool_admin_controls.sql',
      ).readAsStringSync();

      expect(sql, contains('create or replace function public.update_pool'));
      expect(sql, contains("public.current_user_role() <> 'super_admin'"));
      expect(sql, contains("action, entity, entity_id, details"));
      expect(sql, contains("using (false)"));
      expect(sql.toLowerCase(), isNot(contains('delete from public.pools')));
      expect(sql.toLowerCase(), isNot(contains('truncate ')));
    });

    test('signup society lookup has matching normalized location indexes', () {
      final sql = File(
        'supabase/migrations/20261227_signup_society_search_performance.sql',
      ).readAsStringSync();

      expect(sql, contains('idx_societies_signup_location_normalized'));
      expect(sql, contains('lower(trim(country))'));
      expect(sql, contains('lower(trim(region))'));
      expect(sql, contains('lower(trim(district))'));
      expect(sql, contains('union all'));
      expect(sql, contains('limit 1000'));
      expect(sql.toLowerCase(), isNot(contains('delete from')));
    });

    test('tree reviews are idempotent and staff removal is soft and scoped', () {
      final sql = File(
        'supabase/migrations/20261228_tree_review_dedup_and_staff_delete.sql',
      ).readAsStringSync();

      expect(sql, contains('source_request_id'));
      expect(sql, contains('idx_trees_one_verified_tree_per_request'));
      expect(sql, contains('review_tree_registration_request'));
      expect(sql, contains("v_request.status = 'approved'"));
      expect(sql, contains("'already_processed', true"));
      expect(sql, contains('staff_remove_tree'));
      expect(
        sql,
        contains(
          "v_role not in ('environmental_officer', 'society_admin', 'super_admin')",
        ),
      );
      expect(sql.toLowerCase(), isNot(contains('disable row level security')));
      expect(sql.toLowerCase(), isNot(contains('delete from public.trees')));
      expect(sql.toLowerCase(), isNot(contains('truncate ')));
    });
  });
}
