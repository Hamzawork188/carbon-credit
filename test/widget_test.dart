import 'package:carbon_credit/data/local/app_database.dart';
import 'package:carbon_credit/data/repositories/carbon_repository.dart';
import 'package:carbon_credit/domain/models/domain_enums.dart';
import 'package:carbon_credit/features/providers/app_providers.dart';
import 'package:carbon_credit/main.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('TreeCarbonApp renders cloud-only LoginScreen', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => db.close());

    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: const TreeCarbonApp(),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('Tree Carbon Capture'), findsOneWidget);
    expect(find.text('Welcome back'), findsOneWidget);
    expect(find.text('Offline'), findsNothing);
    expect(find.textContaining('demo accounts'), findsNothing);
  });

  testWidgets('Authenticated Pool Admin routes directly to Pool Overview', (
    WidgetTester tester,
  ) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => db.close());

    final repo = CarbonRepository(db);
    final superAdmin = await repo.upsertUser(
      id: 'super-1',
      name: 'Super Admin',
      emailOrPhone: 'super@carbon.pk',
      role: UserRole.superAdmin,
    );
    final pool = await repo.createPool(
      name: 'National Urban Pool',
      region: 'Punjab',
      country: 'Pakistan',
      actorId: superAdmin.id,
    );
    final society = await repo.createSociety(
      name: 'Green Estate',
      city: 'Lahore',
      poolId: pool.id,
      actorId: superAdmin.id,
    );
    await repo.createHouse(
      societyId: society.id,
      houseNo: 'F-10',
      ownerName: 'Mill Corp',
      type: UnitType.factory,
      verificationStatus: HouseVerificationStatus.approved,
      userId: superAdmin.id,
      linkCreator: false,
    );
    final poolAdmin = await repo.upsertUser(
      id: 'pool-admin-1',
      name: 'Pool Overseer',
      emailOrPhone: 'pooladmin@carbon.pk',
      role: UserRole.poolAdmin,
      poolId: pool.id,
    );

    SharedPreferences.setMockInitialValues({'active_user_id': poolAdmin.id});

    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: const TreeCarbonApp(),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('Pool Overview'), findsWidgets);
    expect(find.text('Pool'), findsOneWidget);
    expect(find.text('Alerts'), findsOneWidget);
    expect(find.text('Settings'), findsOneWidget);
    expect(find.text('National Urban Pool'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Green Estate'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Green Estate'), findsOneWidget);
  });
}
