import 'package:carbon_credit/data/local/app_database.dart';
import 'package:carbon_credit/features/providers/app_providers.dart';
import 'package:carbon_credit/main.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
      'TreeCarbonApp renders LoginScreen and launches sample society demo',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => db.close());

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
        ],
        child: const TreeCarbonApp(),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('Tree Carbon Capture'), findsOneWidget);
    expect(find.text('Sign Up / Sign In'), findsOneWidget);

    final demoBtn = find.widgetWithText(OutlinedButton, 'Society Admin');
    await tester.ensureVisible(demoBtn);
    await tester.pumpAndSettle();
    await tester.tap(demoBtn);
    await tester.pumpAndSettle();

    expect(find.textContaining('Model Green Society'), findsWidgets);
    await tester.scrollUntilVisible(
      find.textContaining('House 14-B, Sector G'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.textContaining('House 14-B, Sector G'), findsOneWidget);
  });

  testWidgets('Buyer demo routes directly to Marketplace without society onboarding',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => db.close());

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
        ],
        child: const TreeCarbonApp(),
      ),
    );

    await tester.pumpAndSettle();

    final buyerBtn =
        find.widgetWithText(OutlinedButton, 'Carbon Credit Buyer');
    await tester.ensureVisible(buyerBtn);
    await tester.pumpAndSettle();
    await tester.tap(buyerBtn);
    await tester.pumpAndSettle();

    expect(find.text('Carbon Credit Marketplace'), findsOneWidget);
    expect(find.textContaining('Green Society Urban Canopy'), findsOneWidget);
  });
}
