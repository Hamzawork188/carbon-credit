import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../domain/models/domain_enums.dart';
import '../../domain/services/authorization_service.dart';
import '../auth/complete_registration_screen.dart';
import '../auth/email_otp_screen.dart';
import '../auth/forgot_password_screen.dart';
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
  // Only rebuild the router when a redirect-relevant field actually changes.
  // Watching the whole AsyncValue<SessionState> recreated GoRouter (and reset
  // the whole navigation stack) on every session emission — the visible
  // "app refreshes after login" flash.
  final gate = ref.watch(
    sessionProvider.select(
      (async) => (
        async.isLoading,
        async.value?.isAuthenticated ?? false,
        async.value?.needsEmailVerification ?? false,
        async.value?.passwordRecoveryRequired ?? false,
        async.value?.needsRegistrationCompletion ?? false,
        async.value?.role ?? UserRole.resident,
        async.value?.hasSociety ?? false,
      ),
    ),
  );
  final isLoading = gate.$1;
  final isAuthenticated = gate.$2;
  final needsEmailVerification = gate.$3;
  final passwordRecoveryRequired = gate.$4;
  final needsRegistrationCompletion = gate.$5;
  final role = gate.$6;
  final hasSociety = gate.$7;

  return GoRouter(
    initialLocation: '/',
    redirect: (BuildContext context, GoRouterState state) {
      final loc = state.matchedLocation;
      if (isLoading) return loc == '/loading' ? null : '/loading';

      if (loc == '/landing') {
        return null;
      }

      // A recovery session is locked on the reset screen until the password
      // is changed; an unverified email is locked on the OTP screen.
      if (passwordRecoveryRequired) {
        return loc == '/forgot-password' ? null : '/forgot-password';
      }
      if (needsEmailVerification) {
        return loc == '/verify-email' ? null : '/verify-email';
      }

      // The reset flow starts from the login screen without a session.
      if (loc == '/forgot-password') {
        return isAuthenticated ? '/' : null;
      }
      if (loc == '/verify-email') {
        return isAuthenticated ? '/' : '/login';
      }

      if (!isAuthenticated) {
        return loc == '/login' ? null : '/login';
      }
      // OAuth sign-ups must pick a role before anything else.
      if (needsRegistrationCompletion) {
        return loc == '/complete-registration'
            ? null
            : '/complete-registration';
      }
      if (role.requiresSociety && !hasSociety) {
        return loc == '/society-onboarding' ? null : '/society-onboarding';
      }
      if (loc == '/login' || loc == '/society-onboarding') {
        return '/';
      }
      if (!AuthorizationService.canAccessRoute(role, loc)) {
        return '/';
      }
      return null;
    },
    routes: [
      GoRoute(
        path: '/loading',
        builder: (_, _) =>
            const Scaffold(body: Center(child: CircularProgressIndicator())),
      ),
      GoRoute(path: '/landing', builder: (_, _) => const LandingScreen()),
      GoRoute(path: '/login', builder: (_, _) => const LoginScreen()),
      GoRoute(
        path: '/complete-registration',
        builder: (_, _) => const CompleteRegistrationScreen(),
      ),
      GoRoute(path: '/verify-email', builder: (_, _) => const EmailOtpScreen()),
      GoRoute(
        path: '/forgot-password',
        builder: (_, _) => const ForgotPasswordScreen(),
      ),
      GoRoute(
        path: '/society-onboarding',
        builder: (_, _) => const SocietyOnboardingScreen(),
      ),
      GoRoute(path: '/', builder: (_, _) => const MainShell()),
      GoRoute(
        path: '/house/:houseId',
        builder: (_, state) =>
            HouseDetailScreen(houseId: state.pathParameters['houseId']!),
      ),
      GoRoute(
        path: '/house/:houseId/add-tree',
        builder: (_, state) =>
            AddEditTreeScreen(houseId: state.pathParameters['houseId']!),
      ),
      GoRoute(
        path: '/house/:houseId/edit-tree/:treeId',
        builder: (_, state) => AddEditTreeScreen(
          houseId: state.pathParameters['houseId']!,
          treeId: state.pathParameters['treeId']!,
        ),
      ),
      GoRoute(
        path: '/house/:houseId/edit-request/:requestId',
        builder: (_, state) => AddEditTreeScreen(
          houseId: state.pathParameters['houseId']!,
          requestId: state.pathParameters['requestId']!,
        ),
      ),
      GoRoute(
        path: '/tree/:treeId',
        builder: (_, state) =>
            TreeDetailScreen(treeId: state.pathParameters['treeId']!),
      ),
      GoRoute(
        path: '/tree/:treeId/measure',
        builder: (_, state) =>
            MeasureTreeScreen(treeId: state.pathParameters['treeId']!),
      ),
      GoRoute(
        path: '/credits-info',
        builder: (_, _) => const EstimatedCreditsInfoScreen(),
      ),
      GoRoute(
        path: '/pool/:poolId',
        builder: (_, state) =>
            PoolDashboardScreen(poolId: state.pathParameters['poolId']!),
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
