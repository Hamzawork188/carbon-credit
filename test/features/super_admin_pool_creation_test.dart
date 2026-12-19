import 'package:carbon_credit/data/local/app_database.dart';
import 'package:carbon_credit/data/repositories/carbon_repository.dart';
import 'package:carbon_credit/domain/models/domain_enums.dart';
import 'package:carbon_credit/features/providers/app_providers.dart';
import 'package:carbon_credit/features/admin/super_admin_dashboard_screen.dart';
import 'package:carbon_credit/features/pool/pool_dashboard_screen.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

class _SuperAdminSession extends SessionNotifier {
  _SuperAdminSession(this.user);

  final User user;

  @override
  Future<SessionState> build() async => SessionState(user: user);
}

void main() {
  testWidgets('Super Admin can create a pool and open its empty dashboard', (
    tester,
  ) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    final admin = await CarbonRepository(db).upsertUser(
      id: 'pool-create-admin',
      name: 'Pool Create Admin',
      emailOrPhone: 'pool-create-admin@example.test',
      role: UserRole.superAdmin,
      emailVerified: true,
    );
    final router = GoRouter(
      initialLocation: '/',
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => const SuperAdminDashboardScreen(),
        ),
        GoRoute(
          path: '/pool/:poolId',
          builder: (context, state) =>
              PoolDashboardScreen(poolId: state.pathParameters['poolId']!),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          supabaseClientProvider.overrideWithValue(null),
          sessionProvider.overrideWith(() => _SuperAdminSession(admin)),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.pumpAndSettle();

    await tester.drag(find.byType(ListView).first, const Offset(0, -600));
    await tester.pumpAndSettle();
    expect(find.text('New Pool'), findsOneWidget);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(SuperAdminDashboardScreen)),
    );
    container.read(refreshCounterProvider.notifier).bump();
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await tester.pumpAndSettle();

    await tester.tap(find.text('New Pool'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).at(0), 'Regression Pool');
    await tester.enterText(find.byType(TextField).at(1), 'Punjab');
    await tester.tap(find.widgetWithText(FilledButton, 'Create'));
    await tester.pumpAndSettle();

    expect(find.text('Pool Overview'), findsOneWidget);
    expect(find.text('Regression Pool'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
