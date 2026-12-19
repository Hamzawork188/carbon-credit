import 'dart:math' as math;

import 'package:carbon_credit/domain/models/domain_enums.dart';
import 'package:carbon_credit/domain/models/tree_summary.dart';
import 'package:carbon_credit/domain/services/carbon_calculator.dart';
import 'package:carbon_credit/domain/services/tree_carbon_rules.dart';
import 'package:flutter_test/flutter_test.dart';

MeasurementSummaryItem _m({
  required String id,
  required DateTime measuredAt,
  required double dbhCm,
  required double heightM,
  required double co2eKg,
  MeasurementStatus status = MeasurementStatus.approved,
  MeasurementFlag? flag,
}) {
  return MeasurementSummaryItem(
    id: id,
    treeId: 'tree-1',
    measuredAt: measuredAt,
    circumferenceCm: dbhCm * 3.1416,
    dbhCm: dbhCm,
    heightM: heightM,
    method: MeasurementMethod.tape,
    agbKg: co2eKg / 3.0,
    bgbKg: co2eKg / 12.0,
    biomassKg: co2eKg / 2.5,
    carbonKg: co2eKg / 3.6667,
    co2eKg: co2eKg,
    formulaVersion: 'chave_2014_v1',
    flag: flag ?? status.flag,
    status: status,
    photoUrl: 'test://photo.jpg',
  );
}

void main() {
  group('Chave 2014 formula (spec values)', () {
    test('AGB, total biomass, carbon and CO2e match the documented equation', () {
      final result = const CarbonCalculator().calculateFromCircumference(
        circumferenceCm: 94.25,
        heightM: 12.0,
        woodDensityGPerCm3: 0.60,
      );

      final dbh = 94.25 / math.pi;
      final expectedAgb =
          0.0673 * math.pow(0.60 * dbh * dbh * 12.0, 0.976).toDouble();
      final expectedTotal = expectedAgb * 1.26;
      final expectedCarbon = expectedTotal * 0.47;
      final expectedCo2e = expectedCarbon * 44.0 / 12.0;

      expect(expectedAgb, closeTo(353.29, 0.01));
      expect(result.agbKg, closeTo(expectedAgb, 0.01));
      expect(result.totalBiomassKg, closeTo(expectedTotal, 0.01));
      expect(result.bgbKg, closeTo(expectedAgb * 0.26, 0.01));
      expect(result.carbonKg, closeTo(expectedCarbon, 0.01));
      expect(result.co2eKg, closeTo(expectedCo2e, 0.01));
    });

    test('girth to DBH conversion uses girth / pi', () {
      expect(
        CarbonCalculator.circumferenceToDbh(94.25),
        closeTo(30.0, 0.01),
      );
    });
  });

  group('TreeCarbonRules.approved only', () {
    final t0 = DateTime.utc(2024, 1, 1);
    final t1 = DateTime.utc(2025, 1, 1);
    final t2 = DateTime.utc(2026, 1, 1);

    test('pending and rejected rows never count', () {
      final items = [
        _m(id: 'a', measuredAt: t0, dbhCm: 20, heightM: 8, co2eKg: 100),
        _m(
          id: 'b',
          measuredAt: t1,
          dbhCm: 25,
          heightM: 9,
          co2eKg: 150,
          status: MeasurementStatus.pending,
        ),
        _m(
          id: 'c',
          measuredAt: t2,
          dbhCm: 30,
          heightM: 10,
          co2eKg: 250,
          status: MeasurementStatus.rejected,
        ),
      ];

      final approved = TreeCarbonRules.approvedOldestFirst(items);
      expect(approved.map((e) => e.id), ['a']);
      expect(TreeCarbonRules.latestApproved(items)?.co2eKg, 100);
      expect(TreeCarbonRules.previousApproved(items), isNull);
    });

    test('increase = current approved - previous approved', () {
      final increase = TreeCarbonRules.increaseSincePreviousApproved(
        currentApprovedCo2eKg: 767.1,
        previousApprovedCo2eKg: 500.0,
      );
      expect(increase, closeTo(267.1, 0.001));
    });

    test('first approved reading increases by the full stock', () {
      expect(
        TreeCarbonRules.increaseSincePreviousApproved(
          currentApprovedCo2eKg: 767.1,
        ),
        closeTo(767.1, 0.001),
      );
    });
  });

  group('TreeCarbonRules.no double counting', () {
    test('credits only growth above the highest already credited', () {
      // Reading 1: 767.1 kg credited in full.
      expect(
        TreeCarbonRules.creditableIncrease(
          currentApprovedCo2eKg: 767.1,
          highestCreditedCo2eKg: 0,
        ),
        closeTo(767.1, 0.001),
      );

      // Same reading re-issued: nothing new.
      expect(
        TreeCarbonRules.creditableIncrease(
          currentApprovedCo2eKg: 767.1,
          highestCreditedCo2eKg: 767.1,
        ),
        0,
      );

      // Growth to 900 kg: only the 132.9 kg increase is new.
      expect(
        TreeCarbonRules.creditableIncrease(
          currentApprovedCo2eKg: 900.0,
          highestCreditedCo2eKg: 767.1,
        ),
        closeTo(132.9, 0.001),
      );

      // A drop below the credited high-water mark can never create credits.
      expect(
        TreeCarbonRules.creditableIncrease(
          currentApprovedCo2eKg: 700.0,
          highestCreditedCo2eKg: 767.1,
        ),
        0,
      );
    });
  });

  group('TreeCarbonRules.drop flagging', () {
    test('detects a lower DBH, height or CO2e', () {
      expect(
        TreeCarbonRules.isValueDrop(
          currentDbhCm: 29,
          currentHeightM: 12,
          currentCo2eKg: 760,
          previousDbhCm: 30,
          previousHeightM: 12,
          previousCo2eKg: 767,
        ),
        isTrue,
      );
      expect(
        TreeCarbonRules.isValueDrop(
          currentDbhCm: 30,
          currentHeightM: 11.5,
          currentCo2eKg: 767,
          previousDbhCm: 30,
          previousHeightM: 12,
          previousCo2eKg: 767,
        ),
        isTrue,
      );
      expect(
        TreeCarbonRules.isValueDrop(
          currentDbhCm: 31,
          currentHeightM: 12.5,
          currentCo2eKg: 800,
          previousDbhCm: 30,
          previousHeightM: 12,
          previousCo2eKg: 767,
        ),
        isFalse,
      );
    });

    test('drop reason names the decreased value', () {
      final reason = TreeCarbonRules.dropReason(
        currentDbhCm: 29,
        currentHeightM: 12,
        currentCo2eKg: 760,
        previousDbhCm: 30,
        previousHeightM: 12,
        previousCo2eKg: 767,
      );
      expect(reason, contains('Value dropped'));
      expect(reason, contains('DBH'));
    });

    test('staff readings auto-approve only when values did not drop', () {
      expect(
        TreeCarbonRules.statusForNewMeasurement(
          submittedByStaff: true,
          hasValueDrop: false,
        ),
        MeasurementStatus.approved,
      );
      expect(
        TreeCarbonRules.statusForNewMeasurement(
          submittedByStaff: true,
          hasValueDrop: true,
        ),
        MeasurementStatus.pending,
      );
      expect(
        TreeCarbonRules.statusForNewMeasurement(
          submittedByStaff: false,
          hasValueDrop: false,
        ),
        MeasurementStatus.pending,
      );
    });
  });
}
