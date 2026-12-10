import 'package:carbon_credit/data/local/app_database.dart';
import 'package:carbon_credit/data/repositories/carbon_repository.dart';
import 'package:carbon_credit/domain/models/domain_enums.dart';
import 'package:carbon_credit/features/providers/app_providers.dart';
import 'package:carbon_credit/features/widgets/password_field.dart';
import 'package:carbon_credit/main.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('Super Admin provisions a staff account through the dialog', (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => db.close());

    final repo = CarbonRepository(db);
    final superAdmin = await repo.upsertUser(
      id: 'super-1',
      name: 'Platform Super Admin',
      emailOrPhone: 'super@carbon.pk',
      role: UserRole.superAdmin,
    );
    await repo.createSociety(
      name: 'Test Group',
      city: 'Lahore',
      actorId: superAdmin.id,
    );
    SharedPreferences.setMockInitialValues({'active_user_id': superAdmin.id});

    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: const TreeCarbonApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Platform Console'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Users & Roles'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add Staff'));
    await tester.pumpAndSettle();

    expect(find.text('Provision Society Staff Account'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextField, 'Full Name *'),
      'Widget QA Staff',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Username *'),
      'widgetqastaff',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Email Address *'),
      'widget.qa@carbonplatform.test',
    );
    await tester.enterText(
      find.byType(PasswordField).at(0),
      'WidgetQA@12345',
    );
    await tester.enterText(
      find.byType(PasswordField).at(1),
      'WidgetQA@12345',
    );
    await tester.pump();

    await tester.tap(find.widgetWithText(FilledButton, 'Create Staff'));
    await tester.pumpAndSettle();

    expect(
      find.text('Name, username, email and password are required.'),
      findsNothing,
    );
    expect(find.textContaining('Widget QA Staff'), findsWidgets);
    expect(find.text('Provision Society Staff Account'), findsNothing);
  });
}

