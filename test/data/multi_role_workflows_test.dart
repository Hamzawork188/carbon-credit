import 'package:carbon_credit/core/utils/password_hasher.dart';
import 'package:carbon_credit/data/local/app_database.dart';
import 'package:carbon_credit/data/repositories/carbon_repository.dart';
import 'package:carbon_credit/data/repositories/carbon_repository_workflows.dart';
import 'package:carbon_credit/data/seed/demo_seed_service.dart';
import 'package:carbon_credit/domain/models/domain_enums.dart';
import 'package:carbon_credit/features/reports/report_service.dart';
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
    'Workflow 1: Resident registration, Testing Mode Skip CNIC, Admin rejection & approval',
    () async {
      final superAdmin = await repo.upsertUser(
        id: 'sa-wf1',
        name: 'Super Admin',
        emailOrPhone: 'super@wf1.test',
        role: UserRole.superAdmin,
        emailVerified: true,
      );
      final socA = await repo.createSociety(
        name: 'Society Alpha',
        city: 'Lahore',
        inviteCode: 'ALPHA-WF1',
        actorId: superAdmin.id,
      );
      final socAdmin = await repo.createStaffAccountBySuperAdmin(
        actorId: superAdmin.id,
        name: 'Alpha Admin',
        email: 'admin@alpha.test',
        username: 'alphaadmin',
        initialPassword: 'AlphaAdmin@123',
        role: UserRole.societyAdmin,
        societyId: socA.id,
      );

      // Public self-registration rejects Society Admin / Environmental Officer
      await expectLater(
        repo.registerPublicUserAccount(
          name: 'Rogue Admin',
          email: 'rogue@alpha.test',
          role: UserRole.societyAdmin,
        ),
        throwsStateError,
      );
      await expectLater(
        repo.registerPublicUserAccount(
          name: 'Rogue Officer',
          email: 'rogue2@alpha.test',
          role: UserRole.environmentalOfficer,
        ),
        throwsStateError,
      );

      // Resident registers publicly with Testing Mode
      final resident = await repo.registerPublicUserAccount(
        name: 'Resident Fatima',
        email: 'fatima@alpha.test',
        phone: '+923001112233',
        role: UserRole.resident,
        testingIdentityUnverified: true,
      );
      await repo.joinSociety(userId: resident.id, societyId: socA.id);

      final house = await repo.createHouse(
        societyId: socA.id,
        houseNo: '99-C',
        block: 'Block D',
        streetNo: 'Street 4',
        propertyAddress: 'Plot 99-C, Block D',
        ownerName: resident.name,
        ownershipStatus: PropertyOwnershipStatus.owner,
        verificationStatus: HouseVerificationStatus.pending,
        testingIdentitySkipped: true,
        userId: resident.id,
      );
      expect(house.verificationStatus, HouseVerificationStatus.pending.dbValue);
      expect(house.testingIdentitySkipped, isTrue);

      // Admin rejects with reason -> Resident sees notification & resubmits -> Admin approves
      await repo.reviewHouseVerification(
        houseId: house.id,
        status: HouseVerificationStatus.rejected,
        rejectionReason: 'Please include street number detail',
        reviewerId: socAdmin.id,
      );
      await repo.resubmitHouseVerification(
        houseId: house.id,
        houseNo: '99-C',
        block: 'Block D',
        streetNo: 'Street 4B',
        propertyAddress: 'Plot 99-C, Street 4B, Block D',
        ownershipStatus: PropertyOwnershipStatus.owner,
        testingIdentitySkipped: true,
        residentId: resident.id,
      );
      await repo.reviewHouseVerification(
        houseId: house.id,
        status: HouseVerificationStatus.approved,
        reviewerId: socAdmin.id,
      );

      final summary = await repo.getHouseSummary(house.id);
      expect(summary.verificationStatus, HouseVerificationStatus.approved);

      final notifs = await repo.getNotifications(userId: resident.id);
      expect(notifs.any((n) => n.title.contains('Approved')), isTrue);
    },
  );

  test(
    'Workflow 2 & 3: Tree registration, Officer inspection, Monitoring & Resident locks',
    () async {
      final superAdmin = await repo.upsertUser(
        id: 'super-1',
        name: 'Super Admin',
        emailOrPhone: 'super@platform.org',
        role: UserRole.superAdmin,
        emailVerified: true,
      );
      final societyA = await repo.createSociety(
        name: 'Society Alpha',
        city: 'Islamabad',
        inviteCode: 'ALPHA1',
        actorId: superAdmin.id,
      );
      final admin = await repo.createStaffAccountBySuperAdmin(
        actorId: superAdmin.id,
        name: 'Society Admin A',
        email: 'admin@societya.pk',
        username: 'alphaadmin',
        initialPassword: 'AlphaAdmin@123',
        role: UserRole.societyAdmin,
        societyId: societyA.id,
      );
      final officer = await repo.createStaffAccountBySuperAdmin(
        actorId: superAdmin.id,
        name: 'Env Officer',
        email: 'officer@societya.pk',
        username: 'alphasofficer',
        initialPassword: 'AlphaOfficer@123',
        role: UserRole.environmentalOfficer,
        societyId: societyA.id,
      );
      final resident = await repo.registerPublicUserAccount(
        name: 'Resident Ali',
        email: 'ali@societya.pk',
        role: UserRole.resident,
      );
      await repo.joinSociety(userId: resident.id, societyId: societyA.id);

      final house = await repo.createHouse(
        societyId: societyA.id,
        houseNo: '42',
        block: 'F-8',
        ownerName: resident.name,
        userId: resident.id,
      );
      await repo.reviewHouseVerification(
        houseId: house.id,
        status: HouseVerificationStatus.approved,
        reviewerId: admin.id,
      );

      // Resident submits tree registration request
      final request = await repo.submitTreeRequest(
        societyId: societyA.id,
        houseId: house.id,
        requestedBy: resident.id,
        speciesId: 'neem',
        label: 'Courtyard Neem',
        estimatedCircumferenceCm: 65.0,
        estimatedHeightM: 7.5,
        photoUrl: 'test/photo.jpg',
      );
      expect(request.status, TreeRequestStatus.pending.dbValue);

      // Resident cannot approve their own request
      await expectLater(
        repo.reviewTreeRequest(
          requestId: request.id,
          status: TreeRequestStatus.approved,
          reviewerId: resident.id,
        ),
        throwsStateError,
      );

      // Environmental Officer approves -> creates verified tree + measurement + calculation
      final reviewed = await repo.reviewTreeRequest(
        requestId: request.id,
        status: TreeRequestStatus.approved,
        officerNotes: 'Verified in field inspection',
        verifiedCircumferenceCm: 66.0,
        verifiedHeightM: 8.0,
        reviewerId: officer.id,
      );
      expect(reviewed.status, TreeRequestStatus.approved.dbValue);
      final tree = (await repo.getTree(reviewed.approvedTreeId!))!;
      expect(tree.verificationStatus, TreeVerificationStatus.verified.dbValue);

      // Once approved the request disappears from both the officer review queue
      // and the resident's pending section. Retrying from a stale screen returns
      // the existing tree and must not create a duplicate.
      expect(
        (await repo.getTreeRequests(
          societyId: societyA.id,
        )).any((row) => row.id == request.id),
        isFalse,
      );
      expect(await repo.getTreeRequestsForHouse(house.id), isEmpty);
      final treeCountAfterApproval = (await repo.getSocietyTrees(
        societyA.id,
      )).length;
      final repeatedReview = await repo.reviewTreeRequest(
        requestId: request.id,
        status: TreeRequestStatus.approved,
        reviewerId: officer.id,
      );
      expect(repeatedReview.approvedTreeId, tree.id);
      expect(
        (await repo.getSocietyTrees(societyA.id)).length,
        treeCountAfterApproval,
      );

      // Resident blocked from editing verified tree metadata or verified measurements
      await expectLater(
        repo.updateTree(
          treeId: tree.id,
          speciesId: 'shisham',
          actorId: resident.id,
        ),
        throwsStateError,
      );
      await expectLater(
        repo.addMeasurement(
          treeId: tree.id,
          measuredAt: DateTime.now(),
          circumferenceCm: 99.0,
          heightM: 12.0,
          verifiedBy: resident.id,
          createdBy: resident.id,
        ),
        throwsStateError,
      );

      // Workflow 3: Officer inspects and logs subsequent growth measurement -> stock recalculates
      final beforeSummary = await repo.getTreeSummary(tree.id);
      await repo.recordTreeInspection(
        treeId: tree.id,
        societyId: societyA.id,
        inspectorId: officer.id,
        healthStatus: TreeHealthStatus.healthy,
        inspectedAt: DateTime.now().toUtc().add(const Duration(days: 365)),
        observedCircumferenceCm: 72.0,
        observedHeightM: 8.6,
        notes: 'Annual monitoring growth confirmed',
      );
      final afterSummary = await repo.getTreeSummary(tree.id);
      expect(afterSummary.stockCo2eKg, greaterThan(beforeSummary.stockCo2eKg));
    },
  );

  test(
    'Workflow 6: Cross-society isolation & super admin permission boundaries',
    () async {
      final superAdmin = await repo.upsertUser(
        id: 'sa-iso',
        name: 'Super Admin',
        emailOrPhone: 'sa@iso.test',
        role: UserRole.superAdmin,
      );
      final socA = await repo.createSociety(
        name: 'Green A',
        city: 'Lahore',
        inviteCode: 'SOC-AAA',
        actorId: superAdmin.id,
      );
      final socB = await repo.createSociety(
        name: 'Green B',
        city: 'Karachi',
        inviteCode: 'SOC-BBB',
        actorId: superAdmin.id,
      );
      final adminA = await repo.createStaffAccountBySuperAdmin(
        actorId: superAdmin.id,
        name: 'Admin A',
        email: 'a@soc.pk',
        username: 'admina',
        initialPassword: 'AdminA@123',
        role: UserRole.societyAdmin,
        societyId: socA.id,
      );
      final adminB = await repo.createStaffAccountBySuperAdmin(
        actorId: superAdmin.id,
        name: 'Admin B',
        email: 'b@soc.pk',
        username: 'adminb',
        initialPassword: 'AdminB@123',
        role: UserRole.societyAdmin,
        societyId: socB.id,
      );

      // Non-Super-Admin cannot create Environmental Officers or Society Admins
      await expectLater(
        repo.createStaffAccountBySuperAdmin(
          actorId: adminA.id,
          name: 'Unauthorized Officer',
          email: 'unauth@soc.pk',
          username: 'unauthofficer',
          initialPassword: 'Unauth@123',
          role: UserRole.environmentalOfficer,
          societyId: socA.id,
        ),
        throwsStateError,
      );

      final houseB = await repo.createHouse(
        societyId: socB.id,
        houseNo: 'B-10',
        ownerName: 'Owner B',
        verificationStatus: HouseVerificationStatus.pending,
        userId: adminB.id,
      );

      // Society Admin A cannot verify a house belonging to Society B
      await expectLater(
        repo.reviewHouseVerification(
          houseId: houseB.id,
          status: HouseVerificationStatus.approved,
          reviewerId: adminA.id,
        ),
        throwsStateError,
      );

      await repo.createSocietyArea(
        societyId: socA.id,
        name: 'Park A',
        actorId: adminA.id,
      );
      await repo.createSocietyArea(
        societyId: socB.id,
        name: 'Park B',
        actorId: adminB.id,
      );
      await repo.addEmissionRecord(
        societyId: socA.id,
        periodYear: 2026,
        periodMonth: 1,
        category: EmissionCategory.electricity,
        activityAmount: 1000,
        emissionFactor: 0.5,
        recordedBy: adminA.id,
      );

      expect((await repo.getSocietyAreas(socA.id)).map((a) => a.name), [
        'Park A',
      ]);
      expect((await repo.getSocietyAreas(socB.id)).map((a) => a.name), [
        'Park B',
      ]);
      expect(await repo.getEmissionRecords(socB.id), isEmpty);
    },
  );

  test(
    'Workflow 4 & 5: 11-stage project, simulated payments, anti-double-sale & Excel/PDF',
    () async {
      final superAdmin = await repo.upsertUser(
        id: 'sa-1',
        name: 'Platform Admin',
        emailOrPhone: 'sa@platform.org',
        role: UserRole.superAdmin,
        emailVerified: true,
      );
      final verifiedBuyer = await repo.registerPublicUserAccount(
        name: 'Verified Corp',
        email: 'esg@corp.com',
        role: UserRole.carbonCreditBuyer,
        buyerType: BuyerType.company,
        organizationName: 'GreenCorp Ltd',
        country: 'Pakistan',
        address: 'Commercial Ave',
        contactPerson: 'Ali',
      );
      await repo.updateUserStatusAndRole(
        userId: verifiedBuyer.id,
        buyerVerified: true,
        actorId: superAdmin.id,
      );

      final society = await repo.createSociety(
        name: 'Eco Village',
        city: 'Lahore',
        inviteCode: 'ECO2026',
        actorId: superAdmin.id,
      );
      final project = await repo.createCarbonProject(
        societyId: society.id,
        title: '[DEMO DATA] Eco Village Canopy Phase 1',
        vintageYear: 2026,
        estimatedTonnes: 40.0,
        pricePerCreditUsd: 20.0,
        isDemoData: true,
        createdBy: superAdmin.id,
      );

      // Advance lifecycle stages
      await repo.updateCarbonProjectStatus(
        projectId: project.id,
        status: CarbonProjectStatus.underVerification,
        actorId: superAdmin.id,
      );

      // Unverified project cannot be listed
      await expectLater(
        repo.createMarketplaceListing(
          projectId: project.id,
          creditsToList: 10,
          pricePerCreditUsd: 20,
          actorId: superAdmin.id,
        ),
        throwsStateError,
      );

      await repo.verifyAndIssueCredits(
        projectId: project.id,
        verifierName: 'Demo Audit Body',
        standardName: 'Verra VCS (DEMO)',
        verifiedTonnes: 25.0,
        actorId: superAdmin.id,
      );
      final listing = await repo.createMarketplaceListing(
        projectId: project.id,
        creditsToList: 25.0,
        pricePerCreditUsd: 20.0,
        actorId: superAdmin.id,
      );

      // Simulated payment: failed does not deduct inventory
      await expectLater(
        repo.purchaseCredits(
          listingId: listing.id,
          buyerId: verifiedBuyer.id,
          quantity: 10.0,
          simulatedOutcome: SimulatedPaymentOutcome.failed,
        ),
        throwsStateError,
      );

      // Simulated payment: pending reserves inventory and later confirms
      final pPending = await repo.purchaseCredits(
        listingId: listing.id,
        buyerId: verifiedBuyer.id,
        quantity: 10.0,
        simulatedOutcome: SimulatedPaymentOutcome.pending,
      );
      expect(pPending.status, PurchaseStatus.requested.dbValue);
      final pPaid = await repo.confirmPendingPurchase(
        purchaseId: pPending.id,
        actorId: superAdmin.id,
      );
      expect(pPaid.status, PurchaseStatus.paid.dbValue);

      // Remaining credits = 15; purchasing 20 must fail (anti-double-sale)
      await expectLater(
        repo.purchaseCredits(
          listingId: listing.id,
          buyerId: verifiedBuyer.id,
          quantity: 20.0,
        ),
        throwsStateError,
      );

      // Retire credits & verify Excel + Invoice PDF
      final retirement = await repo.retirePurchasedCredits(
        purchaseId: pPaid.id,
        buyerId: verifiedBuyer.id,
        beneficiary: 'GreenCorp Ltd',
        reason: '2026 Voluntary Offset',
      );
      expect(retirement.certificateCode, startsWith('RET-'));

      final summary = await repo.getSocietySummary(society.id);
      const reportService = ReportService();
      final xls = reportService.buildSocietyExcelXml(summary);
      final invoicePdf = await reportService.buildPurchaseInvoicePdf(
        purchase: pPaid,
        projectTitle: project.title,
        societyName: society.name,
      );
      expect(xls, contains('<Workbook'));
      expect(invoicePdf.length, greaterThan(400));
    },
  );

  test(
    'DemoSeedService populates 3 societies, 51 users, 31 houses, and 105 calculated trees',
    () async {
      final summary = await DemoSeedService(
        db,
      ).seedAll(allowWhenDisabled: true);
      expect(summary.societiesCount, 3);
      expect(summary.usersCount, 51);
      expect(summary.housesCount, 31);
      expect(summary.treesCount, 105);
      expect(summary.projectsCount, 6);

      final superAdmin = await repo.getUserByEmailOrPhone(
        'superadmin@carbonplatform.test',
      );
      expect(superAdmin, isNotNull);
      expect(superAdmin!.role, UserRole.superAdmin.dbValue);

      final socSummary = await repo.getSocietySummary('seed-soc-lahore');
      expect(socSummary.aliveTreeCount, greaterThan(25));
      expect(socSummary.stockCo2eKg, greaterThan(500.0));
      expect(socSummary.annualEmissionsKg, greaterThan(1000.0));
    },
  );

  test('Five primary demo accounts accept their exact passwords', () async {
    await DemoSeedService(db).seedAll(allowWhenDisabled: true);
    const accounts = {
      'superadmin@carbonplatform.test': 'superadmin@123',
      'admin@carbonplatform.test': 'admin@123',
      'officer@carbonplatform.test': 'officer@123',
      'resident@carbonplatform.test': 'resident@123',
      'buyer@carbonplatform.test': 'buyer@123',
    };

    for (final entry in accounts.entries) {
      final user = await repo.getUserByEmailOrPhone(entry.key);
      expect(user, isNotNull, reason: entry.key);
      expect(user!.passwordHash, isNotEmpty, reason: entry.key);
      expect(
        PasswordHasher.verify(entry.value, user.passwordHash),
        isTrue,
        reason: entry.key,
      );
    }
  });
}
