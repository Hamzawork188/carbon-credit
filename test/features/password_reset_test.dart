import 'package:carbon_credit/data/local/app_database.dart';
import 'package:carbon_credit/features/providers/app_providers.dart';
import 'package:carbon_credit/main.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  Future<void> pumpApp(
    WidgetTester tester, {
    required Map<String, Object> prefs,
  }) async {
    SharedPreferences.setMockInitialValues(prefs);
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
  }

  testWidgets('Login screen links to the forgot-password flow', (
    WidgetTester tester,
  ) async {
    await pumpApp(tester, prefs: {});

    expect(find.text('Forgot password?'), findsOneWidget);
    await tester.tap(find.text('Forgot password?'));
    await tester.pumpAndSettle();

    expect(find.text('Send reset code'), findsOneWidget);
    expect(find.text('Email address'), findsOneWidget);
  });

  testWidgets('Persisted recovery gate locks the app on the reset screen', (
    WidgetTester tester,
  ) async {
    await pumpApp(
      tester,
      prefs: {
        'password_recovery_pending': true,
        'password_recovery_email': 'owner@example.com',
      },
    );

    expect(find.text('Set a new password'), findsOneWidget);
    expect(find.text('Save password and sign in'), findsOneWidget);
    // No dashboard / onboarding screen is reachable.
    expect(find.text('Join or Create Society'), findsNothing);
  });

  testWidgets('Persisted pending email resumes on the OTP screen', (
    WidgetTester tester,
  ) async {
    await pumpApp(
      tester,
      prefs: {
        'pending_email_verification_email': 'new@example.com',
        'pending_email_verification_purpose': 'signup',
      },
    );

    expect(find.text('Enter the 6-digit code'), findsOneWidget);
    expect(find.textContaining('new@example.com'), findsWidgets);
    expect(find.text('Join or Create Society'), findsNothing);
  });
}
