import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Guards the SQL that must be applied to the hosted Supabase project. These
/// regressions previously broke username login and the Super Admin overview.
void main() {
  group('Supabase migrations', () {
    test('pool migration creates the hierarchy and login dependencies', () {
      final poolSql = File(
        'supabase/migrations/pool.sql',
      ).readAsStringSync();

      expect(poolSql, contains('create table if not exists public.pools'));
      expect(poolSql, contains('add column if not exists pool_id uuid'));
      expect(poolSql, contains('create or replace function public.pool_summary'));
      expect(poolSql, contains('create or replace function public.create_pool'));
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
      expect(auditPolicy, contains('u.society_id = public.current_user_society_id()'));
      expect(auditPolicy, isNot(contains('and society_id =')));

      expect(sql, contains('create or replace function public.resolve_login_email'));
      expect(sql, contains('grant execute on function public.resolve_login_email(text) to anon, authenticated'));
    });
  });
}
