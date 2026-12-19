import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart' hide Notification;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide User;
import 'package:supabase_flutter/supabase_flutter.dart' as supabase_auth;
import 'package:uuid/uuid.dart';

import '../../core/utils/password_hasher.dart';
import '../../data/local/app_database.dart';
import '../../data/local/database_connection.dart';
import '../../data/repositories/carbon_repository.dart';
import '../../data/repositories/carbon_repository_workflows.dart';
import '../../data/seed/demo_seed_service.dart';
import '../../data/sync/realtime_sync_controller.dart';
import '../../data/sync/supabase_sync_service.dart';
import '../../domain/models/carbon_calculation.dart';
import '../../domain/models/domain_enums.dart';
import '../../domain/models/tree_summary.dart';
import '../../domain/services/authorization_service.dart';
import '../auth/auth_flow.dart';
import '../reports/report_service.dart';

/// True when [value] is a canonical UUID (the cloud id format). Seed/demo rows
/// use strings such as `seed-soc-islamabad`, which Postgres `uuid` rejects.
bool isUuidValue(String value) => RegExp(
  r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-'
  r'[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
).hasMatch(value.trim());

// --- Core Data Providers ---

final databaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase(openLocalConnection());
  ref.onDispose(db.close);
  return db;
});

final repositoryProvider = Provider<CarbonRepository>((ref) {
  return CarbonRepository(ref.watch(databaseProvider));
});

final supabaseClientProvider = Provider<SupabaseClient?>((ref) {
  try {
    return Supabase.instance.client;
  } catch (_) {
    return null;
  }
});

final syncServiceProvider = Provider<SupabaseSyncService>((ref) {
  return SupabaseSyncService(
    db: ref.watch(databaseProvider),
    client: ref.watch(supabaseClientProvider),
  );
});

final reportServiceProvider = Provider<ReportService>((ref) {
  return const ReportService();
});

// --- UI State Notifiers ---

class ThemeModeNotifier extends Notifier<ThemeMode> {
  static const _prefKey = 'app_theme_mode';
  @override
  ThemeMode build() {
    _loadSaved();
    return ThemeMode.system;
  }

  Future<void> _loadSaved() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_prefKey);
    if (saved == 'light') {
      state = ThemeMode.light;
    } else if (saved == 'dark') {
      state = ThemeMode.dark;
    } else if (saved == 'system') {
      state = ThemeMode.system;
    }
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    state = mode;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefKey, mode.name);
  }
}

final themeModeProvider = NotifierProvider<ThemeModeNotifier, ThemeMode>(
  ThemeModeNotifier.new,
);

class LocaleNotifier extends Notifier<Locale> {
  static const _prefKey = 'app_locale_code';

  String _userKey(String userId) => '${_prefKey}_$userId';

  @override
  Locale build() {
    _loadSavedLocale();
    return const Locale('en');
  }

  Future<void> _loadSavedLocale() async {
    final prefs = await SharedPreferences.getInstance();
    final userId = prefs.getString('active_user_id');
    final code =
        (userId != null ? prefs.getString(_userKey(userId)) : null) ??
        prefs.getString(_prefKey);
    if (code == 'ur' || code == 'en') state = Locale(code!);
  }

  /// Re-applies the language saved for the account that just signed in.
  Future<void> loadForUser(String? userId) async {
    final prefs = await SharedPreferences.getInstance();
    final code =
        (userId != null ? prefs.getString(_userKey(userId)) : null) ??
        prefs.getString(_prefKey);
    if (code == 'ur' || code == 'en') state = Locale(code!);
  }

  Future<void> setLocale(Locale locale) async {
    state = locale;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefKey, locale.languageCode);
    final userId = prefs.getString('active_user_id');
    if (userId != null) {
      await prefs.setString(_userKey(userId), locale.languageCode);
    }
  }
}

final localeProvider = NotifierProvider<LocaleNotifier, Locale>(
  LocaleNotifier.new,
);

class RefreshNotifier extends Notifier<int> {
  @override
  int build() => 0;
  void bump() => state = state + 1;
}

final refreshCounterProvider = NotifierProvider<RefreshNotifier, int>(
  RefreshNotifier.new,
);

/// Live-update engine. Watched once by [MainShell]; subscribes to Supabase
/// Realtime for the signed-in user, pulls changed rows into the local cache and
/// bumps [refreshCounterProvider] so every screen updates without a re-login.
final realtimeSyncProvider = Provider<RealtimeSyncController>((ref) {
  final controller = RealtimeSyncController(
    sync: ref.watch(syncServiceProvider),
    onChanged: () => ref.read(refreshCounterProvider.notifier).bump(),
  );
  ref.listen<AsyncValue<SessionState>>(sessionProvider, (_, next) {
    final session = next.value;
    unawaited(ref.read(localeProvider.notifier).loadForUser(session?.user?.id));
    unawaited(
      controller.updateSession(
        authenticated: session?.isAuthenticated ?? false,
        userId: session?.user?.id,
        societyId: session?.society?.id,
        initialSyncComplete: session?.initialCloudSyncComplete ?? false,
      ),
    );
  }, fireImmediately: true);
  ref.onDispose(controller.dispose);
  return controller;
});

// --- Auth & Session Management ---

class SessionState {
  const SessionState({
    this.user,
    this.society,
    this.pool,
    this.pendingEmailVerificationEmail,
    this.pendingEmailVerificationPurpose,
    this.passwordRecoveryRequired = false,
    this.passwordRecoveryEmail,
    this.initialCloudSyncComplete = false,
  });

  final User? user;
  final Society? society;
  final Pool? pool;

  /// When non-null the user must verify this email with a 6-digit OTP before
  /// any app screen or data is reachable.
  final String? pendingEmailVerificationEmail;
  final EmailOtpPurpose? pendingEmailVerificationPurpose;

  /// True after a recovery OTP was accepted and before a new password is set.
  final bool passwordRecoveryRequired;
  final String? passwordRecoveryEmail;
  final bool initialCloudSyncComplete;

  bool get needsEmailVerification =>
      pendingEmailVerificationEmail != null && !passwordRecoveryRequired;
  bool get isAuthenticated =>
      user != null && !needsEmailVerification && !passwordRecoveryRequired;

  /// OAuth sign-ups (e.g. Google) arrive without a chosen role; the user must
  /// pick one on the registration screen before using the app.
  bool get needsRegistrationCompletion =>
      isAuthenticated && user != null && !user!.registrationCompleted;
  bool get hasSociety => society != null;
  bool get hasPool => pool != null;
  UserRole get role =>
      user != null ? UserRole.fromDb(user!.role) : UserRole.resident;
}

/// Result of a sign-in/sign-up attempt.
///
/// Errors are returned instead of thrown so the UI can show the real cause.
/// [emailToVerify] means the next step is the email OTP screen.
class AuthOutcome {
  const AuthOutcome._({this.error, this.emailToVerify, this.notice});

  const AuthOutcome.success() : this._();
  const AuthOutcome.failure(String message) : this._(error: message);
  const AuthOutcome.emailVerificationRequired(String email, {String? notice})
    : this._(emailToVerify: email, notice: notice);

  final String? error;
  final String? emailToVerify;
  final String? notice;

  bool get needsEmailVerification => emailToVerify != null;
}

class SessionNotifier extends AsyncNotifier<SessionState> {
  static const _activeUserKey = 'active_user_id';
  static const _uuid = Uuid();
  StreamSubscription<AuthState>? _authSubscription;
  String? _hydratingAuthUserId;
  bool _manualAuthRequestInFlight = false;
  bool _signingOut = false;

  @override
  Future<SessionState> build() async {
    final stopwatch = Stopwatch()..start();
    final repo = ref.watch(repositoryProvider);
    final supabase = ref.read(supabaseClientProvider);
    final syncService = ref.read(syncServiceProvider);
    final prefs = await SharedPreferences.getInstance();
    debugPrint('[session] prefs loaded @ ${stopwatch.elapsedMilliseconds}ms');

    if (supabase != null && _authSubscription == null) {
      _authSubscription = supabase.auth.onAuthStateChange.listen((change) {
        final event = change.event;
        if (event == AuthChangeEvent.signedIn ||
            event == AuthChangeEvent.userUpdated) {
          final changedUser = change.session?.user;
          if (changedUser != null && !_manualAuthRequestInFlight) {
            unawaited(_handleAuthUser(changedUser));
          }
        } else if (event == AuthChangeEvent.signedOut && !_signingOut) {
          unawaited(_handleExternalSignOut());
        }
      });
      ref.onDispose(() => _authSubscription?.cancel());
    }

    // A recovery session must never reach the dashboard before the password
    // is changed. This flag is persisted so app restarts keep the gate.
    if (prefs.getBool(passwordRecoveryPendingKey) ?? false) {
      return SessionState(
        passwordRecoveryRequired: true,
        passwordRecoveryEmail: prefs.getString(passwordRecoveryEmailKey),
      );
    }

    // A signup/step-up code was sent: resume on the OTP screen even if the
    // browser or app was closed before the code was entered.
    final pendingEmail = prefs.getString(pendingEmailKey);
    if (pendingEmail != null && pendingEmail.trim().isNotEmpty) {
      final rawPurpose = prefs.getString(pendingEmailPurposeKey);
      return SessionState(
        pendingEmailVerificationEmail: pendingEmail.trim(),
        pendingEmailVerificationPurpose:
            rawPurpose == EmailOtpPurpose.signup.name
            ? EmailOtpPurpose.signup
            : EmailOtpPurpose.emailStepUp,
      );
    }

    User? user;
    final authUser = supabase?.auth.currentUser;

    if (supabase != null) {
      // Cloud mode: never restore an arbitrary local account. A Supabase Auth
      // session is required, and the cloud profile is the source of truth for
      // verification, role, status and society membership.
      if (authUser == null) return const SessionState();

      user = await repo.getUserById(authUser.id);
      if (user == null) {
        await syncService.pullUserProfileAndSociety(authUser.id);
        user = await repo.getUserById(authUser.id);
      }
      if (user == null) return const SessionState();

      if (authUser.emailConfirmedAt == null || !user.emailVerified) {
        return SessionState(
          pendingEmailVerificationEmail: authUser.email ?? user.emailOrPhone,
          pendingEmailVerificationPurpose: EmailOtpPurpose.emailStepUp,
        );
      }
    } else {
      // Offline/testing mode only. The app never invents a session from the
      // first local row; it requires the last explicitly selected account.
      final savedUserId = prefs.getString(_activeUserKey);
      if (savedUserId != null) {
        user = await repo.getUserById(savedUserId);
      }
    }

    debugPrint('[session] local profile @ ${stopwatch.elapsedMilliseconds}ms');

    if (user != null &&
        UserAccountStatus.fromDb(user.status) == UserAccountStatus.suspended) {
      user = null;
    }

    final related = await Future.wait<Object?>([
      if (user?.societyId != null) repo.getSociety(user!.societyId!),
      if (user?.poolId != null) repo.getPool(user!.poolId!),
    ]);
    final society = user?.societyId == null ? null : related.first as Society?;
    Pool? pool = user?.poolId == null ? null : related.last as Pool?;
    if (pool == null && society?.poolId != null) {
      pool = await repo.getPool(society!.poolId!);
    }
    debugPrint('[session] restored in ${stopwatch.elapsedMilliseconds}ms');

    final restored = SessionState(user: user, society: society, pool: pool);
    return restored;
  }

  Future<void> _handleAuthUser(supabase_auth.User authUser) async {
    if (_hydratingAuthUserId == authUser.id ||
        state.value?.user?.id == authUser.id)
      return;
    _hydratingAuthUserId = authUser.id;
    try {
      final sync = ref.read(syncServiceProvider);
      final repo = ref.read(repositoryProvider);
      await sync.pullUserProfileAndSociety(authUser.id);
      final user = await repo.getUserById(authUser.id);
      if (user == null) return;
      if (UserAccountStatus.fromDb(user.status) ==
          UserAccountStatus.suspended) {
        state = const AsyncData(SessionState());
        await ref.read(supabaseClientProvider)?.auth.signOut();
        return;
      }
      final related = await Future.wait<Object?>([
        if (user.societyId != null) repo.getSociety(user.societyId!),
        if (user.poolId != null) repo.getPool(user.poolId!),
      ]);
      final society = user.societyId == null ? null : related.first as Society?;
      var pool = user.poolId == null ? null : related.last as Pool?;
      if (pool == null && society?.poolId != null) {
        pool = await repo.getPool(society!.poolId!);
      }
      if (authUser.emailConfirmedAt == null || !user.emailVerified) {
        state = AsyncData(
          SessionState(
            pendingEmailVerificationEmail: authUser.email ?? user.emailOrPhone,
            pendingEmailVerificationPurpose: EmailOtpPurpose.emailStepUp,
          ),
        );
      } else {
        state = AsyncData(
          SessionState(user: user, society: society, pool: pool),
        );
      }
    } catch (e) {
      debugPrint('[session] auth update failed: $e');
    } finally {
      if (_hydratingAuthUserId == authUser.id) _hydratingAuthUserId = null;
    }
  }

  Future<AuthOutcome> signInWithSupabaseEmail({
    required String email,
    String username = '',
    required String password,
    required bool isSignUp,
    required String name,
    required UserRole role,
    String phone = '',
    BuyerType buyerType = BuyerType.individual,
    String organizationName = '',
    String businessType = '',
    String country = 'Pakistan',
    String region = '',
    String district = '',
    String city = '',
    String? societyId,
    String jurisdictionType = 'society',
    String address = '',
    String contactPerson = '',
  }) async {
    if (isSignUp && !role.canPublicSelfRegister) {
      return AuthOutcome.failure(
        '${role.label} accounts can only be created by a Super Admin.',
      );
    }
    final supabase = ref.read(supabaseClientProvider);
    if (supabase == null) {
      return const AuthOutcome.failure('Supabase not initialized.');
    }

    final stopwatch = Stopwatch()..start();
    final contact = email.trim();
    if (isSignUp && !contact.contains('@')) {
      return const AuthOutcome.failure(
        'Enter a valid email address to create an account.',
      );
    }
    if (isSignUp && !contact.trim().toLowerCase().endsWith('@gmail.com')) {
      return const AuthOutcome.failure(
        'Use a Gmail address ending in @gmail.com to sign up.',
      );
    }
    if (isSignUp &&
        !RegExp(r'^[a-zA-Z0-9._]{6,30}$').hasMatch(username.trim())) {
      return const AuthOutcome.failure(
        'Use a username with 6–30 letters, numbers, dots or underscores.',
      );
    }
    if (isSignUp &&
        role.isResidentLike &&
        jurisdictionType == 'society' &&
        (societyId == null || societyId.trim().isEmpty)) {
      return const AuthOutcome.failure(
        'Choose your society or select the government / public area option.',
      );
    }
    // Staff sign in with a username; Supabase Auth needs the mapped email.
    // Sign-up must use the typed address, never a resolved demo account.
    final resolvedEmail = contact.contains('@')
        ? contact
        : (isSignUp ? contact : await resolveLoginEmail(contact));
    if (!isSignUp && !contact.contains('@') && resolvedEmail == null) {
      return const AuthOutcome.failure(
        'Username not found. Enter your full email address or ensure your '
        'account username is registered in the cloud.',
      );
    }
    final loginEmail = (resolvedEmail ?? contact).trim().toLowerCase();
    debugPrint(
      '[login] resolved identifier @ ${stopwatch.elapsedMilliseconds}ms',
    );
    var usernameConflict = false;
    try {
      if (isSignUp) {
        final usernameAvailable = await supabase.rpc(
          'is_username_available',
          params: {'p_username': username.trim().toLowerCase()},
        );
        usernameConflict = usernameAvailable != true;
        final response = await supabase.auth
            .signUp(
              email: loginEmail,
              password: password,
              data: {
                'name': name.trim(),
                'username': username.trim().toLowerCase(),
                'role': role.dbValue,
                'phone': phone.trim(),
                'organization_name': organizationName.trim(),
                'business_type': businessType.trim(),
                'buyer_type': buyerType.dbValue,
                'country': country.trim(),
                'region': region.trim(),
                'district': district.trim(),
                'city': city.trim(),
                if (societyId != null) 'society_id': societyId,
                'jurisdiction_type': jurisdictionType,
                'address': address.trim(),
                'contact_person': contactPerson.trim(),
              },
            )
            .timeout(const Duration(seconds: 30));
        debugPrint(
          '[login] supabase.auth.signUp @ ${stopwatch.elapsedMilliseconds}ms',
        );
        if (response.user == null) {
          return const AuthOutcome.failure(
            'Could not create the account. Please try again.',
          );
        }

        // Supabase deliberately returns an empty identities array for an
        // address that already has an account, instead of exposing an error.
        // Supabase obscures duplicate addresses by returning no identities.
        // Report the existing account clearly instead of advancing signup.
        final repeatedSignup = response.user!.identities?.isEmpty ?? false;
        if (repeatedSignup) {
          return const AuthOutcome.failure(
            'An account with this Gmail already exists. Sign in or use another Gmail address.',
          );
        }

        // Supabase only returns a session here when email confirmation is
        // disabled. Never allow that shortcut: sign out and require an OTP.
        if (response.session != null) {
          await supabase.auth.signOut();
        }

        // `signUp` already sent the "Confirm signup" email (which contains
        // {{ .Token }}). Do not send a second magic-link email here.
        await ref
            .read(emailOtpFlowProvider.notifier)
            .start(email: loginEmail, purpose: EmailOtpPurpose.signup);
        state = AsyncData(
          SessionState(
            pendingEmailVerificationEmail: loginEmail,
            pendingEmailVerificationPurpose: EmailOtpPurpose.signup,
          ),
        );
        return AuthOutcome.emailVerificationRequired(
          loginEmail,
          notice:
              'We sent a 6-digit verification code to $loginEmail. Check your Spam/Junk folder if it is not in your inbox.',
        );
      }

      _manualAuthRequestInFlight = true;
      final response = await supabase.auth
          .signInWithPassword(email: loginEmail, password: password)
          .timeout(const Duration(seconds: 30));
      debugPrint('[login] supabase.auth @ ${stopwatch.elapsedMilliseconds}ms');

      if (response.user == null) {
        _manualAuthRequestInFlight = false;
        return const AuthOutcome.failure('Sign-in failed.');
      }
      final outcome = await _completeCloudLogin(
        authUserId: response.user!.id,
        fallbackName: name,
        contact: loginEmail,
        fallbackRole: role,
        isSignUp: false,
        phone: phone,
        buyerType: buyerType,
        organizationName: organizationName,
        businessType: businessType,
        country: country,
        region: region,
        district: district,
        city: city,
        jurisdictionType: jurisdictionType,
        address: address,
        contactPerson: contactPerson,
      );
      _manualAuthRequestInFlight = false;
      return outcome;
    } on AuthException catch (e) {
      _manualAuthRequestInFlight = false;
      final message = e.message.toLowerCase();
      if (isSignUp &&
          (message.contains('username') || message.contains('unique'))) {
        return const AuthOutcome.failure(
          'Username already taken. Try a unique username.',
        );
      }
      if (isSignUp &&
          (message.contains('already registered') ||
              message.contains('already exists'))) {
        return const AuthOutcome.failure(
          'An account with this Gmail already exists. Sign in or use another Gmail address.',
        );
      }
      if (isSignUp && usernameConflict) {
        return const AuthOutcome.failure(
          'Username already taken. Try a unique username.',
        );
      }
      if (e.code == 'email_not_confirmed' ||
          message.contains('not confirmed')) {
        try {
          await supabase.auth
              .resend(email: loginEmail, type: OtpType.signup)
              .timeout(const Duration(seconds: 30));
        } catch (resendError) {
          debugPrint('[login] resend signup code failed: $resendError');
        }
        await ref
            .read(emailOtpFlowProvider.notifier)
            .start(email: loginEmail, purpose: EmailOtpPurpose.signup);
        state = AsyncData(
          SessionState(
            pendingEmailVerificationEmail: loginEmail,
            pendingEmailVerificationPurpose: EmailOtpPurpose.signup,
          ),
        );
        return AuthOutcome.emailVerificationRequired(
          loginEmail,
          notice:
              'This account is not verified yet. We sent a new code to '
              '$loginEmail.',
        );
      }
      return AuthOutcome.failure(e.message);
    } on TimeoutException {
      _manualAuthRequestInFlight = false;
      return const AuthOutcome.failure(
        'The server did not respond. Check your connection and try again.',
      );
    } catch (e) {
      _manualAuthRequestInFlight = false;
      return AuthOutcome.failure('Sign-in failed: $e');
    }
  }

  /// Verifies a 6-digit email code for signup or a legacy step-up login.
  Future<AuthOutcome> verifyEmailOtp({
    required String email,
    required String token,
    required EmailOtpPurpose purpose,
  }) async {
    final supabase = ref.read(supabaseClientProvider);
    if (supabase == null) {
      return const AuthOutcome.failure('Supabase not initialized.');
    }
    final normalized = email.trim().toLowerCase();
    try {
      final response = await supabase.auth
          .verifyOTP(
            email: normalized,
            token: token.trim(),
            type: purpose == EmailOtpPurpose.signup
                ? OtpType.signup
                : OtpType.email,
          )
          .timeout(const Duration(seconds: 30));
      if (response.user == null || response.session == null) {
        return const AuthOutcome.failure(
          'That code is invalid or has expired. Request a new code.',
        );
      }

      // Server-side proof: the RPC only succeeds when the JWT came from an
      // email OTP. If the Phase 1 migration has not been applied yet the RPC
      // is absent; the auth.users confirmation trigger still updates the
      // profile for new signups, so this is best-effort during rollout.
      try {
        await ref.read(syncServiceProvider).markMyEmailVerified();
      } catch (e) {
        debugPrint('[auth] mark_my_email_verified unavailable: $e');
      }

      final meta = response.user!.userMetadata ?? const <String, dynamic>{};
      final fallbackRole = UserRole.fromDb(
        (meta['role'] as String?) ?? UserRole.resident.dbValue,
      );
      return await _completeCloudLogin(
        authUserId: response.user!.id,
        fallbackName: (meta['name'] as String?) ?? '',
        contact: (response.user!.email ?? normalized).trim().toLowerCase(),
        fallbackRole: fallbackRole,
        isSignUp: purpose == EmailOtpPurpose.signup,
        phone: (meta['phone'] as String?) ?? '',
        buyerType: BuyerType.fromDb(
          (meta['buyer_type'] as String?) ?? BuyerType.individual.dbValue,
        ),
        organizationName: (meta['organization_name'] as String?) ?? '',
        businessType: (meta['business_type'] as String?) ?? '',
        country: (meta['country'] as String?) ?? 'Pakistan',
        region: (meta['region'] as String?) ?? '',
        district: (meta['district'] as String?) ?? '',
        city: (meta['city'] as String?) ?? '',
        jurisdictionType: (meta['jurisdiction_type'] as String?) ?? 'society',
        address: (meta['address'] as String?) ?? '',
        contactPerson: (meta['contact_person'] as String?) ?? '',
        emailOtpVerified: true,
      );
    } on AuthException catch (e) {
      return AuthOutcome.failure(e.message);
    } on TimeoutException {
      return const AuthOutcome.failure(
        'The server did not respond. Check your connection and try again.',
      );
    } catch (e) {
      return AuthOutcome.failure('Verification failed: $e');
    }
  }

  final List<DateTime> _otpSendTimestamps = [];

  String? _checkOtpRateLimit() {
    final now = DateTime.now();
    _otpSendTimestamps.removeWhere(
      (t) => now.difference(t) > const Duration(minutes: 15),
    );
    if (_otpSendTimestamps.isNotEmpty &&
        now.difference(_otpSendTimestamps.last) < const Duration(seconds: 60)) {
      final wait = 60 - now.difference(_otpSendTimestamps.last).inSeconds;
      return 'Please wait ${wait}s before requesting another code.';
    }
    if (_otpSendTimestamps.length >= 5) {
      return 'Too many OTP requests. Please wait 15 minutes and try again.';
    }
    _otpSendTimestamps.add(now);
    return null;
  }

  /// Sends a fresh 6-digit code for the current OTP screen.
  Future<String?> resendEmailOtp({
    required String email,
    required EmailOtpPurpose purpose,
  }) async {
    final rateErr = _checkOtpRateLimit();
    if (rateErr != null) return rateErr;
    final supabase = ref.read(supabaseClientProvider);
    if (supabase == null) return 'Supabase not initialized.';
    final normalized = email.trim().toLowerCase();
    try {
      if (purpose == EmailOtpPurpose.signup) {
        await supabase.auth
            .resend(email: normalized, type: OtpType.signup)
            .timeout(const Duration(seconds: 30));
      } else {
        await supabase.auth
            .signInWithOtp(email: normalized, shouldCreateUser: false)
            .timeout(const Duration(seconds: 30));
      }
      return null;
    } on AuthException catch (e) {
      return e.message;
    } on TimeoutException {
      return 'The server did not respond. Check your connection and try again.';
    } catch (e) {
      return 'Could not send the code: $e';
    }
  }

  /// Sends a recovery code. Returns null for every valid email address so the
  /// screen never reveals whether an account exists.
  Future<String?> requestPasswordReset(String email) async {
    final supabase = ref.read(supabaseClientProvider);
    if (supabase == null) return 'Cloud authentication is not configured.';
    final normalized = email.trim().toLowerCase();
    if (!normalized.contains('@')) {
      return 'Enter a valid email address.';
    }
    try {
      await supabase.auth
          .resetPasswordForEmail(normalized)
          .timeout(const Duration(seconds: 30));
    } catch (e) {
      // Deliberately swallow "user not found" and SMTP detail so the UI cannot
      // be used to enumerate registered addresses.
      debugPrint('[recovery] resetPasswordForEmail failed: $e');
    }
    return null;
  }

  /// Accepts the recovery OTP and locks the app on the new-password step.
  Future<String?> verifyRecoveryOtp({
    required String email,
    required String token,
  }) async {
    final supabase = ref.read(supabaseClientProvider);
    if (supabase == null) return 'Cloud authentication is not configured.';
    try {
      final response = await supabase.auth
          .verifyOTP(
            email: email.trim().toLowerCase(),
            token: token.trim(),
            type: OtpType.recovery,
          )
          .timeout(const Duration(seconds: 30));
      if (response.user == null || response.session == null) {
        return 'That code is invalid or has expired. Request a new code.';
      }
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(passwordRecoveryPendingKey, true);
      await prefs.setString(
        passwordRecoveryEmailKey,
        email.trim().toLowerCase(),
      );
      state = AsyncData(
        SessionState(
          passwordRecoveryRequired: true,
          passwordRecoveryEmail: email.trim().toLowerCase(),
        ),
      );
      return null;
    } on AuthException catch (e) {
      return e.message;
    } on TimeoutException {
      return 'The server did not respond. Check your connection and try again.';
    } catch (e) {
      return 'Verification failed: $e';
    }
  }

  /// Sets the new password, signs out, and clears the recovery gate.
  Future<String?> updateRecoveredPassword(String password) async {
    final supabase = ref.read(supabaseClientProvider);
    if (supabase == null) return 'Cloud authentication is not configured.';
    if (password.length < 8) {
      return 'Password must be at least 8 characters.';
    }
    try {
      await supabase.auth
          .updateUser(UserAttributes(password: password))
          .timeout(const Duration(seconds: 30));
      await signOut();
      return null;
    } on AuthException catch (e) {
      return e.message;
    } on TimeoutException {
      return 'The server did not respond. Check your connection and try again.';
    } catch (e) {
      return 'Could not update the password: $e';
    }
  }

  Future<AuthOutcome> _completeCloudLogin({
    required String authUserId,
    required String fallbackName,
    required String contact,
    required UserRole fallbackRole,
    bool isSignUp = false,
    String phone = '',
    BuyerType buyerType = BuyerType.individual,
    String organizationName = '',
    String businessType = '',
    String country = 'Pakistan',
    String region = '',
    String district = '',
    String city = '',
    String jurisdictionType = 'society',
    String address = '',
    String contactPerson = '',
    bool emailOtpVerified = false,
  }) async {
    final stopwatch = Stopwatch()..start();
    final repo = ref.read(repositoryProvider);
    final sync = ref.read(syncServiceProvider);
    final prefs = await SharedPreferences.getInstance();
    final supabase = ref.read(supabaseClientProvider);

    // Only this request blocks the login: the profile + its society.
    try {
      await sync
          .pullUserProfileAndSociety(authUserId)
          .timeout(const Duration(seconds: 15));
    } catch (e) {
      debugPrint('[login] profile fetch failed: $e');
    }
    debugPrint('[login] profile fetched @ ${stopwatch.elapsedMilliseconds}ms');

    var user = await repo.getUserById(authUserId);
    if (user == null) {
      if (!isSignUp) {
        await supabase?.auth.signOut();
        return const AuthOutcome.failure(
          'Could not load your profile from the server. Please try again.',
        );
      }
      final meta =
          supabase?.auth.currentUser?.userMetadata ?? const <String, dynamic>{};
      final effectiveRole = UserRole.fromDb(
        (meta['role'] as String?) ?? fallbackRole.dbValue,
      );
      user = await repo.upsertUser(
        id: authUserId,
        name: fallbackName.trim().isEmpty
            ? ((meta['name'] as String?) ?? '')
            : fallbackName,
        emailOrPhone: contact,
        phone: phone.isEmpty ? ((meta['phone'] as String?) ?? '') : phone,
        role: effectiveRole,
        emailVerified: emailOtpVerified,
        buyerType: buyerType,
        organizationName: organizationName,
        businessType: businessType,
        country: country,
        region: region,
        district: district,
        city: city,
        jurisdictionType: jurisdictionType,
        address: address,
        contactPerson: contactPerson,
      );
    }

    if (user.status == 'suspended') {
      await supabase?.auth.signOut();
      return const AuthOutcome.failure('Account suspended.');
    }

    // Server is the source of truth: the profile flag must be true. Legacy
    // accounts flagged by the Phase 1 migration are sent through a one-time
    // email OTP step-up instead of being allowed into the app.
    if (!emailOtpVerified && !user.emailVerified) {
      final pendingEmail = user.emailOrPhone.contains('@')
          ? user.emailOrPhone.trim().toLowerCase()
          : contact.trim().toLowerCase();
      String? notice;
      try {
        await supabase?.auth
            .signInWithOtp(email: pendingEmail, shouldCreateUser: false)
            .timeout(const Duration(seconds: 30));
        notice = 'We sent a 6-digit verification code to $pendingEmail.';
      } catch (e) {
        debugPrint('[login] step-up code failed: $e');
        notice = 'Tap "Resend code" to request a verification code.';
      }
      await ref
          .read(emailOtpFlowProvider.notifier)
          .start(email: pendingEmail, purpose: EmailOtpPurpose.emailStepUp);
      state = AsyncData(
        SessionState(
          pendingEmailVerificationEmail: pendingEmail,
          pendingEmailVerificationPurpose: EmailOtpPurpose.emailStepUp,
        ),
      );
      return AuthOutcome.emailVerificationRequired(
        pendingEmail,
        notice: notice,
      );
    }

    await prefs.setString(_activeUserKey, user.id);
    await ref.read(emailOtpFlowProvider.notifier).clear();
    final signedInUser = user;
    var initialCloudSyncComplete = false;
    try {
      await sync
          .syncAll(societyId: signedInUser.societyId)
          .timeout(const Duration(seconds: 15));
      initialCloudSyncComplete = true;
    } catch (e) {
      // Keep sign-in available on a slow or offline connection. The realtime
      // controller retries after the session is visible.
      debugPrint('[login] initial data sync deferred: $e');
    }
    final activeUser = await repo.getUserById(signedInUser.id) ?? signedInUser;
    final society = activeUser.societyId != null
        ? await repo.getSociety(activeUser.societyId!)
        : null;

    Pool? pool;
    if (activeUser.poolId != null) {
      pool = await repo.getPool(activeUser.poolId!);
    } else if (society?.poolId != null) {
      pool = await repo.getPool(society!.poolId!);
    }

    // Wait for the first role-scoped pull so the dashboard does not briefly
    // render as empty and require a manual refresh after a fresh login.
    state = AsyncData(
      SessionState(
        user: activeUser,
        society: society,
        pool: pool,
        initialCloudSyncComplete: initialCloudSyncComplete,
      ),
    );
    debugPrint('[login] session ready @ ${stopwatch.elapsedMilliseconds}ms');
    return const AuthOutcome.success();
  }

  /// Starts Google OAuth sign-in. On web this redirects to Google and back;
  /// the session is picked up automatically on return.
  Future<AuthOutcome> signInWithGoogle() async {
    final supabase = ref.read(supabaseClientProvider);
    if (supabase == null) {
      return const AuthOutcome.failure('Supabase not initialized.');
    }
    try {
      await supabase.auth.signInWithOAuth(
        OAuthProvider.google,
        // Mobile needs a registered deep-link scheme; web uses the site URL.
        redirectTo: kIsWeb ? null : 'carboncredit://login-callback',
      );
      return const AuthOutcome.success();
    } on AuthException catch (e) {
      return AuthOutcome.failure(e.message);
    } catch (e) {
      return AuthOutcome.failure('Google sign-in failed: $e');
    }
  }

  /// Finishes an OAuth registration: the user picks their role and profile
  /// details server-side via the complete_my_registration RPC.
  Future<AuthOutcome> completeRegistration({
    required String name,
    required String username,
    required String phone,
    required UserRole role,
    required BuyerType buyerType,
    required String organizationName,
    required String businessType,
    required String country,
    required String region,
    required String district,
    required String city,
    String? societyId,
    required String jurisdictionType,
    required String address,
    required String contactPerson,
  }) async {
    final supabase = ref.read(supabaseClientProvider);
    if (supabase == null) {
      return const AuthOutcome.failure('Supabase not initialized.');
    }
    if (!role.canPublicSelfRegister) {
      return AuthOutcome.failure(
        '${role.label} accounts can only be created by a Super Admin.',
      );
    }
    try {
      final email =
          supabase.auth.currentUser?.email?.trim().toLowerCase() ?? '';
      if (!email.endsWith('@gmail.com')) {
        return const AuthOutcome.failure(
          'Use a Gmail address ending in @gmail.com to sign up.',
        );
      }
      if (!RegExp(r'^[a-zA-Z0-9._]{6,30}$').hasMatch(username.trim())) {
        return const AuthOutcome.failure(
          'Use a username with 6–30 letters, numbers, dots or underscores.',
        );
      }
      final usernameAvailable = await supabase.rpc(
        'is_username_available',
        params: {'p_username': username.trim().toLowerCase()},
      );
      if (usernameAvailable != true) {
        return const AuthOutcome.failure(
          'Username already taken. Try a unique username.',
        );
      }
      await supabase.rpc(
        'set_registration_username',
        params: {'p_username': username.trim().toLowerCase()},
      );
      if (role.isResidentLike && jurisdictionType == 'society') {
        if (societyId == null || societyId.trim().isEmpty) {
          return const AuthOutcome.failure(
            'Choose your society or select the government / public area option.',
          );
        }
        await supabase.rpc(
          'set_registration_society',
          params: {
            'p_society_id': societyId,
            'p_role': role.dbValue,
            'p_country': country.trim(),
            'p_region': region.trim(),
            'p_district': district.trim(),
            'p_city': city.trim(),
          },
        );
      }
      await supabase
          .rpc(
            'complete_my_registration',
            params: {
              'p_name': name.trim(),
              'p_phone': phone.trim(),
              'p_role': role.dbValue,
              'p_buyer_type': buyerType.dbValue,
              'p_organization_name': organizationName.trim(),
              'p_business_type': businessType.trim(),
              'p_country': country.trim(),
              'p_region': region.trim(),
              'p_district': district.trim(),
              'p_city': city.trim(),
              'p_jurisdiction_type': jurisdictionType,
              'p_address': address.trim(),
              'p_contact_person': contactPerson.trim(),
            },
          )
          .timeout(const Duration(seconds: 30));
      final uid = supabase.auth.currentUser?.id;
      if (uid != null) {
        try {
          await ref.read(syncServiceProvider).pullUserProfileAndSociety(uid);
        } catch (_) {}
      }
      ref.invalidateSelf();
      return const AuthOutcome.success();
    } on AuthException catch (e) {
      return AuthOutcome.failure(e.message);
    } on PostgrestException catch (e) {
      return AuthOutcome.failure(e.message);
    } on TimeoutException {
      return const AuthOutcome.failure(
        'The server did not respond. Check your connection and try again.',
      );
    } catch (e) {
      return AuthOutcome.failure('Could not save your registration: $e');
    }
  }

  /// Maps a username (or email) to the email Supabase Auth expects.
  ///
  /// The local DB can hold a seed account and a cloud account with the same
  /// username, so prefer an exact email/local-part match, then a real password
  /// hash, then the most recently updated row.
  Future<String?> resolveLoginEmail(String contact) async {
    final supabase = ref.read(supabaseClientProvider);
    if (supabase != null) {
      try {
        final rpcResult = await supabase.rpc(
          'resolve_login_email',
          params: {'p_identifier': contact.trim()},
        );
        if (rpcResult is String && rpcResult.trim().isNotEmpty) {
          return rpcResult.trim();
        }
      } catch (_) {}
      try {
        final row = await supabase
            .from('users')
            .select('email')
            .eq('username', contact.trim().toLowerCase())
            .maybeSingle();
        final email = (row?['email'] as String?)?.trim();
        if (email != null && email.isNotEmpty) return email;
      } catch (_) {}
    }
    final matches = await ref
        .read(repositoryProvider)
        .getUsersByEmailOrPhone(contact);
    if (matches.isNotEmpty) {
      return _pickLoginAccount(matches, contact: contact).emailOrPhone;
    }
    return null;
  }

  User _pickLoginAccount(
    List<User> matches, {
    required String contact,
    String? password,
  }) {
    final normalized = contact.trim().toLowerCase();
    final candidates = password == null
        ? matches
        : matches
              .where(
                (u) =>
                    u.passwordHash.isEmpty ||
                    PasswordHasher.verify(password, u.passwordHash),
              )
              .toList();
    if (candidates.isEmpty) return matches.first;

    int score(User u) {
      var value = 0;
      final email = u.emailOrPhone.toLowerCase();
      if (email == normalized) value += 8;
      if (email.split('@').first == normalized) value += 4;
      if (u.username.toLowerCase() == normalized) value += 2;
      if (u.passwordHash.isNotEmpty) value += 1;
      return value;
    }

    candidates.sort((a, b) {
      final byScore = score(b).compareTo(score(a));
      if (byScore != 0) return byScore;
      return b.updatedAt.compareTo(a.updatedAt);
    });
    return candidates.first;
  }

  Future<String?> signInLocal({
    required String name,
    required String emailOrPhone,
    String phone = '',
    String password = '',
    bool isSignUp = true,
    UserRole role = UserRole.resident,
    BuyerType buyerType = BuyerType.individual,
    String organizationName = '',
    String country = 'Pakistan',
    String address = '',
    String contactPerson = '',
  }) async {
    final stopwatch = Stopwatch()..start();
    final repo = ref.read(repositoryProvider);
    final prefs = await SharedPreferences.getInstance();
    final contact = emailOrPhone.trim();
    final matches = await repo.getUsersByEmailOrPhone(contact);

    if (!isSignUp) {
      if (matches.isEmpty) return 'Account not found.';
      final signedIn = _pickLoginAccount(
        matches,
        contact: contact,
        password: password,
      );
      if (signedIn.passwordHash.isNotEmpty &&
          !PasswordHasher.verify(password, signedIn.passwordHash)) {
        return 'Incorrect password.';
      }
      await prefs.setString(_activeUserKey, signedIn.id);
      final society = signedIn.societyId != null
          ? await repo.getSociety(signedIn.societyId!)
          : null;
      final poolId = signedIn.poolId ?? society?.poolId;
      final pool = poolId != null ? await repo.getPool(poolId) : null;
      state = AsyncData(
        SessionState(user: signedIn, society: society, pool: pool),
      );
      ref.read(refreshCounterProvider.notifier).bump();
      debugPrint(
        '[login] offline sign-in @ ${stopwatch.elapsedMilliseconds}ms',
      );
      return null;
    }

    if (!role.canPublicSelfRegister) {
      return '${role.label} accounts cannot self-register.';
    }

    final existing = matches.isEmpty ? null : matches.first;
    final user = await repo.upsertUser(
      id: existing?.id ?? _uuid.v4(),
      name: name.trim(),
      emailOrPhone: contact,
      phone: phone,
      role: role,
      emailVerified: true,
      buyerType: role == UserRole.carbonCreditBuyer ? buyerType : null,
      organizationName: organizationName,
      country: country,
      address: address,
      contactPerson: contactPerson,
      passwordHash: password.isNotEmpty ? PasswordHasher.hash(password) : '',
    );
    await prefs.setString(_activeUserKey, user.id);
    state = AsyncData(SessionState(user: user));
    ref.read(refreshCounterProvider.notifier).bump();
    return null;
  }

  Future<void> createStaffAccount({
    required String name,
    required String email,
    required String username,
    required String phone,
    required UserRole role,
    required String societyId,
    required String initialPassword,
  }) async {
    final actor = state.value?.user;
    if (actor == null || !UserRole.fromDb(actor.role).isSuperAdmin) {
      throw StateError('Only a Super Admin can create staff accounts.');
    }
    if (!role.canManageSociety && role != UserRole.environmentalOfficer) {
      throw StateError('${role.label} is not a staff role.');
    }
    if (initialPassword.length < 8) {
      throw StateError('Initial password must be at least 8 characters.');
    }
    if (societyId.trim().isEmpty) {
      throw StateError('Select the society this staff member belongs to.');
    }

    final sync = ref.read(syncServiceProvider);
    final supabase = ref.read(supabaseClientProvider);
    final userId = _uuid.v4();
    var isCloud = sync.hasCloudSession;

    // Supabase restores a persisted web session asynchronously. Give it a
    // moment, then require it: a local-only staff account can never sign in.
    if (!isCloud && supabase != null) {
      for (var i = 0; i < 10 && !isCloud; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 150));
        isCloud = supabase.auth.currentUser != null;
      }
    }
    if (!isCloud && supabase != null) {
      throw StateError(
        'Cloud sign-in is required to create staff accounts. Sign out and '
        'sign in again, then retry.',
      );
    }

    // Demo/seed societies use ids like "seed-soc-islamabad" locally, while the
    // cloud profile and RPC require the real Supabase UUID. Resolve once and use
    // the same id for both the Auth profile and the local mirror.
    var effectiveSocietyId = societyId;
    if (isCloud && !isUuidValue(societyId)) {
      final local = await ref.read(repositoryProvider).getSociety(societyId);
      if (local == null) {
        throw StateError('Select a valid society.');
      }
      final resolved = await _resolveCloudSocietyId(sync: sync, local: local);
      if (resolved == null) {
        throw StateError(
          'This society is not available in the cloud yet. Run Sync Now and '
          'try again.',
        );
      }
      effectiveSocietyId = resolved;
    }

    // Single online provisioning path: the SECURITY DEFINER RPC creates the
    // Supabase Auth user + public profile in one transaction. The client never
    // handles a service-role key.
    if (isCloud) {
      await sync.createStaffAccountRemote(
        userId: userId,
        name: name,
        username: username,
        email: email,
        phone: phone,
        role: role,
        societyId: effectiveSocietyId,
        password: initialPassword,
      );
    }

    try {
      await ref
          .read(repositoryProvider)
          .createStaffAccountBySuperAdmin(
            actorId: actor.id,
            id: userId,
            name: name,
            email: email,
            username: username,
            phone: phone,
            role: role,
            societyId: effectiveSocietyId,
            initialPassword: initialPassword,
          );
    } catch (e) {
      // Never leave an orphaned Auth user behind if the local mirror fails.
      if (isCloud) {
        try {
          await sync.deleteUserRemote(userId);
        } catch (rollbackError) {
          debugPrint('[staff] rollback failed for $userId: $rollbackError');
          throw StateError(
            'Staff profile could not be saved locally ($e) and the cloud '
            'account rollback also failed ($rollbackError). Contact support '
            'with user id $userId.',
          );
        }
      }
      rethrow;
    }
    ref.read(refreshCounterProvider.notifier).bump();
  }

  /// Maps a local (seed) society to its Supabase UUID by invite code, then by
  /// name + city. Returns null when the cloud has no matching society.
  Future<String?> _resolveCloudSocietyId({
    required SupabaseSyncService sync,
    required Society local,
  }) async {
    try {
      await sync.pullSocieties();
    } catch (e) {
      debugPrint('[staff] society pull failed during id resolution: $e');
    }
    final all = await ref.read(repositoryProvider).getAllSocieties();
    final cloud = all.where((s) => isUuidValue(s.id)).toList();
    if (cloud.isEmpty) return null;

    final code = local.inviteCode.trim().toUpperCase();
    if (code.isNotEmpty) {
      for (final s in cloud) {
        if (s.inviteCode.trim().toUpperCase() == code) return s.id;
      }
    }
    for (final s in cloud) {
      if (s.name.trim().toLowerCase() == local.name.trim().toLowerCase() &&
          s.city.trim().toLowerCase() == local.city.trim().toLowerCase()) {
        return s.id;
      }
    }
    for (final s in cloud) {
      if (s.name.trim().toLowerCase() == local.name.trim().toLowerCase()) {
        return s.id;
      }
    }
    return null;
  }

  /// Changes the signed-in user's password.
  ///
  /// Verifies the current password against the local salted hash when one
  /// exists, re-authenticates with Supabase Auth when a cloud session is
  /// active, then updates both the Auth password and the local mirror.
  Future<String?> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    final current = state.value?.user;
    if (current == null) return 'You are not signed in.';
    if (newPassword.length < 8) {
      return 'New password must be at least 8 characters.';
    }
    if (currentPassword == newPassword) {
      return 'Choose a password different from the current one.';
    }
    if (current.passwordHash.isNotEmpty &&
        !PasswordHasher.verify(currentPassword, current.passwordHash)) {
      return 'Current password is incorrect.';
    }

    final supabase = ref.read(supabaseClientProvider);
    final authUser = supabase?.auth.currentUser;
    if (supabase != null && authUser != null) {
      final email =
          authUser.email ??
          (current.emailOrPhone.contains('@') ? current.emailOrPhone : null);
      if (email == null) {
        return 'No email address is linked to this cloud account.';
      }
      try {
        await supabase.auth.signInWithPassword(
          email: email,
          password: currentPassword,
        );
        await supabase.auth.updateUser(UserAttributes(password: newPassword));
      } on AuthException catch (e) {
        return e.message;
      } catch (e) {
        return 'Could not update the cloud password: $e';
      }
    }

    final repo = ref.read(repositoryProvider);
    await repo.upsertUser(
      id: current.id,
      name: current.name,
      username: current.username.isEmpty ? null : current.username,
      emailOrPhone: current.emailOrPhone,
      phone: current.phone,
      role: UserRole.fromDb(current.role),
      societyId: current.societyId,
      passwordHash: PasswordHasher.hash(newPassword),
    );
    state = AsyncData(
      SessionState(
        user: await repo.getUserById(current.id),
        society: state.value?.society,
      ),
    );
    return null;
  }

  Future<void> signOut() async {
    if (_signingOut) return;
    _signingOut = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_activeUserKey);
      await prefs.remove(passwordRecoveryPendingKey);
      await prefs.remove(passwordRecoveryEmailKey);
      await prefs.remove(pendingEmailKey);
      await prefs.remove(pendingEmailPurposeKey);
      await ref.read(emailOtpFlowProvider.notifier).clear();
      try {
        await ref.read(supabaseClientProvider)?.auth.signOut();
      } catch (e) {
        debugPrint('[session] remote sign-out failed: $e');
      }
      await _clearSignedOutCache();
      state = const AsyncData(SessionState());
    } finally {
      _signingOut = false;
    }
  }

  Future<void> _handleExternalSignOut() async {
    final current = state.value;
    if (_signingOut ||
        current == null ||
        (!current.isAuthenticated &&
            !current.needsEmailVerification &&
            !current.passwordRecoveryRequired)) {
      return;
    }
    _signingOut = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_activeUserKey);
      await prefs.remove(passwordRecoveryPendingKey);
      await prefs.remove(passwordRecoveryEmailKey);
      await prefs.remove(pendingEmailKey);
      await prefs.remove(pendingEmailPurposeKey);
      await ref.read(emailOtpFlowProvider.notifier).clear();
      await _clearSignedOutCache();
      state = const AsyncData(SessionState());
    } finally {
      _signingOut = false;
    }
  }

  Future<void> _clearSignedOutCache() async {
    // Never leave the previous account's rows on a shared device.
    try {
      await ref.read(repositoryProvider).clearSessionCache();
    } catch (_) {
      // Best-effort: sign-out must still complete if the cache is locked.
    }
  }

  Future<void> deleteMyData() async {
    if (state.value?.user != null) {
      await ref.read(repositoryProvider).deleteUserData(state.value!.user!.id);
      await signOut();
    }
  }

  Future<bool> joinSocietyByCode(String code) async {
    final sync = ref.read(syncServiceProvider);
    try {
      final soc = await sync.lookupAndJoinSocietyRemote(code);
      if (soc == null) return false;

      // The RPC updates the cloud profile; pull it before rebuilding the
      // session or the router still sees `hasSociety == false` and keeps the
      // onboarding screen open (the "nothing happens" bug).
      final authUser = ref.read(supabaseClientProvider)?.auth.currentUser;
      if (authUser != null) {
        await sync.pullUserProfileAndSociety(authUser.id);
      }
      state = AsyncData(await build());
      ref.read(refreshCounterProvider.notifier).bump();
      return true;
    } catch (e) {
      debugPrint('[join] society join failed: $e');
      rethrow;
    }
  }

  Future<void> createSociety({
    required String name,
    required String city,
    required String region,
    required String district,
    required String country,
  }) async {
    final actor = state.value?.user;
    if (actor == null) return;
    await ref
        .read(repositoryProvider)
        .createSociety(
          name: name,
          city: city,
          region: region,
          district: district,
          country: country,
          actorId: actor.id,
        );
    try {
      await ref.read(syncServiceProvider).syncAll();
    } catch (_) {
      // Keep the local society queued for the next cloud sync.
    }
    state = AsyncData(await build());
    ref.read(refreshCounterProvider.notifier).bump();
  }

  Future<DemoSeedSummary> seedTestingDataset() async =>
      DemoSeedService(ref.read(databaseProvider)).seedAll();
  Future<DemoSeedSummary> resetAndReseedDemoData() async =>
      DemoSeedService(ref.read(databaseProvider)).resetAndReseed();
}

final sessionProvider = AsyncNotifierProvider<SessionNotifier, SessionState>(
  SessionNotifier.new,
);

// --- Data Summary Providers ---

final speciesListProvider = FutureProvider<List<SpeciesRecord>>((ref) {
  ref.watch(refreshCounterProvider);
  return ref.watch(repositoryProvider).getSpecies(activeOnly: true);
});
final growthRateMapProvider = FutureProvider<Map<String, double>>((ref) {
  ref.watch(refreshCounterProvider);
  return ref.watch(repositoryProvider).getGrowthRateMap();
});
final carbonParametersProvider = FutureProvider<CarbonParameters>((ref) {
  ref.watch(refreshCounterProvider);
  return ref.watch(repositoryProvider).getCarbonParameters();
});
final myHousesProvider = FutureProvider<List<HouseSummary>>((ref) async {
  ref.watch(refreshCounterProvider);
  final session = await ref.watch(sessionProvider.future);
  if (session.user == null || session.society == null) return [];
  final repo = ref.watch(repositoryProvider);
  var houses = session.role.isSocietyStaff
      ? await repo.getHousesInSociety(session.society!.id)
      : await repo.getHousesForUser(session.user!.id, session.society!.id);
  // Officers verify trees, not houses — rejected/removed/needs-info units
  // are admin-managed and stay hidden from them. Society admins keep the
  // full list so they can review and resubmit applications.
  if (session.role.isOfficer) {
    houses = houses
        .where(
          (h) =>
              h.verificationStatus !=
                  HouseVerificationStatus.rejected.dbValue &&
              h.verificationStatus != HouseVerificationStatus.removed.dbValue &&
              h.verificationStatus != HouseVerificationStatus.needsInfo.dbValue,
        )
        .toList();
  }
  return Future.wait(houses.map((h) => repo.getHouseSummary(h.id)));
});
final houseSummaryProvider = FutureProvider.family<HouseSummary, String>((
  ref,
  houseId,
) {
  ref.watch(refreshCounterProvider);
  return ref.watch(repositoryProvider).getHouseSummary(houseId);
});
final treeSummaryProvider = FutureProvider.family<TreeSummary, String>((
  ref,
  treeId,
) {
  ref.watch(refreshCounterProvider);
  return ref.watch(repositoryProvider).getTreeSummary(treeId);
});
final societySummaryProvider = FutureProvider<SocietySummary?>((ref) async {
  ref.watch(refreshCounterProvider);
  final session = await ref.watch(sessionProvider.future);
  if (session.society == null) return null;
  // Society totals are staff-only; residents/commercial users see their own
  // personal carbon summary instead.
  if (!session.role.isSocietyStaff) return null;
  return ref.watch(repositoryProvider).getSocietySummary(session.society!.id);
});
final societySummaryByIdProvider =
    FutureProvider.family<SocietySummary, String>((ref, societyId) {
      ref.watch(refreshCounterProvider);
      return ref.watch(repositoryProvider).getSocietySummary(societyId);
    });
final poolSummaryProvider = FutureProvider<PoolSummary?>((ref) async {
  ref.watch(refreshCounterProvider);
  final session = await ref.watch(sessionProvider.future);
  final poolId = session.user?.poolId ?? session.pool?.id;
  if (poolId == null) return null;
  return ref.watch(repositoryProvider).getPoolSummary(poolId);
});
final poolSummaryByIdProvider = FutureProvider.family<PoolSummary, String>((
  ref,
  poolId,
) {
  ref.watch(refreshCounterProvider);
  return ref.watch(repositoryProvider).getPoolSummary(poolId);
});
final allPoolsProvider = FutureProvider<List<Pool>>((ref) {
  ref.watch(refreshCounterProvider);
  return ref.watch(repositoryProvider).getAllPools();
});
final flaggedMeasurementsProvider =
    FutureProvider<List<FlaggedMeasurementItem>>((ref) async {
      ref.watch(refreshCounterProvider);
      final session = await ref.watch(sessionProvider.future);
      if (session.society == null) return [];
      return ref
          .watch(repositoryProvider)
          .getFlaggedMeasurementsForSociety(session.society!.id);
    });
final societyAreasProvider = FutureProvider<List<SocietyArea>>((ref) async {
  ref.watch(refreshCounterProvider);
  final session = await ref.watch(sessionProvider.future);
  if (session.society == null) return [];
  return ref.watch(repositoryProvider).getSocietyAreas(session.society!.id);
});
final societyTreesProvider = FutureProvider<List<Tree>>((ref) async {
  ref.watch(refreshCounterProvider);
  final session = await ref.watch(sessionProvider.future);
  if (session.society == null || session.user == null) return [];
  final repo = ref.watch(repositoryProvider);
  final all = await repo.getSocietyTrees(session.society!.id);
  if (session.role.isSocietyStaff) return all;
  final myHouses = await repo.getHousesForUser(
    session.user!.id,
    session.society!.id,
  );
  final myHouseIds = myHouses.map((h) => h.id).toSet();
  return all
      .where(
        (t) =>
            t.nextDueAt != null &&
            t.nextDueAt!.toUtc().isAfter(DateTime.now().toUtc()) &&
            (t.ownershipType == TreeOwnershipType.publicSociety.dbValue ||
                (t.houseId != null && myHouseIds.contains(t.houseId))),
      )
      .toList();
});
final treeRequestsProvider = FutureProvider<List<TreeRequest>>((ref) async {
  ref.watch(refreshCounterProvider);
  final session = await ref.watch(sessionProvider.future);
  if (session.society == null || session.user == null) return [];
  return ref
      .watch(repositoryProvider)
      .getTreeRequests(
        societyId: session.society!.id,
        requestedBy: session.role.isResidentLike ? session.user!.id : null,
      );
});

final treeRequestsForHouseProvider =
    FutureProvider.family<List<TreeRequest>, String>((ref, houseId) async {
      ref.watch(refreshCounterProvider);
      return ref.watch(repositoryProvider).getTreeRequestsForHouse(houseId);
    });

final treeReverificationsProvider = FutureProvider<List<TreeReverification>>((
  ref,
) async {
  ref.watch(refreshCounterProvider);
  final session = await ref.watch(sessionProvider.future);
  final societyId = session.society?.id;
  if (societyId == null || session.user == null) return [];
  return ref.watch(repositoryProvider).getTreeReverifications(societyId);
});

final treeReverificationsForTreeProvider =
    FutureProvider.family<List<TreeReverification>, String>((ref, treeId) {
      ref.watch(refreshCounterProvider);
      return ref.watch(repositoryProvider).getReverificationsForTree(treeId);
    });
final inspectionsProvider = FutureProvider<List<TreeInspection>>((ref) async {
  ref.watch(refreshCounterProvider);
  final session = await ref.watch(sessionProvider.future);
  if (session.society == null) return [];
  return ref
      .watch(repositoryProvider)
      .getInspectionsForSociety(session.society!.id);
});
final campaignsProvider = FutureProvider<List<PlantationCampaign>>((ref) async {
  ref.watch(refreshCounterProvider);
  final session = await ref.watch(sessionProvider.future);
  if (session.society == null) return [];
  return ref.watch(repositoryProvider).getCampaigns(session.society!.id);
});
final adoptionsProvider = FutureProvider<List<TreeAdoption>>((ref) async {
  ref.watch(refreshCounterProvider);
  final session = await ref.watch(sessionProvider.future);
  if (session.society == null || session.user == null) return [];
  return ref
      .watch(repositoryProvider)
      .getAdoptionsForSociety(
        session.society!.id,
        userId: session.role.isResidentLike ? session.user!.id : null,
      );
});

/// Trees a resident/commercial member is allowed to adopt: public society trees
/// plus their own private trees. Other residents' private trees never appear.
final eligibleAdoptionTreesProvider = FutureProvider<List<Tree>>((ref) async {
  ref.watch(refreshCounterProvider);
  final session = await ref.watch(sessionProvider.future);
  if (session.society == null || session.user == null) return [];
  final repo = ref.watch(repositoryProvider);
  final all = await repo.getSocietyTrees(session.society!.id);
  final myHouses = await repo.getHousesForUser(
    session.user!.id,
    session.society!.id,
  );
  final myHouseIds = myHouses.map((h) => h.id).toSet();
  return all
      .where(
        (t) =>
            t.ownershipType == TreeOwnershipType.publicSociety.dbValue ||
            (t.houseId != null && myHouseIds.contains(t.houseId)),
      )
      .toList();
});

/// Adoption requests awaiting staff review.
final campaignApprovedCountsProvider = FutureProvider<Map<String, int>>((
  ref,
) async {
  ref.watch(refreshCounterProvider);
  final session = await ref.watch(sessionProvider.future);
  if (session.society == null) return const {};
  return ref
      .watch(repositoryProvider)
      .getApprovedAdoptionCounts(session.society!.id);
});

final pendingAdoptionsProvider = FutureProvider<List<TreeAdoption>>((
  ref,
) async {
  ref.watch(refreshCounterProvider);
  final session = await ref.watch(sessionProvider.future);
  if (session.society == null) return [];
  return ref
      .watch(repositoryProvider)
      .getAdoptionsForSociety(session.society!.id, statuses: const ['pending']);
});

/// The signed-in member's own adoptions (all statuses).
final myAdoptionsProvider = FutureProvider<List<TreeAdoption>>((ref) async {
  ref.watch(refreshCounterProvider);
  final session = await ref.watch(sessionProvider.future);
  if (session.user == null) return [];
  return ref.watch(repositoryProvider).getAdoptionsForUser(session.user!.id);
});

/// Care logs that still need an officer/admin decision.
final careLogsToVerifyProvider = FutureProvider<List<TreeCareLog>>((ref) async {
  ref.watch(refreshCounterProvider);
  final session = await ref.watch(sessionProvider.future);
  if (session.society == null) return [];
  return ref
      .watch(repositoryProvider)
      .getCareLogsForSociety(session.society!.id, status: 'logged');
});

final careLogsForAdoptionProvider =
    FutureProvider.family<List<TreeCareLog>, String>((ref, adoptionId) {
      ref.watch(refreshCounterProvider);
      return ref.watch(repositoryProvider).getCareLogsForAdoption(adoptionId);
    });
final emissionsProvider = FutureProvider<List<EmissionRecord>>((ref) async {
  ref.watch(refreshCounterProvider);
  final session = await ref.watch(sessionProvider.future);
  if (session.society == null) return [];
  return ref.watch(repositoryProvider).getEmissionRecords(session.society!.id);
});
final netFootprintProvider = FutureProvider<SocietyNetFootprint?>((ref) async {
  ref.watch(refreshCounterProvider);
  final session = await ref.watch(sessionProvider.future);
  if (session.society == null) return null;
  return ref
      .watch(repositoryProvider)
      .getSocietyNetFootprint(session.society!.id);
});
final carbonProjectsProvider = FutureProvider<List<CarbonProject>>((ref) async {
  ref.watch(refreshCounterProvider);
  final session = await ref.watch(sessionProvider.future);
  // Super Admins and buyers browse the whole catalogue; buyers have no
  // society but still need project titles for marketplace listings.
  if (session.role == UserRole.superAdmin ||
      session.role == UserRole.carbonCreditBuyer ||
      session.society == null) {
    return ref.watch(repositoryProvider).getCarbonProjects();
  }
  return ref
      .watch(repositoryProvider)
      .getCarbonProjects(societyId: session.society!.id);
});
final marketplaceListingsProvider = FutureProvider<List<MarketplaceListing>>((
  ref,
) async {
  ref.watch(refreshCounterProvider);
  final session = await ref.watch(sessionProvider.future);
  return ref
      .watch(repositoryProvider)
      .getMarketplaceListings(societyId: session.society?.id);
});
final purchasesProvider = FutureProvider<List<Purchase>>((ref) async {
  ref.watch(refreshCounterProvider);
  final session = await ref.watch(sessionProvider.future);
  if (session.user == null) return [];
  final repo = ref.watch(repositoryProvider);
  if (session.role == UserRole.superAdmin) {
    return repo.getAllPurchases();
  }
  if (AuthorizationService.canVerifyBuyerPayment(session.role)) {
    final societyId = session.society?.id;
    return societyId == null
        ? repo.getAllPurchases()
        : repo.getPurchasesForSociety(societyId);
  }
  return repo.getPurchasesForBuyer(session.user!.id);
});
final retirementsProvider = FutureProvider<List<CreditRetirement>>((ref) async {
  ref.watch(refreshCounterProvider);
  final session = await ref.watch(sessionProvider.future);
  if (session.user == null) return [];
  return ref.watch(repositoryProvider).getRetirementsForBuyer(session.user!.id);
});
final notificationsProvider = FutureProvider<List<Notification>>((ref) async {
  ref.watch(refreshCounterProvider);
  final session = await ref.watch(sessionProvider.future);
  if (session.user == null) return [];
  return ref
      .watch(repositoryProvider)
      .getNotifications(
        userId: session.user!.id,
        societyId: session.society?.id,
      );
});
final unreadNotificationsCountProvider = FutureProvider<int>((ref) async {
  final list = await ref.watch(notificationsProvider.future);
  return list.where((n) => !n.isRead).length;
});
final complaintsProvider = FutureProvider<List<Complaint>>((ref) async {
  ref.watch(refreshCounterProvider);
  final session = await ref.watch(sessionProvider.future);
  if (session.society == null || session.user == null) return [];
  return ref
      .watch(repositoryProvider)
      .getComplaints(
        societyId: session.society!.id,
        submittedBy: session.role.isResidentLike ? session.user!.id : null,
      );
});
final documentsProvider = FutureProvider<List<Document>>((ref) async {
  ref.watch(refreshCounterProvider);
  final session = await ref.watch(sessionProvider.future);
  if (session.society == null) return [];
  return ref
      .watch(repositoryProvider)
      .getDocuments(societyId: session.society!.id);
});
final platformOverviewProvider = FutureProvider<PlatformOverviewStats>((
  ref,
) async {
  ref.watch(refreshCounterProvider);
  return ref.watch(repositoryProvider).getPlatformOverview();
});
final allSocietiesProvider = FutureProvider<List<Society>>((ref) async {
  ref.watch(refreshCounterProvider);
  return ref.watch(repositoryProvider).getAllSocieties();
});
final allUsersProvider = FutureProvider<List<User>>((ref) async {
  ref.watch(refreshCounterProvider);
  final session = await ref.watch(sessionProvider.future);
  return ref
      .watch(repositoryProvider)
      .getAllUsers(societyId: session.society?.id);
});
final housesPendingVerificationProvider = FutureProvider<List<House>>((
  ref,
) async {
  ref.watch(refreshCounterProvider);
  final session = await ref.watch(sessionProvider.future);
  if (session.society == null) return [];
  return ref
      .watch(repositoryProvider)
      .getHousesForVerification(session.society!.id);
});
final unsyncedCountProvider = FutureProvider<int>((ref) async {
  ref.watch(refreshCounterProvider);
  return ref.watch(syncServiceProvider).countUnsyncedChanges();
});
final maintenanceModeProvider =
    FutureProvider<({bool enabled, String message})>((ref) async {
      ref.watch(refreshCounterProvider);
      return ref
          .watch(repositoryProvider)
          .getMaintenanceMode(syncService: ref.watch(syncServiceProvider));
    });
