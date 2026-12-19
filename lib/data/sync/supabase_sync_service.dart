import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide User;

import '../../domain/models/domain_enums.dart';
import '../local/app_database.dart';

final RegExp _uuidPattern = RegExp(
  r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-'
  r'[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
);

class SyncReport {
  const SyncReport({
    required this.pushedCount,
    required this.pulledCount,
    required this.isOnline,
    this.failedCount = 0,
    this.message,
  });

  final int pushedCount;
  final int pulledCount;
  final bool isOnline;

  /// Rows that could not be written to the cloud (RLS rejection, network,
  /// duplicate key, ...). They stay dirty locally and are retried next sync.
  final int failedCount;
  final String? message;
}

/// Result of the server-side atomic credit issuance RPC.
class RemoteTreeCreditResult {
  const RemoteTreeCreditResult({
    required this.issuedCo2eKg,
    required this.cumulativeCo2eKg,
    this.measurementId,
    this.ledgerId,
  });

  final double issuedCo2eKg;
  final double cumulativeCo2eKg;
  final String? measurementId;
  final String? ledgerId;

  bool get issued => issuedCo2eKg > 0;
}

/// Cloud <-> local synchronisation.
///
/// Every pull is a single PostgREST request that asks only for the columns the
/// app renders, followed by one batched local transaction. Login only blocks on
/// the signed-in profile; the rest runs after the first frame.
class SupabaseSyncService {
  SupabaseSyncService({required this.db, this.client});

  final AppDatabase db;
  final SupabaseClient? client;

  bool get isConfigured => client != null;
  bool get hasCloudSession => client?.auth.currentUser != null;

  RealtimeChannel? _realtimeChannel;
  String? _realtimeKey;
  Future<SyncReport>? _syncInFlight;

  String? get realtimeKey => _realtimeKey;

  /// Subscribes to Postgres change events for the signed-in user's scope.
  ///
  /// RLS is evaluated by Realtime with the user's JWT, so each role only
  /// receives rows it may already read. [onChange] is called (debounced by the
  /// caller) whenever any watched table changes.
  Future<void> subscribeToChanges({
    required String? societyId,
    required String? userId,
    required void Function(String table) onChange,
  }) async {
    final supabase = client;
    if (supabase == null || supabase.auth.currentUser == null) return;
    final key = '${societyId ?? '-'}:${userId ?? '-'}';
    if (_realtimeKey == key && _realtimeChannel != null) return;
    await unsubscribeFromChanges();

    final channel = supabase.channel('live:$key');
    void listen(String table, {String? column, String? value}) {
      channel.onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: table,
        filter: column != null && value != null
            ? PostgresChangeFilter(
                type: PostgresChangeFilterType.eq,
                column: column,
                value: value,
              )
            : null,
        callback: (_) => onChange(table),
      );
    }

    if (societyId != null) {
      for (final table in const [
        'houses',
        'society_areas',
        'trees',
        'tree_requests',
        'tree_credit_ledger',
        'tree_adoptions',
        'plantation_campaigns',
        'carbon_projects',
        'marketplace_listings',
        'purchases',
        'complaints',
      ]) {
        listen(table, column: 'society_id', value: societyId);
      }
      // house_members has no society_id column. Filtering it by that column
      // makes Postgres Changes reject the subscription, so let RLS scope the
      // membership rows instead.
      listen('house_members');
      listen('users', column: 'society_id', value: societyId);
      listen('societies', column: 'id', value: societyId);
    } else {
      // Roles without a single society (for example Super Admin) still need
      // live house/tree changes. RLS scopes the rows visible to this session.
      for (final table in const [
        'societies',
        'houses',
        'house_members',
        'society_areas',
        'trees',
        'tree_requests',
        'carbon_projects',
        'marketplace_listings',
        'purchases',
      ]) {
        listen(table);
      }
    }

    // Tables without a society_id column (or whose RLS is the scope).
    for (final table in const [
      'measurements',
      'tree_reverifications',
      'tree_care_logs',
      'tree_inspections',
    ]) {
      listen(table);
    }
    listen('platform_settings');
    if (userId != null) {
      listen('notifications', column: 'user_id', value: userId);
    }

    channel.subscribe();
    _realtimeChannel = channel;
    _realtimeKey = key;
  }

  Future<void> unsubscribeFromChanges() async {
    final channel = _realtimeChannel;
    _realtimeChannel = null;
    _realtimeKey = null;
    if (channel == null) return;
    try {
      await client?.removeChannel(channel);
    } catch (e) {
      debugPrint('[realtime] remove channel failed: $e');
    }
  }

  static const int maxPhotoBytes = 5 * 1024 * 1024; // 5 MB

  String _validateAndResolveImageExt(List<int> bytes, String fileName) {
    if (bytes.isEmpty) {
      throw StateError('Selected photo is empty.');
    }
    if (bytes.length > maxPhotoBytes) {
      throw StateError('Photo exceeds the 5 MB size limit.');
    }
    final rawExt = fileName.contains('.')
        ? fileName.split('.').last.toLowerCase().trim()
        : '';
    if (rawExt != 'jpg' &&
        rawExt != 'jpeg' &&
        rawExt != 'png' &&
        rawExt != 'webp') {
      throw StateError('Only JPG, PNG, and WEBP image files are allowed.');
    }
    final isJpeg =
        bytes.length >= 3 &&
        bytes[0] == 0xFF &&
        bytes[1] == 0xD8 &&
        bytes[2] == 0xFF;
    final isPng =
        bytes.length >= 4 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47;
    final isWebp =
        bytes.length >= 4 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46;
    if (!isJpeg && !isPng && !isWebp) {
      throw StateError(
        'Invalid image file contents. Only JPG, PNG, or WEBP allowed.',
      );
    }
    if (isPng) return 'png';
    if (isWebp) return 'webp';
    return 'jpg';
  }

  /// Uploads a mandatory measurement photo to the private `tree-photos`
  /// bucket and returns a long-lived signed URL. Returns null when offline, so
  /// the caller can keep the local file path for this device.
  Future<String?> uploadMeasurementPhoto({
    required String societyId,
    required String treeId,
    required List<int> bytes,
    required String fileName,
  }) async {
    final supabase = client;
    if (supabase == null || supabase.auth.currentUser == null) return null;
    final ext = _validateAndResolveImageExt(bytes, fileName);
    final path =
        '$societyId/$treeId/${DateTime.now().microsecondsSinceEpoch}.$ext';
    await supabase.storage
        .from('tree-photos')
        .uploadBinary(
          path,
          Uint8List.fromList(bytes),
          fileOptions: FileOptions(
            contentType: ext == 'jpg' ? 'image/jpeg' : 'image/$ext',
            upsert: false,
          ),
        );
    return supabase.storage
        .from('tree-photos')
        .createSignedUrl(path, 60 * 60 * 24 * 365);
  }

  /// Uploads a resident/commercial tree-request photo. The request has no tree
  /// id yet, so it is stored under `<society>/requests/`. Returns a signed URL,
  /// or null when offline so the caller can keep the local file path.
  Future<String?> uploadTreeRequestPhoto({
    required String societyId,
    required List<int> bytes,
    required String fileName,
  }) async {
    final supabase = client;
    if (supabase == null || supabase.auth.currentUser == null) return null;
    final ext = _validateAndResolveImageExt(bytes, fileName);
    final path =
        '$societyId/requests/'
        '${DateTime.now().microsecondsSinceEpoch}.$ext';
    await supabase.storage
        .from('tree-photos')
        .uploadBinary(
          path,
          Uint8List.fromList(bytes),
          fileOptions: FileOptions(
            contentType: ext == 'jpg' ? 'image/jpeg' : 'image/$ext',
            upsert: false,
          ),
        );
    return supabase.storage
        .from('tree-photos')
        .createSignedUrl(path, 60 * 60 * 24 * 365);
  }

  /// Atomically issues per-tree credits on the server.
  ///
  /// Returns null when there is no cloud session (offline), so the caller can
  /// fall back to the local ledger. The server computes the increase against
  /// the highest already-credited CO2e, which prevents two devices from
  /// crediting the same growth twice.
  Future<RemoteTreeCreditResult?> issueTreeCreditsRemotely({
    required String treeId,
    String? notes,
  }) async {
    final supabase = client;
    if (supabase == null || supabase.auth.currentUser == null) return null;
    final response = await supabase.rpc(
      'issue_tree_credits',
      params: {'p_tree_id': treeId, 'p_notes': notes},
    );
    if (response is! List || response.isEmpty) return null;
    final row = Map<String, dynamic>.from(response.first as Map);
    return RemoteTreeCreditResult(
      issuedCo2eKg: _dbl(row['issued_co2e_kg']),
      cumulativeCo2eKg: _dbl(row['cumulative_co2e_kg']),
      measurementId: row['measurement_id'] as String?,
      ledgerId: row['ledger_id'] as String?,
    );
  }

  Future<int> countUnsyncedChanges() async {
    int count = 0;
    count += await _countDirty(db.users, (t) => t.synced.equals(false));
    count += await _countDirty(db.houses, (t) => t.synced.equals(false));
    count += await _countDirty(db.trees, (t) => t.synced.equals(false));
    count += await _countDirty(db.measurements, (t) => t.synced.equals(false));
    count += await _countDirty(
      db.treeCreditLedger,
      (t) => t.synced.equals(false),
    );
    count += await _countDirty(db.treeRequests, (t) => t.synced.equals(false));
    count += await _countDirty(
      db.emissionRecords,
      (t) => t.synced.equals(false),
    );
    count += await _countDirty(
      db.carbonProjects,
      (t) => t.synced.equals(false),
    );
    count += await _countDirty(db.notifications, (t) => t.synced.equals(false));
    return count;
  }

  Future<int> _countDirty<T extends Table, D>(
    TableInfo<T, D> table,
    Expression<bool> Function(T) predicate,
  ) async {
    final rows = await (db.select(table)..where(predicate)).get();
    return rows.length;
  }

  Future<void> deleteUserRemote(String targetUserId) async {
    if (client == null) return;
    try {
      await client!.rpc(
        'admin_delete_user',
        params: {'p_target_user_id': targetUserId},
      );
    } catch (e) {
      debugPrint('Remote deletion failed: $e');
      throw StateError('Could not delete account from cloud: $e');
    }
  }

  /// Blocking login work: only the user's own profile + society.
  Future<void> pullUserProfileAndSociety(String authUserId) async {
    final supabase = client;
    if (supabase == null || supabase.auth.currentUser == null) return;

    try {
      Map<String, dynamic>? userRow;
      try {
        userRow = await supabase
            .from('users')
            .select(
              'id,name,username,email,phone,role,society_id,pool_id,status,'
              'email_verified,organization_name,business_type,buyer_type,country,region,district,city,jurisdiction_type,address,'
              'contact_person,buyer_verified,registration_completed,created_at,updated_at',
            )
            .eq('id', authUserId)
            .maybeSingle();
      } catch (_) {
        // Fallback for a remote project without the pool/commercial migrations.
        userRow = await supabase
            .from('users')
            .select(
              'id,name,username,email,phone,role,society_id,status,'
              'email_verified,organization_name,buyer_type,country,address,'
              'contact_person,buyer_verified,registration_completed,created_at,updated_at',
            )
            .eq('id', authUserId)
            .maybeSingle();
      }
      if (userRow == null) return;

      final societyId = userRow['society_id'] as String?;
      if (societyId != null) {
        Map<String, dynamic>? socRow;
        try {
          socRow = await supabase
              .from('societies')
              .select(
                'id,pool_id,name,city,region,country,is_government_region,invite_code,status,created_at,updated_at',
              )
              .eq('id', societyId)
              .maybeSingle();
        } catch (_) {
          socRow = await supabase
              .from('societies')
              .select(
                'id,name,city,country,invite_code,status,created_at,updated_at',
              )
              .eq('id', societyId)
              .maybeSingle();
        }
        if (socRow != null) {
          await db
              .into(db.societies)
              .insertOnConflictUpdate(_societyCompanion(socRow));
        }
      }

      final poolId = userRow['pool_id'] as String?;
      if (poolId != null) {
        try {
          final poolRow = await supabase
              .from('pools')
              .select(
                'id,name,region,country,archived_at,created_at,updated_at',
              )
              .eq('id', poolId)
              .maybeSingle();
          if (poolRow != null) {
            await db
                .into(db.pools)
                .insertOnConflictUpdate(
                  PoolsCompanion.insert(
                    id: poolRow['id'] as String,
                    name: (poolRow['name'] as String?) ?? '',
                    region: Value((poolRow['region'] as String?) ?? ''),
                    country: Value(
                      (poolRow['country'] as String?) ?? 'Pakistan',
                    ),
                    archivedAt: Value(_dateOrNull(poolRow['archived_at'])),
                    createdAt: _date(poolRow['created_at']),
                    updatedAt: _date(poolRow['updated_at']),
                    synced: const Value(true),
                  ),
                );
          }
        } catch (_) {}
      }

      await db
          .into(db.users)
          .insertOnConflictUpdate(
            UsersCompanion.insert(
              id: userRow['id'] as String,
              name: (userRow['name'] as String?) ?? '',
              username: Value((userRow['username'] as String?) ?? ''),
              emailOrPhone:
                  (userRow['email'] as String?) ??
                  (userRow['phone'] as String?) ??
                  '',
              phone: Value((userRow['phone'] as String?) ?? ''),
              role: Value(_userRoleStr(userRow['role'])),
              societyId: Value(societyId),
              poolId: Value(poolId),
              status: Value((userRow['status'] as String?) ?? 'active'),
              emailVerified: Value(
                (userRow['email_verified'] as bool?) ?? false,
              ),
              organizationName: Value(
                (userRow['organization_name'] as String?) ?? '',
              ),
              businessType: Value((userRow['business_type'] as String?) ?? ''),
              buyerType: Value(
                (userRow['buyer_type'] as String?) ?? 'individual',
              ),
              country: Value((userRow['country'] as String?) ?? 'Pakistan'),
              region: Value((userRow['region'] as String?) ?? ''),
              district: Value((userRow['district'] as String?) ?? ''),
              city: Value((userRow['city'] as String?) ?? ''),
              jurisdictionType: Value(
                (userRow['jurisdiction_type'] as String?) ?? 'society',
              ),
              address: Value((userRow['address'] as String?) ?? ''),
              contactPerson: Value(
                (userRow['contact_person'] as String?) ?? '',
              ),
              buyerVerified: Value(
                (userRow['buyer_verified'] as bool?) ?? false,
              ),
              registrationCompleted: Value(
                (userRow['registration_completed'] as bool?) ?? true,
              ),
              createdAt: _date(userRow['created_at']),
              updatedAt: _date(userRow['updated_at']),
              synced: const Value(true),
            ),
          );
    } catch (e) {
      debugPrint('pullUserProfileAndSociety failed: $e');
    }
  }

  String _userRoleStr(dynamic role) => role is String ? role : 'resident';

  Future<void> createStaffAccountRemote({
    required String userId,
    required String name,
    required String username,
    required String email,
    required String phone,
    required UserRole role,
    required String societyId,
    required String password,
  }) async {
    if (client == null) throw StateError('Supabase not configured');
    if (!_uuidPattern.hasMatch(societyId.trim())) {
      throw StateError(
        'Invalid society id for cloud provisioning. Run Sync Now and retry.',
      );
    }
    try {
      await client!.rpc(
        'create_staff_account_with_password',
        params: {
          'p_user_id': userId,
          'p_name': name.trim(),
          'p_username': username.trim().toLowerCase(),
          'p_email': email.trim().toLowerCase(),
          'p_phone': phone.trim(),
          'p_role': role.dbValue,
          'p_society_id': societyId,
          'p_password': password,
        },
      );
    } on PostgrestException catch (e) {
      throw StateError('Cloud provision error: ${e.message}');
    }
  }

  Future<List<Society>> pullSocieties() async {
    if (client == null) return [];
    List<Map<String, dynamic>> rows;
    try {
      rows = await _fetchRows(
        table: 'societies',
        columns:
            'id,pool_id,name,city,region,country,is_government_region,invite_code,status,deleted_at,created_at,updated_at',
        throwOnError: true,
      );
    } catch (_) {
      // The pool migration may not be applied on an older remote project yet.
      // _fetchRows normally swallows errors and returns []; without a rethrow
      // this fallback never ran and every society disappeared for Super Admin.
      rows = await _fetchRows(
        table: 'societies',
        columns:
            'id,name,city,country,invite_code,status,deleted_at,created_at,updated_at',
        throwOnError: true,
      );
    }
    if (rows.isNotEmpty) {
      final companions = rows.map(_societyCompanion).toList();
      await db.batch(
        (b) => b.insertAll(
          db.societies,
          companions,
          mode: InsertMode.insertOrReplace,
        ),
      );
    }
    return db.select(db.societies).get();
  }

  SocietiesCompanion _societyCompanion(Map<String, dynamic> row) {
    return SocietiesCompanion.insert(
      id: row['id'] as String,
      poolId: Value(row['pool_id'] as String?),
      name: (row['name'] as String?) ?? '',
      city: (row['city'] as String?) ?? '',
      country: Value((row['country'] as String?) ?? 'Pakistan'),
      region: Value(
        (row['region'] as String?) ?? (row['city'] as String?) ?? '',
      ),
      district: Value((row['district'] as String?) ?? ''),
      isGovernmentRegion: Value(
        (row['is_government_region'] as bool?) ?? false,
      ),
      inviteCode: (row['invite_code'] as String?) ?? '',
      status: Value((row['status'] as String?) ?? 'approved'),
      deletedAt: Value(_dateOrNull(row['deleted_at'])),
      createdAt: _date(row['created_at']),
      updatedAt: _date(row['updated_at']),
      synced: const Value(true),
    );
  }

  /// Pulls the cloud data the dashboards need.
  ///
  /// Wire-dependent pulls run in parallel; each one is a single request plus a
  /// single batched local transaction.
  Future<SyncReport> syncAll({String? societyId}) {
    final inFlight = _syncInFlight;
    if (inFlight != null) return inFlight;
    late final Future<SyncReport> current;
    current = _syncAll(societyId: societyId).whenComplete(() {
      if (identical(_syncInFlight, current)) _syncInFlight = null;
    });
    _syncInFlight = current;
    return current;
  }

  Future<SyncReport> _syncAll({String? societyId}) async {
    if (client == null || client!.auth.currentUser == null) {
      return const SyncReport(
        pushedCount: 0,
        pulledCount: 0,
        isOnline: false,
        message: 'Offline mode',
      );
    }

    final push = await _pushDirtyRows();
    final pushed = push.pushed;

    final futures = <Future<int>>[
      _safePull('pools', _pullPools),
      _safePull('societies', _pullSocietiesCount),
      _safePull('users', () => _pullUsers(societyId: societyId)),
      _safePull('projects', () => _pullProjects(societyId: societyId)),
      _safePull('listings', () => _pullListings(societyId: societyId)),
      _safePull(
        'notifications',
        () => _pullNotifications(societyId: societyId),
      ),
    ];

    if (societyId != null) {
      futures.add(_safePull('houses', () => _pullHouses(societyId)));
      futures.add(_safePull('trees', () => _pullTrees(societyId)));
      futures.add(
        _safePull('tree_requests', () => _pullTreeRequests(societyId)),
      );
      futures.add(
        _safePull(
          'tree_reverifications',
          () => _pullTreeReverifications(societyId),
        ),
      );
      futures.add(_safePull('campaigns', () => _pullCampaigns(societyId)));
      futures.add(_safePull('adoptions', () => _pullAdoptions(societyId)));
      futures.add(_safePull('care_logs', () => _pullCareLogs(societyId)));
      futures.add(
        _safePull('tree_credit_ledger', () => _pullTreeCreditLedger(societyId)),
      );
    }

    final results = await Future.wait(futures);
    var pulled = results.fold<int>(0, (sum, value) => sum + value);

    if (societyId != null) {
      // Memberships resolve house ids from the LOCAL houses table, so they
      // must run after _pullHouses has populated it - pulling them in the
      // parallel batch above meant first-time syncs fetched zero members and
      // member-only houses stayed invisible until the next sync.
      pulled += await _safePull(
        'house_members',
        () => _pullHouseMembers(societyId),
      );
      pulled += await _safePull(
        'measurements',
        () => _pullMeasurementsForSociety(societyId),
      );
    }

    return SyncReport(
      pushedCount: pushed,
      pulledCount: pulled,
      isOnline: true,
      failedCount: push.failed,
      message: push.failed > 0
          ? '${push.failed} change(s) could not be saved to the cloud. They will be retried on the next sync.'
          : null,
    );
  }

  /// Confirms that an officer's tree review reached Supabase before the UI
  /// reports success. The review workflow is prepared in the local database;
  /// syncAll pushes the tree, its first measurement, and the request in FK
  /// order, then this check catches RLS/schema/network failures explicitly.
  Future<void> requireTreeRequestStatus({
    required String requestId,
    required String status,
    String? approvedTreeId,
  }) async {
    final supabase = client;
    if (supabase == null || supabase.auth.currentUser == null) {
      throw StateError(
        'A signed-in cloud connection is required to save this review.',
      );
    }
    final row = await supabase
        .from('tree_requests')
        .select('status,approved_tree_id')
        .eq('id', requestId)
        .maybeSingle();
    if (row == null || row['status'] != status) {
      throw StateError(
        'The tree review did not reach the server. Please retry when online.',
      );
    }
    if (status == 'approved') {
      final remoteTreeId = row['approved_tree_id'] as String?;
      if (remoteTreeId == null ||
          (approvedTreeId != null && remoteTreeId != approvedTreeId)) {
        throw StateError(
          'The approved tree record is not available on the server yet. Please retry.',
        );
      }
      final verifiedReadings = await supabase
          .from('measurements')
          .select('id')
          .eq('tree_id', remoteTreeId)
          .eq('status', 'approved')
          .limit(1);
      if (verifiedReadings.isEmpty) {
        throw StateError(
          'The tree was reviewed, but its verified measurement is still syncing. Please retry.',
        );
      }
    }
  }

  /// Reads only the fields needed to prevent a stale officer screen from
  /// creating a second tree for a request already approved on another login.
  Future<Map<String, dynamic>?> getTreeRequestRemoteState({
    required String requestId,
  }) async {
    final supabase = client;
    if (supabase == null || supabase.auth.currentUser == null) return null;
    final row = await supabase
        .from('tree_requests')
        .select('status,approved_tree_id')
        .eq('id', requestId)
        .maybeSingle();
    return row == null ? null : Map<String, dynamic>.from(row);
  }

  /// Performs an officer's review in a single server transaction, including
  /// tree creation, its verified first measurement, request status, and the
  /// server-timed 90-day validity window. The RPC returns the existing tree for
  /// an already-reviewed request, so stale screens cannot create duplicates.
  Future<Map<String, dynamic>> reviewTreeRegistrationRequest({
    required String requestId,
    required String status,
    required String officerNotes,
    DateTime? inspectionDate,
    double? circumferenceCm,
    double? heightM,
  }) async {
    final supabase = client;
    if (supabase == null || supabase.auth.currentUser == null) {
      throw StateError('Tree review requires a signed-in cloud connection.');
    }
    final response = await supabase.rpc(
      'review_tree_registration_request',
      params: {
        'p_request_id': requestId,
        'p_status': status,
        'p_officer_notes': officerNotes,
        'p_inspection_date': inspectionDate?.toUtc().toIso8601String(),
        'p_circumference_cm': circumferenceCm,
        'p_height_m': heightM,
      },
    );
    if (response is! Map) {
      throw StateError('The server did not return the tree review result.');
    }
    final result = Map<String, dynamic>.from(response);
    final serverStatus = result['status'] as String?;
    final treeId = result['approved_tree_id'] as String?;
    if (serverStatus == 'approved' && treeId == null) {
      throw StateError(
        'The approved request has no linked tree on the server.',
      );
    }

    final localRequest = await (db.select(
      db.treeRequests,
    )..where((row) => row.id.equals(requestId))).getSingleOrNull();
    if (localRequest == null) {
      throw StateError('The reviewed request is missing from the local cache.');
    }
    final now = DateTime.now().toUtc();
    await db.transaction(() async {
      await (db.update(
        db.treeRequests,
      )..where((row) => row.id.equals(requestId))).write(
        TreeRequestsCompanion(
          status: Value(serverStatus ?? status),
          officerNotes: Value(officerNotes.trim()),
          inspectionDate: Value(inspectionDate?.toUtc()),
          reviewedBy: Value(supabase.auth.currentUser!.id),
          approvedTreeId: Value(treeId),
          updatedAt: Value(now),
          synced: const Value(true),
        ),
      );

      if (serverStatus == 'approved' && treeId != null) {
        // The live database reconciliation archives duplicate rows matching
        // this request. Mirror that soft-archive in any stale local cache so a
        // previously-created duplicate cannot remain in carbon totals here.
        final societyTrees =
            await (db.select(db.trees)..where(
                  (tree) => tree.societyId.equals(localRequest.societyId),
                ))
                .get();
        for (final tree in societyTrees) {
          final sameLocation = localRequest.houseId != null
              ? tree.houseId == localRequest.houseId
              : localRequest.areaId != null &&
                    tree.houseId == null &&
                    tree.areaId == localRequest.areaId;
          final isSameRequest =
              tree.id != treeId &&
              sameLocation &&
              tree.speciesId == localRequest.speciesId &&
              tree.label.trim().toLowerCase() ==
                  localRequest.label.trim().toLowerCase() &&
              !tree.createdAt.isBefore(localRequest.createdAt) &&
              tree.verificationStatus == 'verified' &&
              tree.deletedAt == null;
          if (!isSameRequest) continue;
          await (db.update(
            db.trees,
          )..where((row) => row.id.equals(tree.id))).write(
            TreesCompanion(
              deletedAt: Value(now),
              status: const Value('removed'),
              updatedAt: Value(now),
              synced: const Value(true),
            ),
          );
        }

        // A failed earlier attempt may have left this local tree dirty. The
        // authoritative id is the one returned by the RPC, and the following
        // pulls replace its cached values with server timestamps and fields.
        await (db.update(db.trees)..where((tree) => tree.id.equals(treeId)))
            .write(const TreesCompanion(synced: Value(true)));
      }
    });

    // Pull only; syncAll pushes local changes first and could re-submit a stale
    // pending request from another login before the server's approved row.
    final societyId = localRequest.societyId;
    await _pullHouses(societyId);
    await _pullTrees(societyId);
    await _pullTreeRequests(societyId);
    await _pullMeasurementsForSociety(societyId);
    return result;
  }

  /// Confirms a house decision has been persisted before closing its review.
  Future<void> requireHouseVerificationStatus({
    required String houseId,
    required String status,
  }) async {
    final supabase = client;
    if (supabase == null || supabase.auth.currentUser == null) {
      throw StateError(
        'A signed-in cloud connection is required to save this review.',
      );
    }
    final row = await supabase
        .from('houses')
        .select('verification_status,created_by')
        .eq('id', houseId)
        .maybeSingle();
    if (row == null || row['verification_status'] != status) {
      throw StateError(
        'The house decision did not reach the server. Please retry when online.',
      );
    }
    final ownerId = row['created_by'] as String?;
    if (status == 'approved' && ownerId != null) {
      final membership = await supabase
          .from('house_members')
          .select('user_id')
          .eq('house_id', houseId)
          .eq('user_id', ownerId)
          .maybeSingle();
      if (membership == null) {
        throw StateError(
          'The house is approved, but its owner link is still syncing. Please retry.',
        );
      }
    }
  }

  Future<({int pushed, int failed})> _pushDirtyRows() async {
    final supabase = client;
    if (supabase == null || supabase.auth.currentUser == null) {
      return (pushed: 0, failed: 0);
    }
    var pushed = 0;
    var failed = 0;

    // 0. Push pools and society pool assignments
    final dirtyPools = await (db.select(
      db.pools,
    )..where((p) => p.synced.equals(false))).get();
    for (final p in dirtyPools) {
      if (!_uuidPattern.hasMatch(p.id)) continue;
      try {
        await supabase.from('pools').upsert({
          'id': p.id,
          'name': p.name,
          'region': p.region,
          'country': p.country,
          'created_at': p.createdAt.toIso8601String(),
          'updated_at': p.updatedAt.toIso8601String(),
        });
        await (db.update(db.pools)..where((row) => row.id.equals(p.id))).write(
          const PoolsCompanion(synced: Value(true)),
        );
        pushed++;
      } catch (e) {
        debugPrint('[sync] push pool ${p.id} failed: $e');
        failed++;
      }
    }

    final dirtySocieties = await (db.select(
      db.societies,
    )..where((s) => s.synced.equals(false))).get();
    for (final s in dirtySocieties) {
      if (!_uuidPattern.hasMatch(s.id)) continue;
      try {
        await supabase.from('societies').upsert({
          'id': s.id,
          'pool_id': s.poolId,
          'name': s.name,
          'city': s.city,
          'region': s.region,
          'district': s.district,
          'country': s.country,
          'is_government_region': s.isGovernmentRegion,
          'invite_code': s.inviteCode,
          'status': s.status,
          'created_at': s.createdAt.toIso8601String(),
          'updated_at': s.updatedAt.toIso8601String(),
        });
        await (db.update(db.societies)..where((row) => row.id.equals(s.id)))
            .write(const SocietiesCompanion(synced: Value(true)));
        pushed++;
      } catch (e) {
        debugPrint('[sync] push society ${s.id} failed: $e');
        failed++;
      }
    }

    // 1. Push houses (new resident applications & admin verification decisions)
    final dirtyHouses = await (db.select(
      db.houses,
    )..where((h) => h.synced.equals(false))).get();
    for (final h in dirtyHouses) {
      if (!_uuidPattern.hasMatch(h.id)) continue;
      try {
        await supabase.from('houses').upsert({
          'id': h.id,
          'society_id': h.societyId,
          'house_no': h.houseNo,
          'block': h.block,
          'street_no': h.streetNo,
          'property_address': h.propertyAddress,
          'owner_name': h.ownerName,
          'type': h.type,
          'ownership_status': h.ownershipStatus,
          'verification_status': h.verificationStatus,
          'rejection_reason': h.rejectionReason,
          'testing_identity_skipped': h.testingIdentitySkipped,
          'created_by': h.createdBy,
          'deleted_at': h.deletedAt?.toIso8601String(),
          'created_at': h.createdAt.toIso8601String(),
          'updated_at': h.updatedAt.toIso8601String(),
        });
        await (db.update(db.houses)..where((t) => t.id.equals(h.id))).write(
          const HousesCompanion(synced: Value(true)),
        );
        pushed++;
      } catch (e) {
        debugPrint('[sync] push house ${h.id} failed: $e');
        failed++;
      }
    }

    // 1b. Push house memberships so a resident's own house stays visible on
    //     every device after the server RPC/permission checks.
    final dirtyMembers = await (db.select(
      db.houseMembers,
    )..where((m) => m.synced.equals(false))).get();
    for (final m in dirtyMembers) {
      if (!_uuidPattern.hasMatch(m.houseId) ||
          !_uuidPattern.hasMatch(m.userId)) {
        continue;
      }
      try {
        await supabase.from('house_members').upsert({
          'house_id': m.houseId,
          'user_id': m.userId,
          'created_at': m.createdAt.toIso8601String(),
          'updated_at': m.updatedAt.toIso8601String(),
        });
        await (db.update(db.houseMembers)..where(
              (row) =>
                  row.houseId.equals(m.houseId) & row.userId.equals(m.userId),
            ))
            .write(const HouseMembersCompanion(synced: Value(true)));
        pushed++;
      } catch (e) {
        debugPrint(
          '[sync] push house_member ${m.houseId}/${m.userId} failed: $e',
        );
        failed++;
      }
    }

    // 2. Push trees (staff/admin verified trees)
    final treeRequestLinks = await (db.select(
      db.treeRequests,
    )..where((request) => request.approvedTreeId.isNotNull())).get();
    final requestIdByTreeId = {
      for (final request in treeRequestLinks)
        if (request.approvedTreeId != null) request.approvedTreeId!: request.id,
    };
    final dirtyTrees = await (db.select(
      db.trees,
    )..where((t) => t.synced.equals(false))).get();
    for (final t in dirtyTrees) {
      if (!_uuidPattern.hasMatch(t.id)) continue;
      try {
        await supabase.from('trees').upsert({
          'id': t.id,
          'society_id': t.societyId,
          'house_id': t.houseId,
          'area_id': t.areaId,
          'species_id': t.speciesId,
          'label': t.label,
          'ownership_type': t.ownershipType,
          'planted_year': t.plantedYear,
          'estimated_age_years': t.estimatedAgeYears,
          'lat': t.lat,
          'lng': t.lng,
          'photo_url': t.photoUrl,
          'notes': t.notes,
          'status': t.status,
          'health_status': t.healthStatus,
          'verification_status': t.verificationStatus,
          'verified_by': t.verifiedBy,
          'is_unsupported_form': t.isUnsupportedForm,
          'source_request_id': requestIdByTreeId[t.id],
          'deleted_at': t.deletedAt?.toIso8601String(),
          'created_by': t.createdBy,
          'created_at': t.createdAt.toIso8601String(),
          'updated_at': t.updatedAt.toIso8601String(),
        });
        await (db.update(db.trees)..where((row) => row.id.equals(t.id))).write(
          const TreesCompanion(synced: Value(true)),
        );
        pushed++;
      } catch (e) {
        debugPrint('[sync] push tree ${t.id} failed: $e');
        failed++;
      }
    }

    // 3. Push tree requests (resident submissions & officer reviews)
    final dirtyRequests = await (db.select(
      db.treeRequests,
    )..where((r) => r.synced.equals(false))).get();
    for (final r in dirtyRequests) {
      if (!_uuidPattern.hasMatch(r.id)) continue;
      try {
        await supabase.from('tree_requests').upsert({
          'id': r.id,
          'society_id': r.societyId,
          'house_id': r.houseId,
          'area_id': r.areaId,
          'requested_by': r.requestedBy,
          'species_id': r.speciesId,
          'label': r.label,
          'ownership_type': r.ownershipType,
          'planted_year': r.plantedYear,
          'estimated_circumference_cm': r.estimatedCircumferenceCm > 0
              ? r.estimatedCircumferenceCm
              : 1.0,
          'estimated_height_m': r.estimatedHeightM > 0
              ? r.estimatedHeightM
              : 1.0,
          'lat': r.lat,
          'lng': r.lng,
          'photo_url': r.photoUrl,
          'notes': r.notes,
          'status': r.status,
          'officer_notes': r.officerNotes,
          'inspection_date': r.inspectionDate?.toIso8601String(),
          'reviewed_by': r.reviewedBy,
          'approved_tree_id': r.approvedTreeId,
          'created_at': r.createdAt.toIso8601String(),
          'updated_at': r.updatedAt.toIso8601String(),
        });
        await (db.update(db.treeRequests)..where((row) => row.id.equals(r.id)))
            .write(const TreeRequestsCompanion(synced: Value(true)));
        pushed++;
      } catch (e) {
        debugPrint('[sync] push tree_request ${r.id} failed: $e');
        failed++;
      }
    }

    // 3b. Push tree re-verification requests and decisions
    final dirtyReverifications = await (db.select(
      db.treeReverifications,
    )..where((r) => r.synced.equals(false))).get();
    for (final r in dirtyReverifications) {
      if (!_uuidPattern.hasMatch(r.id)) continue;
      try {
        await supabase.from('tree_reverifications').upsert({
          'id': r.id,
          'tree_id': r.treeId,
          'society_id': r.societyId,
          'requested_by': r.requestedBy,
          'reason': r.reason,
          'status': r.status,
          'photo_url': r.photoUrl,
          'circumference_cm': r.circumferenceCm,
          'height_m': r.heightM,
          'officer_notes': r.officerNotes,
          'reviewed_by': r.reviewedBy,
          'created_at': r.createdAt.toIso8601String(),
          'updated_at': r.updatedAt.toIso8601String(),
        });
        await (db.update(db.treeReverifications)
              ..where((row) => row.id.equals(r.id)))
            .write(const TreeReverificationsCompanion(synced: Value(true)));
        pushed++;
      } catch (e) {
        debugPrint('[sync] push tree_reverification ${r.id} failed: $e');
        failed++;
      }
    }

    // 4. Push measurements
    final dirtyMeasurements = await (db.select(
      db.measurements,
    )..where((m) => m.synced.equals(false))).get();
    for (final m in dirtyMeasurements) {
      if (!_uuidPattern.hasMatch(m.id)) continue;
      try {
        final payload = {
          'id': m.id,
          'tree_id': m.treeId,
          'measured_at': m.measuredAt.toIso8601String(),
          'circumference_cm': m.circumferenceCm,
          'dbh_cm': m.dbhCm,
          'height_m': m.heightM,
          'method': m.method,
          'photo_url': m.photoUrl,
          'lat': m.lat,
          'lng': m.lng,
          'agb_kg': m.agbKg,
          'bgb_kg': m.bgbKg,
          'biomass_kg': m.biomassKg,
          'carbon_kg': m.carbonKg,
          'co2e_kg': m.co2eKg,
          'formula_version': m.formulaVersion,
          'params_json': jsonDecode(m.paramsJson),
          'flag': m.flag,
          'flag_reason': m.flagReason,
          'status': m.status,
          'submitted_by': m.submittedBy.isEmpty ? m.createdBy : m.submittedBy,
          'verified_by': m.verifiedBy,
          'created_by': m.createdBy,
          'created_at': m.createdAt.toIso8601String(),
          'updated_at': m.updatedAt.toIso8601String(),
        };
        if (m.status == 'approved' || m.status == 'rejected') {
          // Existing submissions must use the permission-checked review RPC.
          // A newly approved tree, however, has no measurement row in the
          // cloud yet. Inserting that first officer-verified reading lets the
          // database trigger set last_measured_at / next_due_at from server
          // time; calling the review RPC here used to fail with "Measurement
          // not found" and left the tree request stuck pending after refresh.
          final existing = await supabase
              .from('measurements')
              .select('id')
              .eq('id', m.id)
              .maybeSingle();
          if (existing == null) {
            await supabase.from('measurements').insert(payload);
          } else {
            await supabase.rpc(
              'review_tree_measurement',
              params: {
                'p_measurement_id': m.id,
                'p_status': m.status,
                'p_reason': m.flagReason,
              },
            );
          }
        } else {
          await supabase.from('measurements').upsert(payload);
        }
        await (db.update(db.measurements)..where((row) => row.id.equals(m.id)))
            .write(const MeasurementsCompanion(synced: Value(true)));
        pushed++;
      } catch (e) {
        debugPrint('[sync] push measurement ${m.id} failed: $e');
        failed++;
      }
    }

    // 4b. Push per-tree credit ledger rows
    final dirtyLedger = await (db.select(
      db.treeCreditLedger,
    )..where((l) => l.synced.equals(false))).get();
    for (final l in dirtyLedger) {
      if (!_uuidPattern.hasMatch(l.id)) continue;
      try {
        await supabase.from('tree_credit_ledger').upsert({
          'id': l.id,
          'tree_id': l.treeId,
          'society_id': l.societyId,
          'measurement_id': l.measurementId,
          'credited_co2e_kg': l.creditedCo2eKg,
          'cumulative_co2e_kg': l.cumulativeCo2eKg,
          'issued_by': l.issuedBy,
          'notes': l.notes,
          'issued_at': l.issuedAt.toIso8601String(),
          'created_at': l.createdAt.toIso8601String(),
        });
        await (db.update(db.treeCreditLedger)
              ..where((row) => row.id.equals(l.id)))
            .write(const TreeCreditLedgerCompanion(synced: Value(true)));
        pushed++;
      } catch (e) {
        debugPrint('[sync] push tree_credit_ledger ${l.id} failed: $e');
        failed++;
      }
    }

    // 5. Push notification read-state updates
    final uid = supabase.auth.currentUser?.id;
    if (uid != null) {
      final dirtyNotifs = await (db.select(
        db.notifications,
      )..where((n) => n.synced.equals(false) & n.userId.equals(uid))).get();
      for (final n in dirtyNotifs) {
        if (!_uuidPattern.hasMatch(n.id)) continue;
        try {
          await supabase
              .from('notifications')
              .update({'is_read': n.isRead})
              .eq('id', n.id)
              .eq('user_id', uid);
          await (db.update(db.notifications)
                ..where((row) => row.id.equals(n.id)))
              .write(const NotificationsCompanion(synced: Value(true)));
          pushed++;
        } catch (e) {
          debugPrint('[sync] push notification ${n.id} failed: $e');
          failed++;
        }
      }
    }

    // 6. Push plantation campaigns
    final dirtyCampaigns = await (db.select(
      db.plantationCampaigns,
    )..where((c) => c.synced.equals(false))).get();
    for (final c in dirtyCampaigns) {
      if (!_uuidPattern.hasMatch(c.id)) continue;
      try {
        await supabase.from('plantation_campaigns').upsert({
          'id': c.id,
          'society_id': c.societyId,
          'area_id': c.areaId,
          'title': c.title,
          'description': c.description,
          'photo_url': c.photoUrl,
          'location_text': c.locationText,
          'target_trees': c.targetTrees,
          'planted_trees': c.plantedTrees,
          'start_date': c.startDate.toIso8601String(),
          'end_date': c.endDate.toIso8601String(),
          'status': c.status,
          'created_by': c.createdBy,
          'created_at': c.createdAt.toIso8601String(),
          'updated_at': c.updatedAt.toIso8601String(),
        });
        await (db.update(db.plantationCampaigns)
              ..where((row) => row.id.equals(c.id)))
            .write(const PlantationCampaignsCompanion(synced: Value(true)));
        pushed++;
      } catch (e) {
        debugPrint('[sync] push plantation_campaign ${c.id} failed: $e');
        failed++;
      }
    }

    return (pushed: pushed, failed: failed);
  }

  Future<int> _pullCampaigns(String societyId) async {
    List<Map<String, dynamic>> rows;
    try {
      rows = await _fetchRows(
        table: 'plantation_campaigns',
        columns:
            'id,society_id,area_id,title,description,photo_url,location_text,'
            'target_trees,planted_trees,start_date,end_date,status,'
            'created_by,created_at,updated_at',
        filterColumn: 'society_id',
        filterValue: societyId,
        throwOnError: true,
      );
    } catch (_) {
      // Fallback before the campaign-photo migration is applied remotely.
      rows = await _fetchRows(
        table: 'plantation_campaigns',
        columns:
            'id,society_id,area_id,title,description,target_trees,'
            'planted_trees,start_date,end_date,status,created_by,'
            'created_at,updated_at',
        filterColumn: 'society_id',
        filterValue: societyId,
      );
    }
    if (rows.isEmpty) return 0;
    final companions = [
      for (final row in rows)
        PlantationCampaignsCompanion.insert(
          id: row['id'] as String,
          societyId: row['society_id'] as String,
          areaId: Value(row['area_id'] as String?),
          title: (row['title'] as String?) ?? '',
          description: Value((row['description'] as String?) ?? ''),
          photoUrl: Value(row['photo_url'] as String?),
          locationText: Value((row['location_text'] as String?) ?? ''),
          targetTrees: Value((row['target_trees'] as num?)?.toInt() ?? 0),
          plantedTrees: Value((row['planted_trees'] as num?)?.toInt() ?? 0),
          startDate: _date(row['start_date']),
          endDate: _date(row['end_date']),
          status: Value((row['status'] as String?) ?? 'active'),
          createdBy: (row['created_by'] as String?) ?? '',
          createdAt: _date(row['created_at']),
          updatedAt: _date(row['updated_at']),
          synced: const Value(true),
        ),
    ];
    await db.batch(
      (b) => b.insertAll(
        db.plantationCampaigns,
        companions,
        mode: InsertMode.insertOrReplace,
      ),
    );
    return companions.length;
  }

  Future<int> _pullPools() async {
    final rows = await _fetchRows(
      table: 'pools',
      columns: 'id,name,region,country,archived_at,created_at,updated_at',
    );
    if (rows.isEmpty) return 0;
    final companions = [
      for (final row in rows)
        PoolsCompanion.insert(
          id: row['id'] as String,
          name: (row['name'] as String?) ?? '',
          region: Value((row['region'] as String?) ?? ''),
          country: Value((row['country'] as String?) ?? 'Pakistan'),
          archivedAt: Value(_dateOrNull(row['archived_at'])),
          createdAt: _date(row['created_at']),
          updatedAt: _date(row['updated_at']),
          synced: const Value(true),
        ),
    ];
    await db.batch(
      (b) =>
          b.insertAll(db.pools, companions, mode: InsertMode.insertOrReplace),
    );
    return companions.length;
  }

  Future<int> _pullSocietiesCount() async => (await pullSocieties()).length;

  Future<int> _pullUsers({String? societyId}) async {
    List<Map<String, dynamic>> rows;
    try {
      rows = await _fetchRows(
        table: 'users',
        columns:
            'id,name,username,email,phone,role,society_id,status,'
            'email_verified,organization_name,business_type,buyer_type,country,region,district,city,jurisdiction_type,address,'
            'contact_person,buyer_verified,registration_completed,created_at,updated_at',
        filterColumn: 'society_id',
        filterValue: societyId,
        throwOnError: true,
      );
    } catch (_) {
      // Fallback before the commercial-role migration is applied remotely.
      rows = await _fetchRows(
        table: 'users',
        columns:
            'id,name,username,email,phone,role,society_id,status,'
            'email_verified,organization_name,buyer_type,country,address,'
            'contact_person,buyer_verified,registration_completed,created_at,updated_at',
        filterColumn: 'society_id',
        filterValue: societyId,
      );
    }
    if (rows.isEmpty) return 0;
    final companions = [
      for (final row in rows)
        UsersCompanion.insert(
          id: row['id'] as String,
          name: (row['name'] as String?) ?? '',
          username: Value((row['username'] as String?) ?? ''),
          emailOrPhone:
              (row['email'] as String?) ?? (row['phone'] as String?) ?? '',
          phone: Value((row['phone'] as String?) ?? ''),
          role: Value(_userRoleStr(row['role'])),
          societyId: Value(row['society_id'] as String?),
          status: Value((row['status'] as String?) ?? 'active'),
          emailVerified: Value((row['email_verified'] as bool?) ?? false),
          organizationName: Value((row['organization_name'] as String?) ?? ''),
          businessType: Value((row['business_type'] as String?) ?? ''),
          buyerType: Value((row['buyer_type'] as String?) ?? 'individual'),
          country: Value((row['country'] as String?) ?? 'Pakistan'),
          region: Value((row['region'] as String?) ?? ''),
          district: Value((row['district'] as String?) ?? ''),
          city: Value((row['city'] as String?) ?? ''),
          jurisdictionType: Value(
            (row['jurisdiction_type'] as String?) ?? 'society',
          ),
          address: Value((row['address'] as String?) ?? ''),
          contactPerson: Value((row['contact_person'] as String?) ?? ''),
          buyerVerified: Value((row['buyer_verified'] as bool?) ?? false),
          registrationCompleted: Value(
            (row['registration_completed'] as bool?) ?? true,
          ),
          createdAt: _date(row['created_at']),
          updatedAt: _date(row['updated_at']),
          synced: const Value(true),
        ),
    ];
    await db.batch(
      (b) =>
          b.insertAll(db.users, companions, mode: InsertMode.insertOrReplace),
    );
    return companions.length;
  }

  Future<int> _pullHouses(String societyId) async {
    List<Map<String, dynamic>> rows;
    try {
      rows = await _fetchRows(
        table: 'houses',
        columns:
            'id,society_id,house_no,block,street_no,property_address,owner_name,type,'
            'ownership_status,verification_status,rejection_reason,'
            'testing_identity_skipped,created_by,deleted_at,created_at,updated_at',
        filterColumn: 'society_id',
        filterValue: societyId,
        throwOnError: true,
      );
    } catch (_) {
      // Older remote without the rejection/soft-delete migration. Never
      // silently return [] here: that made every house disappear after login.
      rows = await _fetchRows(
        table: 'houses',
        columns:
            'id,society_id,house_no,block,street_no,property_address,owner_name,type,'
            'ownership_status,verification_status,testing_identity_skipped,'
            'created_by,created_at,updated_at',
        filterColumn: 'society_id',
        filterValue: societyId,
      );
    }
    if (rows.isEmpty) return 0;
    final dirtyHouses = await (db.select(
      db.houses,
    )..where((h) => h.synced.equals(false))).get();
    final dirtyHouseIds = dirtyHouses.map((h) => h.id).toSet();
    rows = rows
        .where((row) => !dirtyHouseIds.contains(row['id'] as String))
        .toList();
    if (rows.isEmpty) return 0;
    final companions = [
      for (final row in rows)
        HousesCompanion.insert(
          id: row['id'] as String,
          societyId: row['society_id'] as String,
          houseNo: (row['house_no'] as String?) ?? '',
          block: Value((row['block'] as String?) ?? ''),
          streetNo: Value((row['street_no'] as String?) ?? ''),
          propertyAddress: Value((row['property_address'] as String?) ?? ''),
          ownerName: (row['owner_name'] as String?) ?? '',
          type: Value((row['type'] as String?) ?? 'home'),
          ownershipStatus: Value(
            (row['ownership_status'] as String?) ?? 'owner',
          ),
          verificationStatus: Value(
            (row['verification_status'] as String?) ?? 'pending_verification',
          ),
          rejectionReason: Value(row['rejection_reason'] as String?),
          testingIdentitySkipped: Value(
            (row['testing_identity_skipped'] as bool?) ?? false,
          ),
          createdBy: Value(row['created_by'] as String?),
          deletedAt: Value(_dateOrNull(row['deleted_at'])),
          createdAt: _date(row['created_at']),
          updatedAt: _date(row['updated_at']),
          synced: const Value(true),
        ),
    ];
    await db.batch(
      (b) =>
          b.insertAll(db.houses, companions, mode: InsertMode.insertOrReplace),
    );
    return companions.length;
  }

  Future<int> _pullHouseMembers(String societyId) async {
    final localHouses = await (db.select(
      db.houses,
    )..where((h) => h.societyId.equals(societyId))).get();
    final houseIds = localHouses.map((h) => h.id).toList();
    if (houseIds.isEmpty) return 0;

    final rows = await _fetchRows(
      table: 'house_members',
      columns: 'house_id,user_id,created_at,updated_at',
      inColumn: 'house_id',
      inValues: houseIds,
    );
    if (rows.isEmpty) return 0;
    final companions = [
      for (final row in rows)
        HouseMembersCompanion.insert(
          houseId: row['house_id'] as String,
          userId: row['user_id'] as String,
          createdAt: _date(row['created_at']),
          updatedAt: _date(row['updated_at']),
          synced: const Value(true),
        ),
    ];
    await db.batch(
      (b) => b.insertAll(
        db.houseMembers,
        companions,
        mode: InsertMode.insertOrReplace,
      ),
    );
    return companions.length;
  }

  Future<int> _pullAdoptions(String societyId) async {
    final rows = await _fetchRows(
      table: 'tree_adoptions',
      columns:
          'id,campaign_id,tree_id,society_id,user_id,notes,status,approved_by,'
          'approved_at,rejection_reason,care_start_date,next_care_due,'
          'last_care_at,adopted_at,updated_at',
      filterColumn: 'society_id',
      filterValue: societyId,
    );
    if (rows.isEmpty) return 0;
    final companions = [for (final row in rows) _adoptionCompanion(row)];
    await db.batch(
      (b) => b.insertAll(
        db.treeAdoptions,
        companions,
        mode: InsertMode.insertOrReplace,
      ),
    );
    return companions.length;
  }

  TreeAdoptionsCompanion _adoptionCompanion(Map<String, dynamic> row) {
    return TreeAdoptionsCompanion.insert(
      id: row['id'] as String,
      campaignId: Value(row['campaign_id'] as String?),
      treeId: row['tree_id'] as String,
      societyId: row['society_id'] as String,
      userId: row['user_id'] as String,
      notes: Value((row['notes'] as String?) ?? ''),
      status: Value((row['status'] as String?) ?? 'pending'),
      approvedBy: Value(row['approved_by'] as String?),
      approvedAt: Value(_dateOrNull(row['approved_at'])),
      rejectionReason: Value(row['rejection_reason'] as String?),
      careStartDate: Value(_dateOrNull(row['care_start_date'])),
      nextCareDue: Value(_dateOrNull(row['next_care_due'])),
      lastCareAt: Value(_dateOrNull(row['last_care_at'])),
      adoptedAt: _date(row['adopted_at']),
      updatedAt: Value(_dateOrNull(row['updated_at'])),
      synced: const Value(true),
    );
  }

  Future<int> _pullTreeCreditLedger(String societyId) async {
    final treeRows = await (db.select(
      db.trees,
    )..where((t) => t.societyId.equals(societyId))).get();
    final treeIds = treeRows.map((row) => row.id).toList();
    if (treeIds.isEmpty) return 0;
    final rows = await _fetchRows(
      table: 'tree_credit_ledger',
      columns:
          'id,tree_id,society_id,measurement_id,credited_co2e_kg,'
          'cumulative_co2e_kg,issued_by,notes,issued_at,created_at',
      inColumn: 'tree_id',
      inValues: treeIds,
    );
    if (rows.isEmpty) return 0;
    final companions = [
      for (final row in rows)
        TreeCreditLedgerCompanion.insert(
          id: row['id'] as String,
          treeId: row['tree_id'] as String,
          societyId: Value(row['society_id'] as String?),
          measurementId: Value(row['measurement_id'] as String?),
          creditedCo2eKg: _dbl(row['credited_co2e_kg']),
          cumulativeCo2eKg: _dbl(row['cumulative_co2e_kg']),
          issuedBy: (row['issued_by'] as String?) ?? '',
          notes: Value((row['notes'] as String?) ?? ''),
          issuedAt: _date(row['issued_at']),
          createdAt: _date(row['created_at']),
          synced: const Value(true),
        ),
    ];
    await db.batch(
      (b) => b.insertAll(
        db.treeCreditLedger,
        companions,
        mode: InsertMode.insertOrReplace,
      ),
    );
    return companions.length;
  }

  Future<int> _pullCareLogs(String societyId) async {
    final localAdoptions = await (db.select(
      db.treeAdoptions,
    )..where((a) => a.societyId.equals(societyId))).get();
    final adoptionIds = localAdoptions.map((a) => a.id).toList();
    if (adoptionIds.isEmpty) return 0;

    final rows = await _fetchRows(
      table: 'tree_care_logs',
      columns:
          'id,adoption_id,tree_id,performed_by,care_type,notes,photo_url,'
          'performed_at,status,verified_by,verified_at,created_at',
      inColumn: 'adoption_id',
      inValues: adoptionIds,
    );
    if (rows.isEmpty) return 0;
    final companions = [for (final row in rows) _careLogCompanion(row)];
    await db.batch(
      (b) => b.insertAll(
        db.treeCareLogs,
        companions,
        mode: InsertMode.insertOrReplace,
      ),
    );
    return companions.length;
  }

  TreeCareLogsCompanion _careLogCompanion(Map<String, dynamic> row) {
    return TreeCareLogsCompanion.insert(
      id: row['id'] as String,
      adoptionId: row['adoption_id'] as String,
      treeId: row['tree_id'] as String,
      performedBy: row['performed_by'] as String,
      careType: Value((row['care_type'] as String?) ?? 'watering'),
      notes: Value((row['notes'] as String?) ?? ''),
      photoUrl: Value(row['photo_url'] as String?),
      performedAt: _date(row['performed_at']),
      status: Value((row['status'] as String?) ?? 'logged'),
      verifiedBy: Value(row['verified_by'] as String?),
      verifiedAt: Value(_dateOrNull(row['verified_at'])),
      createdAt: _date(row['created_at']),
      synced: const Value(true),
    );
  }

  Future<int> _pullTrees(String societyId) async {
    List<Map<String, dynamic>> rows;
    try {
      rows = await _fetchRows(
        table: 'trees',
        columns:
            'id,society_id,house_id,area_id,species_id,label,ownership_type,'
            'planted_year,estimated_age_years,lat,lng,photo_url,notes,status,'
            'health_status,verification_status,verified_by,is_unsupported_form,'
            'is_demo_data,deleted_at,last_measured_at,next_due_at,'
            'created_by,created_at,updated_at',
        filterColumn: 'society_id',
        filterValue: societyId,
        throwOnError: true,
      );
    } catch (_) {
      // Older remote without the soft-delete / demo-data columns.
      rows = await _fetchRows(
        table: 'trees',
        columns:
            'id,society_id,house_id,area_id,species_id,label,ownership_type,'
            'planted_year,estimated_age_years,lat,lng,photo_url,notes,status,'
            'health_status,verification_status,verified_by,created_by,'
            'created_at,updated_at',
        filterColumn: 'society_id',
        filterValue: societyId,
      );
    }
    if (rows.isEmpty) return 0;
    final dirtyTrees = await (db.select(
      db.trees,
    )..where((t) => t.synced.equals(false))).get();
    final dirtyTreeIds = dirtyTrees.map((t) => t.id).toSet();
    rows = rows
        .where((row) => !dirtyTreeIds.contains(row['id'] as String))
        .toList();
    if (rows.isEmpty) return 0;
    final companions = [
      for (final row in rows)
        TreesCompanion.insert(
          id: row['id'] as String,
          societyId: Value(row['society_id'] as String?),
          houseId: Value(row['house_id'] as String?),
          areaId: Value(row['area_id'] as String?),
          speciesId: (row['species_id'] as String?) ?? 'neem',
          label: (row['label'] as String?) ?? '',
          ownershipType: Value(
            (row['ownership_type'] as String?) ?? 'private_resident',
          ),
          plantedYear: Value(_intOrNull(row['planted_year'])),
          estimatedAgeYears: Value(_intOrNull(row['estimated_age_years'])),
          lat: Value(_dblOrNull(row['lat'])),
          lng: Value(_dblOrNull(row['lng'])),
          photoUrl: Value(row['photo_url'] as String?),
          notes: Value((row['notes'] as String?) ?? ''),
          status: Value((row['status'] as String?) ?? 'alive'),
          healthStatus: Value((row['health_status'] as String?) ?? 'healthy'),
          verificationStatus: Value(
            (row['verification_status'] as String?) ?? 'pending',
          ),
          verifiedBy: Value(row['verified_by'] as String?),
          lastMeasuredAt: Value(_dateOrNull(row['last_measured_at'])),
          nextDueAt: Value(_dateOrNull(row['next_due_at'])),
          isUnsupportedForm: Value(
            (row['is_unsupported_form'] as bool?) ?? false,
          ),
          isDemoData: Value((row['is_demo_data'] as bool?) ?? false),
          deletedAt: Value(_dateOrNull(row['deleted_at'])),
          createdBy: (row['created_by'] as String?) ?? '',
          createdAt: _date(row['created_at']),
          updatedAt: _date(row['updated_at']),
          synced: const Value(true),
        ),
    ];
    await db.batch(
      (b) =>
          b.insertAll(db.trees, companions, mode: InsertMode.insertOrReplace),
    );
    return companions.length;
  }

  Future<int> _pullTreeRequests(String societyId) async {
    final rows = await _fetchRows(
      table: 'tree_requests',
      columns:
          'id,society_id,house_id,area_id,requested_by,species_id,label,'
          'ownership_type,estimated_circumference_cm,estimated_height_m,'
          'lat,lng,photo_url,notes,'
          'status,officer_notes,reviewed_by,approved_tree_id,created_at,updated_at',
      filterColumn: 'society_id',
      filterValue: societyId,
    );
    if (rows.isEmpty) return 0;
    final dirtyRequests = await (db.select(
      db.treeRequests,
    )..where((r) => r.synced.equals(false))).get();
    final dirtyRequestIds = dirtyRequests.map((r) => r.id).toSet();
    final cleanRows = rows
        .where((row) => !dirtyRequestIds.contains(row['id'] as String))
        .toList();
    if (cleanRows.isEmpty) return 0;
    final companions = [
      for (final row in cleanRows)
        TreeRequestsCompanion.insert(
          id: row['id'] as String,
          societyId: row['society_id'] as String,
          houseId: Value(row['house_id'] as String?),
          areaId: Value(row['area_id'] as String?),
          requestedBy: (row['requested_by'] as String?) ?? '',
          speciesId: (row['species_id'] as String?) ?? 'neem',
          label: (row['label'] as String?) ?? '',
          ownershipType: Value(
            (row['ownership_type'] as String?) ?? 'private_resident',
          ),
          estimatedCircumferenceCm: _dbl(row['estimated_circumference_cm']),
          estimatedHeightM: _dbl(row['estimated_height_m']),
          lat: Value(_dblOrNull(row['lat'])),
          lng: Value(_dblOrNull(row['lng'])),
          photoUrl: Value(row['photo_url'] as String?),
          notes: Value((row['notes'] as String?) ?? ''),
          status: Value((row['status'] as String?) ?? 'pending'),
          officerNotes: Value((row['officer_notes'] as String?) ?? ''),
          reviewedBy: Value(row['reviewed_by'] as String?),
          approvedTreeId: Value(row['approved_tree_id'] as String?),
          inspectionDate: Value(_dateOrNull(row['inspection_date'])),
          createdAt: _date(row['created_at']),
          updatedAt: _date(row['updated_at']),
          synced: const Value(true),
        ),
    ];
    await db.batch(
      (b) => b.insertAll(
        db.treeRequests,
        companions,
        mode: InsertMode.insertOrReplace,
      ),
    );
    return companions.length;
  }

  Future<int> _pullTreeReverifications(String societyId) async {
    final rows = await _fetchRows(
      table: 'tree_reverifications',
      columns:
          'id,tree_id,society_id,requested_by,reason,status,photo_url,'
          'circumference_cm,height_m,officer_notes,reviewed_by,'
          'created_at,updated_at',
      filterColumn: 'society_id',
      filterValue: societyId,
    );
    if (rows.isEmpty) return 0;
    final companions = [
      for (final row in rows)
        TreeReverificationsCompanion.insert(
          id: row['id'] as String,
          treeId: row['tree_id'] as String,
          societyId: (row['society_id'] as String?) ?? societyId,
          requestedBy: Value(row['requested_by'] as String?),
          reason: Value((row['reason'] as String?) ?? ''),
          status: Value((row['status'] as String?) ?? 'pending'),
          photoUrl: Value(row['photo_url'] as String?),
          circumferenceCm: Value((row['circumference_cm'] as num?)?.toDouble()),
          heightM: Value((row['height_m'] as num?)?.toDouble()),
          officerNotes: Value((row['officer_notes'] as String?) ?? ''),
          reviewedBy: Value(row['reviewed_by'] as String?),
          createdAt:
              DateTime.tryParse(
                (row['created_at'] as String?) ?? '',
              )?.toUtc() ??
              DateTime.now().toUtc(),
          updatedAt:
              DateTime.tryParse(
                (row['updated_at'] as String?) ?? '',
              )?.toUtc() ??
              DateTime.now().toUtc(),
          synced: const Value(true),
        ),
    ];
    await db.batch(
      (b) => b.insertAll(
        db.treeReverifications,
        companions,
        mode: InsertMode.insertOrReplace,
      ),
    );
    return companions.length;
  }

  Future<int> _pullMeasurementsForSociety(String societyId) async {
    final treeRows = await (db.select(
      db.trees,
    )..where((t) => t.societyId.equals(societyId))).get();
    final ids = treeRows.map((row) => row.id).toList();
    if (ids.isEmpty) return 0;
    List<Map<String, dynamic>> rows;
    try {
      rows = await _fetchRows(
        table: 'measurements',
        columns:
            'id,tree_id,measured_at,circumference_cm,dbh_cm,height_m,method,'
            'photo_url,lat,lng,agb_kg,bgb_kg,biomass_kg,carbon_kg,co2e_kg,'
            'formula_version,params_json,flag,flag_reason,status,submitted_by,'
            'verified_by,created_by,created_at,updated_at',
        inColumn: 'tree_id',
        inValues: ids,
        throwOnError: true,
      );
    } catch (_) {
      // Older remote before the measurement-tracking migration: derive the
      // status from the legacy flag so carbon totals still load.
      rows = await _fetchRows(
        table: 'measurements',
        columns:
            'id,tree_id,measured_at,circumference_cm,dbh_cm,height_m,method,'
            'photo_url,lat,lng,agb_kg,bgb_kg,biomass_kg,carbon_kg,co2e_kg,'
            'formula_version,params_json,flag,flag_reason,'
            'verified_by,created_by,created_at,updated_at',
        inColumn: 'tree_id',
        inValues: ids,
      );
    }
    if (rows.isEmpty) return 0;
    final companions = [
      for (final row in rows)
        MeasurementsCompanion.insert(
          id: row['id'] as String,
          treeId: row['tree_id'] as String,
          measuredAt: _date(row['measured_at']),
          circumferenceCm: _dbl(row['circumference_cm']),
          dbhCm: _dbl(row['dbh_cm']),
          heightM: _dbl(row['height_m']),
          method: Value((row['method'] as String?) ?? 'tape'),
          photoUrl: Value(row['photo_url'] as String?),
          lat: Value(_dblOrNull(row['lat'])),
          lng: Value(_dblOrNull(row['lng'])),
          agbKg: _dbl(row['agb_kg']),
          bgbKg: _dbl(row['bgb_kg']),
          biomassKg: _dbl(row['biomass_kg']),
          carbonKg: _dbl(row['carbon_kg']),
          co2eKg: _dbl(row['co2e_kg']),
          formulaVersion:
              (row['formula_version'] as String?) ?? 'chave_2014_v1',
          paramsJson: Value(_jsonText(row['params_json'])),
          flag: Value((row['flag'] as String?) ?? 'none'),
          flagReason: Value(row['flag_reason'] as String?),
          status: Value(
            (row['status'] as String?) ??
                MeasurementStatus.fromFlagDb(
                  (row['flag'] as String?) ?? 'pending',
                ).dbValue,
          ),
          submittedBy: Value(
            (row['submitted_by'] as String?) ??
                (row['created_by'] as String?) ??
                '',
          ),
          verifiedBy: Value(row['verified_by'] as String?),
          createdBy: (row['created_by'] as String?) ?? '',
          createdAt: _date(row['created_at']),
          updatedAt: _date(row['updated_at']),
          synced: const Value(true),
        ),
    ];
    await db.batch(
      (b) => b.insertAll(
        db.measurements,
        companions,
        mode: InsertMode.insertOrReplace,
      ),
    );
    return companions.length;
  }

  Future<int> _pullProjects({String? societyId}) async {
    final rows = await _fetchRows(
      table: 'carbon_projects',
      columns:
          'id,society_id,title,description,category,location_boundary,'
          'vintage_year,estimated_tonnes,verified_tonnes,issued_credits,'
          'available_credits,price_per_credit_usd,status,is_officially_verified,'
          'is_demo_data,registry_name,created_by,created_at,updated_at',
      filterColumn: 'society_id',
      filterValue: societyId,
    );
    if (rows.isEmpty) return 0;
    final companions = [
      for (final row in rows)
        CarbonProjectsCompanion.insert(
          id: row['id'] as String,
          societyId: (row['society_id'] as String?) ?? '',
          title: (row['title'] as String?) ?? '',
          description: Value((row['description'] as String?) ?? ''),
          category: Value((row['category'] as String?) ?? 'urban_forestry'),
          locationBoundary: Value((row['location_boundary'] as String?) ?? ''),
          registryName: Value((row['registry_name'] as String?) ?? ''),
          vintageYear: _intOrNull(row['vintage_year']) ?? DateTime.now().year,
          estimatedTonnes: Value(_dbl(row['estimated_tonnes'])),
          verifiedTonnes: Value(_dbl(row['verified_tonnes'])),
          issuedCredits: Value(_dbl(row['issued_credits'])),
          availableCredits: Value(_dbl(row['available_credits'])),
          pricePerCreditUsd: Value(_dbl(row['price_per_credit_usd'])),
          status: Value((row['status'] as String?) ?? 'draft'),
          isOfficiallyVerified: Value(
            (row['is_officially_verified'] as bool?) ?? false,
          ),
          isDemoData: Value((row['is_demo_data'] as bool?) ?? false),
          createdBy: (row['created_by'] as String?) ?? '',
          createdAt: _date(row['created_at']),
          updatedAt: _date(row['updated_at']),
          synced: const Value(true),
        ),
    ];
    await db.batch(
      (b) => b.insertAll(
        db.carbonProjects,
        companions,
        mode: InsertMode.insertOrReplace,
      ),
    );
    return companions.length;
  }

  Future<int> _pullListings({String? societyId}) async {
    final rows = await _fetchRows(
      table: 'marketplace_listings',
      columns:
          'id,project_id,society_id,vintage_year,standard_name,'
          'available_credits,price_per_credit_usd,currency,status,created_at,updated_at',
      filterColumn: 'society_id',
      filterValue: societyId,
    );
    if (rows.isEmpty) return 0;
    final companions = [
      for (final row in rows)
        MarketplaceListingsCompanion.insert(
          id: row['id'] as String,
          projectId: (row['project_id'] as String?) ?? '',
          societyId: (row['society_id'] as String?) ?? '',
          vintageYear: _intOrNull(row['vintage_year']) ?? DateTime.now().year,
          standardName: (row['standard_name'] as String?) ?? '',
          availableCredits: _dbl(row['available_credits']),
          pricePerCreditUsd: _dbl(row['price_per_credit_usd']),
          currency: Value((row['currency'] as String?) ?? 'USD'),
          status: Value((row['status'] as String?) ?? 'active'),
          createdAt: _date(row['created_at']),
          updatedAt: _date(row['updated_at']),
          synced: const Value(true),
        ),
    ];
    await db.batch(
      (b) => b.insertAll(
        db.marketplaceListings,
        companions,
        mode: InsertMode.insertOrReplace,
      ),
    );
    return companions.length;
  }

  Future<int> _pullNotifications({String? societyId}) async {
    final uid = client?.auth.currentUser?.id;
    if (uid == null) return 0;
    final columns =
        'id,user_id,society_id,title,body,category,entity_id,is_read,created_at';
    final batches = await Future.wait([
      _fetchRows(
        table: 'notifications',
        columns: columns,
        filterColumn: 'user_id',
        filterValue: uid,
      ),
      if (societyId != null)
        _fetchRows(
          table: 'notifications',
          columns: columns,
          filterColumn: 'society_id',
          filterValue: societyId,
        )
      else
        Future.value(const <Map<String, dynamic>>[]),
    ]);
    final rowsById = <String, Map<String, dynamic>>{
      for (final row in batches.expand((batch) => batch))
        row['id'] as String: row,
    };
    final rows = rowsById.values.toList();
    if (rows.isEmpty) return 0;
    final companions = [
      for (final row in rows)
        NotificationsCompanion.insert(
          id: row['id'] as String,
          userId: Value(row['user_id'] as String?),
          societyId: Value(row['society_id'] as String?),
          title: (row['title'] as String?) ?? '',
          body: (row['body'] as String?) ?? '',
          category: Value((row['category'] as String?) ?? 'general'),
          entityId: Value(row['entity_id'] as String?),
          isRead: Value((row['is_read'] as bool?) ?? false),
          createdAt: _date(row['created_at']),
          synced: const Value(true),
        ),
    ];
    await db.batch(
      (b) => b.insertAll(
        db.notifications,
        companions,
        mode: InsertMode.insertOrReplace,
      ),
    );
    return companions.length;
  }

  // ===========================================================================
  // SERVER-FIRST WRITES (house permanence + adoption workflow)
  // ===========================================================================

  bool get canWriteToServer =>
      client != null && client!.auth.currentUser != null;

  Future<void> archivePoolRemote(String poolId) async {
    final supabase = client;
    if (supabase == null || supabase.auth.currentUser == null) {
      throw StateError('Sign in is required to archive a pool.');
    }
    await supabase.rpc('archive_pool', params: {'p_pool_id': poolId});
    await (db.update(db.pools)..where((p) => p.id.equals(poolId))).write(
      PoolsCompanion(
        archivedAt: Value(DateTime.now().toUtc()),
        updatedAt: Value(DateTime.now().toUtc()),
        synced: const Value(true),
      ),
    );
  }

  Future<void> updatePoolRemote({
    required String poolId,
    required String name,
    required String region,
    required String country,
  }) async {
    final supabase = client;
    if (supabase == null || supabase.auth.currentUser == null) {
      throw StateError('Sign in is required to update a pool.');
    }
    final updated = await supabase.rpc(
      'update_pool',
      params: {
        'p_pool_id': poolId,
        'p_name': name.trim(),
        'p_region': region.trim(),
        'p_country': country.trim(),
      },
    );
    final row = updated is Map
        ? Map<String, dynamic>.from(updated)
        : <String, dynamic>{};
    await (db.update(db.pools)..where((pool) => pool.id.equals(poolId))).write(
      PoolsCompanion(
        name: Value((row['name'] as String?) ?? name.trim()),
        region: Value((row['region'] as String?) ?? region.trim()),
        country: Value((row['country'] as String?) ?? country.trim()),
        updatedAt: Value(_date(row['updated_at'])),
        synced: const Value(true),
      ),
    );
  }

  Future<void> transferHouseRemote({
    required String houseId,
    required String targetEmail,
  }) async {
    final supabase = client;
    if (supabase == null || supabase.auth.currentUser == null) {
      throw StateError('Sign in is required to transfer a house.');
    }
    final result = await supabase.rpc(
      'admin_transfer_house',
      params: {
        'p_house_id': houseId,
        'p_target_email': targetEmail.trim().toLowerCase(),
      },
    );
    if (result is Map) {
      final row = Map<String, dynamic>.from(result);
      await db
          .into(db.houses)
          .insertOnConflictUpdate(
            HousesCompanion.insert(
              id: row['id'] as String,
              societyId: row['society_id'] as String,
              houseNo: (row['house_no'] as String?) ?? '',
              block: Value((row['block'] as String?) ?? ''),
              streetNo: Value((row['street_no'] as String?) ?? ''),
              propertyAddress: Value(
                (row['property_address'] as String?) ?? '',
              ),
              ownerName: (row['owner_name'] as String?) ?? '',
              type: Value((row['type'] as String?) ?? 'home'),
              ownershipStatus: Value(
                (row['ownership_status'] as String?) ?? 'owner',
              ),
              verificationStatus: Value(
                (row['verification_status'] as String?) ?? 'approved',
              ),
              rejectionReason: Value(row['rejection_reason'] as String?),
              testingIdentitySkipped: Value(
                (row['testing_identity_skipped'] as bool?) ?? false,
              ),
              createdBy: Value(row['created_by'] as String?),
              deletedAt: Value(_dateOrNull(row['deleted_at'])),
              createdAt: _date(row['created_at']),
              updatedAt: _date(row['updated_at']),
              synced: const Value(true),
            ),
          );
      await _pullHouseMembers(row['society_id'] as String);
    }
  }

  /// Creates a unit through the server RPC so the house + membership are
  /// persisted atomically. The local row is cached only after the server
  /// confirms, which is why "Saved" is never shown for a failed request.
  Future<House> createHouseApplicationRemote({
    required String societyId,
    required String houseNo,
    String block = '',
    String streetNo = '',
    String propertyAddress = '',
    required String ownerName,
    String type = 'home',
    String ownershipStatus = 'owner',
    bool testingIdentitySkipped = false,
  }) async {
    final supabase = client;
    if (supabase == null || supabase.auth.currentUser == null) {
      throw StateError('Internet connection required to save this unit.');
    }

    Map<String, dynamic> row;
    try {
      final res = await supabase.rpc(
        'create_house_application',
        params: {
          'p_society_id': societyId,
          'p_house_no': houseNo,
          'p_block': block,
          'p_street_no': streetNo,
          'p_property_address': propertyAddress,
          'p_owner_name': ownerName,
          'p_type': type,
          'p_ownership_status': ownershipStatus,
          'p_testing_identity_skipped': testingIdentitySkipped,
        },
      );
      row = Map<String, dynamic>.from(res as Map);
    } on PostgrestException catch (e) {
      throw StateError(e.message);
    } catch (e) {
      throw StateError('Could not save the unit: $e');
    }

    final houseId = row['id'] as String;
    await db
        .into(db.houses)
        .insertOnConflictUpdate(
          HousesCompanion.insert(
            id: houseId,
            societyId: row['society_id'] as String,
            houseNo: (row['house_no'] as String?) ?? houseNo,
            block: Value((row['block'] as String?) ?? ''),
            streetNo: Value((row['street_no'] as String?) ?? ''),
            propertyAddress: Value((row['property_address'] as String?) ?? ''),
            ownerName: (row['owner_name'] as String?) ?? ownerName,
            type: Value((row['type'] as String?) ?? type),
            ownershipStatus: Value(
              (row['ownership_status'] as String?) ?? ownershipStatus,
            ),
            verificationStatus: Value(
              (row['verification_status'] as String?) ?? 'pending_verification',
            ),
            rejectionReason: Value(row['rejection_reason'] as String?),
            testingIdentitySkipped: Value(
              (row['testing_identity_skipped'] as bool?) ?? false,
            ),
            createdBy: Value(row['created_by'] as String?),
            createdAt: _date(row['created_at']),
            updatedAt: _date(row['updated_at']),
            synced: const Value(true),
          ),
        );

    final uid = (row['created_by'] as String?) ?? supabase.auth.currentUser!.id;
    await db
        .into(db.houseMembers)
        .insertOnConflictUpdate(
          HouseMembersCompanion.insert(
            houseId: houseId,
            userId: uid,
            createdAt: _date(row['created_at']),
            updatedAt: _date(row['updated_at']),
            synced: const Value(true),
          ),
        );

    return (await (db.select(
      db.houses,
    )..where((h) => h.id.equals(houseId))).getSingle());
  }

  Future<TreeAdoption> requestTreeAdoptionRemote({
    required String treeId,
    String? campaignId,
    String notes = '',
  }) async {
    final supabase = client;
    if (supabase == null || supabase.auth.currentUser == null) {
      throw StateError('Internet connection required to request an adoption.');
    }
    Map<String, dynamic> row;
    try {
      final res = await supabase.rpc(
        'request_tree_adoption',
        params: {
          'p_tree_id': treeId,
          'p_campaign_id': campaignId,
          'p_notes': notes,
        },
      );
      row = Map<String, dynamic>.from(res as Map);
    } on PostgrestException catch (e) {
      throw StateError(e.message);
    } catch (e) {
      throw StateError('Could not request the adoption: $e');
    }
    return _cacheAdoption(row);
  }

  Future<TreeAdoption> reviewTreeAdoptionRemote({
    required String adoptionId,
    required bool approve,
    String? reason,
  }) async {
    final supabase = client;
    if (supabase == null || supabase.auth.currentUser == null) {
      throw StateError('Internet connection required to review an adoption.');
    }
    Map<String, dynamic> row;
    try {
      final res = await supabase.rpc(
        'review_tree_adoption',
        params: {
          'p_adoption_id': adoptionId,
          'p_approve': approve,
          'p_reason': reason,
        },
      );
      row = Map<String, dynamic>.from(res as Map);
    } on PostgrestException catch (e) {
      throw StateError(e.message);
    } catch (e) {
      throw StateError('Could not review the adoption: $e');
    }
    return _cacheAdoption(row);
  }

  Future<TreeCareLog> logTreeCareRemote({
    required String adoptionId,
    required String careType,
    String notes = '',
    String? photoUrl,
  }) async {
    final supabase = client;
    if (supabase == null || supabase.auth.currentUser == null) {
      throw StateError('Internet connection required to log care.');
    }
    Map<String, dynamic> row;
    try {
      final res = await supabase.rpc(
        'log_tree_care',
        params: {
          'p_adoption_id': adoptionId,
          'p_care_type': careType,
          'p_notes': notes,
          'p_photo_url': photoUrl,
        },
      );
      row = Map<String, dynamic>.from(res as Map);
    } on PostgrestException catch (e) {
      throw StateError(e.message);
    } catch (e) {
      throw StateError('Could not log care: $e');
    }
    return _cacheCareLog(row);
  }

  Future<TreeCareLog> verifyTreeCareRemote({
    required String logId,
    required bool approve,
    String? reason,
  }) async {
    final supabase = client;
    if (supabase == null || supabase.auth.currentUser == null) {
      throw StateError('Internet connection required to verify care.');
    }
    Map<String, dynamic> row;
    try {
      final res = await supabase.rpc(
        'verify_tree_care',
        params: {'p_log_id': logId, 'p_approve': approve, 'p_reason': reason},
      );
      row = Map<String, dynamic>.from(res as Map);
    } on PostgrestException catch (e) {
      throw StateError(e.message);
    } catch (e) {
      throw StateError('Could not verify the care log: $e');
    }
    return _cacheCareLog(row);
  }

  Future<TreeAdoption> releaseTreeAdoptionRemote(String adoptionId) async {
    final supabase = client;
    if (supabase == null || supabase.auth.currentUser == null) {
      throw StateError('Internet connection required to release an adoption.');
    }
    Map<String, dynamic> row;
    try {
      final res = await supabase.rpc(
        'release_tree_adoption',
        params: {'p_adoption_id': adoptionId},
      );
      row = Map<String, dynamic>.from(res as Map);
    } on PostgrestException catch (e) {
      throw StateError(e.message);
    } catch (e) {
      throw StateError('Could not release the adoption: $e');
    }
    return _cacheAdoption(row);
  }

  Future<TreeAdoption> _cacheAdoption(Map<String, dynamic> row) async {
    await db
        .into(db.treeAdoptions)
        .insertOnConflictUpdate(_adoptionCompanion(row));
    return (await (db.select(
      db.treeAdoptions,
    )..where((a) => a.id.equals(row['id'] as String))).getSingle());
  }

  Future<TreeCareLog> _cacheCareLog(Map<String, dynamic> row) async {
    await db
        .into(db.treeCareLogs)
        .insertOnConflictUpdate(_careLogCompanion(row));
    return (await (db.select(
      db.treeCareLogs,
    )..where((l) => l.id.equals(row['id'] as String))).getSingle());
  }

  /// Runs one pull without letting it abort the rest of the sync.
  ///
  /// A single missing table/column on an older remote project used to throw
  /// out of `Future.wait` and skip every later pull, which emptied the cache
  /// (for example, an admin seeing no houses after login).
  Future<int> _safePull(String label, Future<int> Function() pull) async {
    try {
      return await pull();
    } catch (e) {
      debugPrint('[sync] pull $label failed: $e');
      return 0;
    }
  }

  Future<List<Map<String, dynamic>>> _fetchRows({
    required String table,
    required String columns,
    String? filterColumn,
    String? filterValue,
    String? inColumn,
    List<String>? inValues,
    bool throwOnError = false,
  }) async {
    final supabase = client;
    if (supabase == null) return const [];
    try {
      const pageSize = 500;
      final rows = <Map<String, dynamic>>[];
      var offset = 0;
      while (true) {
        var query = supabase.from(table).select(columns);
        if (filterColumn != null && filterValue != null) {
          query = query.eq(filterColumn, filterValue);
        }
        if (inColumn != null && inValues != null) {
          query = query.inFilter(inColumn, inValues);
        }
        final ordered = table == 'house_members'
            ? query.order('house_id').order('user_id')
            : query.order('id');
        final page = await ordered.range(offset, offset + pageSize - 1);
        rows.addAll(page.cast<Map<String, dynamic>>());
        if (page.length < pageSize) break;
        offset += pageSize;
      }
      return rows;
    } catch (e) {
      debugPrint('Pull $table failed: $e');
      if (throwOnError) rethrow;
      return const [];
    }
  }

  double _dbl(dynamic v) => v is num ? v.toDouble() : 0.0;

  /// jsonb columns arrive as maps/lists from PostgREST; Drift stores text.
  String _jsonText(dynamic v) {
    if (v == null) return '{}';
    if (v is String) return v;
    try {
      return jsonEncode(v);
    } catch (_) {
      return '{}';
    }
  }

  double? _dblOrNull(dynamic v) => v is num ? v.toDouble() : null;
  int? _intOrNull(dynamic v) => v is num ? v.toInt() : null;
  DateTime _date(dynamic v) =>
      v is String ? DateTime.parse(v).toUtc() : DateTime.now().toUtc();
  DateTime? _dateOrNull(dynamic v) =>
      v is String ? DateTime.parse(v).toUtc() : null;

  Future<Society?> lookupAndJoinSocietyRemote(String inviteCode) async {
    if (client == null) return null;
    // Do not swallow the error: the onboarding screen must show the real
    // reason (invalid code, pending account, blocked society) instead of
    // silently doing nothing.
    final rows = await client!.rpc(
      'join_society_by_invite_code',
      params: {'p_invite_code': inviteCode},
    );
    if (rows is List && rows.isNotEmpty) {
      final r = Map<String, dynamic>.from(rows.first as Map);
      await db.into(db.societies).insertOnConflictUpdate(_societyCompanion(r));
      return await (db.select(
        db.societies,
      )..where((t) => t.id.equals(r['id']))).getSingleOrNull();
    }
    return null;
  }

  /// Server-authoritative role / status / buyer-verification change.
  ///
  /// Throws when the cloud is unavailable or the RPC rejects the action, so
  /// the caller never edits the local cache without server acceptance.
  Future<void> adminUpdateUserAccess({
    required String targetUserId,
    UserRole? role,
    UserAccountStatus? status,
    bool? buyerVerified,
  }) async {
    final supabase = client;
    if (supabase == null ||
        supabase.auth.currentUser == null ||
        !hasCloudSession) {
      throw StateError('Changing user access requires a cloud connection.');
    }
    await supabase.rpc(
      'admin_update_user_access',
      params: {
        'p_target_user_id': targetUserId,
        'p_role': role?.dbValue,
        'p_status': status?.dbValue,
        'p_buyer_verified': buyerVerified,
      },
    );
  }

  /// Super Admin soft-deletes a tree through the server RPC. The local row is
  /// marked deleted only after the server confirms, so the UI never shows a
  /// deletion that did not happen.
  Future<void> adminDeleteTreeRemote(String treeId) async {
    final supabase = client;
    if (supabase == null ||
        supabase.auth.currentUser == null ||
        !hasCloudSession) {
      throw StateError('Deleting a tree requires a cloud connection.');
    }
    try {
      await supabase.rpc('admin_delete_tree', params: {'p_tree_id': treeId});
    } on PostgrestException catch (e) {
      throw StateError(e.message);
    }
    final now = DateTime.now().toUtc();
    await (db.update(db.trees)..where((t) => t.id.equals(treeId))).write(
      TreesCompanion(
        deletedAt: Value(now),
        status: const Value('removed'),
        updatedAt: Value(now),
        synced: const Value(true),
      ),
    );
  }

  /// Officer/admin tree removal. The server RPC checks role and society,
  /// records the reason, and soft-removes the tree while preserving history.
  Future<void> removeTreeRemote({
    required String treeId,
    required String reason,
  }) async {
    final supabase = client;
    if (supabase == null || supabase.auth.currentUser == null) {
      throw StateError('Removing a tree requires a cloud connection.');
    }
    if (reason.trim().isEmpty) throw StateError('A reason is required.');
    try {
      await supabase.rpc(
        'staff_remove_tree',
        params: {'p_tree_id': treeId, 'p_reason': reason.trim()},
      );
    } on PostgrestException catch (e) {
      throw StateError(e.message);
    }
    final now = DateTime.now().toUtc();
    await (db.update(db.trees)..where((tree) => tree.id.equals(treeId))).write(
      TreesCompanion(
        deletedAt: Value(now),
        status: const Value('removed'),
        updatedAt: Value(now),
        synced: const Value(true),
      ),
    );
  }

  /// Super Admin soft-deletes a house (and archives its live trees) through
  /// the server RPC.
  Future<void> adminDeleteHouseRemote(String houseId) async {
    final supabase = client;
    if (supabase == null ||
        supabase.auth.currentUser == null ||
        !hasCloudSession) {
      throw StateError('Deleting a house requires a cloud connection.');
    }
    try {
      await supabase.rpc('admin_delete_house', params: {'p_house_id': houseId});
    } on PostgrestException catch (e) {
      throw StateError(e.message);
    }
    final now = DateTime.now().toUtc();
    await (db.update(db.houses)..where((h) => h.id.equals(houseId))).write(
      HousesCompanion(
        deletedAt: Value(now),
        updatedAt: Value(now),
        synced: const Value(true),
      ),
    );
    await (db.update(db.trees)..where((t) => t.houseId.equals(houseId))).write(
      TreesCompanion(
        deletedAt: Value(now),
        status: const Value('removed'),
        updatedAt: Value(now),
        synced: const Value(true),
      ),
    );
  }

  /// Super Admin soft-deletes a society. [confirmName] must match the society
  /// name exactly; the RPC refuses when purchase history exists.
  Future<void> adminDeleteSocietyRemote(
    String societyId, {
    required String confirmName,
  }) async {
    final supabase = client;
    if (supabase == null ||
        supabase.auth.currentUser == null ||
        !hasCloudSession) {
      throw StateError('Deleting a society requires a cloud connection.');
    }
    try {
      await supabase.rpc(
        'admin_delete_society',
        params: {'p_society_id': societyId, 'p_confirm_name': confirmName},
      );
    } on PostgrestException catch (e) {
      throw StateError(e.message);
    }
    final now = DateTime.now().toUtc();
    await (db.update(db.societies)..where((s) => s.id.equals(societyId))).write(
      SocietiesCompanion(
        deletedAt: Value(now),
        status: const Value('suspended'),
        updatedAt: Value(now),
        synced: const Value(true),
      ),
    );
    await (db.update(db.users)..where((u) => u.societyId.equals(societyId)))
        .write(const UsersCompanion(societyId: Value(null)));
  }

  /// Server-side proof that this session was created by an email OTP.
  ///
  /// The RPC rejects password-only sessions, so the local `email_verified`
  /// flag can never be flipped by simply editing local storage.
  Future<void> markMyEmailVerified() async {
    final supabase = client;
    if (supabase == null) return;
    try {
      await supabase.rpc('mark_my_email_verified');
    } catch (e) {
      debugPrint('[auth] mark_my_email_verified failed: $e');
      rethrow;
    }
  }

  Future<void> setMaintenanceModeRemote({
    required bool enabled,
    String message = '',
  }) async {
    final supabase = client;
    if (supabase == null) return;
    try {
      await supabase.rpc(
        'set_maintenance_mode',
        params: {'p_enabled': enabled, 'p_message': message.trim()},
      );
    } on PostgrestException catch (e) {
      throw StateError(e.message);
    }
  }

  Future<({bool enabled, String message})?> fetchMaintenanceModeRemote() async {
    final supabase = client;
    if (supabase == null) return null;
    try {
      final row = await supabase
          .from('platform_settings')
          .select('value')
          .eq('key', 'maintenance_mode')
          .maybeSingle();
      if (row == null || row['value'] is! Map) return null;
      final val = Map<String, dynamic>.from(row['value'] as Map);
      return (
        enabled: val['enabled'] == true,
        message: (val['message'] as String?) ?? '',
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> sendPasswordResetRemote(String email) async {
    final supabase = client;
    if (supabase == null) {
      throw StateError('Cloud connection is required to send password resets.');
    }
    await supabase.auth.resetPasswordForEmail(email.trim());
  }
}
