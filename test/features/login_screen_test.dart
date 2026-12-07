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

  testWidgets('LoginScreen starts in Sign In mode', (WidgetTester tester) async {
    await pumpApp(tester);

    // The toggle offers sign-up, which means the current form is sign-in.
    expect(find.text('New Resident / Buyer? Sign Up'), findsOneWidget);
    expect(find.text('Already registered? Sign In'), findsNothing);
    // Sign-in does not ask for a full name.
    expect(find.text('Full Name *'), findsNothing);
    // The offline demo hint is shown for the identifier field.
    expect(
      find.text('superadmin / admin / officer / resident / buyer'),
      findsOneWidget,
    );
  });

  testWidgets('LoginScreen signs up via Offline mode when Supabase is absent',
      (WidgetTester tester) async {
    await pumpApp(tester);

    await tester.tap(find.text('New Resident / Buyer? Sign Up'));
    await tester.pumpAndSettle();

    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'Ali Khan');
    await tester.enterText(fields.at(1), 'ali@society.pk');

    final continueBtn = find.widgetWithText(ElevatedButton, 'Continue');
    await tester.ensureVisible(continueBtn);
    await tester.pumpAndSettle();
    await tester.tap(continueBtn);
    await tester.pumpAndSettle();

    // After offline sign-up, user is routed to SocietyOnboardingScreen.
    expect(find.text('Join or Create Society'), findsOneWidget);
  });
}
