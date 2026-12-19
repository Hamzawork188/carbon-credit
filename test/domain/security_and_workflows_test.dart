import 'package:carbon_credit/data/local/app_database.dart';
import 'package:carbon_credit/data/repositories/carbon_repository.dart';
import 'package:carbon_credit/data/repositories/carbon_repository_workflows.dart';
import 'package:carbon_credit/domain/models/domain_enums.dart';
import 'package:carbon_credit/domain/services/authorization_service.dart';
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

  group('AuthorizationService', () {
    test('enforces route and action boundaries across all roles', () {
      expect(AuthorizationService.canApproveHouse(UserRole.societyAdmin), isTrue);
      expect(AuthorizationService.canApproveHouse(UserRole.superAdmin), isTrue);
      expect(AuthorizationService.canApproveHouse(UserRole.environmentalOfficer), isFalse);
      expect(AuthorizationService.canApproveHouse(UserRole.resident), isFalse);
      expect(AuthorizationService.canDeleteTree(UserRole.environmentalOfficer), isTrue);
      expect(AuthorizationService.canDeleteTree(UserRole.societyAdmin), isTrue);
      expect(AuthorizationService.canDeleteTree(UserRole.superAdmin), isTrue);
      expect(AuthorizationService.canDeleteTree(UserRole.resident), isFalse);

      expect(AuthorizationService.canAddInventoryTreeDirectly(UserRole.resident), isFalse);
      expect(AuthorizationService.canAddInventoryTreeDirectly(UserRole.poolAdmin), isFalse);
      expect(AuthorizationService.canAddInventoryTreeDirectly(UserRole.environmentalOfficer), isFalse);
      expect(AuthorizationService.canVerifyTrees(UserRole.environmentalOfficer), isTrue);
      expect(AuthorizationService.canVerifyTrees(UserRole.societyAdmin), isFalse);
      expect(AuthorizationService.canEditTree(UserRole.environmentalOfficer, isVerified: false), isFalse);

      expect(AuthorizationService.canRecordOfficialVerification(UserRole.superAdmin), isTrue);
      expect(AuthorizationService.canRecordOfficialVerification(UserRole.societyAdmin), isFalse);

      expect(AuthorizationService.canAccessRoute(UserRole.poolAdmin, '/pool/p1'), isTrue);
      expect(AuthorizationService.canAccessRoute(UserRole.resident, '/pool/p1'), isFalse);
      expect(AuthorizationService.canAccessRoute(UserRole.carbonCreditBuyer, '/house/h1'), isFalse);
      expect(AuthorizationService.canAccessRoute(UserRole.resident, '/tree/t1/measure'), isTrue);
      expect(AuthorizationService.canAccessRoute(UserRole.carbonCreditBuyer, '/tree/t1/measure'), isFalse);
    });
  });

  group('House & Tree Security Workflows', () {
    test('resident house submission is forced pending, blocks duplicates, and officer cannot approve', () async {
      final superAdmin = await repo.upsertUser(
        id: 'super-1',
        name: 'Super',
        emailOrPhone: 'super@test.pk',
        role: UserRole.superAdmin,
      );
      final soc = await repo.createSociety(
        name: 'Green Group',
        city: 'Lahore',
        actorId: superAdmin.id,
      );
      final officer = await repo.upsertUser(
        id: 'off-1',
        name: 'Officer',
        emailOrPhone: 'off@test.pk',
        role: UserRole.environmentalOfficer,
        societyId: soc.id,
      );
      final admin = await repo.upsertUser(
        id: 'adm-1',
        name: 'Admin',
        emailOrPhone: 'adm@test.pk',
        role: UserRole.societyAdmin,
        societyId: soc.id,
      );
      final resident = await repo.upsertUser(
        id: 'res-1',
        name: 'Resident',
        emailOrPhone: 'res@test.pk',
        role: UserRole.resident,
        societyId: soc.id,
      );

      // Even if caller passes approved, resident submission is forced pending
      final house = await repo.createHouse(
        societyId: soc.id,
        houseNo: '10-A',
        block: 'B',
        ownerName: 'Resident',
        verificationStatus: HouseVerificationStatus.approved,
        userId: resident.id,
      );
      expect(house.verificationStatus, HouseVerificationStatus.pending.dbValue);

      // Pending house must NOT appear in Group/Estate units or houseCount before approval
      final summaryBeforeApproval = await repo.getSocietySummary(soc.id);
      expect(summaryBeforeApproval.houseCount, 0);
      expect(summaryBeforeApproval.topHouses, isEmpty);

      // Duplicate unit in same society+block+houseNo is blocked
      await expectLater(
        repo.createHouse(
          societyId: soc.id,
          houseNo: '10-a',
          block: 'b',
          ownerName: 'Duplicate',
          userId: resident.id,
        ),
        throwsStateError,
      );

      // Officer cannot approve houses
      await expectLater(
        repo.reviewHouseVerification(
          houseId: house.id,
          status: HouseVerificationStatus.approved,
          reviewerId: officer.id,
        ),
        throwsStateError,
      );

      // Resident cannot submit tree request for pending house
      await expectLater(
        repo.submitTreeRequest(
          societyId: soc.id,
          houseId: house.id,
          requestedBy: resident.id,
          speciesId: 'neem',
          label: 'Neem 1',
        ),
        throwsStateError,
      );

      // Resident cannot add inventory tree or official measurement directly
      await expectLater(
        repo.addTree(
          houseId: house.id,
          speciesId: 'neem',
          label: 'Illegal Direct Tree',
          createdBy: resident.id,
        ),
        throwsStateError,
      );

      // Rejection requires a reason
      await expectLater(
        repo.reviewHouseVerification(
          houseId: house.id,
          status: HouseVerificationStatus.rejected,
          rejectionReason: '',
          reviewerId: admin.id,
        ),
        throwsStateError,
      );

      // Society Admin approves house -> unlocks tree request
      await repo.reviewHouseVerification(
        houseId: house.id,
        status: HouseVerificationStatus.approved,
        reviewerId: admin.id,
      );

      final req = await repo.submitTreeRequest(
        societyId: soc.id,
        houseId: house.id,
        requestedBy: resident.id,
        speciesId: 'neem',
        label: 'Neem 1',
        estimatedCircumferenceCm: 50,
        estimatedHeightM: 5,
        photoUrl: 'test/photo.jpg',
      );

      // Officer approves once -> creates 1 tree; second approve is idempotent
      final approved1 = await repo.reviewTreeRequest(
        requestId: req.id,
        status: TreeRequestStatus.approved,
        verifiedCircumferenceCm: 52,
        verifiedHeightM: 5.2,
        reviewerId: officer.id,
      );
      final approved2 = await repo.reviewTreeRequest(
        requestId: req.id,
        status: TreeRequestStatus.approved,
        verifiedCircumferenceCm: 52,
        verifiedHeightM: 5.2,
        reviewerId: officer.id,
      );
      expect(approved1.approvedTreeId, isNotNull);
      expect(approved2.approvedTreeId, approved1.approvedTreeId);

      // Targeted notifications: resident and admin/officer each see only their own
      final resNotifs = await repo.getNotifications(userId: resident.id);
      final admNotifs = await repo.getNotifications(userId: admin.id);
      final offNotifs = await repo.getNotifications(userId: officer.id);

      expect(resNotifs.any((n) => n.title == 'Unit Application Submitted'), isTrue);
      expect(resNotifs.any((n) => n.title == 'New Unit Verification Request'), isFalse);
      expect(resNotifs.any((n) => n.title == 'Tree Request Submitted'), isTrue);
      expect(resNotifs.any((n) => n.title == 'New Tree Registration Request'), isFalse);

      expect(admNotifs.any((n) => n.title == 'New Unit Verification Request'), isTrue);
      expect(admNotifs.any((n) => n.title == 'Unit Application Submitted'), isFalse);
      expect(offNotifs.any((n) => n.title == 'New Tree Registration Request'), isTrue);
    });
  });

  group('Marketplace Security', () {
    test('society admin cannot issue official credits and unverified buyer cannot buy', () async {
      final superAdmin = await repo.upsertUser(
        id: 'super-1',
        name: 'Super',
        emailOrPhone: 'super@test.pk',
        role: UserRole.superAdmin,
      );
      final soc = await repo.createSociety(
        name: 'Green Group',
        city: 'Lahore',
        actorId: superAdmin.id,
      );
      final admin = await repo.upsertUser(
        id: 'adm-1',
        name: 'Admin',
        emailOrPhone: 'adm@test.pk',
        role: UserRole.societyAdmin,
        societyId: soc.id,
      );
      final unverifiedBuyer = await repo.upsertUser(
        id: 'buy-1',
        name: 'Unverified Buyer',
        emailOrPhone: 'buyer@test.pk',
        role: UserRole.carbonCreditBuyer,
        buyerVerified: false,
      );
      final project = await repo.createCarbonProject(
        societyId: soc.id,
        title: 'Urban Canopy',
        vintageYear: 2026,
        estimatedTonnes: 10,
        createdBy: admin.id,
      );

      // Society Admin cannot self-verify & issue official credits
      await expectLater(
        repo.verifyAndIssueCredits(
          projectId: project.id,
          verifierName: 'Self',
          standardName: 'VCS',
          verifiedTonnes: 10,
          actorId: admin.id,
        ),
        throwsStateError,
      );

      // Super Admin records official verification & issuance
      await repo.verifyAndIssueCredits(
        projectId: project.id,
        verifierName: 'Independent VVB',
        standardName: 'Verra VCS',
        verifiedTonnes: 10,
        actorId: superAdmin.id,
      );
      final listing = await repo.createMarketplaceListing(
        projectId: project.id,
        creditsToList: 10,
        pricePerCreditUsd: 15,
        actorId: admin.id,
      );

      // Unverified buyer cannot purchase
      await expectLater(
        repo.purchaseCredits(
          listingId: listing.id,
          buyerId: unverifiedBuyer.id,
          quantity: 2,
        ),
        throwsStateError,
      );
    });
  });
}
