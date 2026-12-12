import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../core/constants/app_constants.dart';
import '../../domain/aggregation.dart';
import '../../domain/models/carbon_calculation.dart';
import '../../domain/models/domain_enums.dart';
import '../../domain/models/tree_summary.dart';
import '../../domain/services/authorization_service.dart';
import '../../domain/services/carbon_calculator.dart';
import '../local/app_database.dart';

class FlaggedMeasurementItem {
  const FlaggedMeasurementItem({
    required this.measurement,
    required this.tree,
    required this.house,
    required this.speciesName,
  });

  final Measurement measurement;
  final Tree tree;
  final House house;
  final String speciesName;
}

class CarbonRepository {
  CarbonRepository(this.db);

  final AppDatabase db;
  static const Uuid _uuid = Uuid();

  // ===========================================================================
  // SETTINGS & PARAMETERS
  // ===========================================================================

  Future<Map<String, String>> getAllSettings() async {
    final rows = await db.select(db.settings).get();
    return {for (final r in rows) r.key: r.value};
  }

  Future<CarbonParameters> getCarbonParameters() async {
    final map = await getAllSettings();
    return CarbonParameters(
      rootShootRatio:
          double.tryParse(map['root_shoot_ratio'] ?? '') ??
          AppConstants.defaultRootShootRatio,
      carbonFraction:
          double.tryParse(map['carbon_fraction'] ?? '') ??
          AppConstants.defaultCarbonFraction,
      co2Factor:
          double.tryParse(map['co2_factor'] ?? '') ??
          AppConstants.co2ToCarbonFactor,
      uncertaintyPercent:
          double.tryParse(map['uncertainty_percent'] ?? '') ??
          AppConstants.defaultUncertaintyPercent,
      bufferPercent:
          double.tryParse(map['buffer_percent'] ?? '') ??
          AppConstants.defaultBufferPercent,
      formulaVersion: map['formula_version'] ?? AppConstants.formulaVersion,
    );
  }

  Future<void> updateSetting(
    String key,
    String value, {
    required String actorId,
  }) async {
    final now = DateTime.now().toUtc();
    await db
        .into(db.settings)
        .insertOnConflictUpdate(
          SettingsCompanion.insert(
            key: key,
            value: value,
            updatedAt: now,
            synced: const Value(false),
          ),
        );
    await _logAudit(
      userId: actorId,
      action: 'update_setting',
      entity: 'setting',
      entityId: key,
      details: {'value': value},
    );
  }

  // ===========================================================================
  // SPECIES & GROWTH RATES
  // ===========================================================================

  Future<List<SpeciesRecord>> getSpecies({bool activeOnly = true}) {
    final query = db.select(db.speciesTable)
      ..orderBy([(t) => OrderingTerm.asc(t.commonName)]);
    if (activeOnly) {
      query.where((t) => t.active.equals(true));
    }
    return query.get();
  }

  Future<Map<String, double>> getGrowthRateMap() async {
    final rows = await db.select(db.growthRates).get();
    return {for (final r in rows) r.speciesId: r.dbhIncrementCmPerYear};
  }

  Future<List<GrowthRate>> getAllGrowthRates() =>
      db.select(db.growthRates).get();

  Future<void> upsertSpecies({
    required String id,
    required String commonName,
    String localName = '',
    required String scientificName,
    required double woodDensity,
    required String source,
    bool active = true,
    double? growthIncrementCmPerYear,
    String? growthSource,
    required String actorId,
  }) async {
    final now = DateTime.now().toUtc();
    final existing = await (db.select(
      db.speciesTable,
    )..where((t) => t.id.equals(id))).getSingleOrNull();

    await db
        .into(db.speciesTable)
        .insertOnConflictUpdate(
          SpeciesTableCompanion.insert(
            id: id,
            commonName: commonName,
            localName: Value(localName),
            scientificName: scientificName,
            woodDensity: woodDensity,
            source: source,
            active: Value(active),
            createdAt: existing?.createdAt ?? now,
            updatedAt: now,
            synced: const Value(false),
          ),
        );

    if (growthIncrementCmPerYear != null) {
      final existingRate = await (db.select(
        db.growthRates,
      )..where((t) => t.speciesId.equals(id))).getSingleOrNull();
      await db
          .into(db.growthRates)
          .insertOnConflictUpdate(
            GrowthRatesCompanion.insert(
              speciesId: id,
              dbhIncrementCmPerYear: growthIncrementCmPerYear,
              source:
                  growthSource ??
                  existingRate?.source ??
                  'Edited by Society Admin',
              isAssumption: const Value(false),
              createdAt: existingRate?.createdAt ?? now,
              updatedAt: now,
              synced: const Value(false),
            ),
          );
    }

    await _logAudit(
      userId: actorId,
      action: 'upsert_species',
      entity: 'species',
      entityId: id,
      details: {'commonName': commonName, 'woodDensity': woodDensity},
    );
  }

  // ===========================================================================
  // AUTH, SOCIETIES & HOUSES
  // ===========================================================================

  Future<User?> getUserById(String id) {
    return (db.select(
      db.users,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
  }

  /// Returns every local account that matches [contact] as an email, phone or
  /// username. The local database can legitimately hold both an offline seed
  /// account and the same person's cloud account, so callers must not assume
  /// the match is unique.
  Future<List<User>> getUsersByEmailOrPhone(String contact) {
    final normalized = contact.trim().toLowerCase();
    return (db.select(db.users)
          ..where(
            (t) =>
                t.emailOrPhone.lower().equals(normalized) |
                t.username.lower().equals(normalized),
          )
          ..orderBy([
            (t) =>
                OrderingTerm(expression: t.updatedAt, mode: OrderingMode.desc),
          ]))
        .get();
  }

  /// Backwards-compatible single-result lookup. Never throws when several
  /// rows share the same username/email; returns the most recently updated.
  Future<User?> getUserByEmailOrPhone(String contact) async {
    final matches = await getUsersByEmailOrPhone(contact);
    return matches.isEmpty ? null : matches.first;
  }

  Future<User> upsertUser({
    required String id,
    required String name,
    String? username,
    required String emailOrPhone,
    String? phone,
    required UserRole role,
    String? societyId,
    String? poolId,
    UserAccountStatus? status,
    bool? emailVerified,
    String? organizationName,
    String? businessType,
    BuyerType? buyerType,
    String? country,
    String? address,
    String? contactPerson,
    bool? buyerVerified,
    bool? registrationCompleted,
    bool? testingIdentityUnverified,
    String? passwordHash,
  }) async {
    final now = DateTime.now().toUtc();
    final existing = await getUserById(id);
    final companion = UsersCompanion.insert(
      id: id,
      name: name,
      username: Value(
        username?.trim().toLowerCase() ?? existing?.username ?? '',
      ),
      emailOrPhone: emailOrPhone.trim(),
      phone: Value(phone ?? existing?.phone ?? ''),
      role: Value(role.dbValue),
      societyId: Value(societyId),
      poolId: Value(poolId ?? existing?.poolId),
      status: Value(
        (status ??
                (existing != null
                    ? UserAccountStatus.fromDb(existing.status)
                    : UserAccountStatus.active))
            .dbValue,
      ),
      emailVerified: Value(emailVerified ?? existing?.emailVerified ?? false),
      organizationName: Value(
        organizationName ?? existing?.organizationName ?? '',
      ),
      businessType: Value(businessType ?? existing?.businessType ?? ''),
      buyerType: Value(
        (buyerType ??
                (existing != null
                    ? BuyerType.fromDb(existing.buyerType)
                    : BuyerType.individual))
            .dbValue,
      ),
      country: Value(country ?? existing?.country ?? 'Pakistan'),
      address: Value(address ?? existing?.address ?? ''),
      contactPerson: Value(contactPerson ?? existing?.contactPerson ?? ''),
      buyerVerified: Value(buyerVerified ?? existing?.buyerVerified ?? false),
      registrationCompleted: Value(
        registrationCompleted ?? existing?.registrationCompleted ?? true,
      ),
      testingIdentityUnverified: Value(
        testingIdentityUnverified ??
            existing?.testingIdentityUnverified ??
            false,
      ),
      passwordHash: Value(passwordHash ?? existing?.passwordHash ?? ''),
      createdAt: existing?.createdAt ?? now,
      updatedAt: now,
      synced: const Value(false),
    );
    await db.into(db.users).insertOnConflictUpdate(companion);
    return (await getUserById(id))!;
  }

  Future<Pool> createPool({
    required String name,
    String region = '',
    String country = 'Pakistan',
    required String actorId,
  }) async {
    final actor = await getUserById(actorId);
    if (actor == null || UserRole.fromDb(actor.role) != UserRole.superAdmin) {
      throw StateError('Only Super Admin can create a pool.');
    }

    final now = DateTime.now().toUtc();
    final id = _uuid.v4();
    await db
        .into(db.pools)
        .insert(
          PoolsCompanion.insert(
            id: id,
            name: name.trim(),
            region: Value(region.trim()),
            country: Value(country.trim()),
            createdAt: now,
            updatedAt: now,
            synced: const Value(false),
          ),
        );

    await _logAudit(
      userId: actorId,
      action: 'create_pool',
      entity: 'pool',
      entityId: id,
      details: {'name': name, 'region': region, 'country': country},
    );

    return (await (db.select(
      db.pools,
    )..where((t) => t.id.equals(id))).getSingle());
  }

  Future<Pool?> getPool(String id) {
    return (db.select(
      db.pools,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
  }

  Future<List<Pool>> getAllPools() => db.select(db.pools).get();

  Future<List<Society>> getSocietiesInPool(String poolId) {
    return (db.select(db.societies)
          ..where((t) => t.poolId.equals(poolId))
          ..orderBy([(t) => OrderingTerm.asc(t.name)]))
        .get();
  }

  Future<void> assignSocietyToPool({
    required String societyId,
    String? poolId,
    required String actorId,
  }) async {
    final actor = await getUserById(actorId);
    if (actor == null || UserRole.fromDb(actor.role) != UserRole.superAdmin) {
      throw StateError('Only Super Admin can assign groups to pools.');
    }
    await (db.update(db.societies)..where((t) => t.id.equals(societyId))).write(
      SocietiesCompanion(
        poolId: Value(poolId),
        updatedAt: Value(DateTime.now().toUtc()),
        synced: const Value(false),
      ),
    );
    await _logAudit(
      userId: actorId,
      action: 'assign_society_pool',
      entity: 'society',
      entityId: societyId,
      details: {'poolId': poolId},
    );
  }

  Future<void> assignSocietiesToPool({
    required List<String> societyIds,
    required String poolId,
    required String actorId,
  }) async {
    final actor = await getUserById(actorId);
    if (actor == null || UserRole.fromDb(actor.role) != UserRole.superAdmin) {
      throw StateError('Only Super Admin can assign groups to pools.');
    }
    if (societyIds.isEmpty) return;
    final now = DateTime.now().toUtc();
    await (db.update(db.societies)..where((t) => t.id.isIn(societyIds))).write(
      SocietiesCompanion(
        poolId: Value(poolId),
        updatedAt: Value(now),
        synced: const Value(false),
      ),
    );
    await _logAudit(
      userId: actorId,
      action: 'assign_societies_pool',
      entity: 'pool',
      entityId: poolId,
      details: {'societyIds': societyIds},
    );
  }

  Future<Society> createSociety({
    required String name,
    required String city,
    String country = 'Pakistan',
    String? inviteCode,
    String? poolId,
    required String actorId,
  }) async {
    final actor = await getUserById(actorId);
    if (actor == null || UserRole.fromDb(actor.role) != UserRole.superAdmin) {
      throw StateError('Only Super Admin can create a society.');
    }

    final now = DateTime.now().toUtc();
    final id = _uuid.v4();
    final code = (inviteCode ?? _generateInviteCode(name)).toUpperCase();
    await db
        .into(db.societies)
        .insert(
          SocietiesCompanion.insert(
            id: id,
            poolId: Value(poolId),
            name: name.trim(),
            city: city.trim(),
            country: Value(country.trim()),
            inviteCode: code,
            status: const Value('approved'),
            createdAt: now,
            updatedAt: now,
            synced: const Value(false),
          ),
        );

    await _logAudit(
      userId: actorId,
      action: 'create_society',
      entity: 'society',
      entityId: id,
      details: {'name': name, 'inviteCode': code},
    );

    return (await (db.select(
      db.societies,
    )..where((t) => t.id.equals(id))).getSingle());
  }

  Future<Society?> findSocietyByInviteCode(String inviteCode) {
    final normalized = inviteCode.trim().toUpperCase();
    return (db.select(
      db.societies,
    )..where((t) => t.inviteCode.equals(normalized))).getSingleOrNull();
  }

  Future<Society?> getSociety(String id) async {
    final row = await (db.select(
      db.societies,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
    return row != null && row.deletedAt == null ? row : null;
  }

  Future<List<Society>> getAllSocieties() =>
      (db.select(db.societies)..where((t) => t.deletedAt.isNull())).get();

  Future<void> joinSociety({
    required String userId,
    required String societyId,
  }) async {
    final user = await getUserById(userId);
    if (user == null) return;
    await upsertUser(
      id: user.id,
      name: user.name,
      emailOrPhone: user.emailOrPhone,
      role: UserRole.fromDb(user.role),
      societyId: societyId,
    );
    await _logAudit(
      userId: userId,
      action: 'join_society',
      entity: 'society',
      entityId: societyId,
    );
  }

  Future<House> createHouse({
    required String societyId,
    required String houseNo,
    String block = '',
    String streetNo = '',
    String propertyAddress = '',
    required String ownerName,
    UnitType type = UnitType.home,
    PropertyOwnershipStatus ownershipStatus = PropertyOwnershipStatus.owner,
    HouseVerificationStatus verificationStatus =
        HouseVerificationStatus.pending, // Default to pending (Section 5)
    bool testingIdentitySkipped = false,
    required String userId,
    bool linkCreator = true,
  }) async {
    final actor = await getUserById(userId);
    final actorRole = actor != null ? UserRole.fromDb(actor.role) : null;
    if (actorRole != null &&
        !AuthorizationService.canSubmitHouseApplication(actorRole)) {
      throw StateError('${actorRole.label} cannot submit house applications.');
    }
    final effectiveVerification =
        (actorRole != null && !AuthorizationService.canApproveHouse(actorRole))
        ? HouseVerificationStatus.pending
        : verificationStatus;

    final existingHouses = await getHousesInSociety(societyId);
    final normNo = houseNo.trim().toUpperCase();
    final normBlock = block.trim().toUpperCase();
    final duplicate = existingHouses.any(
      (h) =>
          h.houseNo.trim().toUpperCase() == normNo &&
          h.block.trim().toUpperCase() == normBlock &&
          h.verificationStatus != HouseVerificationStatus.rejected.dbValue,
    );
    if (duplicate) {
      throw StateError(
        'A unit with this number and block already exists or is pending in this group.',
      );
    }

    final now = DateTime.now().toUtc();
    final id = _uuid.v4();
    await db
        .into(db.houses)
        .insert(
          HousesCompanion.insert(
            id: id,
            societyId: societyId,
            houseNo: houseNo.trim(),
            block: Value(block.trim()),
            streetNo: Value(streetNo.trim()),
            propertyAddress: Value(propertyAddress.trim()),
            ownerName: ownerName.trim(),
            type: Value(type.dbValue),
            ownershipStatus: Value(ownershipStatus.dbValue),
            verificationStatus: Value(effectiveVerification.dbValue),
            testingIdentitySkipped: Value(testingIdentitySkipped),
            createdBy: Value(userId),
            createdAt: now,
            updatedAt: now,
            synced: const Value(false),
          ),
        );
    if (linkCreator &&
        effectiveVerification == HouseVerificationStatus.approved) {
      await linkUserToHouse(houseId: id, userId: userId);
    }
    if (effectiveVerification == HouseVerificationStatus.pending) {
      await db
          .into(db.notifications)
          .insert(
            NotificationsCompanion.insert(
              id: _uuid.v4(),
              userId: Value(userId),
              societyId: Value(societyId),
              title: 'Unit Application Submitted',
              body:
                  'Unit $houseNo ${block.isNotEmpty ? '($block) ' : ''}has been submitted and is awaiting Group / Estate Admin approval.',
              category: const Value('house_verification'),
              entityId: Value(id),
              createdAt: now,
              synced: const Value(false),
            ),
          );
      final admins =
          await (db.select(db.users)..where(
                (u) =>
                    u.societyId.equals(societyId) &
                    u.role.equals(UserRole.societyAdmin.dbValue) &
                    u.status.equals(UserAccountStatus.active.dbValue),
              ))
              .get();
      for (final admin in admins) {
        if (admin.id == userId) continue;
        await db
            .into(db.notifications)
            .insert(
              NotificationsCompanion.insert(
                id: _uuid.v4(),
                userId: Value(admin.id),
                societyId: Value(societyId),
                title: 'New Unit Verification Request',
                body:
                    'Unit $houseNo ${block.isNotEmpty ? '($block) ' : ''}submitted by $ownerName awaits your approval.',
                category: const Value('house_verification'),
                entityId: Value(id),
                createdAt: now,
                synced: const Value(false),
              ),
            );
      }
    }
    await _logAudit(
      userId: userId,
      action: 'create_house',
      entity: 'house',
      entityId: id,
      details: {
        'houseNo': houseNo,
        'block': block,
        'verificationStatus': effectiveVerification.dbValue,
      },
    );
    return (await (db.select(
      db.houses,
    )..where((t) => t.id.equals(id))).getSingle());
  }

  Future<void> linkUserToHouse({
    required String houseId,
    required String userId,
  }) async {
    final now = DateTime.now().toUtc();
    await db
        .into(db.houseMembers)
        .insertOnConflictUpdate(
          HouseMembersCompanion.insert(
            houseId: houseId,
            userId: userId,
            createdAt: now,
            updatedAt: now,
            synced: const Value(false),
          ),
        );
  }

  Future<List<House>> getHousesInSociety(String societyId) {
    return (db.select(db.houses)
          ..where((t) => t.societyId.equals(societyId) & t.deletedAt.isNull())
          ..orderBy([
            (t) => OrderingTerm.asc(t.block),
            (t) => OrderingTerm.asc(t.houseNo),
          ]))
        .get();
  }

  Future<List<House>> getHousesForUser(String userId, String societyId) async {
    final memberRows = await (db.select(
      db.houseMembers,
    )..where((t) => t.userId.equals(userId))).get();
    final houseIds = memberRows.map((e) => e.houseId).toSet();

    return (db.select(db.houses)
          ..where(
            (t) =>
                t.societyId.equals(societyId) &
                t.deletedAt.isNull() &
                (t.createdBy.equals(userId) |
                    (houseIds.isEmpty
                        ? const Constant(false)
                        : t.id.isIn(houseIds))),
          )
          ..orderBy([(t) => OrderingTerm.asc(t.houseNo)]))
        .get();
  }

  // ===========================================================================
  // TREE CRUD (FR-8, FR-9, FR-10)
  // ===========================================================================

  Future<Tree> addTree({
    String? houseId,
    required String speciesId,
    required String label,
    String? societyId,
    String? areaId,
    TreeOwnershipType ownershipType = TreeOwnershipType.privateResident,
    int? plantedYear,
    int? estimatedAgeYears,
    double? lat,
    double? lng,
    String? photoUrl,
    String notes = '',
    TreeStatus status = TreeStatus.alive,
    TreeHealthStatus healthStatus = TreeHealthStatus.healthy,
    TreeVerificationStatus verificationStatus = TreeVerificationStatus.verified,
    String? verifiedBy,
    bool isUnsupportedForm = false,
    bool isDemoData = false,
    required String createdBy,
  }) async {
    final actor = await getUserById(createdBy);
    final actorRole = actor != null ? UserRole.fromDb(actor.role) : null;
    if (actorRole != null &&
        !AuthorizationService.canAddInventoryTreeDirectly(actorRole)) {
      throw StateError(
        'Residents must submit a tree request for officer verification.',
      );
    }
    final effectiveVerification = verificationStatus;
    final effectiveVerifiedBy = verifiedBy;

    // Enforce separation: public trees attach to society/park, private trees to house.
    final effectiveHouseId = ownershipType == TreeOwnershipType.publicSociety
        ? null
        : houseId;

    final now = DateTime.now().toUtc();
    final id = _uuid.v4();
    String? resolvedSocietyId = societyId;
    if (resolvedSocietyId == null && effectiveHouseId != null) {
      final house = await (db.select(
        db.houses,
      )..where((h) => h.id.equals(effectiveHouseId))).getSingleOrNull();
      resolvedSocietyId = house?.societyId;
    }

    await db
        .into(db.trees)
        .insert(
          TreesCompanion.insert(
            id: id,
            societyId: Value(resolvedSocietyId),
            houseId: Value(effectiveHouseId),
            areaId: Value(areaId),
            speciesId: speciesId,
            label: label.trim(),
            ownershipType: Value(ownershipType.dbValue),
            plantedYear: Value(plantedYear),
            estimatedAgeYears: Value(estimatedAgeYears),
            lat: Value(lat),
            lng: Value(lng),
            photoUrl: Value(photoUrl),
            notes: Value(notes.trim()),
            status: Value(status.dbValue),
            healthStatus: Value(healthStatus.dbValue),
            verificationStatus: Value(effectiveVerification.dbValue),
            verifiedBy: Value(effectiveVerifiedBy),
            isUnsupportedForm: Value(isUnsupportedForm),
            isDemoData: Value(isDemoData),
            createdBy: createdBy,
            createdAt: now,
            updatedAt: now,
            synced: const Value(false),
          ),
        );
    await _logAudit(
      userId: createdBy,
      action: 'create_tree',
      entity: 'tree',
      entityId: id,
      details: {
        'label': label,
        'speciesId': speciesId,
        'ownership': ownershipType.dbValue,
      },
    );
    return (await (db.select(
      db.trees,
    )..where((t) => t.id.equals(id))).getSingle());
  }

  Future<void> updateTree({
    required String treeId,
    String? speciesId,
    String? label,
    int? plantedYear,
    bool clearPlantedYear = false,
    double? lat,
    double? lng,
    String? photoUrl,
    String? notes,
    TreeStatus? status,
    TreeHealthStatus? healthStatus,
    TreeVerificationStatus? verificationStatus,
    String? verifiedBy,
    bool? isUnsupportedForm,
    required String actorId,
  }) async {
    final existing = await getTree(treeId);
    if (existing == null) return;

    // Protect verified trees from direct resident edits to core verified metadata.
    final actor = await getUserById(actorId);
    final actorRole = actor != null ? UserRole.fromDb(actor.role) : null;
    if (existing.verificationStatus ==
            TreeVerificationStatus.verified.dbValue &&
        actorRole == UserRole.resident &&
        (speciesId != null ||
            plantedYear != null ||
            isUnsupportedForm != null)) {
      throw StateError(
        'Residents cannot modify verified tree records directly. Submit a request or complaint instead.',
      );
    }

    await (db.update(db.trees)..where((t) => t.id.equals(treeId))).write(
      TreesCompanion(
        speciesId: speciesId != null ? Value(speciesId) : const Value.absent(),
        label: label != null ? Value(label.trim()) : const Value.absent(),
        plantedYear: clearPlantedYear
            ? const Value(null)
            : (plantedYear != null ? Value(plantedYear) : const Value.absent()),
        lat: lat != null ? Value(lat) : const Value.absent(),
        lng: lng != null ? Value(lng) : const Value.absent(),
        photoUrl: photoUrl != null ? Value(photoUrl) : const Value.absent(),
        notes: notes != null ? Value(notes.trim()) : const Value.absent(),
        status: status != null ? Value(status.dbValue) : const Value.absent(),
        healthStatus: healthStatus != null
            ? Value(healthStatus.dbValue)
            : const Value.absent(),
        verificationStatus: verificationStatus != null
            ? Value(verificationStatus.dbValue)
            : const Value.absent(),
        verifiedBy: verifiedBy != null
            ? Value(verifiedBy)
            : const Value.absent(),
        isUnsupportedForm: isUnsupportedForm != null
            ? Value(isUnsupportedForm)
            : const Value.absent(),
        updatedAt: Value(DateTime.now().toUtc()),
        synced: const Value(false),
      ),
    );
    await _logAudit(
      userId: actorId,
      action: 'update_tree',
      entity: 'tree',
      entityId: treeId,
      details: {'status': status?.dbValue ?? existing.status},
    );
  }

  Future<void> softDeleteTree({
    required String treeId,
    required String actorId,
  }) async {
    final now = DateTime.now().toUtc();
    await (db.update(db.trees)..where((t) => t.id.equals(treeId))).write(
      TreesCompanion(
        deletedAt: Value(now),
        updatedAt: Value(now),
        synced: const Value(false),
      ),
    );
    await _logAudit(
      userId: actorId,
      action: 'soft_delete_tree',
      entity: 'tree',
      entityId: treeId,
    );
  }

  Future<Tree?> getTree(String treeId) {
    return (db.select(
      db.trees,
    )..where((t) => t.id.equals(treeId))).getSingleOrNull();
  }

  Future<List<Tree>> getTreesForHouse(
    String houseId, {
    bool includeDeleted = false,
  }) {
    final query = db.select(db.trees)..where((t) => t.houseId.equals(houseId));
    if (!includeDeleted) {
      query.where((t) => t.deletedAt.isNull());
    }
    query.orderBy([(t) => OrderingTerm.asc(t.label)]);
    return query.get();
  }

  // ===========================================================================
  // MEASUREMENT CRUD (APPEND-ONLY)
  // ===========================================================================

  Future<Measurement> addMeasurement({
    required String treeId,
    required DateTime measuredAt,
    required double circumferenceCm,
    required double heightM,
    MeasurementMethod method = MeasurementMethod.tape,
    String? photoUrl,
    double? lat,
    double? lng,
    String? verifiedBy,
    required String createdBy,
  }) async {
    final actor = await getUserById(createdBy);
    if (actor != null &&
        !AuthorizationService.canRecordOfficialMeasurement(
          UserRole.fromDb(actor.role),
        )) {
      throw StateError(
        'Only Environmental Officers or Admins can record official measurements.',
      );
    }
    final tree = await getTree(treeId);
    if (tree == null) {
      throw StateError('Tree $treeId not found');
    }

    final actorRole = UserRole.fromDb(actor?.role ?? UserRole.resident.dbValue);
    if (verifiedBy != null && actorRole == UserRole.resident) {
      throw StateError('Residents cannot mark measurements as verified.');
    }

    final species = await (db.select(
      db.speciesTable,
    )..where((t) => t.id.equals(tree.speciesId))).getSingleOrNull();
    final params = await getCarbonParameters();
    final calculator = CarbonCalculator(parameters: params);
    final calc = calculator.calculateFromCircumference(
      circumferenceCm: circumferenceCm,
      heightM: heightM,
      woodDensityGPerCm3: species?.woodDensity,
    );

    final now = DateTime.now().toUtc();
    final id = _uuid.v4();
    await db
        .into(db.measurements)
        .insert(
          MeasurementsCompanion.insert(
            id: id,
            treeId: treeId,
            measuredAt: measuredAt.toUtc(),
            circumferenceCm: circumferenceCm,
            dbhCm: calc.dbhCm,
            heightM: heightM,
            method: Value(method.dbValue),
            photoUrl: Value(photoUrl),
            lat: Value(lat),
            lng: Value(lng),
            agbKg: calc.agbKg,
            bgbKg: calc.bgbKg,
            biomassKg: calc.totalBiomassKg,
            carbonKg: calc.carbonKg,
            co2eKg: calc.co2eKg,
            formulaVersion: calc.formulaVersion,
            paramsJson: Value(jsonEncode(params.toJson())),
            flag: Value(MeasurementFlag.none.dbValue),
            verifiedBy: Value(verifiedBy),
            createdBy: createdBy,
            createdAt: now,
            updatedAt: now,
            synced: const Value(false),
          ),
        );

    await _logAudit(
      userId: createdBy,
      action: 'add_measurement',
      entity: 'measurement',
      entityId: id,
      details: {
        'treeId': treeId,
        'circumferenceCm': circumferenceCm,
        'heightM': heightM,
        'co2eKg': calc.co2eKg,
        'verified': verifiedBy != null,
      },
    );

    return (await (db.select(
      db.measurements,
    )..where((t) => t.id.equals(id))).getSingle());
  }

  Future<List<Measurement>> getMeasurementsForTree(String treeId) {
    return (db.select(db.measurements)
          ..where((t) => t.treeId.equals(treeId))
          ..orderBy([(t) => OrderingTerm.desc(t.measuredAt)]))
        .get();
  }

  Future<void> updateMeasurementFlag({
    required String measurementId,
    required MeasurementFlag flag,
    String? reason,
    required String actorId,
  }) async {
    await (db.update(
      db.measurements,
    )..where((t) => t.id.equals(measurementId))).write(
      MeasurementsCompanion(
        flag: Value(flag.dbValue),
        flagReason: Value(reason?.trim()),
        updatedAt: Value(DateTime.now().toUtc()),
        synced: const Value(false),
      ),
    );
    await _logAudit(
      userId: actorId,
      action: 'flag_measurement',
      entity: 'measurement',
      entityId: measurementId,
      details: {'flag': flag.dbValue, 'reason': reason},
    );
  }

  // ===========================================================================
  // AGGREGATIONS (FR-18..FR-22, FR-25)
  // ===========================================================================

  Future<TreeSummary> getTreeSummary(String treeId) async {
    final tree = await getTree(treeId);
    if (tree == null) throw StateError('Tree $treeId not found');
    final params = await getCarbonParameters();
    final speciesList = await getSpecies(activeOnly: false);
    final speciesMap = {for (final s in speciesList) s.id: s};
    final growthMap = await getGrowthRateMap();
    final measurements = await getMeasurementsForTree(treeId);
    return _buildTreeSummary(
      tree: tree,
      measurements: measurements,
      params: params,
      speciesMap: speciesMap,
      growthMap: growthMap,
    );
  }

  TreeSummary _buildTreeSummary({
    required Tree tree,
    required List<Measurement> measurements,
    required CarbonParameters params,
    required Map<String, SpeciesRecord> speciesMap,
    required Map<String, double> growthMap,
  }) {
    final sortedDesc = [...measurements]
      ..sort((a, b) => b.measuredAt.compareTo(a.measuredAt));

    final summaryItems = sortedDesc
        .map(
          (m) => MeasurementSummaryItem(
            id: m.id,
            treeId: m.treeId,
            measuredAt: m.measuredAt,
            circumferenceCm: m.circumferenceCm,
            dbhCm: m.dbhCm,
            heightM: m.heightM,
            method: MeasurementMethod.fromDb(m.method),
            agbKg: m.agbKg,
            bgbKg: m.bgbKg,
            biomassKg: m.biomassKg,
            carbonKg: m.carbonKg,
            co2eKg: m.co2eKg,
            formulaVersion: m.formulaVersion,
            flag: MeasurementFlag.fromDb(m.flag),
            flagReason: m.flagReason,
            photoUrl: m.photoUrl,
            lat: m.lat,
            lng: m.lng,
          ),
        )
        .toList();

    final validMeasurements = summaryItems
        .where((m) => !m.flag.isExcludedFromTotals)
        .toList();
    final latestValid = validMeasurements.isEmpty
        ? null
        : validMeasurements.first;

    final species = speciesMap[tree.speciesId];
    final calculator = CarbonCalculator(parameters: params);
    final flux = calculator.calculateAnnualFlux(
      measurements: summaryItems
          .map(
            (m) => FluxMeasurementPoint(
              measuredAt: m.measuredAt,
              dbhCm: m.dbhCm,
              heightM: m.heightM,
              co2eKg: m.co2eKg,
              isRejectedOrFlagged: m.flag.isExcludedFromTotals,
            ),
          )
          .toList(),
      woodDensityGPerCm3: species?.woodDensity,
      fallbackDbhIncrementCmPerYear: growthMap[tree.speciesId] ?? 0.6,
    );

    final status = TreeStatus.fromDb(tree.status);
    final now = DateTime.now().toUtc();
    final needsRemeasurement =
        status == TreeStatus.alive &&
        (latestValid == null ||
            now.difference(latestValid.measuredAt).inDays >= 330);

    return TreeSummary(
      treeId: tree.id,
      societyId: tree.societyId,
      houseId: tree.houseId,
      areaId: tree.areaId,
      speciesId: tree.speciesId,
      speciesName: species?.commonName ?? 'Other / Unknown',
      scientificName: species?.scientificName ?? 'N/A',
      label: tree.label,
      ownershipType: TreeOwnershipType.fromDb(tree.ownershipType),
      status: status,
      healthStatus: TreeHealthStatus.fromDb(tree.healthStatus),
      verificationStatus: TreeVerificationStatus.fromDb(
        tree.verificationStatus,
      ),
      verifiedBy: tree.verifiedBy,
      estimatedAgeYears: tree.estimatedAgeYears,
      isUnsupportedForm: tree.isUnsupportedForm,
      latestValidMeasurement: latestValid,
      allMeasurements: summaryItems,
      annualFlux: flux,
      needsRemeasurement: needsRemeasurement,
      hasFlaggedMeasurements: summaryItems.any(
        (m) => m.flag != MeasurementFlag.none,
      ),
      plantedYear: tree.plantedYear,
      lat: tree.lat,
      lng: tree.lng,
      photoUrl: tree.photoUrl,
      notes: tree.notes,
    );
  }

  Future<HouseSummary> getHouseSummary(String houseId) async {
    final house = await (db.select(
      db.houses,
    )..where((t) => t.id.equals(houseId))).getSingle();
    final params = await getCarbonParameters();
    final speciesList = await getSpecies(activeOnly: false);
    final speciesMap = {for (final s in speciesList) s.id: s};
    final growthMap = await getGrowthRateMap();

    final trees = await getTreesForHouse(houseId);
    final treeIds = trees.map((t) => t.id).toList();
    final allMeasurements = treeIds.isEmpty
        ? <Measurement>[]
        : await (db.select(
            db.measurements,
          )..where((m) => m.treeId.isIn(treeIds))).get();

    final measurementsByTree = <String, List<Measurement>>{};
    for (final m in allMeasurements) {
      measurementsByTree.putIfAbsent(m.treeId, () => []).add(m);
    }

    final treeSummaries = trees
        .map(
          (t) => _buildTreeSummary(
            tree: t,
            measurements: measurementsByTree[t.id] ?? const [],
            params: params,
            speciesMap: speciesMap,
            growthMap: growthMap,
          ),
        )
        .toList();

    return _aggregateHouse(house, treeSummaries, params);
  }

  HouseSummary _aggregateHouse(
    House house,
    List<TreeSummary> treeSummaries,
    CarbonParameters params,
  ) {
    return CarbonAggregation.aggregateUnit(
      houseId: house.id,
      societyId: house.societyId,
      houseNo: house.houseNo,
      block: house.block,
      streetNo: house.streetNo,
      propertyAddress: house.propertyAddress,
      ownerName: house.ownerName,
      type: UnitType.fromDb(house.type),
      ownershipStatus: PropertyOwnershipStatus.fromDb(house.ownershipStatus),
      verificationStatus: HouseVerificationStatus.fromDb(
        house.verificationStatus,
      ),
      rejectionReason: house.rejectionReason,
      testingIdentitySkipped: house.testingIdentitySkipped,
      trees: treeSummaries,
      parameters: params,
    );
  }

  /// FR-19, FR-25: Aggregates entire society in batch queries for <3s performance at 5,000 trees.
  Future<SocietySummary> getSocietySummary(String societyId) async {
    final society = await getSociety(societyId);
    if (society == null) throw StateError('Society $societyId not found');

    final params = await getCarbonParameters();
    final speciesList = await getSpecies(activeOnly: false);
    final speciesMap = {for (final s in speciesList) s.id: s};
    final growthMap = await getGrowthRateMap();

    final allHouses = await getHousesInSociety(societyId);
    final houses = allHouses
        .where(
          (h) =>
              h.verificationStatus == HouseVerificationStatus.approved.dbValue,
        )
        .toList();
    final houseIds = houses.map((h) => h.id).toList();

    final trees =
        await (db.select(db.trees)..where(
              (t) =>
                  (t.societyId.equals(societyId) | t.houseId.isIn(houseIds)) &
                  t.deletedAt.isNull(),
            ))
            .get();
    final treeIds = trees.map((t) => t.id).toList();

    final allMeasurements = treeIds.isEmpty
        ? <Measurement>[]
        : await (db.select(
            db.measurements,
          )..where((m) => m.treeId.isIn(treeIds))).get();

    final measurementsByTree = <String, List<Measurement>>{};
    for (final m in allMeasurements) {
      measurementsByTree.putIfAbsent(m.treeId, () => []).add(m);
    }

    final treesByHouse = <String, List<TreeSummary>>{};
    final publicTrees = <TreeSummary>[];
    final speciesMix = <String, int>{};
    final remeasure = <TreeSummary>[];
    var flaggedCount = 0;

    for (final tree in trees) {
      final summary = _buildTreeSummary(
        tree: tree,
        measurements: measurementsByTree[tree.id] ?? const [],
        params: params,
        speciesMap: speciesMap,
        growthMap: growthMap,
      );
      final treeHouseId = tree.houseId;
      if (treeHouseId != null && houses.any((h) => h.id == treeHouseId)) {
        treesByHouse.putIfAbsent(treeHouseId, () => []).add(summary);
      } else {
        publicTrees.add(summary);
      }

      if (summary.status == TreeStatus.alive) {
        speciesMix.update(summary.speciesName, (v) => v + 1, ifAbsent: () => 1);
      }
      if (summary.needsRemeasurement) {
        remeasure.add(summary);
      }
      flaggedCount += summary.allMeasurements
          .where((m) => m.flag != MeasurementFlag.none)
          .length;
    }

    final houseSummaries = houses
        .map((h) => _aggregateHouse(h, treesByHouse[h.id] ?? const [], params))
        .toList();

    final emissions = await (db.select(
      db.emissionRecords,
    )..where((e) => e.societyId.equals(societyId))).get();
    final annualEmissionsKg = emissions.fold<double>(
      0,
      (sum, e) => sum + e.co2eKg,
    );

    final pendingReqRows =
        await (db.select(db.treeRequests)..where(
              (r) =>
                  r.societyId.equals(societyId) &
                  r.status.isIn([
                    'pending',
                    'needs_info',
                    'inspection_scheduled',
                  ]),
            ))
            .get();
    final openCompRows =
        await (db.select(db.complaints)..where(
              (c) =>
                  c.societyId.equals(societyId) &
                  c.status.isIn(['open', 'in_review']),
            ))
            .get();
    final publicCount = trees
        .where(
          (t) =>
              t.status == TreeStatus.alive.dbValue &&
              t.ownershipType == TreeOwnershipType.publicSociety.dbValue,
        )
        .length;
    final privateCount = trees
        .where(
          (t) =>
              t.status == TreeStatus.alive.dbValue &&
              t.ownershipType == TreeOwnershipType.privateResident.dbValue,
        )
        .length;

    return CarbonAggregation.aggregateGroup(
      societyId: society.id,
      name: society.name,
      city: society.city,
      country: society.country,
      inviteCode: society.inviteCode,
      poolId: society.poolId,
      status: SocietyStatus.fromDb(society.status),
      units: houseSummaries,
      publicTrees: publicTrees,
      speciesMix: speciesMix,
      treesNeedingRemeasurement: remeasure,
      flaggedMeasurementsCount: flaggedCount,
      annualEmissionsKg: annualEmissionsKg,
      publicTreeCount: publicCount,
      privateTreeCount: privateCount,
      pendingRequestsCount: pendingReqRows.length,
      openComplaintsCount: openCompRows.length,
      parameters: params,
    );
  }

  /// Aggregates all groups (societies) belonging to [poolId].
  Future<PoolSummary> getPoolSummary(String poolId) async {
    final pool = await getPool(poolId);
    if (pool == null) throw StateError('Pool $poolId not found');

    final params = await getCarbonParameters();
    final societies = await getSocietiesInPool(poolId);
    final groups = await Future.wait(
      societies.map((s) => getSocietySummary(s.id)),
    );

    return CarbonAggregation.aggregatePool(
      poolId: pool.id,
      name: pool.name,
      region: pool.region,
      country: pool.country,
      groups: groups,
      parameters: params,
    );
  }

  Future<List<FlaggedMeasurementItem>> getFlaggedMeasurementsForSociety(
    String societyId,
  ) async {
    final houses = await getHousesInSociety(societyId);
    final houseMap = {for (final h in houses) h.id: h};

    final trees =
        await (db.select(db.trees)..where(
              (t) =>
                  (t.societyId.equals(societyId) |
                      t.houseId.isIn(houseMap.keys.toList())) &
                  t.deletedAt.isNull(),
            ))
            .get();
    final treeMap = {for (final t in trees) t.id: t};
    if (treeMap.isEmpty) return [];

    final speciesList = await getSpecies(activeOnly: false);
    final speciesMap = {for (final s in speciesList) s.id: s};

    final flagged =
        await (db.select(db.measurements)
              ..where(
                (m) =>
                    m.treeId.isIn(treeMap.keys.toList()) &
                    m.flag.isNotValue(MeasurementFlag.none.dbValue),
              )
              ..orderBy([(m) => OrderingTerm.desc(m.updatedAt)]))
            .get();

    return flagged.map((m) {
      final tree = treeMap[m.treeId]!;
      final treeHouseId = tree.houseId;
      final house =
          (treeHouseId != null ? houseMap[treeHouseId] : null) ??
          House(
            id: 'public',
            societyId: societyId,
            houseNo: 'PUBLIC',
            block: '',
            streetNo: '',
            propertyAddress: '',
            ownerName: 'Society Green Area',
            type: 'home',
            ownershipStatus: 'owner',
            verificationStatus: 'approved',
            testingIdentitySkipped: false,
            createdAt: DateTime.now(),
            updatedAt: DateTime.now(),
            synced: false,
          );
      return FlaggedMeasurementItem(
        measurement: m,
        tree: tree,
        house: house,
        speciesName: speciesMap[tree.speciesId]?.commonName ?? 'Other',
      );
    }).toList();
  }

  Future<List<AuditLog>> getRecentAuditLogs({int limit = 50}) {
    return (db.select(db.auditLogs)
          ..orderBy([(t) => OrderingTerm.desc(t.timestamp)])
          ..limit(limit))
        .get();
  }

  Future<Report> recordReport({
    required String scope,
    required String scopeId,
    required String fileUrl,
    required String createdBy,
  }) async {
    final now = DateTime.now().toUtc();
    final id = _uuid.v4();
    await db
        .into(db.reports)
        .insert(
          ReportsCompanion.insert(
            id: id,
            scope: scope,
            scopeId: scopeId,
            generatedAt: now,
            fileUrl: fileUrl,
            createdBy: createdBy,
            createdAt: now,
            updatedAt: now,
            synced: const Value(false),
          ),
        );
    await _logAudit(
      userId: createdBy,
      action: 'export_report',
      entity: 'report',
      entityId: id,
      details: {'scope': scope, 'scopeId': scopeId, 'fileUrl': fileUrl},
    );
    return (await (db.select(
      db.reports,
    )..where((t) => t.id.equals(id))).getSingle());
  }

  Future<List<Report>> getRecentReports({int limit = 20}) {
    return (db.select(db.reports)
          ..orderBy([(t) => OrderingTerm.desc(t.generatedAt)])
          ..limit(limit))
        .get();
  }

  /// Clears cached operational data on sign-out / account switch so a different
  /// user on the same device never sees the previous user's rows. Reference
  /// catalogues (species, growth rates, settings) are kept.
  Future<void> clearSessionCache() async {
    await db.transaction(() async {
      await db.delete(db.treeCareLogs).go();
      await db.delete(db.treeAdoptions).go();
      await db.delete(db.houseMembers).go();
      await db.delete(db.measurements).go();
      await db.delete(db.treeInspections).go();
      await db.delete(db.carbonCalculations).go();
      await db.delete(db.trees).go();
      await db.delete(db.treeRequests).go();
      await db.delete(db.houses).go();
      await db.delete(db.residentProfiles).go();
      await db.delete(db.plantationCampaigns).go();
      await db.delete(db.emissionRecords).go();
      await db.delete(db.projectMonitorings).go();
      await db.delete(db.verificationRecords).go();
      await db.delete(db.carbonCredits).go();
      await db.delete(db.carbonProjects).go();
      await db.delete(db.marketplaceListings).go();
      await db.delete(db.purchases).go();
      await db.delete(db.creditTransactions).go();
      await db.delete(db.creditRetirements).go();
      await db.delete(db.notifications).go();
      await db.delete(db.documents).go();
      await db.delete(db.complaints).go();
      await db.delete(db.reports).go();
      await db.delete(db.auditLogs).go();
      await db.delete(db.users).go();
    });
  }

  /// Section 13 Privacy: allow user to delete their personal data / measurements.
  Future<void> deleteUserData(String userId) async {
    await db.transaction(() async {
      final userTrees = await (db.select(
        db.trees,
      )..where((t) => t.createdBy.equals(userId))).get();
      final treeIds = userTrees.map((t) => t.id).toList();
      if (treeIds.isNotEmpty) {
        await (db.delete(
          db.measurements,
        )..where((m) => m.treeId.isIn(treeIds))).go();
        await (db.delete(db.trees)..where((t) => t.id.isIn(treeIds))).go();
      }
      await (db.delete(
        db.houseMembers,
      )..where((hm) => hm.userId.equals(userId))).go();
      await (db.delete(db.users)..where((u) => u.id.equals(userId))).go();
    });
  }

  Future<void> logAuditAction({
    required String userId,
    required String action,
    required String entity,
    required String entityId,
    Map<String, dynamic>? details,
  }) => _logAudit(
    userId: userId,
    action: action,
    entity: entity,
    entityId: entityId,
    details: details,
  );

  Future<void> _logAudit({
    required String userId,
    required String action,
    required String entity,
    required String entityId,
    Map<String, dynamic>? details,
  }) async {
    await db
        .into(db.auditLogs)
        .insert(
          AuditLogsCompanion.insert(
            id: _uuid.v4(),
            userId: userId,
            action: action,
            entity: entity,
            entityId: entityId,
            details: Value(jsonEncode(details ?? {})),
            timestamp: DateTime.now().toUtc(),
            synced: const Value(false),
          ),
        );
  }

  String _generateInviteCode(String name) {
    final cleaned = name.replaceAll(RegExp(r'[^A-Za-z0-9]'), '').toUpperCase();
    final prefix = cleaned.length >= 4 ? cleaned.substring(0, 4) : 'TREE';
    final suffix = _uuid.v4().substring(0, 4).toUpperCase();
    return '$prefix-$suffix';
  }
}
