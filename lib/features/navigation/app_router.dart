import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../domain/services/authorization_service.dart';
import '../auth/landing_screen.dart';
import '../auth/login_screen.dart';
import '../dashboard/society_dashboard_screen.dart';
import '../house/house_detail_screen.dart';
import '../measurement/measure_tree_screen.dart';
import '../pool/pool_dashboard_screen.dart';
import '../providers/app_providers.dart';
import '../reports/estimated_credits_info_screen.dart';
import '../society/society_onboarding_screen.dart';
import '../tree/add_edit_tree_screen.dart';
import '../tree/tree_detail_screen.dart';
import 'main_shell.dart';

final appRouterProvider = Provider<GoRouter>((ref) {
  final sessionState = ref.watch(sessionProvider);

  return GoRouter(
    initialLocation: '/',
    redirect: (BuildContext context, GoRouterState state) {
      if (sessionState.isLoading) return null;
      final session = sessionState.value ?? const SessionState();
      final loc = state.matchedLocation;

      if (loc == '/landing') {
        return null;
      }
      if (!session.isAuthenticated) {
        return loc == '/login' ? null : '/login';
      }
      if (session.role.requiresSociety && !session.hasSociety) {
        return loc == '/society-onboarding' ? null : '/society-onboarding';
      }
      if (loc == '/login' || loc == '/society-onboarding') {
        return '/';
      }
      if (!AuthorizationService.canAccessRoute(session.role, loc)) {
        return '/';
      }
      return null;
    },
    routes: [
      GoRoute(
        path: '/landing',
        builder: (_, _) => const LandingScreen(),
      ),
      GoRoute(
        path: '/login',
        builder: (_, _) => const LoginScreen(),
      ),
      GoRoute(
        path: '/society-onboarding',
        builder: (_, _) => const SocietyOnboardingScreen(),
      ),
      GoRoute(
        path: '/',
        builder: (_, _) => const MainShell(),
      ),
      GoRoute(
        path: '/house/:houseId',
        builder: (_, state) => HouseDetailScreen(
          houseId: state.pathParameters['houseId']!,
        ),
      ),
      GoRoute(
        path: '/house/:houseId/add-tree',
        builder: (_, state) => AddEditTreeScreen(
          houseId: state.pathParameters['houseId']!,
        ),
      ),
      GoRoute(
        path: '/house/:houseId/edit-tree/:treeId',
        builder: (_, state) => AddEditTreeScreen(
          houseId: state.pathParameters['houseId']!,
          treeId: state.pathParameters['treeId']!,
        ),
      ),
      GoRoute(
        path: '/tree/:treeId',
        builder: (_, state) => TreeDetailScreen(
          treeId: state.pathParameters['treeId']!,
        ),
      ),
      GoRoute(
        path: '/tree/:treeId/measure',
        builder: (_, state) => MeasureTreeScreen(
          treeId: state.pathParameters['treeId']!,
        ),
      ),
      GoRoute(
        path: '/credits-info',
        builder: (_, _) => const EstimatedCreditsInfoScreen(),
      ),
      GoRoute(
        path: '/pool/:poolId',
        builder: (_, state) => PoolDashboardScreen(
          poolId: state.pathParameters['poolId']!,
        ),
      ),
      GoRoute(
        path: '/group/:societyId',
        builder: (_, state) => SocietyDashboardScreen(
          societyId: state.pathParameters['societyId']!,
        ),
      ),
    ],
  );
});
