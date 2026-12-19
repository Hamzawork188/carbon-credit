import 'package:carbon_credit/data/local/app_database.dart';
import 'package:carbon_credit/data/repositories/carbon_repository.dart';
import 'package:carbon_credit/data/repositories/carbon_repository_workflows.dart';
import 'package:carbon_credit/domain/models/domain_enums.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late CarbonRepository repo;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    repo = CarbonRepository(db);
  });

  tearDown(() async {
    await db.close();
  });

  test(
    'admin house removal stops counting, reverification adds history only, '
    'and campaign progress counts approved adoptions only',
    () async {
      final superAdmin = await repo.upsertUser(
        id: 'sa1',
        name: 'Platform Owner',
        emailOrPhone: 'owner@example.com',
        role: UserRole.superAdmin,
      );
      final society = await repo.createSociety(
        name: 'Green Haven',
        city: 'Lahore',
        inviteCode: 'GH-ADMIN',
        actorId: superAdmin.id,
      );
      final admin = await repo.upsertUser(
        id: 'admin1',
        name: 'Society Admin',
        emailOrPhone: 'admin@example.com',
        role: UserRole.societyAdmin,
        societyId: society.id,
      );
      final officer = await repo.upsertUser(
        id: 'officer1',
        name: 'Field Officer',
        emailOrPhone: 'officer@example.com',
        role: UserRole.environmentalOfficer,
        societyId: society.id,
      );
      final resident = await repo.upsertUser(
        id: 'resident1',
        name: 'Resident',
        emailOrPhone: 'resident@example.com',
        role: UserRole.resident,
        societyId: society.id,
      );
      final resident2 = await repo.upsertUser(
        id: 'resident2',
        name: 'Resident Two',
        emailOrPhone: 'resident2@example.com',
        role: UserRole.resident,
        societyId: society.id,
      );

      final house = await repo.createHouse(
        societyId: society.id,
        houseNo: '1',
        block: 'A',
        ownerName: 'Resident',
        verificationStatus: HouseVerificationStatus.approved,
        userId: admin.id,
        linkCreator: false,
      );
      await repo.linkUserToHouse(houseId: house.id, userId: resident.id);

      final tree = await repo.addTree(
        houseId: house.id,
        speciesId: 'other',
        label: 'Neem 1',
        createdBy: officer.id,
        fromApprovedRequest: true,
      );
      await repo.addMeasurement(
        treeId: tree.id,
        measuredAt: DateTime.utc(2025, 1, 1),
        circumferenceCm: 80,
        heightM: 10,
        photoUrl: 'test://first.jpg',
        createdBy: officer.id,
      );
      final before = await repo.getHouseSummary(house.id);
      expect(before.aliveTreeCount, 1);
      expect(before.stockCo2eKg, greaterThan(0));

      final secondTree = await repo.addTree(
        houseId: house.id,
        speciesId: 'neem',
        label: 'Neem 2',
        createdBy: officer.id,
        fromApprovedRequest: true,
      );

      // Campaign progress counts approved adoptions only.
      final campaign = await repo.createCampaign(
        societyId: society.id,
        title: 'Monsoon Drive',
        description: 'Plant together',
        photoUrl: 'https://example.com/campaign.jpg',
        locationText: 'Block A Park',
        targetTrees: 10,
        createdBy: admin.id,
      );
      await repo.adoptTree(
        treeId: tree.id,
        societyId: society.id,
        userId: resident.id,
        campaignId: campaign.id,
        status: 'approved',
      );
      await repo.adoptTree(
        treeId: secondTree.id,
        societyId: society.id,
        userId: resident2.id,
        campaignId: campaign.id,
        status: 'pending',
      );
      final counts = await repo.getApprovedAdoptionCounts(society.id);
      expect(counts[campaign.id], 1);
      // One active adopter per tree.
      await expectLater(
        repo.adoptTree(
          treeId: tree.id,
          societyId: society.id,
          userId: resident2.id,
          campaignId: campaign.id,
          status: 'pending',
        ),
        throwsStateError,
      );

      // Admin requests re-verification; officer approves with a new photo.
      final request = await repo.requestTreeReverification(
        treeId: tree.id,
        reason: 'Canopy looks larger',
        requestedBy: admin.id,
      );
      expect(request.status, 'requested');
      final pendingQueue = await repo.getTreeReverifications(
        society.id,
        statuses: const ['requested', 'pending'],
      );
      expect(pendingQueue.map((r) => r.id), contains(request.id));

      final measurementsBefore = await repo.getMeasurementsForTree(tree.id);
      final ledgerBefore = await repo.getTreeCreditLedger(tree.id);
      final decided = await repo.submitTreeReverification(
        treeId: tree.id,
        decision: 'approved',
        photoUrl: 'test://reverify.jpg',
        circumferenceCm: 92,
        heightM: 11.5,
        officerNotes: 'Healthy growth',
        requestId: request.id,
        reviewerId: officer.id,
      );
      expect(decided.status, 'approved');
      final measurementsAfter = await repo.getMeasurementsForTree(tree.id);
      expect(measurementsAfter.length, measurementsBefore.length + 1);
      // History is kept; re-verification never creates credits.
      expect(await repo.getTreeCreditLedger(tree.id), ledgerBefore);
      final treeAfter = await repo.getTree(tree.id);
      expect(treeAfter?.verificationStatus, TreeVerificationStatus.verified.dbValue);

      // Admin removal requires a reason, notifies the owner and removes the
      // house's trees from carbon totals (soft delete).
      await expectLater(
        repo.adminSetHouseStatus(
          houseId: house.id,
          status: HouseVerificationStatus.removed,
          reason: '  ',
          actorId: admin.id,
        ),
        throwsStateError,
      );
      await repo.adminSetHouseStatus(
        houseId: house.id,
        status: HouseVerificationStatus.removed,
        reason: 'Duplicate unit',
        actorId: admin.id,
      );
      final removedHouse = await repo.getHouseById(house.id);
      expect(removedHouse?.verificationStatus, HouseVerificationStatus.removed.dbValue);
      final after = await repo.getHouseSummary(house.id);
      expect(after.stockCo2eKg, 0);
      expect(after.aliveTreeCount, 0);

      final notifications = await repo.getNotifications(userId: admin.id);
      expect(notifications, isNotEmpty);
      final history = await repo.getEntityAuditHistory('house', house.id);
      expect(history, isNotEmpty);
    },
  );
}
