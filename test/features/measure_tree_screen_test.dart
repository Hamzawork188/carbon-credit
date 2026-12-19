import 'package:carbon_credit/core/localization/app_localizations.dart';
import 'package:carbon_credit/core/theme/app_theme.dart';
import 'package:carbon_credit/data/local/app_database.dart';
import 'package:carbon_credit/domain/models/domain_enums.dart';
import 'package:carbon_credit/features/measurement/measure_tree_screen.dart';
import 'package:carbon_credit/features/providers/app_providers.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('MeasureTreeScreen shows live preview and FR-14 warning',
      (WidgetTester tester) async {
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
    final user = await repo.upsertUser(
      id: 'u1',
      name: 'Tester',
      emailOrPhone: 'tester@example.com',
      role: UserRole.environmentalOfficer,
      societyId: soc.id,
    );
    final house = await repo.createHouse(
      societyId: soc.id,
      houseNo: '1',
      ownerName: 'Tester',
      userId: superAdmin.id,
    );
    final tree = await repo.addTree(
      houseId: house.id,
      speciesId: 'other',
      label: 'Neem #1',
      createdBy: user.id,
      fromApprovedRequest: true,
    );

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
          home: MeasureTreeScreen(treeId: tree.id),
        ),
      ),
    );

    await tester.pumpAndSettle();

    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), '94.25');
    await tester.enterText(fields.at(1), '12.0');
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.textContaining('Live Result Preview'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Live Result Preview'), findsOneWidget);
    expect(find.textContaining('767.1 kg'), findsOneWidget);

    // Trigger FR-14 warning with small circumference
    await tester.scrollUntilVisible(
      fields.at(0),
      -200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.enterText(fields.at(0), '3.0');
    await tester.pumpAndSettle();
    expect(find.textContaining('Circumference is below 5 cm'), findsOneWidget);
  });
}
