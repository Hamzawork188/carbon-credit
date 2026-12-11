import 'dart:async';

import 'package:flutter/material.dart' hide Notification;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide User;
import 'package:uuid/uuid.dart';

import '../../core/utils/password_hasher.dart';
import '../../data/local/app_database.dart';
import '../../data/local/database_connection.dart';
import '../../data/repositories/carbon_repository.dart';
import '../../data/repositories/carbon_repository_workflows.dart';
import '../../data/seed/demo_seed_service.dart';
import '../../data/sync/supabase_sync_service.dart';
import '../../domain/models/carbon_calculation.dart';
import '../../domain/models/domain_enums.dart';
import '../../domain/models/tree_summary.dart';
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
final themeModeProvider = NotifierProvider<ThemeModeNotifier, ThemeMode>(ThemeModeNotifier.new);

class LocaleNotifier extends Notifier<Locale> {
  static const _prefKey = 'app_locale_code';
  @override
  Locale build() {
    _loadSavedLocale();
    return const Locale('en');
  }
  Future<void> _loadSavedLocale() async {
    final prefs = await SharedPreferences.getInstance();
    final code = prefs.getString(_prefKey);
    if (code == 'ur' || code == 'en') state = Locale(code!);
  }
  Future<void> setLocale(Locale locale) async {
    state = locale;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefKey, locale.languageCode);
  }
}
final localeProvider = NotifierProvider<LocaleNotifier, Locale>(LocaleNotifier.new);

class RefreshNotifier extends Notifier<int> {
  @override
  int build() => 0;
  void bump() => state = state + 1;
}
final refreshCounterProvider = NotifierProvider<RefreshNotifier, int>(RefreshNotifier.new);

// --- Auth & Session Management ---

class SessionState {
  const SessionState({this.user, this.society, this.pool});
  final User? user;
  final Society? society;
  final Pool? pool;
  bool get isAuthenticated => user != null;
  bool get hasSociety => society != null;
  bool get hasPool => pool != null;
  UserRole get role => user != null ? UserRole.fromDb(user!.role) : UserRole.resident;
}

class SessionNotifier extends AsyncNotifier<SessionState> {
  static const _activeUserKey = 'active_user_id';
  static const _uuid = Uuid();

  @override
  Future<SessionState> build() async {
    final stopwatch = Stopwatch()..start();
    final repo = ref.watch(repositoryProvider);
    final supabase = ref.read(supabaseClientProvider);
    final syncService = ref.read(syncServiceProvider);
    final prefs = await SharedPreferences.getInstance();
    debugPrint('[session] prefs loaded @ ${stopwatch.elapsedMilliseconds}ms');

    final authUser = supabase?.auth.currentUser;
    final savedUserId = authUser?.id ?? prefs.getString(_activeUserKey);

    // Local lookup first: an existing session must restore without waiting for
    // the network. The cloud profile is refreshed in the background afterwards.
    User? user;
    if (savedUserId != null) {
      user = await repo.getUserById(savedUserId);
    }
    user ??= await repo.getFirstLocalUser();
    debugPrint('[session] local profile @ ${stopwatch.elapsedMilliseconds}ms');

    if (user != null && UserAccountStatus.fromDb(user.status) == UserAccountStatus.suspended) {
      user = null;
    }

    Society? society;
    if (user?.societyId != null) {
      society = await repo.getSociety(user!.societyId!);
    }
    Pool? pool;
    if (user?.poolId != null) {
      pool = await repo.getPool(user!.poolId!);
    } else if (society?.poolId != null) {
      pool = await repo.getPool(society!.poolId!);
    }
    debugPrint('[session] restored in ${stopwatch.elapsedMilliseconds}ms');

    if (authUser != null) {
      unawaited(syncService.pullUserProfileAndSociety(authUser.id));
    }
    return SessionState(user: user, society: society, pool: pool);
  }

  Future<String?> signInWithSupabaseEmail({
    required String email,
    required String password,
    required bool isSignUp,
    required String name,
    required UserRole role,
    String phone = '',
    BuyerType buyerType = BuyerType.individual,
    String organizationName = '',
    String country = 'Pakistan',
    String address = '',
    String contactPerson = '',
  }) async {
    if (isSignUp && !role.canPublicSelfRegister) return '${role.label} accounts can only be created by a Super Admin.';
    final supabase = ref.read(supabaseClientProvider);
    if (supabase == null) return 'Supabase not initialized.';

    final stopwatch = Stopwatch()..start();
    final contact = email.trim();
    if (isSignUp && !contact.contains('@')) {
      return 'Enter a valid email address to create an account.';
    }
    // Staff sign in with a username; Supabase Auth needs the mapped email.
    // Sign-up must use the typed address, never a resolved demo account.
    final resolvedEmail = contact.contains('@')
        ? contact
        : (isSignUp ? contact : await resolveLoginEmail(contact));
    if (!isSignUp && !contact.contains('@') && resolvedEmail == null) {
      return 'Username not found. Enter your full email address or ensure your account username is registered in the cloud.';
    }
    final loginEmail = resolvedEmail ?? contact;
    debugPrint('[login] resolved identifier @ ${stopwatch.elapsedMilliseconds}ms');
    try {
      final response = isSignUp
          ? await supabase.auth.signUp(
              email: loginEmail,
              password: password,
              data: {'name': name.trim(), 'role': role.dbValue, 'phone': phone.trim()},
            )
          : await supabase.auth.signInWithPassword(email: loginEmail, password: password);
      debugPrint('[login] supabase.auth @ ${stopwatch.elapsedMilliseconds}ms');

      if (response.user == null) return 'Auth failed.';
      if (isSignUp && response.session == null) return 'Account created! Verify email.';
      return await _completeCloudLogin(
        authUserId: response.user!.id,
        fallbackName: name,
        contact: loginEmail,
        fallbackRole: role,
        isSignUp: isSignUp,
        phone: phone,
        buyerType: buyerType,
        organizationName: organizationName,
        country: country,
        address: address,
        contactPerson: contactPerson,
      );
    } on AuthException catch (e) {
      return e.message;
    } catch (e) {
      return 'Sign-in failed: $e';
    }
  }

  /// Sends an SMS OTP to [phone] through Supabase Auth.
  Future<String?> sendPhoneOtp(String phone) async {
    final supabase = ref.read(supabaseClientProvider);
    if (supabase == null) return 'Supabase not initialized.';
    final normalized = phone.trim();
    if (normalized.isEmpty) return 'Enter a phone number first.';
    try {
      await supabase.auth.signInWithOtp(phone: normalized);
      return null;
    } on AuthException catch (e) {
      return e.message;
    } catch (e) {
      return 'Could not send OTP: $e';
    }
  }

  /// Verifies the SMS [token] and establishes the local session.
  Future<String?> verifyPhoneOtp({
    required String phone,
    required String token,
    required String name,
    required UserRole role,
    String organizationName = '',
  }) async {
    if (!role.canPublicSelfRegister) {
      return '${role.label} accounts can only be created by a Super Admin.';
    }
    final supabase = ref.read(supabaseClientProvider);
    if (supabase == null) return 'Supabase not initialized.';
    try {
      final response = await supabase.auth.verifyOTP(
        phone: phone.trim(),
        token: token.trim(),
        type: OtpType.sms,
      );
      if (response.user == null || response.session == null) {
        return 'Invalid or expired code.';
      }
      return await _completeCloudLogin(
        authUserId: response.user!.id,
        fallbackName: name.trim(),
        contact: phone.trim(),
        fallbackRole: role,
        phone: phone.trim(),
        organizationName: organizationName,
      );
    } on AuthException catch (e) {
      return e.message;
    } catch (e) {
      return 'Verification failed: $e';
    }
  }

  Future<String?> _completeCloudLogin({
    required String authUserId,
    required String fallbackName,
    required String contact,
    required UserRole fallbackRole,
    bool isSignUp = false,
    String phone = '',
    BuyerType buyerType = BuyerType.individual,
    String organizationName = '',
    String country = 'Pakistan',
    String address = '',
    String contactPerson = '',
  }) async {
    final stopwatch = Stopwatch()..start();
    final repo = ref.read(repositoryProvider);
    final sync = ref.read(syncServiceProvider);
    final prefs = await SharedPreferences.getInstance();

    // Only this request blocks the login: the profile + its society.
    await sync.pullUserProfileAndSociety(authUserId);
    debugPrint('[login] profile fetched @ ${stopwatch.elapsedMilliseconds}ms');

    var user = await repo.getUserById(authUserId);
    if (user == null) {
      if (!isSignUp) {
        await ref.read(supabaseClientProvider)?.auth.signOut();
        return 'Could not load your profile from the server. Please try again.';
      }
      user = await repo.upsertUser(
        id: authUserId,
        name: fallbackName,
        emailOrPhone: contact,
        phone: phone,
        role: fallbackRole,
        emailVerified: true,
        buyerType: buyerType,
        organizationName: organizationName,
        country: country,
        address: address,
        contactPerson: contactPerson,
      );
    }

    if (user.status == 'suspended') {
      await ref.read(supabaseClientProvider)?.auth.signOut();
      return 'Account suspended.';
    }

    await prefs.setString(_activeUserKey, user.id);
    final society = user.societyId != null ? await repo.getSociety(user.societyId!) : null;

    Pool? pool;
    if (user.poolId != null) {
      pool = await repo.getPool(user.poolId!);
    } else if (society?.poolId != null) {
      pool = await repo.getPool(society!.poolId!);
    }

    // Hand control back to the UI as soon as the session is usable.
    state = AsyncData(SessionState(user: user, society: society, pool: pool));
    debugPrint('[login] session ready (blocking) @ ${stopwatch.elapsedMilliseconds}ms');

    // Catalogs, trees, measurements and notifications warm in the background.
    unawaited(_warmCloudCaches(user: user, society: society));
    return null;
  }

  /// Background data warm-up after a successful login. Never blocks the UI.
  Future<void> _warmCloudCaches({required User user, required Society? society}) async {
    final stopwatch = Stopwatch()..start();
    final sync = ref.read(syncServiceProvider);
    try {
      final role = UserRole.fromDb(user.role);
      if (role == UserRole.superAdmin || user.societyId == null) {
        final societies = await sync.pullSocieties();
        await sync.syncAll();
        // Bounded fan-out: only the society data that dashboards aggregate.
        await Future.wait(societies.take(3).map((s) => sync.syncAll(societyId: s.id)));
      } else {
        await sync.syncAll(societyId: user.societyId);
      }
    } catch (e) {
      debugPrint('[login] background sync failed: $e');
    } finally {
      debugPrint('[login] background sync finished @ ${stopwatch.elapsedMilliseconds}ms');
      ref.read(refreshCounterProvider.notifier).bump();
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
    final matches = await ref.read(repositoryProvider).getUsersByEmailOrPhone(contact);
    if (matches.isNotEmpty) {
      return _pickLoginAccount(matches, contact: contact).emailOrPhone;
    }
    return null;
  }

  User _pickLoginAccount(List<User> matches, {required String contact, String? password}) {
    final normalized = contact.trim().toLowerCase();
    final candidates = password == null
        ? matches
        : matches.where((u) => u.passwordHash.isEmpty || PasswordHasher.verify(password, u.passwordHash)).toList();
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
      final signedIn = _pickLoginAccount(matches, contact: contact, password: password);
      if (signedIn.passwordHash.isNotEmpty && !PasswordHasher.verify(password, signedIn.passwordHash)) {
        return 'Incorrect password.';
      }
      await prefs.setString(_activeUserKey, signedIn.id);
      final society = signedIn.societyId != null
          ? await repo.getSociety(signedIn.societyId!)
          : null;
      final poolId = signedIn.poolId ?? society?.poolId;
      final pool = poolId != null ? await repo.getPool(poolId) : null;
      state = AsyncData(SessionState(
        user: signedIn,
        society: society,
        pool: pool,
      ));
      ref.read(refreshCounterProvider.notifier).bump();
      debugPrint('[login] offline sign-in @ ${stopwatch.elapsedMilliseconds}ms');
      return null;
    }

    if (!role.canPublicSelfRegister) return '${role.label} accounts cannot self-register.';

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

  Future<void> createStaffAccount({required String name, required String email, required String username, required String phone, required UserRole role, required String societyId, required String initialPassword}) async {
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
      await ref.read(repositoryProvider).createStaffAccountBySuperAdmin(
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
      final email = authUser.email ??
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
    state = AsyncData(SessionState(
      user: await repo.getUserById(current.id),
      society: state.value?.society,
    ));
    return null;
  }


  Future<void> signOut() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_activeUserKey);
    await ref.read(supabaseClientProvider)?.auth.signOut();
    state = const AsyncData(SessionState());
  }

  Future<void> deleteMyData() async {
    if (state.value?.user != null) {
      await ref.read(repositoryProvider).deleteUserData(state.value!.user!.id);
      await signOut();
    }
  }

  Future<bool> joinSocietyByCode(String code) async {
    final sync = ref.read(syncServiceProvider);
    final soc = await sync.lookupAndJoinSocietyRemote(code);
    if (soc != null) { await build(); return true; }
    return false;
  }

  Future<void> createSociety({required String name, required String city, required String country}) async {
    final actor = state.value?.user;
    if (actor == null) return;
    await ref.read(repositoryProvider).createSociety(name: name, city: city, country: country, actorId: actor.id);
    await build();
  }

  Future<DemoSeedSummary> seedTestingDataset() async => DemoSeedService(ref.read(databaseProvider)).seedAll();
  Future<DemoSeedSummary> resetAndReseedDemoData() async => DemoSeedService(ref.read(databaseProvider)).resetAndReseed();
}
final sessionProvider = AsyncNotifierProvider<SessionNotifier, SessionState>(SessionNotifier.new);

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
  final houses = session.role.canVerifyTrees ? await repo.getHousesInSociety(session.society!.id) : await repo.getHousesForUser(session.user!.id, session.society!.id);
  return Future.wait(houses.map((h) => repo.getHouseSummary(h.id)));
});
final houseSummaryProvider = FutureProvider.family<HouseSummary, String>((ref, houseId) {
  ref.watch(refreshCounterProvider);
  return ref.watch(repositoryProvider).getHouseSummary(houseId);
});
final treeSummaryProvider = FutureProvider.family<TreeSummary, String>((ref, treeId) {
  ref.watch(refreshCounterProvider);
  return ref.watch(repositoryProvider).getTreeSummary(treeId);
});
final societySummaryProvider = FutureProvider<SocietySummary?>((ref) async {
  ref.watch(refreshCounterProvider);
  final session = await ref.watch(sessionProvider.future);
  if (session.society == null) return null;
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
final poolSummaryByIdProvider =
    FutureProvider.family<PoolSummary, String>((ref, poolId) {
  ref.watch(refreshCounterProvider);
  return ref.watch(repositoryProvider).getPoolSummary(poolId);
});
final allPoolsProvider = FutureProvider<List<Pool>>((ref) {
  ref.watch(refreshCounterProvider);
  return ref.watch(repositoryProvider).getAllPools();
});
final flaggedMeasurementsProvider = FutureProvider<List<FlaggedMeasurementItem>>((ref) async {
  ref.watch(refreshCounterProvider);
  final session = await ref.watch(sessionProvider.future);
  if (session.society == null) return [];
  return ref.watch(repositoryProvider).getFlaggedMeasurementsForSociety(session.society!.id);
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
  if (session.society == null) return [];
  return ref.watch(repositoryProvider).getSocietyTrees(session.society!.id);
});
final treeRequestsProvider = FutureProvider<List<TreeRequest>>((ref) async {
  ref.watch(refreshCounterProvider);
  final session = await ref.watch(sessionProvider.future);
  if (session.society == null || session.user == null) return [];
  return ref.watch(repositoryProvider).getTreeRequests(societyId: session.society!.id, requestedBy: session.role == UserRole.resident ? session.user!.id : null);
});
final inspectionsProvider = FutureProvider<List<TreeInspection>>((ref) async {
  ref.watch(refreshCounterProvider);
  final session = await ref.watch(sessionProvider.future);
  if (session.society == null) return [];
  return ref.watch(repositoryProvider).getInspectionsForSociety(session.society!.id);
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
  return ref.watch(repositoryProvider).getAdoptionsForSociety(session.society!.id, userId: session.role == UserRole.resident ? session.user!.id : null);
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
  return ref.watch(repositoryProvider).getSocietyNetFootprint(session.society!.id);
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
  return ref.watch(repositoryProvider).getCarbonProjects(societyId: session.society!.id);
});
final marketplaceListingsProvider = FutureProvider<List<MarketplaceListing>>((ref) async {
  ref.watch(refreshCounterProvider);
  final session = await ref.watch(sessionProvider.future);
  return ref.watch(repositoryProvider).getMarketplaceListings(societyId: session.society?.id);
});
final purchasesProvider = FutureProvider<List<Purchase>>((ref) async {
  ref.watch(refreshCounterProvider);
  final session = await ref.watch(sessionProvider.future);
  if (session.user == null) return [];
  if (session.role == UserRole.superAdmin) return ref.watch(repositoryProvider).getAllPurchases();
  return ref.watch(repositoryProvider).getPurchasesForBuyer(session.user!.id);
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
  return ref.watch(repositoryProvider).getNotifications(userId: session.user!.id, societyId: session.society?.id);
});
final unreadNotificationsCountProvider = FutureProvider<int>((ref) async {
  final list = await ref.watch(notificationsProvider.future);
  return list.where((n) => !n.isRead).length;
});
final complaintsProvider = FutureProvider<List<Complaint>>((ref) async {
  ref.watch(refreshCounterProvider);
  final session = await ref.watch(sessionProvider.future);
  if (session.society == null || session.user == null) return [];
  return ref.watch(repositoryProvider).getComplaints(societyId: session.society!.id, submittedBy: session.role == UserRole.resident ? session.user!.id : null);
});
final documentsProvider = FutureProvider<List<Document>>((ref) async {
  ref.watch(refreshCounterProvider);
  final session = await ref.watch(sessionProvider.future);
  if (session.society == null) return [];
  return ref.watch(repositoryProvider).getDocuments(societyId: session.society!.id);
});
final platformOverviewProvider = FutureProvider<PlatformOverviewStats>((ref) async {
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
  return ref.watch(repositoryProvider).getAllUsers(societyId: session.society?.id);
});
final housesPendingVerificationProvider = FutureProvider<List<House>>((ref) async {
  ref.watch(refreshCounterProvider);
  final session = await ref.watch(sessionProvider.future);
  if (session.society == null) return [];
  return ref.watch(repositoryProvider).getHousesForVerification(session.society!.id);
});
final unsyncedCountProvider = FutureProvider<int>((ref) async {
  ref.watch(refreshCounterProvider);
  return ref.watch(syncServiceProvider).countUnsyncedChanges();
});
