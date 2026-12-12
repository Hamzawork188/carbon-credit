import 'package:carbon_credit/data/local/app_database.dart';
import 'package:carbon_credit/features/providers/app_providers.dart';
import 'package:carbon_credit/main.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  Future<AppDatabase> pumpApp(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => db.close());

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          supabaseClientProvider.overrideWithValue(null),
        ],
        child: const TreeCarbonApp(),
      ),
    );
    await tester.pumpAndSettle();
    return db;
  }

  testWidgets('LoginScreen starts in Sign In mode without demo or offline options',
      (WidgetTester tester) async {
    await pumpApp(tester);

    expect(
      find.text('New Resident / Commercial / Buyer? Sign Up'),
      findsOneWidget,
    );
    expect(find.text('Already registered? Sign In'), findsNothing);
    expect(find.text('Full Name *'), findsNothing);
    expect(find.text('Offline'), findsNothing);
    expect(find.textContaining('demo accounts'), findsNothing);
  });

  testWidgets('Commercial sign-up asks for business details', (
    WidgetTester tester,
  ) async {
    await pumpApp(tester);

    await tester.tap(find.text('New Resident / Commercial / Buyer? Sign Up'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Resident'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Commercial').last);
    await tester.pumpAndSettle();

    expect(find.text('Business / Shop Name *'), findsOneWidget);
    expect(find.text('Business Type'), findsOneWidget);
    expect(find.text('Business Address (optional)'), findsOneWidget);
  });

  testWidgets('LoginScreen blocks sign-in when Supabase cloud is not configured',
      (WidgetTester tester) async {
    await pumpApp(tester);

    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'ali@society.pk');
    await tester.enterText(fields.at(1), 'Secret@123');

    final continueBtn = find.widgetWithText(ElevatedButton, 'Continue');
    await tester.ensureVisible(continueBtn);
    await tester.pumpAndSettle();
    await tester.tap(continueBtn);
    await tester.pumpAndSettle();

    expect(find.text('Cloud authentication is not configured.'), findsOneWidget);
  });
}
