import 'package:carbon_credit/core/localization/app_localizations.dart';
import 'package:carbon_credit/core/theme/app_theme.dart';
import 'package:carbon_credit/features/calculator/calculator_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('CalculatorScreen displays reference calculation and warnings',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: const Scaffold(
          body: CalculatorScreen(),
        ),
      ),
    );

    await tester.pumpAndSettle();

    // Default inputs are 94.25 cm, 12.0 m, Other (0.60) -> reference case!
    final scrollable = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(
      find.textContaining('CO₂ Equivalent'),
      200,
      scrollable: scrollable,
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('353.3 kg'), findsOneWidget);
    expect(find.textContaining('84.8 kg'), findsOneWidget);
    expect(find.textContaining('438.1 kg'), findsOneWidget);
    expect(find.textContaining('205.9 kg'), findsOneWidget);
    expect(find.textContaining('755.0 kg'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.byType(TextFormField).first,
      -200,
      scrollable: scrollable,
    );
    await tester.pumpAndSettle();

    // Enter out-of-range circumference to trigger FR-14 warning
    final circField = find.byType(TextFormField).first;
    await tester.enterText(circField, '3.0');
    await tester.pumpAndSettle();

    expect(
      find.textContaining('Circumference is below 5 cm'),
      findsOneWidget,
    );
  });
}
