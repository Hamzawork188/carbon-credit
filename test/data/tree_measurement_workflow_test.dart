import 'package:carbon_credit/data/local/app_database.dart';
import 'package:carbon_credit/data/repositories/carbon_repository.dart';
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
      'resident readings stay pending, approved readings drive totals, '
      'and credits never double count', () async {
    final superAdmin = await repo.upsertUser(
      id: 'sa-tree',
      name: 'Super Admin',
      emailOrPhone: 'sa-tree@test.dev',
      role: UserRole.superAdmin,
    );
    final society = await repo.createSociety(
      name: 'Tree Test Society',
      city: 'Lahore',
      inviteCode: 'TREE-TEST',
      actorId: superAdmin.id,
    );
    final officer = await repo.upsertUser(
      id: 'officer-tree',
      name: 'Officer',
      emailOrPhone: 'officer-tree@test.dev',
      role: UserRole.environmentalOfficer,
      societyId: society.id,
    );
    final resident = await repo.upsertUser(
      id: 'resident-tree',
      name: 'Resident',
      emailOrPhone: 'resident-tree@test.dev',
      role: UserRole.resident,
      societyId: society.id,
    );
    final house = await repo.createHouse(
      societyId: society.id,
      houseNo: '7',
      block: 'B',
      ownerName: 'Resident',
      verificationStatus: HouseVerificationStatus.approved,
      userId: resident.id,
    );
    await repo.linkUserToHouse(houseId: house.id, userId: resident.id);

    final tree = await repo.addTree(
      houseId: house.id,
      speciesId: 'other',
      label: 'Tree 7',
      createdBy: officer.id,
      fromApprovedRequest: true,
    );

    // 1. Resident submission is pending with a mandatory photo.
    final first = await repo.addMeasurement(
      treeId: tree.id,
      measuredAt: DateTime.utc(2025, 1, 1),
      circumferenceCm: 94.25,
      heightM: 12.0,
      photoUrl: 'test://first.jpg',
      createdBy: resident.id,
    );
    expect(first.status, MeasurementStatus.pending.dbValue);
    expect(first.submittedBy, resident.id);
    expect(first.verifiedBy, isNull);

    var summary = await repo.getTreeSummary(tree.id);
    expect(summary.stockCo2eKg, 0);
    expect(summary.pendingMeasurementsCount, 1);

    // Missing photo is rejected before insert.
    await expectLater(
      repo.addMeasurement(
        treeId: tree.id,
        measuredAt: DateTime.utc(2025, 1, 2),
        circumferenceCm: 95,
        heightM: 12,
        createdBy: resident.id,
      ),
      throwsStateError,
    );

    // 2. Officer approval makes it count.
    await repo.reviewMeasurement(
      measurementId: first.id,
      status: MeasurementStatus.approved,
      actorId: officer.id,
    );
    summary = await repo.getTreeSummary(tree.id);
    expect(summary.stockCo2eKg, closeTo(first.co2eKg, 1e-6));
    expect(summary.pendingMeasurementsCount, 0);
    expect(summary.latestValidMeasurement?.id, first.id);

    // 3. First credit issuance = full stock; a repeat issues nothing.
    final credit1 = await repo.issueTreeCredits(
      treeId: tree.id,
      actorId: officer.id,
    );
    expect(credit1.issuedCo2eKg, closeTo(first.co2eKg, 1e-6));
    expect(
      await repo.getHighestCreditedCo2eKg(tree.id),
      closeTo(first.co2eKg, 1e-6),
    );
    final repeat = await repo.issueTreeCredits(
      treeId: tree.id,
      actorId: officer.id,
    );
    expect(repeat.issuedCo2eKg, 0);

    // 4. A higher pending reading does not affect totals until approved.
    final second = await repo.addMeasurement(
      treeId: tree.id,
      measuredAt: DateTime.utc(2026, 1, 1),
      circumferenceCm: 110,
      heightM: 13.5,
      photoUrl: 'test://second.jpg',
      createdBy: resident.id,
    );
    expect(second.status, MeasurementStatus.pending.dbValue);
    summary = await repo.getTreeSummary(tree.id);
    expect(summary.stockCo2eKg, closeTo(first.co2eKg, 1e-6));
    expect(summary.pendingMeasurementsCount, 1);

    await repo.reviewMeasurement(
      measurementId: second.id,
      status: MeasurementStatus.approved,
      actorId: officer.id,
    );
    summary = await repo.getTreeSummary(tree.id);
    expect(summary.stockCo2eKg, closeTo(second.co2eKg, 1e-6));
    expect(
      summary.changeSinceLastReadingKg,
      closeTo(second.co2eKg - first.co2eKg, 1e-6),
    );

    // 5. Only growth above the highest credited value is issued.
    final credit2 = await repo.issueTreeCredits(
      treeId: tree.id,
      actorId: officer.id,
    );
    expect(
      credit2.issuedCo2eKg,
      closeTo(second.co2eKg - first.co2eKg, 1e-6),
    );

    // 6. A drop is forced to pending and flagged for the officer.
    final dropped = await repo.addMeasurement(
      treeId: tree.id,
      measuredAt: DateTime.utc(2026, 6, 1),
      circumferenceCm: 95,
      heightM: 12.0,
      photoUrl: 'test://dropped.jpg',
      createdBy: resident.id,
    );
    expect(dropped.status, MeasurementStatus.pending.dbValue);
    expect(dropped.flagReason, contains('Value dropped'));
    summary = await repo.getTreeSummary(tree.id);
    expect(summary.stockCo2eKg, closeTo(second.co2eKg, 1e-6));

    // Rejection keeps history but never counts.
    await repo.reviewMeasurement(
      measurementId: dropped.id,
      status: MeasurementStatus.rejected,
      actorId: officer.id,
      reason: 'Girth decreased without a documented cause',
    );
    summary = await repo.getTreeSummary(tree.id);
    expect(summary.stockCo2eKg, closeTo(second.co2eKg, 1e-6));
    expect(
      summary.allMeasurements
          .firstWhere((m) => m.id == dropped.id)
          .status,
      MeasurementStatus.rejected,
    );
  });
}
