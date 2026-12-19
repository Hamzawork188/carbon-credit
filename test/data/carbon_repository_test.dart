import 'package:carbon_credit/data/local/app_database.dart';
import 'package:carbon_credit/data/repositories/carbon_repository.dart';
import 'package:carbon_credit/data/sync/supabase_sync_service.dart';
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
    'seeds 10 reference species, growth rates, and default settings',
    () async {
      final species = await repo.getSpecies();
      final growthRates = await repo.getGrowthRateMap();
      final params = await repo.getCarbonParameters();

      expect(species.length, 10);
      expect(
        species.map((s) => s.id),
        containsAll(['shisham', 'neem', 'other']),
      );
      expect(growthRates['shisham'], 0.8);
      expect(params.rootShootRatio, 0.26);
      expect(params.carbonFraction, 0.47);
      expect(params.uncertaintyPercent, 20.0);
    },
  );

  test('stores society country, region, district, and city', () async {
    final superAdmin = await repo.upsertUser(
      id: 'society-location-admin',
      name: 'Platform Owner',
      emailOrPhone: 'owner@example.com',
      role: UserRole.superAdmin,
    );
    final society = await repo.createSociety(
      name: 'Lahore Society',
      city: 'Lahore',
      region: 'Punjab',
      district: 'Lahore',
      country: 'Pakistan',
      actorId: superAdmin.id,
    );

    expect(society.country, 'Pakistan');
    expect(society.region, 'Punjab');
    expect(society.district, 'Lahore');
    expect(society.city, 'Lahore');
  });

  test(
    'getHouseById is nullable for requests synced before their house',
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
        actorId: superAdmin.id,
      );
      final house = await repo.createHouse(
        societyId: society.id,
        houseNo: '12',
        block: 'A',
        ownerName: 'Ayesha',
        userId: superAdmin.id,
      );

      final found = await repo.getHouseById(house.id);
      expect(found?.houseNo, '12');
      expect(found?.block, 'A');

      // A cloud-synced request may reference a house this device has not pulled
      // yet; the officer review dialog must still open.
      expect(await repo.getHouseById('missing-house-id'), isNull);
      await expectLater(
        repo.getHouseSummary('missing-house-id'),
        throwsA(anything),
      );
    },
  );

  test(
    'rolls up alive trees to house and society totals and excludes dead/deleted/flagged',
    () async {
      final superAdmin = await repo.upsertUser(
        id: 'sa1',
        name: 'Platform Owner',
        emailOrPhone: 'owner@example.com',
        role: UserRole.superAdmin,
      );
      final user = await repo.upsertUser(
        id: 'u1',
        name: 'Ayesha',
        emailOrPhone: 'ayesha@example.com',
        role: UserRole.societyAdmin,
        societyId: null,
      );
      final society = await repo.createSociety(
        name: 'Green Haven',
        city: 'Lahore',
        inviteCode: 'GH2026',
        actorId: superAdmin.id,
      );
      final officer = await repo.upsertUser(
        id: 'officer1',
        name: 'Field Officer',
        emailOrPhone: 'officer@example.com',
        role: UserRole.environmentalOfficer,
        societyId: society.id,
      );
      final reviewingOfficer = await repo.upsertUser(
        id: 'officer2',
        name: 'Reviewing Officer',
        emailOrPhone: 'officer2@example.com',
        role: UserRole.environmentalOfficer,
        societyId: society.id,
      );

      final foundSociety = await repo.findSocietyByInviteCode('gh2026');
      expect(foundSociety?.id, society.id);

      final house1 = await repo.createHouse(
        societyId: society.id,
        houseNo: '10',
        block: 'A',
        ownerName: 'Ayesha',
        verificationStatus: HouseVerificationStatus.approved,
        userId: superAdmin.id,
        linkCreator: false,
      );
      final house2 = await repo.createHouse(
        societyId: society.id,
        houseNo: '11',
        block: 'A',
        ownerName: 'Bilal',
        verificationStatus: HouseVerificationStatus.approved,
        userId: superAdmin.id,
        linkCreator: false,
      );

      // Tree 1: Alive, measured twice 365 days apart
      final t1 = await repo.addTree(
        houseId: house1.id,
        speciesId: 'other', // rho 0.60
        label: 'T1',
        createdBy: officer.id,
        fromApprovedRequest: true,
      );
      final m1Old = await repo.addMeasurement(
        treeId: t1.id,
        measuredAt: DateTime(2025, 1, 1),
        circumferenceCm: 80.0,
        heightM: 10.0,
        photoUrl: 'test://photo.jpg',
        createdBy: officer.id,
      );
      final m1Latest = await repo.addMeasurement(
        treeId: t1.id,
        measuredAt: DateTime(2026, 1, 1),
        circumferenceCm: 94.25,
        heightM: 12.0,
        photoUrl: 'test://photo.jpg',
        createdBy: officer.id,
      );
      // Add a flagged measurement that should NOT drive totals
      final m1Flagged = await repo.addMeasurement(
        treeId: t1.id,
        measuredAt: DateTime(2026, 2, 1),
        circumferenceCm: 400.0,
        heightM: 50.0,
        photoUrl: 'test://photo.jpg',
        createdBy: officer.id,
      );
      await repo.updateMeasurementFlag(
        measurementId: m1Flagged.id,
        flag: MeasurementFlag.flagged,
        reason: 'Implausible spike',
        actorId: reviewingOfficer.id,
      );

      // Tree 2: Dead tree (should be excluded from stock & flux)
      final t2 = await repo.addTree(
        houseId: house1.id,
        speciesId: 'neem',
        label: 'T2-Dead',
        status: TreeStatus.dead,
        createdBy: officer.id,
        fromApprovedRequest: true,
      );
      await repo.addMeasurement(
        treeId: t2.id,
        measuredAt: DateTime(2026, 1, 1),
        circumferenceCm: 60.0,
        heightM: 8.0,
        photoUrl: 'test://photo.jpg',
        createdBy: officer.id,
      );

      // Tree 3: Soft-deleted tree (should be excluded)
      final t3 = await repo.addTree(
        houseId: house1.id,
        speciesId: 'shisham',
        label: 'T3-Deleted',
        createdBy: officer.id,
        fromApprovedRequest: true,
      );
      await repo.addMeasurement(
        treeId: t3.id,
        measuredAt: DateTime(2026, 1, 1),
        circumferenceCm: 70.0,
        heightM: 9.0,
        photoUrl: 'test://photo.jpg',
        createdBy: officer.id,
      );
      await repo.softDeleteTree(
        treeId: t3.id,
        actorId: user.id,
        reason: 'Test removal',
      );

      // Tree 4 in House 2: Alive, single measurement (modelled flux)
      final t4 = await repo.addTree(
        houseId: house2.id,
        speciesId: 'shisham',
        label: 'T4',
        createdBy: officer.id,
        fromApprovedRequest: true,
      );
      final m4 = await repo.addMeasurement(
        treeId: t4.id,
        measuredAt: DateTime(2026, 1, 1),
        circumferenceCm: 94.25,
        heightM: 12.0,
        photoUrl: 'test://photo.jpg',
        createdBy: officer.id,
      );

      final house1Summary = await repo.getHouseSummary(house1.id);
      final house2Summary = await repo.getHouseSummary(house2.id);
      final societySummary = await repo.getSocietySummary(society.id);

      expect(house1Summary.aliveTreeCount, 1);
      expect(house1Summary.stockCo2eKg, closeTo(m1Latest.co2eKg, 1e-6));
      expect(house1Summary.hasModelledFlux, isFalse);
      expect(
        house1Summary.annualCaptureKg,
        closeTo((m1Latest.co2eKg - m1Old.co2eKg) * (365.25 / 365.0), 0.1),
      );

      expect(house2Summary.aliveTreeCount, 1);
      expect(house2Summary.stockCo2eKg, closeTo(m4.co2eKg, 1e-6));
      expect(house2Summary.hasModelledFlux, isTrue);

      // Society sum == sum of houses
      expect(societySummary.houseCount, 2);
      expect(societySummary.aliveTreeCount, 2);
      expect(
        societySummary.stockCo2eKg,
        closeTo(house1Summary.stockCo2eKg + house2Summary.stockCo2eKg, 1e-6),
      );
      expect(societySummary.flaggedMeasurementsCount, 1);

      // Report generation (PDF + CSV)
      const reportService = ReportService();
      final pdfBytes = await reportService.buildSocietyPdf(societySummary);
      final housePdfBytes = await reportService.buildHousePdf(
        house1Summary,
        societySummary.name,
      );
      final csv = reportService.buildSocietyCsv(societySummary);

      expect(pdfBytes.length, greaterThan(500));
      expect(housePdfBytes.length, greaterThan(500));
      expect(csv, contains('Green Haven'));
      expect(csv, contains('T1'));
      expect(csv, contains('T4'));

      // Report recording & unsynced count tracking
      final report = await repo.recordReport(
        scope: 'society',
        scopeId: society.id,
        fileUrl: 'local://green_haven.pdf',
        createdBy: officer.id,
      );
      final reports = await repo.getRecentReports();
      expect(reports.map((r) => r.id), contains(report.id));

      final syncService = SupabaseSyncService(db: db);
      expect(await syncService.countUnsyncedChanges(), greaterThan(0));
      final offlineReport = await syncService.syncAll(societyId: society.id);
      expect(offlineReport.isOnline, isFalse);
    },
  );
}
