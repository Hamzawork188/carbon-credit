import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../../core/utils/password_hasher.dart';
import '../../domain/models/domain_enums.dart';
import '../../domain/services/authorization_service.dart';
import '../local/app_database.dart';
import '../sync/supabase_sync_service.dart';
import 'carbon_repository.dart';

final RegExp _uuidPattern = RegExp(
  r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-'
  r'[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
);

class SocietyNetFootprint {
  const SocietyNetFootprint({
    required this.annualSequestrationKg,
    required this.annualEmissionsKg,
    required this.netEmissionsKg,
    required this.emissionsByCategoryKg,
  });

  final double annualSequestrationKg;
  final double annualEmissionsKg;
  final double netEmissionsKg;
  final Map<String, double> emissionsByCategoryKg;

  double get annualSequestrationTonnes => annualSequestrationKg / 1000.0;
  double get annualEmissionsTonnes => annualEmissionsKg / 1000.0;
  double get netEmissionsTonnes => netEmissionsKg / 1000.0;
  bool get isCarbonNegative => netEmissionsKg < 0;
}

class PlatformOverviewStats {
  const PlatformOverviewStats({
    required this.totalSocieties,
    required this.approvedSocieties,
    required this.totalUsers,
    required this.totalTrees,
    required this.totalProjects,
    required this.verifiedProjects,
    required this.totalListings,
    required this.availableCredits,
    required this.totalPurchases,
    required this.totalRevenueUsd,
    required this.pendingTreeRequests,
    required this.openComplaints,
  });

  final int totalSocieties;
  final int approvedSocieties;
  final int totalUsers;
  final int totalTrees;
  final int totalProjects;
  final int verifiedProjects;
  final int totalListings;
  final double availableCredits;
  final int totalPurchases;
  final double totalRevenueUsd;
  final int pendingTreeRequests;
  final int openComplaints;
}

/// Community, marketplace and governance workflows that build on the core
/// [CarbonRepository] CRUD surface.
extension CarbonRepositoryWorkflows on CarbonRepository {
  static const Uuid _wfUuid = Uuid();

  // ===========================================================================
  // PERMISSION HELPERS
  // ===========================================================================

  Future<User> _actor(String actorId) async {
    final user = await getUserById(actorId);
    if (user == null) {
      throw StateError('Actor $actorId not found.');
    }
    return user;
  }

  Future<User> _requireRole(
    String actorId,
    bool Function(UserRole role) allow,
  ) async {
    final actor = await _actor(actorId);
    if (!allow(UserRole.fromDb(actor.role))) {
      throw StateError('Your role is not allowed to perform this action.');
    }
    return actor;
  }

  void _requireSameSociety(User actor, String societyId) {
    final role = UserRole.fromDb(actor.role);
    if (role == UserRole.superAdmin) return;
    if (actor.societyId == null || actor.societyId != societyId) {
      throw StateError('Cross-society access denied.');
    }
  }

  // ===========================================================================
  // USER & SOCIETY ADMINISTRATION
  // ===========================================================================

  Future<User> registerPublicUserAccount({
    required String name,
    required String email,
    String phone = '',
    required UserRole role,
    bool testingIdentityUnverified = false,
    BuyerType buyerType = BuyerType.individual,
    String organizationName = '',
    String country = 'Pakistan',
    String address = '',
    String contactPerson = '',
  }) async {
    if (!role.canPublicSelfRegister) {
      throw StateError(
        '${role.label} accounts can only be created by a Super Admin.',
      );
    }
    return upsertUser(
      id: _wfUuid.v4(),
      name: name.trim(),
      emailOrPhone: email.trim().toLowerCase(),
      phone: phone.trim(),
      role: role,
      status: UserAccountStatus.active,
      emailVerified: true,
      testingIdentityUnverified: testingIdentityUnverified,
      buyerType: role == UserRole.carbonCreditBuyer ? buyerType : null,
      organizationName: organizationName.trim(),
      country: country.trim(),
      address: address.trim(),
      contactPerson: contactPerson.trim(),
    );
  }

  Future<User> createStaffAccountBySuperAdmin({
    required String actorId,
    String? id,
    required String name,
    required String email,
    required String username,
    String phone = '',
    required UserRole role,
    required String societyId,
    required String initialPassword,
  }) async {
    final actor = await _actor(actorId);
    if (UserRole.fromDb(actor.role) != UserRole.superAdmin) {
      throw StateError(
        'Only Super Admin can create Society Admin or Environmental Officer accounts.',
      );
    }
    if (initialPassword.length < 8) {
      throw StateError('Initial password must be at least 8 characters.');
    }
    if (!role.canManageSociety && role != UserRole.environmentalOfficer) {
      throw StateError('${role.label} is not a staff role.');
    }
    final emailKey = email.trim().toLowerCase();
    final usernameKey = username.trim().toLowerCase();
    final emailClash = emailKey.isEmpty
        ? <User>[]
        : await (db.select(
            db.users,
          )..where((u) => u.emailOrPhone.lower().equals(emailKey))).get();
    final usernameClash = usernameKey.isEmpty
        ? <User>[]
        : await (db.select(
            db.users,
          )..where((u) => u.username.lower().equals(usernameKey))).get();
    if (emailClash.any((u) => u.id != id) ||
        usernameClash.any((u) => u.id != id)) {
      throw StateError('A user with this email or username already exists.');
    }
    final created = await upsertUser(
      id: id ?? _wfUuid.v4(),
      name: name.trim(),
      username: username.trim().toLowerCase(),
      emailOrPhone: email.trim().toLowerCase(),
      phone: phone.trim(),
      role: role,
      societyId: societyId,
      status: UserAccountStatus.active,
      emailVerified: true,
      passwordHash: PasswordHasher.hash(initialPassword),
    );

    await createNotification(
      userId: created.id,
      societyId: societyId,
      title: 'Staff Account Assigned',
      body: 'Super Admin assigned your ${role.label} account.',
      category: 'governance',
      entityId: created.id,
    );
    await logAuditAction(
      userId: actorId,
      action: 'create_staff_account',
      entity: 'user',
      entityId: created.id,
      details: {'role': role.dbValue, 'societyId': societyId},
    );
    return created;
  }

  Future<void> deleteUserAccountByAdmin({
    required String targetUserId,
    required String actorId,
    SupabaseSyncService? syncService,
  }) async {
    await _requireRole(actorId, (role) => role.isSuperAdmin);
    if (syncService != null && syncService.hasCloudSession) {
      await syncService.deleteUserRemote(targetUserId);
    }
    await deleteUserData(targetUserId);
    await logAuditAction(
      userId: actorId,
      action: 'admin_delete_user',
      entity: 'user',
      entityId: targetUserId,
    );
  }

  Future<void> updateUserStatusAndRole({
    required String userId,
    UserAccountStatus? status,
    UserRole? role,
    bool? buyerVerified,
    required String actorId,
    SupabaseSyncService? syncService,
  }) async {
    await _requireRole(actorId, (r) => r.isSuperAdmin);
    if (userId == actorId) {
      throw StateError('You cannot change your own role or status.');
    }

    // Cloud mode: the server is the source of truth. When the action is
    // rejected (or offline) the local cache is left untouched so the next
    // sync cannot silently revert the change.
    final target = await getUserById(userId);
    if (target == null) throw StateError('User not found.');
    if (syncService != null &&
        syncService.hasCloudSession &&
        _uuidPattern.hasMatch(userId)) {
      await syncService.adminUpdateUserAccess(
        targetUserId: userId,
        role: role,
        status: status,
        buyerVerified: buyerVerified,
      );
    }

    await (db.update(db.users)..where((u) => u.id.equals(userId))).write(
      UsersCompanion(
        status: status != null ? Value(status.dbValue) : const Value.absent(),
        role: role != null ? Value(role.dbValue) : const Value.absent(),
        buyerVerified: buyerVerified != null
            ? Value(buyerVerified)
            : const Value.absent(),
        updatedAt: Value(DateTime.now().toUtc()),
        synced: const Value(false),
      ),
    );
    await logAuditAction(
      userId: actorId,
      action: 'update_user',
      entity: 'user',
      entityId: userId,
      details: {
        if (status != null) 'status': status.dbValue,
        if (role != null) 'role': role.dbValue,
        'buyerVerified': ?buyerVerified,
      },
    );
  }

  Future<List<User>> getAllUsers({String? societyId}) {
    final query = db.select(db.users);
    if (societyId != null) {
      query.where((u) => u.societyId.equals(societyId));
    }
    query.orderBy([(u) => OrderingTerm.asc(u.name)]);
    return query.get();
  }

  Future<void> updateSocietyStatus({
    required String societyId,
    required SocietyStatus status,
    required String actorId,
  }) async {
    await _requireRole(actorId, (role) => role.isSuperAdmin);
    await (db.update(db.societies)..where((s) => s.id.equals(societyId))).write(
      SocietiesCompanion(
        status: Value(status.dbValue),
        updatedAt: Value(DateTime.now().toUtc()),
        synced: const Value(false),
      ),
    );
  }

  Future<void> reviewHouseVerification({
    required String houseId,
    required HouseVerificationStatus status,
    String? rejectionReason,
    required String reviewerId,
  }) async {
    final reviewer = await _requireRole(
      reviewerId,
      AuthorizationService.canApproveHouse,
    );
    final house = await (db.select(
      db.houses,
    )..where((h) => h.id.equals(houseId))).getSingleOrNull();
    if (house == null) throw StateError('House not found.');
    if (house.createdBy == reviewerId) {
      throw StateError('You cannot approve or reject your own house request.');
    }
    _requireSameSociety(reviewer, house.societyId);

    if ((status == HouseVerificationStatus.rejected ||
            status == HouseVerificationStatus.needsInfo) &&
        (rejectionReason ?? '').trim().isEmpty) {
      throw StateError(
        'A reason is required when rejecting or requesting info.',
      );
    }

    await (db.update(db.houses)..where((h) => h.id.equals(houseId))).write(
      HousesCompanion(
        verificationStatus: Value(status.dbValue),
        rejectionReason: Value(
          status == HouseVerificationStatus.rejected ||
                  status == HouseVerificationStatus.needsInfo
              ? rejectionReason?.trim()
              : null,
        ),
        updatedAt: Value(DateTime.now().toUtc()),
        synced: const Value(false),
      ),
    );

    if (status == HouseVerificationStatus.rejected) {
      // Match the server trigger immediately so a rejection cannot leave the
      // linked trees looking verified while this device is still syncing.
      await (db.update(
        db.trees,
      )..where((t) => t.houseId.equals(houseId))).write(
        TreesCompanion(
          verificationStatus: const Value('rejected'),
          updatedAt: Value(DateTime.now().toUtc()),
          synced: const Value(false),
        ),
      );
      await (db.update(
        db.treeRequests,
      )..where((r) => r.houseId.equals(houseId))).write(
        TreeRequestsCompanion(
          status: const Value('rejected'),
          officerNotes: Value(rejectionReason?.trim() ?? ''),
          updatedAt: Value(DateTime.now().toUtc()),
          synced: const Value(false),
        ),
      );
    }

    if (status == HouseVerificationStatus.approved && house.createdBy != null) {
      await linkUserToHouse(houseId: houseId, userId: house.createdBy!);
    }

    await createNotification(
      societyId: house.societyId,
      userId: house.createdBy,
      title: switch (status) {
        HouseVerificationStatus.approved => 'House Approved',
        HouseVerificationStatus.rejected => 'House Verification Rejected',
        HouseVerificationStatus.needsInfo =>
          'House Verification: More Info Needed',
        HouseVerificationStatus.pending => 'House Verification Pending',
        HouseVerificationStatus.suspended => 'House Suspended',
        HouseVerificationStatus.removed => 'House Removed',
      },
      body:
          status == HouseVerificationStatus.rejected &&
              (rejectionReason ?? '').isNotEmpty
          ? 'House ${house.houseNo}: $rejectionReason'
          : 'House ${house.houseNo} is now ${status.label}.',
      category: 'house_verification',
      entityId: houseId,
    );
    await logAuditAction(
      userId: reviewerId,
      action: 'review_house_verification',
      entity: 'house',
      entityId: houseId,
      details: {'status': status.dbValue, 'reason': rejectionReason},
    );
  }

  Future<void> resubmitHouseVerification({
    required String houseId,
    required String houseNo,
    String block = '',
    String streetNo = '',
    String propertyAddress = '',
    String? ownerName,
    UnitType? unitType,
    required PropertyOwnershipStatus ownershipStatus,
    bool testingIdentitySkipped = false,
    List<String> photoUrls = const [],
    required String residentId,
  }) async {
    final house = await (db.select(
      db.houses,
    )..where((h) => h.id.equals(houseId))).getSingleOrNull();
    if (house == null) throw StateError('House not found.');
    if (house.verificationStatus == HouseVerificationStatus.approved.dbValue) {
      throw StateError('Approved houses cannot be resubmitted.');
    }
    final membership =
        await (db.select(db.houseMembers)..where(
              (m) => m.houseId.equals(houseId) & m.userId.equals(residentId),
            ))
            .getSingleOrNull();
    if (membership == null && house.createdBy != residentId) {
      throw StateError('You can only resubmit your own house.');
    }

    final now = DateTime.now().toUtc();
    await (db.update(db.houses)..where((h) => h.id.equals(houseId))).write(
      HousesCompanion(
        houseNo: Value(houseNo.trim()),
        block: Value(block.trim()),
        streetNo: Value(streetNo.trim()),
        propertyAddress: Value(propertyAddress.trim()),
        ownerName: ownerName != null && ownerName.trim().isNotEmpty
            ? Value(ownerName.trim())
            : const Value.absent(),
        type: unitType != null ? Value(unitType.dbValue) : const Value.absent(),
        ownershipStatus: Value(ownershipStatus.dbValue),
        testingIdentitySkipped: Value(testingIdentitySkipped),
        verificationStatus: Value(HouseVerificationStatus.pending.dbValue),
        rejectionReason: const Value(null),
        updatedAt: Value(now),
        synced: const Value(false),
      ),
    );
    for (final url in photoUrls) {
      final trimmed = url.trim();
      if (trimmed.isEmpty) continue;
      await db
          .into(db.documents)
          .insert(
            DocumentsCompanion.insert(
              id: _wfUuid.v4(),
              societyId: Value(house.societyId),
              title: 'House ${houseNo.trim()} Verification Photo',
              docType: Value('house_photo:$houseId'),
              fileUrl: trimmed,
              uploadedBy: residentId,
              createdAt: now,
              synced: const Value(false),
            ),
          );
    }
    await createNotification(
      societyId: house.societyId,
      title: 'House Verification Resubmitted',
      body:
          'House ${houseNo.trim()} was resubmitted and awaits Society Admin review.',
      category: 'house_verification',
      entityId: houseId,
    );
    await logAuditAction(
      userId: residentId,
      action: 'resubmit_house_verification',
      entity: 'house',
      entityId: houseId,
      details: {
        'house_no': houseNo.trim(),
        'block': block.trim(),
        'photos_added': photoUrls.length,
      },
    );
  }

  Future<List<Document>> getHousePhotos(String houseId) {
    return (db.select(db.documents)
          ..where((d) => d.docType.equals('house_photo:$houseId'))
          ..orderBy([(d) => OrderingTerm.desc(d.createdAt)]))
        .get();
  }

  Future<List<AuditLog>> getEntityAuditHistory(String entity, String entityId) {
    return (db.select(db.auditLogs)
          ..where((a) => a.entity.equals(entity) & a.entityId.equals(entityId))
          ..orderBy([(a) => OrderingTerm.desc(a.timestamp)]))
        .get();
  }

  // ===========================================================================
  // SOCIETY AREAS
  // ===========================================================================

  Future<SocietyArea> createSocietyArea({
    required String societyId,
    required String name,
    AreaType areaType = AreaType.park,
    double areaHectares = 0.0,
    String description = '',
    String? assignedOfficerId,
    required String actorId,
  }) async {
    final actor = await _requireRole(actorId, (role) => role.canManageSociety);
    _requireSameSociety(actor, societyId);
    final now = DateTime.now().toUtc();
    final id = _wfUuid.v4();
    await db
        .into(db.societyAreas)
        .insert(
          SocietyAreasCompanion.insert(
            id: id,
            societyId: societyId,
            name: name.trim(),
            areaType: Value(areaType.dbValue),
            areaHectares: Value(areaHectares),
            description: Value(description.trim()),
            assignedOfficerId: Value(assignedOfficerId),
            createdAt: now,
            updatedAt: now,
            synced: const Value(false),
          ),
        );
    await logAuditAction(
      userId: actorId,
      action: 'create_society_area',
      entity: 'society_area',
      entityId: id,
      details: {'name': name, 'societyId': societyId},
    );
    return (await (db.select(
      db.societyAreas,
    )..where((a) => a.id.equals(id))).getSingle());
  }

  Future<List<SocietyArea>> getSocietyAreas(String societyId) {
    return (db.select(db.societyAreas)
          ..where((a) => a.societyId.equals(societyId))
          ..orderBy([(a) => OrderingTerm.asc(a.name)]))
        .get();
  }

  // ===========================================================================
  // TREE REQUESTS & INSPECTIONS
  // ===========================================================================

  Future<List<Tree>> getSocietyTrees(String societyId) {
    return (db.select(db.trees)
          ..where((t) => t.societyId.equals(societyId) & t.deletedAt.isNull())
          ..orderBy([(t) => OrderingTerm.desc(t.updatedAt)]))
        .get();
  }

  Future<TreeRequest> submitTreeRequest({
    required String societyId,
    String? houseId,
    String? areaId,
    required String requestedBy,
    required String speciesId,
    required String label,
    TreeOwnershipType ownershipType = TreeOwnershipType.privateResident,
    int? plantedYear,
    double? estimatedCircumferenceCm = 0,
    double? estimatedHeightM = 0,
    double? lat,
    double? lng,
    String? photoUrl,
    String notes = '',
  }) async {
    final requester = await _actor(requestedBy);
    _requireSameSociety(requester, societyId);
    final requesterRole = UserRole.fromDb(requester.role);
    if (!AuthorizationService.canSubmitTreeRequest(requesterRole)) {
      throw StateError(
        'Only residents and commercial members can submit tree requests.',
      );
    }
    if (photoUrl == null || photoUrl.trim().isEmpty) {
      throw StateError('A photo of the tree is required for tree requests.');
    }
    if (ownershipType == TreeOwnershipType.privateResident) {
      if (houseId == null || houseId.trim().isEmpty) {
        throw StateError(
          'An approved unit is required for private tree requests.',
        );
      }
      final house = await (db.select(
        db.houses,
      )..where((h) => h.id.equals(houseId))).getSingleOrNull();
      if (house == null || house.societyId != societyId) {
        throw StateError('Unit does not belong to this society.');
      }
      if (house.verificationStatus !=
          HouseVerificationStatus.approved.dbValue) {
        throw StateError(
          'Unit must be approved before submitting tree requests.',
        );
      }
      final normLabel = label.trim().toLowerCase();
      final existingReqs =
          await (db.select(db.treeRequests)..where(
                (r) =>
                    r.houseId.equals(houseId) &
                    r.status.isIn([
                      TreeRequestStatus.pending.dbValue,
                      TreeRequestStatus.approved.dbValue,
                    ]),
              ))
              .get();
      if (existingReqs.any((r) => r.label.trim().toLowerCase() == normLabel)) {
        throw StateError(
          'A tree with label "${label.trim()}" is already pending or approved for this house.',
        );
      }
    }
    final now = DateTime.now().toUtc();
    final id = _wfUuid.v4();
    await db
        .into(db.treeRequests)
        .insert(
          TreeRequestsCompanion.insert(
            id: id,
            societyId: societyId,
            houseId: Value(
              ownershipType == TreeOwnershipType.publicSociety ? null : houseId,
            ),
            areaId: Value(
              ownershipType == TreeOwnershipType.publicSociety ? areaId : null,
            ),
            requestedBy: requestedBy,
            speciesId: speciesId,
            label: label.trim(),
            ownershipType: Value(ownershipType.dbValue),
            plantedYear: Value(plantedYear),
            estimatedCircumferenceCm: estimatedCircumferenceCm ?? 0,
            estimatedHeightM: estimatedHeightM ?? 0,
            lat: Value(lat),
            lng: Value(lng),
            photoUrl: Value(photoUrl),
            notes: Value(notes.trim()),
            status: Value(TreeRequestStatus.pending.dbValue),
            createdAt: now,
            updatedAt: now,
            synced: const Value(false),
          ),
        );
    await createNotification(
      userId: requestedBy,
      societyId: societyId,
      title: 'Tree Request Submitted',
      body:
          'Your tree request "$label" has been sent for officer verification.',
      category: 'tree_request',
      entityId: id,
    );
    final staff =
        await (db.select(db.users)..where(
              (u) =>
                  u.societyId.equals(societyId) &
                  u.role.isIn([
                    UserRole.environmentalOfficer.dbValue,
                    UserRole.societyAdmin.dbValue,
                  ]) &
                  u.status.equals(UserAccountStatus.active.dbValue),
            ))
            .get();
    for (final member in staff) {
      if (member.id == requestedBy) continue;
      await createNotification(
        userId: member.id,
        societyId: societyId,
        title: 'New Tree Registration Request',
        body: '$label submitted for officer inspection and approval.',
        category: 'tree_request',
        entityId: id,
      );
    }
    return (await (db.select(
      db.treeRequests,
    )..where((r) => r.id.equals(id))).getSingle());
  }

  Future<List<TreeRequest>> getTreeRequests({
    required String societyId,
    String? requestedBy,
  }) {
    final query = db.select(db.treeRequests)
      ..where(
        (r) =>
            r.societyId.equals(societyId) &
            r.status.isNotValue(TreeRequestStatus.approved.dbValue),
      );
    if (requestedBy != null) {
      query.where((r) => r.requestedBy.equals(requestedBy));
    }
    query.orderBy([(r) => OrderingTerm.desc(r.createdAt)]);
    return query.get();
  }

  Future<List<TreeRequest>> getTreeRequestsForHouse(String houseId) {
    return (db.select(db.treeRequests)
          ..where(
            (r) =>
                r.houseId.equals(houseId) &
                r.status.isNotValue(TreeRequestStatus.approved.dbValue),
          )
          ..orderBy([(r) => OrderingTerm.desc(r.createdAt)]))
        .get();
  }

  Future<TreeRequest?> getTreeRequestById(String requestId) {
    return (db.select(
      db.treeRequests,
    )..where((r) => r.id.equals(requestId))).getSingleOrNull();
  }

  Future<TreeRequest> resubmitTreeRequest({
    required String requestId,
    required String residentId,
    required String speciesId,
    required String label,
    int? plantedYear,
    double? estimatedCircumferenceCm,
    double? estimatedHeightM,
    double? lat,
    double? lng,
    required String photoUrl,
    String notes = '',
  }) async {
    final req = await getTreeRequestById(requestId);
    if (req == null) throw StateError('Tree request not found.');
    if (req.requestedBy != residentId) {
      throw StateError(
        'Only the owner can edit and resubmit this tree request.',
      );
    }
    if (req.status != TreeRequestStatus.rejected.dbValue &&
        req.status != TreeRequestStatus.needsInfo.dbValue) {
      throw StateError(
        'Only rejected or needs-info tree requests can be resubmitted.',
      );
    }
    if (photoUrl.trim().isEmpty) {
      throw StateError('A photo of the tree is required.');
    }
    final now = DateTime.now().toUtc();
    await (db.update(
      db.treeRequests,
    )..where((r) => r.id.equals(requestId))).write(
      TreeRequestsCompanion(
        speciesId: Value(speciesId),
        label: Value(label.trim()),
        plantedYear: Value(plantedYear),
        estimatedCircumferenceCm: Value(estimatedCircumferenceCm ?? 0),
        estimatedHeightM: Value(estimatedHeightM ?? 0),
        lat: Value(lat),
        lng: Value(lng),
        photoUrl: Value(photoUrl.trim()),
        notes: Value(notes.trim()),
        status: Value(TreeRequestStatus.pending.dbValue),
        officerNotes: const Value(''),
        updatedAt: Value(now),
        synced: const Value(false),
      ),
    );
    await createNotification(
      societyId: req.societyId,
      title: 'Tree Request Resubmitted',
      body: '${label.trim()} was updated and resubmitted for officer review.',
      category: 'tree_request',
      entityId: requestId,
    );
    await logAuditAction(
      userId: residentId,
      action: 'resubmit_tree_request',
      entity: 'tree_request',
      entityId: requestId,
      details: {'label': label.trim(), 'species_id': speciesId},
    );
    return (await getTreeRequestById(requestId))!;
  }

  Future<TreeRequest> reviewTreeRequest({
    required String requestId,
    required TreeRequestStatus status,
    String officerNotes = '',
    DateTime? inspectionDate,
    double? verifiedCircumferenceCm,
    double? verifiedHeightM,
    required String reviewerId,
    VoidCallback? onRefresh,
  }) async {
    final reviewer = await _requireRole(
      reviewerId,
      (role) => role.canVerifyTrees,
    );
    final request = await (db.select(
      db.treeRequests,
    )..where((r) => r.id.equals(requestId))).getSingleOrNull();
    if (request == null) throw StateError('Tree request not found.');
    if (request.requestedBy == reviewerId) {
      throw StateError('You cannot approve or reject your own tree request.');
    }
    _requireSameSociety(reviewer, request.societyId);

    // A stale client can reopen an already completed request after a sign-in
    // or a delayed Realtime event. Treat approval as idempotent and never
    // create another inventory tree for the same request.
    if (request.status == TreeRequestStatus.approved.dbValue) {
      if (request.approvedTreeId == null) {
        throw StateError(
          'This request is already approved, but its linked tree is unavailable. Refresh the tree list.',
        );
      }
      return request;
    }

    String? approvedTreeId = request.approvedTreeId;
    final now = DateTime.now().toUtc();

    if ((status == TreeRequestStatus.rejected ||
            status == TreeRequestStatus.needsInfo) &&
        officerNotes.trim().isEmpty) {
      throw StateError('Officer notes / reason are required.');
    }

    if (status == TreeRequestStatus.approved && approvedTreeId == null) {
      final circumference =
          verifiedCircumferenceCm != null && verifiedCircumferenceCm > 0
          ? verifiedCircumferenceCm
          : request.estimatedCircumferenceCm;
      final height = verifiedHeightM != null && verifiedHeightM > 0
          ? verifiedHeightM
          : request.estimatedHeightM;
      if (circumference <= 0 || height <= 0) {
        throw StateError(
          'Verified girth and height are required to approve a tree.',
        );
      }
      final tree = await addTree(
        houseId: request.houseId,
        areaId: request.areaId,
        societyId: request.societyId,
        speciesId: request.speciesId,
        label: request.label,
        ownershipType: TreeOwnershipType.fromDb(request.ownershipType),
        notes: request.notes,
        healthStatus: TreeHealthStatus.healthy,
        verificationStatus: TreeVerificationStatus.verified,
        verifiedBy: reviewerId,
        fromApprovedRequest: true,
        createdBy: reviewerId,
      );
      await addMeasurement(
        treeId: tree.id,
        measuredAt: now,
        circumferenceCm: circumference,
        heightM: height,
        method: MeasurementMethod.tape,
        photoUrl: request.photoUrl,
        verifiedBy: reviewerId,
        createdBy: reviewerId,
        requirePhoto: false,
      );
      approvedTreeId = tree.id;
    }

    await (db.update(
      db.treeRequests,
    )..where((r) => r.id.equals(requestId))).write(
      TreeRequestsCompanion(
        status: Value(status.dbValue),
        officerNotes: Value(officerNotes.trim()),
        inspectionDate: Value(inspectionDate),
        reviewedBy: Value(reviewerId),
        approvedTreeId: Value(approvedTreeId),
        updatedAt: Value(now),
        synced: const Value(false),
      ),
    );

    await createNotification(
      societyId: request.societyId,
      userId: request.requestedBy,
      title: 'Tree Request ${status.label}',
      body: status == TreeRequestStatus.approved
          ? 'Your tree "${request.label}" was approved and verified.'
          : 'Your tree request "${request.label}" is now ${status.label}. ${officerNotes.trim()}',
      category: 'tree_request',
      entityId: requestId,
    );
    await logAuditAction(
      userId: reviewerId,
      action: 'review_tree_request',
      entity: 'tree_request',
      entityId: requestId,
      details: {'status': status.dbValue},
    );
    onRefresh?.call();
    return (await (db.select(
      db.treeRequests,
    )..where((r) => r.id.equals(requestId))).getSingle());
  }

  /// Admin action on a house: un-verify, suspend, remove (soft delete) or
  /// restore. Every action requires a reason, notifies the owner and is
  /// written to the audit log.
  Future<void> adminSetHouseStatus({
    required String houseId,
    required HouseVerificationStatus status,
    required String reason,
    required String actorId,
  }) async {
    final trimmedReason = reason.trim();
    if (trimmedReason.isEmpty) {
      throw StateError('A reason is required.');
    }
    if (status != HouseVerificationStatus.pending &&
        status != HouseVerificationStatus.approved &&
        status != HouseVerificationStatus.suspended &&
        status != HouseVerificationStatus.removed) {
      throw StateError('Unsupported house status action.');
    }
    final actor = await _requireRole(
      actorId,
      AuthorizationService.canApproveHouse,
    );
    final house = await (db.select(
      db.houses,
    )..where((h) => h.id.equals(houseId))).getSingleOrNull();
    if (house == null) throw StateError('House not found.');
    _requireSameSociety(actor, house.societyId);

    final now = DateTime.now().toUtc();
    await (db.update(db.houses)..where((h) => h.id.equals(houseId))).write(
      HousesCompanion(
        verificationStatus: Value(status.dbValue),
        rejectionReason: Value(
          status == HouseVerificationStatus.approved ? null : trimmedReason,
        ),
        deletedAt: status == HouseVerificationStatus.removed
            ? Value(now)
            : const Value(null),
        updatedAt: Value(now),
        synced: const Value(false),
      ),
    );

    // Freeze listings that may still hold credits from this house's trees.
    // Already-sold balances are left untouched and flagged for the admin.
    if (status == HouseVerificationStatus.removed ||
        status == HouseVerificationStatus.suspended ||
        status == HouseVerificationStatus.pending) {
      final trees = await (db.select(
        db.trees,
      )..where((t) => t.houseId.equals(houseId))).get();
      final treeIds = trees.map((t) => t.id).toList();
      var hadCredits = false;
      if (treeIds.isNotEmpty) {
        final ledger = await (db.select(
          db.treeCreditLedger,
        )..where((l) => l.treeId.isIn(treeIds))).get();
        hadCredits = ledger.isNotEmpty;
      }
      if (hadCredits) {
        await (db.update(db.marketplaceListings)..where(
              (l) =>
                  l.societyId.equals(house.societyId) &
                  l.status.equals('active'),
            ))
            .write(
              MarketplaceListingsCompanion(
                status: const Value('frozen'),
                updatedAt: Value(now),
                synced: const Value(false),
              ),
            );
        final sold =
            await (db.select(db.purchases)..where(
                  (p) =>
                      p.societyId.equals(house.societyId) &
                      p.status.isIn(['paid', 'retired']),
                ))
                .get();
        if (sold.isNotEmpty) {
          await logAuditAction(
            userId: actorId,
            action: 'flag_house_sold_credits',
            entity: 'house',
            entityId: houseId,
            details: {
              'reason': trimmedReason,
              'sold_purchases': sold.length,
              'note':
                  'Credits already sold were not reversed; review manually.',
            },
          );
        }
      }
    }

    final label = status.label;
    await createNotification(
      societyId: house.societyId,
      userId: house.createdBy,
      title: 'House $label',
      body:
          'House ${house.houseNo} was marked "$label". Reason: $trimmedReason',
      category: 'house_admin_action',
      entityId: houseId,
    );
    await logAuditAction(
      userId: actorId,
      action: 'admin_house_status_${status.dbValue}',
      entity: 'house',
      entityId: houseId,
      details: {'status': status.dbValue, 'reason': trimmedReason},
    );
  }

  /// Admin sends the officer a "Reverify tree" request with a reason.
  Future<TreeReverification> requestTreeReverification({
    required String treeId,
    required String reason,
    required String requestedBy,
  }) async {
    final trimmedReason = reason.trim();
    if (trimmedReason.isEmpty) throw StateError('A reason is required.');
    final actor = await _requireRole(
      requestedBy,
      AuthorizationService.canApproveHouse,
    );
    final tree = await getTree(treeId);
    if (tree == null) throw StateError('Tree not found.');
    final societyId = tree.societyId;
    if (societyId != null) _requireSameSociety(actor, societyId);

    final existing =
        await (db.select(db.treeReverifications)..where(
              (r) =>
                  r.treeId.equals(treeId) &
                  r.status.isIn(['requested', 'pending']),
            ))
            .getSingleOrNull();
    if (existing != null) {
      throw StateError('A re-verification is already pending for this tree.');
    }

    final now = DateTime.now().toUtc();
    final id = _wfUuid.v4();
    await db
        .into(db.treeReverifications)
        .insert(
          TreeReverificationsCompanion.insert(
            id: id,
            treeId: treeId,
            societyId: societyId ?? '',
            requestedBy: Value(requestedBy),
            reason: Value(trimmedReason),
            status: const Value('requested'),
            createdAt: now,
            updatedAt: now,
            synced: const Value(false),
          ),
        );

    if (societyId != null) {
      final officers =
          await (db.select(db.users)..where(
                (u) =>
                    u.societyId.equals(societyId) &
                    u.role.equals(UserRole.environmentalOfficer.dbValue),
              ))
              .get();
      for (final officer in officers) {
        await createNotification(
          societyId: societyId,
          userId: officer.id,
          title: 'Tree Re-verification Requested',
          body: '${tree.label}: $trimmedReason',
          category: 'tree_reverification',
          entityId: id,
        );
      }
    }
    await logAuditAction(
      userId: requestedBy,
      action: 'request_tree_reverification',
      entity: 'tree',
      entityId: treeId,
      details: {'reason': trimmedReason, 'reverificationId': id},
    );
    return (await (db.select(
      db.treeReverifications,
    )..where((r) => r.id.equals(id))).getSingle());
  }

  Future<List<TreeReverification>> getTreeReverifications(
    String societyId, {
    List<String>? statuses,
  }) {
    final query = db.select(db.treeReverifications)
      ..where((r) => r.societyId.equals(societyId));
    if (statuses != null && statuses.isNotEmpty) {
      query.where((r) => r.status.isIn(statuses));
    }
    query.orderBy([(r) => OrderingTerm.desc(r.createdAt)]);
    return query.get();
  }

  Future<List<TreeReverification>> getReverificationsForTree(String treeId) {
    return (db.select(db.treeReverifications)
          ..where((r) => r.treeId.equals(treeId))
          ..orderBy([(r) => OrderingTerm.desc(r.createdAt)]))
        .get();
  }

  /// Officer records the result of a re-verification. The tree keeps its
  /// previous status until this is called. History is never overwritten:
  /// approved re-verifications add a new measurement, and no credit ledger row
  /// is created here (credits are issued only by the explicit credit step).
  Future<TreeReverification> submitTreeReverification({
    required String treeId,
    required String decision, // 'approved' or 'rejected'
    String? photoUrl,
    double? circumferenceCm,
    double? heightM,
    String officerNotes = '',
    String? requestId,
    required String reviewerId,
  }) async {
    final reviewer = await _requireRole(
      reviewerId,
      AuthorizationService.canVerifyTrees,
    );
    final tree = await getTree(treeId);
    if (tree == null) throw StateError('Tree not found.');
    if (decision == 'approved' &&
        (tree.nextDueAt == null ||
            !tree.nextDueAt!.toUtc().isAfter(DateTime.now().toUtc()))) {
      throw StateError(
        'Expired trees must be re-measured by their owner and approved from the pending measurement queue.',
      );
    }
    final societyId = tree.societyId;
    if (societyId == null) throw StateError('Tree is missing a society.');
    _requireSameSociety(reviewer, societyId);

    if (decision != 'approved' && decision != 'rejected') {
      throw StateError('Decision must be approved or rejected.');
    }
    final notes = officerNotes.trim();
    if (decision == 'rejected' && notes.isEmpty) {
      throw StateError(
        'Remarks are required when rejecting a re-verification.',
      );
    }
    final now = DateTime.now().toUtc();
    TreeReverification? pending;
    if (requestId != null) {
      pending = await (db.select(
        db.treeReverifications,
      )..where((r) => r.id.equals(requestId))).getSingleOrNull();
    } else {
      pending =
          await (db.select(db.treeReverifications)..where(
                (r) =>
                    r.treeId.equals(treeId) &
                    r.status.isIn(['requested', 'pending']),
              ))
              .getSingleOrNull();
    }

    if (decision == 'approved') {
      if ((photoUrl ?? '').trim().isEmpty) {
        throw StateError('A new photo is required for re-verification.');
      }
      final girth = circumferenceCm ?? 0;
      final height = heightM ?? 0;
      if (!girth.isFinite || girth <= 0 || !height.isFinite || height <= 0) {
        throw StateError('Valid circumference and height are required.');
      }
      final measurement = await addMeasurement(
        treeId: treeId,
        measuredAt: now,
        circumferenceCm: girth,
        heightM: height,
        method: MeasurementMethod.tape,
        photoUrl: photoUrl!.trim(),
        verifiedBy: reviewerId,
        createdBy: reviewerId,
        requirePhoto: true,
      );
      // An explicit officer approval is the review, even when values dropped.
      if (measurement.status != MeasurementStatus.approved.dbValue ||
          measurement.flag != MeasurementFlag.none.dbValue) {
        await (db.update(
          db.measurements,
        )..where((m) => m.id.equals(measurement.id))).write(
          const MeasurementsCompanion(
            status: Value('approved'),
            flag: Value('none'),
            synced: Value(false),
          ),
        );
      }
      await (db.update(db.trees)..where((t) => t.id.equals(treeId))).write(
        TreesCompanion(
          verificationStatus: const Value('verified'),
          verifiedBy: Value(reviewerId),
          updatedAt: Value(now),
          synced: const Value(false),
        ),
      );
    } else {
      await (db.update(db.trees)..where((t) => t.id.equals(treeId))).write(
        TreesCompanion(
          verificationStatus: const Value('rejected'),
          verifiedBy: Value(reviewerId),
          updatedAt: Value(now),
          synced: const Value(false),
        ),
      );
    }

    late final String rowId;
    if (pending != null) {
      rowId = pending.id;
      await (db.update(
        db.treeReverifications,
      )..where((r) => r.id.equals(pending!.id))).write(
        TreeReverificationsCompanion(
          status: Value(decision),
          photoUrl: Value(
            (photoUrl ?? '').trim().isEmpty ? null : photoUrl!.trim(),
          ),
          circumferenceCm: Value(circumferenceCm),
          heightM: Value(heightM),
          officerNotes: Value(notes),
          reviewedBy: Value(reviewerId),
          updatedAt: Value(now),
          synced: const Value(false),
        ),
      );
    } else {
      rowId = _wfUuid.v4();
      await db
          .into(db.treeReverifications)
          .insert(
            TreeReverificationsCompanion.insert(
              id: rowId,
              treeId: treeId,
              societyId: societyId,
              reason: const Value(''),
              status: Value(decision),
              photoUrl: Value(
                (photoUrl ?? '').trim().isEmpty ? null : photoUrl!.trim(),
              ),
              circumferenceCm: Value(circumferenceCm),
              heightM: Value(heightM),
              officerNotes: Value(notes),
              reviewedBy: Value(reviewerId),
              createdAt: now,
              updatedAt: now,
              synced: const Value(false),
            ),
          );
    }

    await createNotification(
      societyId: societyId,
      userId: tree.createdBy,
      title:
          'Tree Re-verification ${decision == 'approved' ? 'Approved' : 'Rejected'}',
      body:
          'Tree "${tree.label}" re-verification was $decision. ${notes.isNotEmpty ? notes : ''}',
      category: 'tree_reverification',
      entityId: rowId,
    );
    await logAuditAction(
      userId: reviewerId,
      action: 'submit_tree_reverification',
      entity: 'tree',
      entityId: treeId,
      details: {
        'decision': decision,
        'notes': notes,
        'reverificationId': rowId,
        'requestedBy': pending?.requestedBy,
      },
    );
    return (await (db.select(
      db.treeReverifications,
    )..where((r) => r.id.equals(rowId))).getSingle());
  }

  Future<List<TreeInspection>> getInspectionsForSociety(String societyId) {
    return (db.select(db.treeInspections)
          ..where((i) => i.societyId.equals(societyId))
          ..orderBy([(i) => OrderingTerm.desc(i.inspectedAt)]))
        .get();
  }

  Future<void> recordTreeInspection({
    required String treeId,
    required String societyId,
    required String inspectorId,
    required TreeHealthStatus healthStatus,
    DateTime? inspectedAt,
    double? observedCircumferenceCm,
    double? observedHeightM,
    String notes = '',
    bool followUpRequired = false,
  }) async {
    final inspector = await _requireRole(
      inspectorId,
      (role) => role.canVerifyTrees,
    );
    _requireSameSociety(inspector, societyId);
    final when = (inspectedAt ?? DateTime.now()).toUtc();
    final id = _wfUuid.v4();
    await db
        .into(db.treeInspections)
        .insert(
          TreeInspectionsCompanion.insert(
            id: id,
            treeId: treeId,
            societyId: societyId,
            inspectorId: inspectorId,
            inspectedAt: when,
            healthStatus: Value(healthStatus.dbValue),
            observedCircumferenceCm: Value(observedCircumferenceCm),
            observedHeightM: Value(observedHeightM),
            notes: Value(notes.trim()),
            followUpRequired: Value(followUpRequired),
            createdAt: DateTime.now().toUtc(),
            synced: const Value(false),
          ),
        );

    await (db.update(db.trees)..where((t) => t.id.equals(treeId))).write(
      TreesCompanion(
        healthStatus: Value(healthStatus.dbValue),
        updatedAt: Value(DateTime.now().toUtc()),
        synced: const Value(false),
      ),
    );

    // A field inspection that records new girth/height also produces a
    // verified growth measurement, which recalculates the tree's stock.
    if (observedCircumferenceCm != null &&
        observedCircumferenceCm > 0 &&
        observedHeightM != null &&
        observedHeightM > 0) {
      await addMeasurement(
        treeId: treeId,
        measuredAt: when,
        circumferenceCm: observedCircumferenceCm,
        heightM: observedHeightM,
        method: MeasurementMethod.tape,
        verifiedBy: inspectorId,
        createdBy: inspectorId,
        requirePhoto: false,
      );
    }

    await logAuditAction(
      userId: inspectorId,
      action: 'record_tree_inspection',
      entity: 'tree_inspection',
      entityId: id,
      details: {'treeId': treeId, 'health': healthStatus.dbValue},
    );
  }

  // ===========================================================================
  // CAMPAIGNS & ADOPTIONS
  // ===========================================================================

  Future<PlantationCampaign> createCampaign({
    required String societyId,
    required String title,
    String description = '',
    String? photoUrl,
    String locationText = '',
    int targetTrees = 0,
    int plantedTrees = 0,
    DateTime? startDate,
    DateTime? endDate,
    String? areaId,
    required String createdBy,
  }) async {
    final actor = await _requireRole(
      createdBy,
      (role) => role.canManageSociety,
    );
    _requireSameSociety(actor, societyId);
    final now = DateTime.now().toUtc();
    final id = _wfUuid.v4();
    await db
        .into(db.plantationCampaigns)
        .insert(
          PlantationCampaignsCompanion.insert(
            id: id,
            societyId: societyId,
            areaId: Value(areaId),
            title: title.trim(),
            description: Value(description.trim()),
            photoUrl: Value(
              (photoUrl ?? '').trim().isEmpty ? null : photoUrl!.trim(),
            ),
            locationText: Value(locationText.trim()),
            targetTrees: Value(targetTrees),
            plantedTrees: Value(plantedTrees),
            startDate: (startDate ?? now).toUtc(),
            endDate: (endDate ?? now.add(const Duration(days: 30))).toUtc(),
            status: Value(CampaignStatus.active.dbValue),
            createdBy: createdBy,
            createdAt: now,
            updatedAt: now,
            synced: const Value(false),
          ),
        );
    await logAuditAction(
      userId: createdBy,
      action: 'create_campaign',
      entity: 'campaign',
      entityId: id,
      details: {'title': title},
    );
    return (await (db.select(
      db.plantationCampaigns,
    )..where((c) => c.id.equals(id))).getSingle());
  }

  Future<List<PlantationCampaign>> getCampaigns(String societyId) {
    return (db.select(db.plantationCampaigns)
          ..where((c) => c.societyId.equals(societyId))
          ..orderBy([(c) => OrderingTerm.desc(c.startDate)]))
        .get();
  }

  /// Admin removes a campaign (soft delete: status becomes cancelled).
  /// Requires a reason, notifies the creator and is audit logged.
  Future<void> adminRemoveCampaign({
    required String campaignId,
    required String reason,
    required String actorId,
  }) async {
    final trimmed = reason.trim();
    if (trimmed.isEmpty) throw StateError('A reason is required.');
    final actor = await _requireRole(
      actorId,
      AuthorizationService.canManageSociety,
    );
    final campaign = await (db.select(
      db.plantationCampaigns,
    )..where((c) => c.id.equals(campaignId))).getSingleOrNull();
    if (campaign == null) throw StateError('Campaign not found.');
    _requireSameSociety(actor, campaign.societyId);
    final now = DateTime.now().toUtc();
    await (db.update(
      db.plantationCampaigns,
    )..where((c) => c.id.equals(campaignId))).write(
      PlantationCampaignsCompanion(
        status: Value(CampaignStatus.cancelled.dbValue),
        updatedAt: Value(now),
        synced: const Value(false),
      ),
    );
    await createNotification(
      societyId: campaign.societyId,
      userId: campaign.createdBy,
      title: 'Campaign Removed',
      body: '${campaign.title} was removed. Reason: $trimmed',
      category: 'campaign_admin_action',
      entityId: campaignId,
    );
    await logAuditAction(
      userId: actorId,
      action: 'admin_remove_campaign',
      entity: 'campaign',
      entityId: campaignId,
      details: {'reason': trimmed},
    );
  }

  /// Admin freezes/removes a marketplace listing. Already-sold credits are
  /// untouched; sellers and society admins are notified and the reason is
  /// audit logged.
  Future<void> adminRemoveListing({
    required String listingId,
    required String reason,
    required String actorId,
    bool freezeOnly = false,
  }) async {
    final trimmed = reason.trim();
    if (trimmed.isEmpty) throw StateError('A reason is required.');
    final actor = await _requireRole(
      actorId,
      AuthorizationService.canManageListings,
    );
    final listing = await (db.select(
      db.marketplaceListings,
    )..where((l) => l.id.equals(listingId))).getSingleOrNull();
    if (listing == null) throw StateError('Listing not found.');
    _requireSameSociety(actor, listing.societyId);
    final newStatus = freezeOnly ? 'frozen' : 'removed';
    await (db.update(
      db.marketplaceListings,
    )..where((l) => l.id.equals(listingId))).write(
      MarketplaceListingsCompanion(
        status: Value(newStatus),
        updatedAt: Value(DateTime.now().toUtc()),
        synced: const Value(false),
      ),
    );
    final admins =
        await (db.select(db.users)..where(
              (u) =>
                  u.societyId.equals(listing.societyId) &
                  u.role.isIn([
                    UserRole.societyAdmin.dbValue,
                    UserRole.superAdmin.dbValue,
                  ]),
            ))
            .get();
    for (final admin in admins) {
      await createNotification(
        societyId: listing.societyId,
        userId: admin.id,
        title: freezeOnly ? 'Listing Frozen' : 'Listing Removed',
        body:
            'Listing ${listing.standardName} ${listing.vintageYear} was '
            '${freezeOnly ? 'frozen' : 'removed'}. Reason: $trimmed',
        category: 'listing_admin_action',
        entityId: listingId,
      );
    }
    await logAuditAction(
      userId: actorId,
      action: freezeOnly ? 'admin_freeze_listing' : 'admin_remove_listing',
      entity: 'marketplace_listing',
      entityId: listingId,
      details: {
        'reason': trimmed,
        'available_credits': listing.availableCredits,
        'note': 'Credits already sold were not reversed.',
      },
    );
  }

  Future<TreeAdoption> adoptTree({
    required String treeId,
    required String societyId,
    required String userId,
    String? campaignId,
    String notes = '',
    String status = 'pending',
    String? id,
  }) async {
    final tree = await getTree(treeId);
    if (tree == null) throw StateError('Tree not found.');
    // One active adopter per tree: block a second pending/active request.
    final active =
        await (db.select(db.treeAdoptions)..where(
              (a) =>
                  a.treeId.equals(treeId) &
                  a.status.isIn(['pending', 'approved', 'active']),
            ))
            .get();
    if (active.any((a) => a.userId != userId)) {
      throw StateError('This tree already has an active adopter.');
    }
    final adoptionId = id ?? _wfUuid.v4();
    final now = DateTime.now().toUtc();
    await db
        .into(db.treeAdoptions)
        .insertOnConflictUpdate(
          TreeAdoptionsCompanion.insert(
            id: adoptionId,
            campaignId: Value(campaignId),
            treeId: treeId,
            societyId: societyId,
            userId: userId,
            notes: Value(notes.trim()),
            status: Value(status),
            adoptedAt: now,
            updatedAt: Value(now),
            synced: const Value(false),
          ),
        );
    await logAuditAction(
      userId: userId,
      action: 'adopt_tree',
      entity: 'tree_adoption',
      entityId: adoptionId,
      details: {'treeId': treeId, 'campaignId': campaignId, 'status': status},
    );
    return (await (db.select(
      db.treeAdoptions,
    )..where((a) => a.id.equals(adoptionId))).getSingle());
  }

  Future<List<TreeAdoption>> getAdoptionsForSociety(
    String societyId, {
    String? userId,
    List<String>? statuses,
  }) {
    final query = db.select(db.treeAdoptions)
      ..where((a) => a.societyId.equals(societyId));
    if (userId != null) {
      query.where((a) => a.userId.equals(userId));
    }
    if (statuses != null && statuses.isNotEmpty) {
      query.where((a) => a.status.isIn(statuses));
    }
    query.orderBy([(a) => OrderingTerm.desc(a.adoptedAt)]);
    return query.get();
  }

  Future<List<TreeAdoption>> getAdoptionsForUser(String userId) {
    return (db.select(db.treeAdoptions)
          ..where((a) => a.userId.equals(userId))
          ..orderBy([(a) => OrderingTerm.desc(a.adoptedAt)]))
        .get();
  }

  /// Progress for a campaign counts only approved/active adoptions.
  Future<int> getApprovedTreeCountForCampaign(String campaignId) async {
    final rows =
        await (db.select(db.treeAdoptions)..where(
              (a) =>
                  a.campaignId.equals(campaignId) &
                  a.status.isIn(['approved', 'active']),
            ))
            .get();
    return rows.map((a) => a.treeId).toSet().length;
  }

  /// Approved/active distinct tree count per campaign for a society.
  Future<Map<String, int>> getApprovedAdoptionCounts(String societyId) async {
    final rows =
        await (db.select(db.treeAdoptions)..where(
              (a) =>
                  a.societyId.equals(societyId) &
                  a.campaignId.isNotNull() &
                  a.status.isIn(['approved', 'active']),
            ))
            .get();
    final byCampaign = <String, Set<String>>{};
    for (final row in rows) {
      final campaignId = row.campaignId;
      if (campaignId == null) continue;
      byCampaign.putIfAbsent(campaignId, () => <String>{}).add(row.treeId);
    }
    return byCampaign.map((key, value) => MapEntry(key, value.length));
  }

  Future<List<TreeCareLog>> getCareLogsForAdoption(String adoptionId) {
    return (db.select(db.treeCareLogs)
          ..where((l) => l.adoptionId.equals(adoptionId))
          ..orderBy([(l) => OrderingTerm.desc(l.performedAt)]))
        .get();
  }

  Future<List<TreeCareLog>> getCareLogsForSociety(
    String societyId, {
    String? status,
  }) async {
    final adoptions = await getAdoptionsForSociety(societyId);
    final ids = adoptions.map((a) => a.id).toList();
    if (ids.isEmpty) return [];
    final query = db.select(db.treeCareLogs)
      ..where((l) => l.adoptionId.isIn(ids));
    if (status != null) {
      query.where((l) => l.status.equals(status));
    }
    query.orderBy([(l) => OrderingTerm.desc(l.performedAt)]);
    return query.get();
  }

  // ===========================================================================
  // EMISSIONS
  // ===========================================================================

  Future<EmissionRecord> addEmissionRecord({
    required String societyId,
    required int periodYear,
    required int periodMonth,
    required EmissionCategory category,
    required double activityAmount,
    double? emissionFactor,
    String notes = '',
    required String recordedBy,
  }) async {
    if (activityAmount < 0) {
      throw StateError('Activity amount cannot be negative.');
    }
    final actor = await _requireRole(
      recordedBy,
      (role) => role.canManageEmissions,
    );
    _requireSameSociety(actor, societyId);
    final factor = emissionFactor ?? category.defaultFactorKgPerUnit;
    final now = DateTime.now().toUtc();
    final id = _wfUuid.v4();
    await db
        .into(db.emissionRecords)
        .insert(
          EmissionRecordsCompanion.insert(
            id: id,
            societyId: societyId,
            periodYear: periodYear,
            periodMonth: periodMonth,
            category: category.dbValue,
            activityAmount: activityAmount,
            activityUnit: category.defaultUnit,
            emissionFactor: factor,
            co2eKg: activityAmount * factor,
            notes: Value(notes.trim()),
            recordedBy: recordedBy,
            createdAt: now,
            updatedAt: now,
            synced: const Value(false),
          ),
        );
    return (await (db.select(
      db.emissionRecords,
    )..where((e) => e.id.equals(id))).getSingle());
  }

  Future<List<EmissionRecord>> getEmissionRecords(String societyId) {
    return (db.select(db.emissionRecords)
          ..where((e) => e.societyId.equals(societyId))
          ..orderBy([
            (e) => OrderingTerm.desc(e.periodYear),
            (e) => OrderingTerm.desc(e.periodMonth),
          ]))
        .get();
  }

  Future<SocietyNetFootprint> getSocietyNetFootprint(String societyId) async {
    final records = await getEmissionRecords(societyId);
    final summary = await getSocietySummary(societyId);
    final byCategory = <String, double>{};
    double annualEmissionsKg = 0;
    final currentYear = DateTime.now().year;
    for (final record in records) {
      if (record.periodYear != currentYear) continue;
      annualEmissionsKg += record.co2eKg;
      byCategory.update(
        record.category,
        (value) => value + record.co2eKg,
        ifAbsent: () => record.co2eKg,
      );
    }
    return SocietyNetFootprint(
      annualSequestrationKg: summary.annualCaptureKg,
      annualEmissionsKg: annualEmissionsKg,
      netEmissionsKg: annualEmissionsKg - summary.annualCaptureKg,
      emissionsByCategoryKg: byCategory,
    );
  }

  // ===========================================================================
  // PROJECTS, VERIFICATION & MARKETPLACE
  // ===========================================================================

  Future<CarbonProject> createCarbonProject({
    required String societyId,
    required String title,
    required int vintageYear,
    double estimatedTonnes = 0,
    double pricePerCreditUsd = 15,
    bool isDemoData = false,
    String description = '',
    String locationBoundary = '',
    String baselineSummary = '',
    String monitoringPlan = '',
    String category = 'urban_forestry',
    required String createdBy,
  }) async {
    final actor = await _requireRole(
      createdBy,
      (role) => role.canManageProjects,
    );
    if (UserRole.fromDb(actor.role) != UserRole.superAdmin) {
      _requireSameSociety(actor, societyId);
    }
    final now = DateTime.now().toUtc();
    final id = _wfUuid.v4();
    await db
        .into(db.carbonProjects)
        .insert(
          CarbonProjectsCompanion.insert(
            id: id,
            societyId: societyId,
            title: title.trim(),
            description: Value(description.trim()),
            category: Value(category),
            locationBoundary: Value(locationBoundary.trim()),
            baselineSummary: Value(baselineSummary.trim()),
            monitoringPlan: Value(monitoringPlan.trim()),
            vintageYear: vintageYear,
            estimatedTonnes: Value(estimatedTonnes),
            pricePerCreditUsd: Value(pricePerCreditUsd),
            status: Value(CarbonProjectStatus.draft.dbValue),
            isDemoData: Value(isDemoData),
            createdBy: createdBy,
            createdAt: now,
            updatedAt: now,
            synced: const Value(false),
          ),
        );
    await logAuditAction(
      userId: createdBy,
      action: 'create_carbon_project',
      entity: 'carbon_project',
      entityId: id,
      details: {'title': title, 'societyId': societyId},
    );
    return (await (db.select(
      db.carbonProjects,
    )..where((p) => p.id.equals(id))).getSingle());
  }

  Future<List<CarbonProject>> getCarbonProjects({String? societyId}) {
    final query = db.select(db.carbonProjects);
    if (societyId != null) {
      query.where((p) => p.societyId.equals(societyId));
    }
    query.orderBy([(p) => OrderingTerm.desc(p.createdAt)]);
    return query.get();
  }

  Future<void> updateCarbonProjectStatus({
    required String projectId,
    required CarbonProjectStatus status,
    required String actorId,
  }) async {
    final project = await (db.select(
      db.carbonProjects,
    )..where((p) => p.id.equals(projectId))).getSingleOrNull();
    if (project == null) throw StateError('Project not found.');
    final actor = await _requireRole(
      actorId,
      AuthorizationService.canRecordOfficialVerification,
    );
    if (UserRole.fromDb(actor.role) != UserRole.superAdmin) {
      _requireSameSociety(actor, project.societyId);
    }
    await (db.update(
      db.carbonProjects,
    )..where((p) => p.id.equals(projectId))).write(
      CarbonProjectsCompanion(
        status: Value(status.dbValue),
        updatedAt: Value(DateTime.now().toUtc()),
        synced: const Value(false),
      ),
    );
    await logAuditAction(
      userId: actorId,
      action: 'update_project_status',
      entity: 'carbon_project',
      entityId: projectId,
      details: {'status': status.dbValue},
    );
  }

  Future<VerificationRecord> verifyAndIssueCredits({
    required String projectId,
    required String verifierName,
    required String standardName,
    required double verifiedTonnes,
    required String actorId,
  }) async {
    if (verifiedTonnes <= 0) {
      throw StateError('Verified tonnage must be greater than zero.');
    }
    final project = await (db.select(
      db.carbonProjects,
    )..where((p) => p.id.equals(projectId))).getSingleOrNull();
    if (project == null) throw StateError('Project not found.');
    final actor = await _requireRole(
      actorId,
      AuthorizationService.canRecordOfficialVerification,
    );
    if (UserRole.fromDb(actor.role) != UserRole.superAdmin) {
      _requireSameSociety(actor, project.societyId);
    }
    final now = DateTime.now().toUtc();

    final verificationId = _wfUuid.v4();
    await db
        .into(db.verificationRecords)
        .insert(
          VerificationRecordsCompanion.insert(
            id: verificationId,
            projectId: projectId,
            verifierName: verifierName.trim(),
            standardName: standardName.trim(),
            verifiedTonnes: verifiedTonnes,
            status: const Value('verified'),
            verifiedAt: now,
            createdAt: now,
            synced: const Value(false),
          ),
        );

    await db
        .into(db.carbonCredits)
        .insert(
          CarbonCreditsCompanion.insert(
            id: _wfUuid.v4(),
            projectId: projectId,
            serialPrefix: 'DEMO-${projectId.substring(0, 4).toUpperCase()}',
            vintageYear: project.vintageYear,
            totalCredits: verifiedTonnes,
            availableCredits: verifiedTonnes,
            status: const Value('issued'),
            createdAt: now,
            synced: const Value(false),
          ),
        );

    await (db.update(
      db.carbonProjects,
    )..where((p) => p.id.equals(projectId))).write(
      CarbonProjectsCompanion(
        verifiedTonnes: Value(verifiedTonnes),
        issuedCredits: Value(project.issuedCredits + verifiedTonnes),
        availableCredits: Value(project.availableCredits + verifiedTonnes),
        isOfficiallyVerified: const Value(true),
        status: Value(CarbonProjectStatus.creditsIssued.dbValue),
        updatedAt: Value(now),
        synced: const Value(false),
      ),
    );

    await logAuditAction(
      userId: actorId,
      action: 'verify_and_issue_credits',
      entity: 'carbon_project',
      entityId: projectId,
      details: {'verifiedTonnes': verifiedTonnes, 'standard': standardName},
    );
    return (await (db.select(
      db.verificationRecords,
    )..where((v) => v.id.equals(verificationId))).getSingle());
  }

  Future<MarketplaceListing> createMarketplaceListing({
    required String projectId,
    required double creditsToList,
    required double pricePerCreditUsd,
    required String actorId,
  }) async {
    if (creditsToList <= 0) {
      throw StateError('Credits to list must be greater than zero.');
    }
    final project = await (db.select(
      db.carbonProjects,
    )..where((p) => p.id.equals(projectId))).getSingleOrNull();
    if (project == null) throw StateError('Project not found.');
    if (!project.isOfficiallyVerified) {
      throw StateError(
        'Only officially verified projects can be listed on the marketplace.',
      );
    }
    if (project.availableCredits + 1e-9 < creditsToList) {
      throw StateError('Not enough verified credits available to list.');
    }
    final actor = await _requireRole(
      actorId,
      AuthorizationService.canManageListings,
    );
    if (UserRole.fromDb(actor.role) != UserRole.superAdmin) {
      _requireSameSociety(actor, project.societyId);
    }
    final now = DateTime.now().toUtc();
    final id = _wfUuid.v4();
    await db
        .into(db.marketplaceListings)
        .insert(
          MarketplaceListingsCompanion.insert(
            id: id,
            projectId: projectId,
            societyId: project.societyId,
            vintageYear: project.vintageYear,
            standardName: project.registryName.trim().isEmpty
                ? 'Independent Standard (DEMO)'
                : project.registryName,
            availableCredits: creditsToList,
            pricePerCreditUsd: pricePerCreditUsd,
            status: const Value('active'),
            createdAt: now,
            updatedAt: now,
            synced: const Value(false),
          ),
        );
    await (db.update(
      db.carbonProjects,
    )..where((p) => p.id.equals(projectId))).write(
      CarbonProjectsCompanion(
        availableCredits: Value(project.availableCredits - creditsToList),
        status: Value(CarbonProjectStatus.listedForSale.dbValue),
        updatedAt: Value(now),
        synced: const Value(false),
      ),
    );
    await logAuditAction(
      userId: actorId,
      action: 'create_marketplace_listing',
      entity: 'marketplace_listing',
      entityId: id,
      details: {
        'projectId': projectId,
        'credits': creditsToList,
        'price': pricePerCreditUsd,
      },
    );
    return (await (db.select(
      db.marketplaceListings,
    )..where((l) => l.id.equals(id))).getSingle());
  }

  Future<List<MarketplaceListing>> getMarketplaceListings({String? societyId}) {
    final query = db.select(db.marketplaceListings);
    if (societyId != null) {
      query.where((l) => l.societyId.equals(societyId));
    }
    query.orderBy([(l) => OrderingTerm.desc(l.createdAt)]);
    return query.get();
  }

  Future<Purchase> purchaseCredits({
    required String listingId,
    required String buyerId,
    required double quantity,
    String beneficiaryName = '',
    String retirementReason = '',
    SimulatedPaymentOutcome simulatedOutcome = SimulatedPaymentOutcome.success,
  }) async {
    if (quantity <= 0) throw StateError('Quantity must be greater than zero.');
    debugPrint('[purchase] begin listing=$listingId qty=$quantity');
    final buyer = await _actor(buyerId);
    debugPrint('[purchase] buyer loaded');
    final buyerRole = UserRole.fromDb(buyer.role);
    if (!AuthorizationService.canPurchaseCredits(
      buyerRole,
      buyerVerified: buyer.buyerVerified,
    )) {
      throw StateError('Only verified buyers may purchase carbon credits.');
    }
    final listing = await (db.select(
      db.marketplaceListings,
    )..where((l) => l.id.equals(listingId))).getSingleOrNull();
    debugPrint('[purchase] listing loaded status=${listing?.status}');
    if (listing == null) throw StateError('Listing not found.');
    if (listing.status != 'active') {
      throw StateError('This listing is no longer active.');
    }
    final project = await (db.select(
      db.carbonProjects,
    )..where((p) => p.id.equals(listing.projectId))).getSingleOrNull();
    if (project == null || !project.isOfficiallyVerified) {
      throw StateError(
        'Credits can only be purchased from officially verified projects.',
      );
    }
    if (listing.availableCredits + 1e-9 < quantity) {
      throw StateError(
        'Only ${listing.availableCredits.toStringAsFixed(2)} tCO₂e remain on this listing. Anti-double-sale protection blocked the order.',
      );
    }
    if (simulatedOutcome == SimulatedPaymentOutcome.failed) {
      throw StateError(
        'Simulated payment failed. No credits were transferred and inventory was not deducted.',
      );
    }

    final now = DateTime.now().toUtc();
    final purchaseId = _wfUuid.v4();
    final invoiceNo =
        'INV-${now.year}-${purchaseId.substring(0, 6).toUpperCase()}';
    // Credits are only issued after Society Admin verifies payment.
    const status = PurchaseStatus.requested;

    debugPrint('[purchase] writing purchase row (pending admin verification)');
    await db
        .into(db.purchases)
        .insert(
          PurchasesCompanion.insert(
            id: purchaseId,
            listingId: listingId,
            projectId: listing.projectId,
            societyId: listing.societyId,
            buyerId: buyerId,
            quantity: quantity,
            unitPriceUsd: listing.pricePerCreditUsd,
            totalAmountUsd: quantity * listing.pricePerCreditUsd,
            status: Value(status.dbValue),
            invoiceNumber: invoiceNo,
            paymentReference: Value(
              'SIM-${simulatedOutcome.dbValue.toUpperCase()}',
            ),
            beneficiaryName: Value(beneficiaryName.trim()),
            retirementReason: Value(retirementReason.trim()),
            createdAt: now,
            updatedAt: now,
            synced: const Value(false),
          ),
        );
    debugPrint('[purchase] purchase row written');

    await logAuditAction(
      userId: buyerId,
      action: 'purchase_credits_requested',
      entity: 'purchase',
      entityId: purchaseId,
      details: {
        'listingId': listingId,
        'quantity': quantity,
        'status': status.dbValue,
      },
    );
    debugPrint('[purchase] audit logged');
    final saved = await (db.select(
      db.purchases,
    )..where((p) => p.id.equals(purchaseId))).getSingle();
    debugPrint('[purchase] done ${saved.invoiceNumber}');
    return saved;
  }

  Future<Purchase> confirmPendingPurchase({
    required String purchaseId,
    required String actorId,
  }) async {
    final actor = await _requireRole(
      actorId,
      AuthorizationService.canVerifyBuyerPayment,
    );
    return db.transaction(() async {
      final purchase = await (db.select(
        db.purchases,
      )..where((p) => p.id.equals(purchaseId))).getSingleOrNull();
      if (purchase == null) throw StateError('Purchase not found.');
      if (purchase.buyerId == actorId) {
        throw StateError('You cannot approve your own purchase.');
      }
      if (UserRole.fromDb(actor.role) != UserRole.superAdmin) {
        _requireSameSociety(actor, purchase.societyId);
      }
      if (purchase.status != PurchaseStatus.requested.dbValue) {
        throw StateError(
          'Only pending purchases can be verified (prevents double issuance).',
        );
      }
      final existingTx = await (db.select(
        db.creditTransactions,
      )..where((t) => t.purchaseId.equals(purchaseId))).getSingleOrNull();
      if (existingTx != null) {
        throw StateError('Credits were already issued for this purchase.');
      }
      final listing = await (db.select(
        db.marketplaceListings,
      )..where((l) => l.id.equals(purchase.listingId))).getSingleOrNull();
      if (listing == null || listing.status != 'active') {
        throw StateError('Listing is no longer active.');
      }
      if (listing.availableCredits + 1e-9 < purchase.quantity) {
        throw StateError(
          'Insufficient credits remaining (${listing.availableCredits.toStringAsFixed(2)} tCO₂e).',
        );
      }
      final now = DateTime.now().toUtc();
      await (db.update(
        db.marketplaceListings,
      )..where((l) => l.id.equals(listing.id))).write(
        MarketplaceListingsCompanion(
          availableCredits: Value(listing.availableCredits - purchase.quantity),
          updatedAt: Value(now),
          synced: const Value(false),
        ),
      );
      await (db.update(
        db.purchases,
      )..where((p) => p.id.equals(purchaseId))).write(
        PurchasesCompanion(
          status: Value(PurchaseStatus.paid.dbValue),
          updatedAt: Value(now),
          synced: const Value(false),
        ),
      );
      await _recordCreditTransaction(
        purchaseId: purchaseId,
        projectId: purchase.projectId,
        buyerId: purchase.buyerId,
        quantity: purchase.quantity,
        txType: 'purchase',
        referenceCode: purchase.invoiceNumber,
      );
      await createNotification(
        societyId: purchase.societyId,
        userId: purchase.buyerId,
        title: 'Payment Verified & Credits Issued',
        body:
            'Order ${purchase.invoiceNumber} (${purchase.quantity.toStringAsFixed(2)} tCO₂e) has been verified.',
        category: 'purchase',
        entityId: purchaseId,
      );
      await logAuditAction(
        userId: actorId,
        action: 'verify_buyer_payment',
        entity: 'purchase',
        entityId: purchaseId,
        details: {
          'quantity': purchase.quantity,
          'invoice': purchase.invoiceNumber,
        },
      );
      return (await (db.select(
        db.purchases,
      )..where((p) => p.id.equals(purchaseId))).getSingle());
    });
  }

  Future<void> raisePurchaseDispute({
    required String purchaseId,
    required String buyerId,
    required String notes,
  }) async {
    final purchase = await (db.select(
      db.purchases,
    )..where((p) => p.id.equals(purchaseId))).getSingleOrNull();
    if (purchase == null) throw StateError('Purchase not found.');
    if (purchase.buyerId != buyerId) {
      throw StateError('You can only dispute your own purchases.');
    }
    await (db.update(
      db.purchases,
    )..where((p) => p.id.equals(purchaseId))).write(
      PurchasesCompanion(
        status: Value(PurchaseStatus.disputed.dbValue),
        disputeNotes: Value(notes.trim()),
        updatedAt: Value(DateTime.now().toUtc()),
        synced: const Value(false),
      ),
    );
    await logAuditAction(
      userId: buyerId,
      action: 'dispute_purchase',
      entity: 'purchase',
      entityId: purchaseId,
      details: {'notes': notes},
    );
  }

  Future<CreditRetirement> retirePurchasedCredits({
    required String purchaseId,
    required String buyerId,
    required String beneficiary,
    String reason = '',
  }) async {
    final purchase = await (db.select(
      db.purchases,
    )..where((p) => p.id.equals(purchaseId))).getSingleOrNull();
    if (purchase == null) throw StateError('Purchase not found.');
    if (purchase.buyerId != buyerId) {
      throw StateError('You can only retire your own purchases.');
    }
    if (purchase.status == PurchaseStatus.retired.dbValue) {
      final existing = await (db.select(
        db.creditRetirements,
      )..where((r) => r.purchaseId.equals(purchaseId))).getSingleOrNull();
      if (existing != null) return existing;
    }
    if (purchase.status != PurchaseStatus.paid.dbValue &&
        purchase.status != PurchaseStatus.transferred.dbValue) {
      throw StateError(
        'Credits can only be retired after payment is confirmed.',
      );
    }

    final now = DateTime.now().toUtc();
    final retirementId = _wfUuid.v4();
    final certificateCode =
        'RET-${now.year}-${retirementId.substring(0, 8).toUpperCase()}';
    final serialRange =
        '${purchase.projectId.substring(0, 4).toUpperCase()}-${purchase.quantity.toStringAsFixed(2)}';

    await db
        .into(db.creditRetirements)
        .insert(
          CreditRetirementsCompanion.insert(
            id: retirementId,
            purchaseId: purchaseId,
            projectId: purchase.projectId,
            buyerId: buyerId,
            quantity: purchase.quantity,
            serialRange: serialRange,
            beneficiary: beneficiary.trim(),
            reason: Value(reason.trim()),
            certificateCode: certificateCode,
            retiredAt: now,
            synced: const Value(false),
          ),
        );

    await (db.update(
      db.purchases,
    )..where((p) => p.id.equals(purchaseId))).write(
      PurchasesCompanion(
        status: Value(PurchaseStatus.retired.dbValue),
        updatedAt: Value(now),
        synced: const Value(false),
      ),
    );

    await _recordCreditTransaction(
      purchaseId: purchaseId,
      projectId: purchase.projectId,
      buyerId: buyerId,
      quantity: purchase.quantity,
      txType: 'retirement',
      referenceCode: certificateCode,
    );

    await logAuditAction(
      userId: buyerId,
      action: 'retire_credits',
      entity: 'credit_retirement',
      entityId: retirementId,
      details: {'purchaseId': purchaseId, 'beneficiary': beneficiary},
    );
    return (await (db.select(
      db.creditRetirements,
    )..where((r) => r.id.equals(retirementId))).getSingle());
  }

  Future<void> _recordCreditTransaction({
    required String purchaseId,
    required String projectId,
    required String buyerId,
    required double quantity,
    required String txType,
    required String referenceCode,
  }) async {
    await db
        .into(db.creditTransactions)
        .insert(
          CreditTransactionsCompanion.insert(
            id: _wfUuid.v4(),
            purchaseId: purchaseId,
            projectId: projectId,
            fromEntity: 'society_registry',
            toBuyerId: buyerId,
            quantity: quantity,
            txType: txType,
            referenceCode: referenceCode,
            createdAt: DateTime.now().toUtc(),
            synced: const Value(false),
          ),
        );
  }

  Future<List<Purchase>> getAllPurchases() {
    return (db.select(
      db.purchases,
    )..orderBy([(p) => OrderingTerm.desc(p.createdAt)])).get();
  }

  Future<List<Purchase>> getPurchasesForSociety(String societyId) {
    return (db.select(db.purchases)
          ..where((p) => p.societyId.equals(societyId))
          ..orderBy([(p) => OrderingTerm.desc(p.createdAt)]))
        .get();
  }

  Future<List<Purchase>> getPurchasesForBuyer(String buyerId) {
    return (db.select(db.purchases)
          ..where((p) => p.buyerId.equals(buyerId))
          ..orderBy([(p) => OrderingTerm.desc(p.createdAt)]))
        .get();
  }

  Future<List<CreditRetirement>> getRetirementsForBuyer(String buyerId) {
    return (db.select(db.creditRetirements)
          ..where((r) => r.buyerId.equals(buyerId))
          ..orderBy([(r) => OrderingTerm.desc(r.retiredAt)]))
        .get();
  }

  // ===========================================================================
  // DOCUMENTS, NOTIFICATIONS & COMPLAINTS
  // ===========================================================================

  Future<Document> addDocument({
    String? societyId,
    String? projectId,
    required String title,
    String docType = 'general',
    required String fileUrl,
    required String uploadedBy,
  }) async {
    final id = _wfUuid.v4();
    await db
        .into(db.documents)
        .insert(
          DocumentsCompanion.insert(
            id: id,
            societyId: Value(societyId),
            projectId: Value(projectId),
            title: title.trim(),
            docType: Value(docType),
            fileUrl: fileUrl.trim(),
            uploadedBy: uploadedBy,
            createdAt: DateTime.now().toUtc(),
            synced: const Value(false),
          ),
        );
    return (await (db.select(
      db.documents,
    )..where((d) => d.id.equals(id))).getSingle());
  }

  Future<List<Document>> getDocuments({required String societyId}) {
    return (db.select(db.documents)
          ..where((d) => d.societyId.equals(societyId))
          ..orderBy([(d) => OrderingTerm.desc(d.createdAt)]))
        .get();
  }

  Future<void> createNotification({
    String? userId,
    String? societyId,
    required String title,
    required String body,
    String category = 'general',
    String? entityId,
  }) async {
    await db
        .into(db.notifications)
        .insert(
          NotificationsCompanion.insert(
            id: _wfUuid.v4(),
            userId: Value(userId),
            societyId: Value(societyId),
            title: title,
            body: body,
            category: Value(category),
            entityId: Value(entityId),
            createdAt: DateTime.now().toUtc(),
            synced: const Value(false),
          ),
        );
  }

  Future<List<Notification>> getNotifications({
    String? userId,
    String? societyId,
  }) {
    final query = db.select(db.notifications);
    if (userId != null) {
      query.where((n) => n.userId.equals(userId));
    } else if (societyId != null) {
      query.where((n) => n.societyId.equals(societyId));
    }
    query.orderBy([(n) => OrderingTerm.desc(n.createdAt)]);
    return query.get();
  }

  Future<void> markNotificationRead(String notificationId) async {
    await (db.update(
      db.notifications,
    )..where((n) => n.id.equals(notificationId))).write(
      const NotificationsCompanion(isRead: Value(true), synced: Value(false)),
    );
  }

  Future<void> markAllNotificationsRead(String userId) async {
    await (db.update(
      db.notifications,
    )..where((n) => n.userId.equals(userId) & n.isRead.equals(false))).write(
      const NotificationsCompanion(isRead: Value(true), synced: Value(false)),
    );
  }

  Future<Complaint> submitComplaint({
    required String societyId,
    required String submittedBy,
    String? treeId,
    String? areaId,
    required String title,
    required String description,
    String category = 'tree_damage',
  }) async {
    final now = DateTime.now().toUtc();
    final id = _wfUuid.v4();
    await db
        .into(db.complaints)
        .insert(
          ComplaintsCompanion.insert(
            id: id,
            societyId: societyId,
            submittedBy: submittedBy,
            treeId: Value(treeId),
            areaId: Value(areaId),
            title: title.trim(),
            description: description.trim(),
            category: Value(category),
            status: Value(ComplaintStatus.open.dbValue),
            createdAt: now,
            updatedAt: now,
            synced: const Value(false),
          ),
        );
    await createNotification(
      societyId: societyId,
      title: 'New Complaint: ${title.trim()}',
      body: description.trim(),
      category: 'complaint',
      entityId: id,
    );
    return (await (db.select(
      db.complaints,
    )..where((c) => c.id.equals(id))).getSingle());
  }

  Future<List<Complaint>> getComplaints({
    required String societyId,
    String? submittedBy,
  }) {
    final query = db.select(db.complaints)
      ..where((c) => c.societyId.equals(societyId));
    if (submittedBy != null) {
      query.where((c) => c.submittedBy.equals(submittedBy));
    }
    query.orderBy([(c) => OrderingTerm.desc(c.createdAt)]);
    return query.get();
  }

  Future<void> resolveComplaint({
    required String complaintId,
    required ComplaintStatus status,
    String resolutionNotes = '',
    required String resolvedBy,
  }) async {
    final complaint = await (db.select(
      db.complaints,
    )..where((c) => c.id.equals(complaintId))).getSingleOrNull();
    if (complaint == null) throw StateError('Complaint not found.');
    await (db.update(
      db.complaints,
    )..where((c) => c.id.equals(complaintId))).write(
      ComplaintsCompanion(
        status: Value(status.dbValue),
        resolutionNotes: Value(resolutionNotes.trim()),
        resolvedBy: Value(resolvedBy),
        updatedAt: Value(DateTime.now().toUtc()),
        synced: const Value(false),
      ),
    );
    await createNotification(
      societyId: complaint.societyId,
      userId: complaint.submittedBy,
      title: 'Complaint ${status.label}',
      body:
          'Your complaint "${complaint.title}" is now ${status.label}. ${resolutionNotes.trim()}',
      category: 'complaint',
      entityId: complaintId,
    );
    await logAuditAction(
      userId: resolvedBy,
      action: 'resolve_complaint',
      entity: 'complaint',
      entityId: complaintId,
      details: {'status': status.dbValue},
    );
  }

  // ===========================================================================
  // VERIFICATION QUEUES
  // ===========================================================================

  Future<List<House>> getHousesForVerification(String societyId) {
    return (db.select(db.houses)
          ..where(
            (h) =>
                h.societyId.equals(societyId) &
                (h.verificationStatus.equals(
                      HouseVerificationStatus.pending.dbValue,
                    ) |
                    h.verificationStatus.equals(
                      HouseVerificationStatus.needsInfo.dbValue,
                    )),
          )
          ..orderBy([(h) => OrderingTerm.asc(h.createdAt)]))
        .get();
  }

  // ===========================================================================
  // PLATFORM AGGREGATIONS
  // ===========================================================================

  Future<PlatformOverviewStats> getPlatformOverview() async {
    final societies = await getAllSocieties();
    final users = await getAllUsers();
    final trees = await (db.select(
      db.trees,
    )..where((t) => t.deletedAt.isNull())).get();
    final projects = await getCarbonProjects();
    final listings = await getMarketplaceListings();
    final purchases = await getAllPurchases();
    final pendingRequests = await (db.select(
      db.treeRequests,
    )..where((r) => r.status.equals(TreeRequestStatus.pending.dbValue))).get();
    final openComplaints = await (db.select(
      db.complaints,
    )..where((c) => c.status.equals(ComplaintStatus.open.dbValue))).get();

    return PlatformOverviewStats(
      totalSocieties: societies.length,
      approvedSocieties: societies
          .where((s) => s.status == SocietyStatus.approved.dbValue)
          .length,
      totalUsers: users.length,
      totalTrees: trees.length,
      totalProjects: projects.length,
      verifiedProjects: projects.where((p) => p.isOfficiallyVerified).length,
      totalListings: listings.length,
      availableCredits: listings.fold<double>(
        0,
        (sum, l) => sum + l.availableCredits,
      ),
      totalPurchases: purchases.length,
      totalRevenueUsd: purchases
          .where(
            (p) =>
                p.status == PurchaseStatus.paid.dbValue ||
                p.status == PurchaseStatus.retired.dbValue,
          )
          .fold<double>(0, (sum, p) => sum + p.totalAmountUsd),
      pendingTreeRequests: pendingRequests.length,
      openComplaints: openComplaints.length,
    );
  }

  static const _maintEnabledKey = 'platform_maintenance_enabled';
  static const _maintMessageKey = 'platform_maintenance_message';

  Future<({bool enabled, String message})> getMaintenanceMode({
    SupabaseSyncService? syncService,
  }) async {
    if (syncService != null && syncService.hasCloudSession) {
      final remote = await syncService.fetchMaintenanceModeRemote();
      if (remote != null) {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setBool(_maintEnabledKey, remote.enabled);
        await prefs.setString(_maintMessageKey, remote.message);
        return remote;
      }
    }
    final prefs = await SharedPreferences.getInstance();
    return (
      enabled: prefs.getBool(_maintEnabledKey) ?? false,
      message: prefs.getString(_maintMessageKey) ?? '',
    );
  }

  Future<void> setMaintenanceMode({
    required bool enabled,
    String message = '',
    required String actorId,
    SupabaseSyncService? syncService,
  }) async {
    await _requireRole(actorId, (role) => role.isSuperAdmin);
    if (syncService != null && syncService.hasCloudSession) {
      await syncService.setMaintenanceModeRemote(
        enabled: enabled,
        message: message,
      );
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_maintEnabledKey, enabled);
    await prefs.setString(_maintMessageKey, message.trim());
    await logAuditAction(
      userId: actorId,
      action: enabled ? 'enable_maintenance_mode' : 'disable_maintenance_mode',
      entity: 'platform_settings',
      entityId: 'maintenance_mode',
      details: {'enabled': enabled, 'message': message.trim()},
    );
  }

  Future<void> sendPasswordReset({
    required String targetUserId,
    required String email,
    required String actorId,
    SupabaseSyncService? syncService,
  }) async {
    await _requireRole(actorId, (role) => role.isSuperAdmin);
    final trimmed = email.trim();
    if (trimmed.isEmpty) {
      throw StateError('User has no email address for password reset.');
    }
    if (syncService != null && syncService.hasCloudSession) {
      await syncService.sendPasswordResetRemote(trimmed);
    }
    await logAuditAction(
      userId: actorId,
      action: 'send_password_reset',
      entity: 'user',
      entityId: targetUserId,
      details: {'email': trimmed},
    );
  }
}
