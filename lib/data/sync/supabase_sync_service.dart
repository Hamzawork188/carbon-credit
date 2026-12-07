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
    this.message,
  });

  final int pushedCount;
  final int pulledCount;
  final bool isOnline;
  final String? message;
}

/// Cloud <-> local synchronisation.
///
/// Every pull is a single PostgREST request that asks only for the columns the
/// app renders, followed by one batched local transaction. Login only blocks on
/// the signed-in profile; the rest runs after the first frame.
class SupabaseSyncService {
  SupabaseSyncService({
    required this.db,
    this.client,
  });

  final AppDatabase db;
  final SupabaseClient? client;

  bool get isConfigured => client != null;
  bool get hasCloudSession => client?.auth.currentUser != null;

  Future<int> countUnsyncedChanges() async {
    int count = 0;
    count += await _countDirty(db.societies, (t) => t.synced.equals(false));
    count += await _countDirty(db.users, (t) => t.synced.equals(false));
    count += await _countDirty(db.houses, (t) => t.synced.equals(false));
    count += await _countDirty(db.trees, (t) => t.synced.equals(false));
    count += await _countDirty(db.measurements, (t) => t.synced.equals(false));
    count += await _countDirty(db.treeRequests, (t) => t.synced.equals(false));
    count += await _countDirty(db.emissionRecords, (t) => t.synced.equals(false));
    count += await _countDirty(db.carbonProjects, (t) => t.synced.equals(false));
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
      await client!.rpc('admin_delete_user', params: {'p_target_user_id': targetUserId});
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
      final userRow = await supabase
          .from('users')
          .select('id,name,username,email,phone,role,society_id,status,'
              'email_verified,organization_name,buyer_type,country,address,'
              'contact_person,buyer_verified,created_at,updated_at')
          .eq('id', authUserId)
          .maybeSingle();
      if (userRow == null) return;

      final societyId = userRow['society_id'] as String?;
      if (societyId != null) {
        final socRow = await supabase
            .from('societies')
            .select('id,name,city,country,invite_code,status,created_at,updated_at')
            .eq('id', societyId)
            .maybeSingle();
        if (socRow != null) {
          await db.into(db.societies).insertOnConflictUpdate(_societyCompanion(socRow));
        }
      }

      await db.into(db.users).insertOnConflictUpdate(
        UsersCompanion.insert(
          id: userRow['id'] as String,
          name: (userRow['name'] as String?) ?? '',
          username: Value((userRow['username'] as String?) ?? ''),
          emailOrPhone: (userRow['email'] as String?) ?? (userRow['phone'] as String?) ?? '',
          phone: Value((userRow['phone'] as String?) ?? ''),
          role: Value(_userRoleStr(userRow['role'])),
          societyId: Value(societyId),
          status: Value((userRow['status'] as String?) ?? 'active'),
          emailVerified: Value((userRow['email_verified'] as bool?) ?? false),
          organizationName: Value((userRow['organization_name'] as String?) ?? ''),
          buyerType: Value((userRow['buyer_type'] as String?) ?? 'individual'),
          country: Value((userRow['country'] as String?) ?? 'Pakistan'),
          address: Value((userRow['address'] as String?) ?? ''),
          contactPerson: Value((userRow['contact_person'] as String?) ?? ''),
          buyerVerified: Value((userRow['buyer_verified'] as bool?) ?? false),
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
    final rows = await _fetchRows(
      table: 'societies',
      columns: 'id,name,city,country,invite_code,status,created_at,updated_at',
    );
    if (rows.isNotEmpty) {
      final companions = rows.map(_societyCompanion).toList();
      await db.batch((b) => b.insertAll(db.societies, companions, mode: InsertMode.insertOrReplace));
    }
    return db.select(db.societies).get();
  }

  SocietiesCompanion _societyCompanion(Map<String, dynamic> row) {
    return SocietiesCompanion.insert(
      id: row['id'] as String,
      name: (row['name'] as String?) ?? '',
      city: (row['city'] as String?) ?? '',
      country: Value((row['country'] as String?) ?? 'Pakistan'),
      inviteCode: (row['invite_code'] as String?) ?? '',
      status: Value((row['status'] as String?) ?? 'approved'),
      createdAt: _date(row['created_at']),
      updatedAt: _date(row['updated_at']),
      synced: const Value(true),
    );
  }

  /// Pulls the cloud data the dashboards need.
  ///
  /// Wire-dependent pulls run in parallel; each one is a single request plus a
  /// single batched local transaction.
  Future<SyncReport> syncAll({String? societyId}) async {
    if (client == null || client!.auth.currentUser == null) {
      return const SyncReport(pushedCount: 0, pulledCount: 0, isOnline: false, message: 'Offline mode');
    }

    final futures = <Future<int>>[
      _pullSocietiesCount(),
      _pullUsers(societyId: societyId),
      _pullProjects(societyId: societyId),
      _pullListings(societyId: societyId),
      _pullNotifications(societyId: societyId),
    ];

    if (societyId != null) {
      futures.add(_pullHouses(societyId));
      futures.add(_pullTrees(societyId));
      futures.add(_pullTreeRequests(societyId));
    }

    final results = await Future.wait(futures);
    var pulled = results.fold<int>(0, (sum, value) => sum + value);

    if (societyId != null) {
      pulled += await _pullMeasurementsForSociety(societyId);
    }

    return SyncReport(pushedCount: 0, pulledCount: pulled, isOnline: true);
  }

  Future<int> _pullSocietiesCount() async => (await pullSocieties()).length;

  Future<int> _pullUsers({String? societyId}) async {
    final rows = await _fetchRows(
      table: 'users',
      columns: 'id,name,username,email,phone,role,society_id,status,'
          'email_verified,organization_name,buyer_type,country,address,'
          'contact_person,buyer_verified,created_at,updated_at',
      filterColumn: 'society_id',
      filterValue: societyId,
    );
    if (rows.isEmpty) return 0;
    final companions = [
      for (final row in rows)
        UsersCompanion.insert(
          id: row['id'] as String,
          name: (row['name'] as String?) ?? '',
          username: Value((row['username'] as String?) ?? ''),
          emailOrPhone: (row['email'] as String?) ?? (row['phone'] as String?) ?? '',
          phone: Value((row['phone'] as String?) ?? ''),
          role: Value(_userRoleStr(row['role'])),
          societyId: Value(row['society_id'] as String?),
          status: Value((row['status'] as String?) ?? 'active'),
          emailVerified: Value((row['email_verified'] as bool?) ?? false),
          organizationName: Value((row['organization_name'] as String?) ?? ''),
          buyerType: Value((row['buyer_type'] as String?) ?? 'individual'),
          country: Value((row['country'] as String?) ?? 'Pakistan'),
          address: Value((row['address'] as String?) ?? ''),
          contactPerson: Value((row['contact_person'] as String?) ?? ''),
          buyerVerified: Value((row['buyer_verified'] as bool?) ?? false),
          createdAt: _date(row['created_at']),
          updatedAt: _date(row['updated_at']),
          synced: const Value(true),
        ),
    ];
    await db.batch((b) => b.insertAll(db.users, companions, mode: InsertMode.insertOrReplace));
    return companions.length;
  }

  Future<int> _pullHouses(String societyId) async {
    final rows = await _fetchRows(
      table: 'houses',
      columns: 'id,society_id,house_no,block,street_no,property_address,owner_name,'
          'ownership_status,verification_status,rejection_reason,'
          'testing_identity_skipped,created_by,created_at,updated_at',
      filterColumn: 'society_id',
      filterValue: societyId,
    );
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
          ownershipStatus: Value((row['ownership_status'] as String?) ?? 'owner'),
          verificationStatus: Value((row['verification_status'] as String?) ?? 'pending_verification'),
          rejectionReason: Value(row['rejection_reason'] as String?),
          testingIdentitySkipped: Value((row['testing_identity_skipped'] as bool?) ?? false),
          createdBy: Value(row['created_by'] as String?),
          createdAt: _date(row['created_at']),
          updatedAt: _date(row['updated_at']),
          synced: const Value(true),
        ),
    ];
    await db.batch((b) => b.insertAll(db.houses, companions, mode: InsertMode.insertOrReplace));
    return companions.length;
  }

  Future<int> _pullTrees(String societyId) async {
    final rows = await _fetchRows(
      table: 'trees',
      columns: 'id,society_id,house_id,area_id,species_id,label,ownership_type,'
          'planted_year,estimated_age_years,lat,lng,photo_url,notes,status,'
          'health_status,verification_status,verified_by,is_unsupported_form,'
          'is_demo_data,deleted_at,created_by,created_at,updated_at',
      filterColumn: 'society_id',
      filterValue: societyId,
    );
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
          ownershipType: Value((row['ownership_type'] as String?) ?? 'private_resident'),
          plantedYear: Value(_intOrNull(row['planted_year'])),
          estimatedAgeYears: Value(_intOrNull(row['estimated_age_years'])),
          lat: Value(_dblOrNull(row['lat'])),
          lng: Value(_dblOrNull(row['lng'])),
          photoUrl: Value(row['photo_url'] as String?),
          notes: Value((row['notes'] as String?) ?? ''),
          status: Value((row['status'] as String?) ?? 'alive'),
          healthStatus: Value((row['health_status'] as String?) ?? 'healthy'),
          verificationStatus: Value((row['verification_status'] as String?) ?? 'pending'),
          verifiedBy: Value(row['verified_by'] as String?),
          isUnsupportedForm: Value((row['is_unsupported_form'] as bool?) ?? false),
          isDemoData: Value((row['is_demo_data'] as bool?) ?? false),
          deletedAt: Value(_dateOrNull(row['deleted_at'])),
          createdBy: (row['created_by'] as String?) ?? '',
          createdAt: _date(row['created_at']),
          updatedAt: _date(row['updated_at']),
          synced: const Value(true),
        ),
    ];
    await db.batch((b) => b.insertAll(db.trees, companions, mode: InsertMode.insertOrReplace));
    return companions.length;
  }

  Future<int> _pullTreeRequests(String societyId) async {
    final rows = await _fetchRows(
      table: 'tree_requests',
      columns: 'id,society_id,house_id,area_id,requested_by,species_id,label,'
          'ownership_type,estimated_circumference_cm,estimated_height_m,notes,'
          'status,officer_notes,reviewed_by,approved_tree_id,created_at,updated_at',
      filterColumn: 'society_id',
      filterValue: societyId,
    );
    if (rows.isEmpty) return 0;
    final companions = [
      for (final row in rows)
        TreeRequestsCompanion.insert(
          id: row['id'] as String,
          societyId: row['society_id'] as String,
          houseId: Value(row['house_id'] as String?),
          areaId: Value(row['area_id'] as String?),
          requestedBy: (row['requested_by'] as String?) ?? '',
          speciesId: (row['species_id'] as String?) ?? 'neem',
          label: (row['label'] as String?) ?? '',
          ownershipType: Value((row['ownership_type'] as String?) ?? 'private_resident'),
          estimatedCircumferenceCm: _dbl(row['estimated_circumference_cm']),
          estimatedHeightM: _dbl(row['estimated_height_m']),
          notes: Value((row['notes'] as String?) ?? ''),
          status: Value((row['status'] as String?) ?? 'pending'),
          officerNotes: Value((row['officer_notes'] as String?) ?? ''),
          reviewedBy: Value(row['reviewed_by'] as String?),
          approvedTreeId: Value(row['approved_tree_id'] as String?),
          createdAt: _date(row['created_at']),
          updatedAt: _date(row['updated_at']),
          synced: const Value(true),
        ),
    ];
    await db.batch((b) => b.insertAll(db.treeRequests, companions, mode: InsertMode.insertOrReplace));
    return companions.length;
  }

  Future<int> _pullMeasurementsForSociety(String societyId) async {
    final treeRows = await (db.select(db.trees)..where((t) => t.societyId.equals(societyId))).get();
    final ids = treeRows.map((row) => row.id).toList();
    if (ids.isEmpty) return 0;
    final rows = await _fetchRows(
      table: 'measurements',
      columns: 'id,tree_id,measured_at,circumference_cm,dbh_cm,height_m,method,'
          'photo_url,lat,lng,agb_kg,bgb_kg,biomass_kg,carbon_kg,co2e_kg,'
          'formula_version,params_json,flag,flag_reason,verified_by,created_by,'
          'created_at,updated_at',
      inColumn: 'tree_id',
      inValues: ids,
    );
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
          formulaVersion: (row['formula_version'] as String?) ?? 'chave_2014_v1',
          paramsJson: Value(_jsonText(row['params_json'])),
          flag: Value((row['flag'] as String?) ?? 'none'),
          flagReason: Value(row['flag_reason'] as String?),
          verifiedBy: Value(row['verified_by'] as String?),
          createdBy: (row['created_by'] as String?) ?? '',
          createdAt: _date(row['created_at']),
          updatedAt: _date(row['updated_at']),
          synced: const Value(true),
        ),
    ];
    await db.batch((b) => b.insertAll(db.measurements, companions, mode: InsertMode.insertOrReplace));
    return companions.length;
  }

  Future<int> _pullProjects({String? societyId}) async {
    final rows = await _fetchRows(
      table: 'carbon_projects',
      columns: 'id,society_id,title,description,category,location_boundary,'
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
          isOfficiallyVerified: Value((row['is_officially_verified'] as bool?) ?? false),
          isDemoData: Value((row['is_demo_data'] as bool?) ?? false),
          createdBy: (row['created_by'] as String?) ?? '',
          createdAt: _date(row['created_at']),
          updatedAt: _date(row['updated_at']),
          synced: const Value(true),
        ),
    ];
    await db.batch((b) => b.insertAll(db.carbonProjects, companions, mode: InsertMode.insertOrReplace));
    return companions.length;
  }

  Future<int> _pullListings({String? societyId}) async {
    final rows = await _fetchRows(
      table: 'marketplace_listings',
      columns: 'id,project_id,society_id,vintage_year,standard_name,'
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
    await db.batch((b) => b.insertAll(db.marketplaceListings, companions, mode: InsertMode.insertOrReplace));
    return companions.length;
  }

  Future<int> _pullNotifications({String? societyId}) async {
    final rows = await _fetchRows(
      table: 'notifications',
      columns: 'id,user_id,society_id,title,body,category,entity_id,is_read,created_at',
      filterColumn: societyId == null ? null : 'society_id',
      filterValue: societyId,
    );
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
    await db.batch((b) => b.insertAll(db.notifications, companions, mode: InsertMode.insertOrReplace));
    return companions.length;
  }

  Future<List<Map<String, dynamic>>> _fetchRows({
    required String table,
    required String columns,
    String? filterColumn,
    String? filterValue,
    String? inColumn,
    List<String>? inValues,
  }) async {
    final supabase = client;
    if (supabase == null) return const [];
    try {
      var query = supabase.from(table).select(columns);
      if (filterColumn != null && filterValue != null) {
        query = query.eq(filterColumn, filterValue);
      }
      if (inColumn != null && inValues != null) {
        query = query.inFilter(inColumn, inValues);
      }
      final rows = await query;
      return rows.cast<Map<String, dynamic>>();
    } catch (e) {
      debugPrint('Pull $table failed: $e');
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
  DateTime _date(dynamic v) => v is String ? DateTime.parse(v).toUtc() : DateTime.now().toUtc();
  DateTime? _dateOrNull(dynamic v) => v is String ? DateTime.parse(v).toUtc() : null;

  Future<Society?> lookupAndJoinSocietyRemote(String inviteCode) async {
    if (client == null) return null;
    try {
      final rows = await client!.rpc('join_society_by_invite_code', params: {'p_invite_code': inviteCode});
      if (rows is List && rows.isNotEmpty) {
        final r = Map<String, dynamic>.from(rows.first as Map);
        await db.into(db.societies).insertOnConflictUpdate(_societyCompanion(r));
        return await (db.select(db.societies)..where((t) => t.id.equals(r['id']))).getSingleOrNull();
      }
    } catch (_) {}
    return null;
  }
}
