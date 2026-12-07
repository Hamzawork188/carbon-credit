import 'package:carbon_credit/data/local/app_database.dart';
import 'package:carbon_credit/core/utils/password_hasher.dart';
import 'package:carbon_credit/data/repositories/carbon_repository_workflows.dart';
import 'package:carbon_credit/domain/models/domain_enums.dart';
import 'package:carbon_credit/features/providers/app_providers.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('Staff created by Super Admin can sign in offline',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => db.close());

    final container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        supabaseClientProvider.overrideWithValue(null),
      ],
    );
    addTearDown(container.dispose);

    final repo = container.read(repositoryProvider);
    final superAdmin = await repo.upsertUser(
      id: 'test-super-admin',
      name: 'Super Admin',
      emailOrPhone: 'super@test.local',
      role: UserRole.superAdmin,
      emailVerified: true,
    );
    final society = await repo.createSociety(
      name: 'Test Society',
      city: 'Lahore',
      inviteCode: 'TEST-STAFF1',
      actorId: superAdmin.id,
    );
    final staff = await repo.createStaffAccountBySuperAdmin(
      actorId: superAdmin.id,
      name: 'New Society Admin',
      email: 'new.admin@test.local',
      username: 'newadmin',
      initialPassword: 'StaffPass@123',
      role: UserRole.societyAdmin,
      societyId: society.id,
    );

    final notifier = container.read(sessionProvider.notifier);
    final resolvedEmail = await notifier.resolveLoginEmail('newadmin');
    expect(resolvedEmail, 'new.admin@test.local');

    final error = await notifier.signInLocal(
      name: '',
      emailOrPhone: 'newadmin',
      password: 'StaffPass@123',
      isSignUp: false,
    );

    expect(error, isNull);
    final session = container.read(sessionProvider).value;
    expect(session?.user?.id, staff.id);
    expect(session?.user?.role, UserRole.societyAdmin.dbValue);
    expect(session?.user?.societyId, society.id);
  });

  testWidgets('Staff login rejects a wrong password', (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => db.close());

    final container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        supabaseClientProvider.overrideWithValue(null),
      ],
    );
    addTearDown(container.dispose);

    final repo = container.read(repositoryProvider);
    final superAdmin = await repo.upsertUser(
      id: 'test-super-admin-2',
      name: 'Super Admin',
      emailOrPhone: 'super2@test.local',
      role: UserRole.superAdmin,
      emailVerified: true,
    );
    final society = await repo.createSociety(
      name: 'Test Society 2',
      city: 'Karachi',
      inviteCode: 'TEST-STAFF2',
      actorId: superAdmin.id,
    );
    await repo.createStaffAccountBySuperAdmin(
      actorId: superAdmin.id,
      name: 'New Officer',
      email: 'new.officer@test.local',
      username: 'newofficer',
      initialPassword: 'StaffPass@123',
      role: UserRole.environmentalOfficer,
      societyId: society.id,
    );

    final notifier = container.read(sessionProvider.notifier);
    final error = await notifier.signInLocal(
      name: '',
      emailOrPhone: 'new.officer@test.local',
      password: 'WrongPassword',
      isSignUp: false,
    );

    expect(error, 'Incorrect password.');
  });

  testWidgets('Login still works when a seed and cloud account share a username',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => db.close());

    final container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        supabaseClientProvider.overrideWithValue(null),
      ],
    );
    addTearDown(container.dispose);

    final repo = container.read(repositoryProvider);
    await repo.upsertUser(
      id: 'seed-superadmin',
      name: 'Seed Super Admin',
      username: 'superadmin',
      emailOrPhone: 'seed.superadmin@carbonplatform.test',
      role: UserRole.superAdmin,
      emailVerified: true,
      passwordHash: 'not-a-real-hash',
    );
    await repo.upsertUser(
      id: 'cloud-superadmin',
      name: 'Cloud Super Admin',
      username: 'superadmin',
      emailOrPhone: 'superadmin@carbonplatform.test',
      role: UserRole.superAdmin,
      emailVerified: true,
      passwordHash: PasswordHasher.hash('superadmin@123'),
    );

    final notifier = container.read(sessionProvider.notifier);
    final resolved = await notifier.resolveLoginEmail('superadmin');
    expect(resolved, 'superadmin@carbonplatform.test');

    final error = await notifier.signInLocal(
      name: '',
      emailOrPhone: 'superadmin',
      password: 'superadmin@123',
      isSignUp: false,
    );

    expect(error, isNull);
    final session = container.read(sessionProvider).value;
    expect(session?.user?.id, 'cloud-superadmin');
    expect(session?.user?.role, UserRole.superAdmin.dbValue);
  });
}
