import 'package:carbon_credit/core/localization/app_localizations.dart';
import 'package:carbon_credit/core/theme/app_theme.dart';
import 'package:carbon_credit/data/local/app_database.dart';
import 'package:carbon_credit/data/repositories/carbon_repository_workflows.dart';
import 'package:carbon_credit/domain/models/domain_enums.dart';
import 'package:carbon_credit/features/providers/app_providers.dart';
import 'package:carbon_credit/features/workflows/areas_and_requests_screen.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('officer review dialog renders for a request with a photo',
      (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => db.close());

    final container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(db)],
    );
    addTearDown(container.dispose);

    final repo = container.read(repositoryProvider);
    final superAdmin = await repo.upsertUser(
      id: 'sa1',
      name: 'Platform Owner',
      emailOrPhone: 'owner@example.com',
      role: UserRole.superAdmin,
    );
    final soc = await repo.createSociety(
      name: 'Test Soc',
      city: 'Lahore',
      actorId: superAdmin.id,
    );
    final officer = await repo.upsertUser(
      id: 'o1',
      name: 'Officer',
      emailOrPhone: 'officer@example.com',
      role: UserRole.environmentalOfficer,
      societyId: soc.id,
    );
    final resident = await repo.upsertUser(
      id: 'r1',
      name: 'Resident',
      emailOrPhone: 'resident@example.com',
      role: UserRole.resident,
      societyId: soc.id,
    );
    final house = await repo.createHouse(
      societyId: soc.id,
      houseNo: '12',
      block: 'A',
      ownerName: 'Resident',
      userId: superAdmin.id,
      verificationStatus: HouseVerificationStatus.approved,
      linkCreator: false,
    );
    await repo.submitTreeRequest(
      societyId: soc.id,
      houseId: house.id,
      requestedBy: resident.id,
      speciesId: 'neem',
      label: 'Tree2',
      ownershipType: TreeOwnershipType.privateResident,
      estimatedCircumferenceCm: 82,
      estimatedHeightM: 9,
      photoUrl: 'https://example.com/tree.jpg',
    );

    SharedPreferences.setMockInitialValues({'active_user_id': officer.id});

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: const AreasAndRequestsScreen(),
        ),
      ),
    );

    await tester.pumpAndSettle();
    expect(find.text('Tree2 (neem)'), findsOneWidget);

    await tester.tap(find.text('Review').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // Regression: the dialog photo used `width: double.infinity`, which broke
    // AlertDialog's IntrinsicWidth layout and left only the black barrier.
    expect(tester.takeException(), isNull);
    expect(find.textContaining('Officer Review'), findsOneWidget);
    expect(find.text('Save Decision'), findsOneWidget);
  });
}
