import 'package:carbon_credit/domain/models/carbon_calculation.dart';
import 'package:carbon_credit/domain/models/domain_enums.dart';
import 'package:carbon_credit/domain/models/tree_summary.dart';
import 'package:flutter_test/flutter_test.dart';

TreeSummary _tree(String id, DateTime dueAt) => TreeSummary(
  treeId: id,
  houseId: 'house-1',
  societyId: 'society-1',
  speciesId: 'neem',
  speciesName: 'Neem',
  scientificName: 'Azadirachta indica',
  label: id,
  status: TreeStatus.alive,
  isUnsupportedForm: false,
  latestValidMeasurement: MeasurementSummaryItem(
    id: 'measurement-$id',
    treeId: id,
    measuredAt: DateTime.utc(2026, 1, 1),
    circumferenceCm: 94,
    dbhCm: 30,
    heightM: 12,
    method: MeasurementMethod.tape,
    agbKg: 100,
    bgbKg: 26,
    biomassKg: 126,
    carbonKg: 59,
    co2eKg: 216,
    formulaVersion: 'test',
    flag: MeasurementFlag.none,
    status: MeasurementStatus.approved,
  ),
  allMeasurements: const [],
  annualFlux: const FluxCalculationResult(
    annualCo2eKg: 40,
    annualCo2eTonnes: 0.04,
    isModelled: false,
    daysBetweenMeasurements: 365,
  ),
  needsRemeasurement: false,
  hasFlaggedMeasurements: false,
  lastMeasuredAt: DateTime.utc(2026, 9, 17),
  nextDueAt: dueAt,
);

void main() {
  test('an expired measurement locks the tree and excludes all carbon', () {
    final expired = _tree(
      'expired',
      DateTime.now().toUtc().subtract(const Duration(seconds: 1)),
    );

    expect(expired.isMeasurementLocked, isTrue);
    expect(expired.stockCo2eKg, 0);
    expect(expired.annualCaptureKg, 0);
    expect(expired.creditableIncreaseKg, 0);
  });

  test('house totals keep valid trees and exclude expired trees', () {
    final now = DateTime.now().toUtc();
    final expired = _tree('expired', now.subtract(const Duration(days: 1)));
    final current = _tree('current', now.add(const Duration(days: 8)));
    final house = HouseSummary(
      houseId: 'house-1',
      societyId: 'society-1',
      houseNo: '14-B',
      block: 'A',
      ownerName: 'Demo',
      aliveTreeCount: 2,
      totalTreeCount: 2,
      stockCo2eKg: 432,
      stockCo2eTonnes: 0.432,
      stockRangeTonnes: CarbonEstimateRange.fromValue(0.432, 20),
      annualCaptureKg: 80,
      annualCaptureTonnes: 0.08,
      trees: [expired, current],
    );

    expect(house.stockCo2eKg, 216);
    expect(house.annualCaptureKg, 40);
  });
}
