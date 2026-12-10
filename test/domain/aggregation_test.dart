import 'package:carbon_credit/domain/aggregation.dart';
import 'package:carbon_credit/domain/models/carbon_calculation.dart';
import 'package:carbon_credit/domain/models/domain_enums.dart';
import 'package:carbon_credit/domain/models/tree_summary.dart';
import 'package:carbon_credit/domain/services/pool_location_filter.dart';
import 'package:flutter_test/flutter_test.dart';

TreeSummary _makeTree({
  required String id,
  required String houseId,
  required TreeStatus status,
  required double co2eKg,
  required double annualCo2eKg,
  bool isModelled = false,
}) {
  return TreeSummary(
    treeId: id,
    houseId: houseId,
    speciesId: 'neem',
    speciesName: 'Neem',
    scientificName: 'Azadirachta indica',
    label: 'Tree $id',
    status: status,
    isUnsupportedForm: false,
    latestValidMeasurement: MeasurementSummaryItem(
      id: 'm-$id',
      treeId: id,
      measuredAt: DateTime.utc(2026, 1, 1),
      circumferenceCm: 94.25,
      dbhCm: 30.0,
      heightM: 12.0,
      method: MeasurementMethod.tape,
      agbKg: 100.0,
      bgbKg: 24.0,
      biomassKg: 124.0,
      carbonKg: 58.28,
      co2eKg: co2eKg,
      formulaVersion: 'chave_2014_v1',
      flag: MeasurementFlag.none,
    ),
    allMeasurements: const [],
    annualFlux: FluxCalculationResult(
      annualCo2eKg: annualCo2eKg,
      annualCo2eTonnes: annualCo2eKg / 1000.0,
      isModelled: isModelled,
      daysBetweenMeasurements: isModelled ? null : 365,
    ),
    needsRemeasurement: false,
    hasFlaggedMeasurements: false,
  );
}

void main() {
  const params = CarbonParameters(
    uncertaintyPercent: 20.0,
    bufferPercent: 20.0,
  );

  group('CarbonAggregation', () {
    test('aggregateUnit sums alive trees, supports home/factory types, and estimates credits with buffer', () {
      final t1 = _makeTree(
        id: 't1',
        houseId: 'u1',
        status: TreeStatus.alive,
        co2eKg: 1200.0,
        annualCo2eKg: 500.0,
      );
      final t2 = _makeTree(
        id: 't2',
        houseId: 'u1',
        status: TreeStatus.dead,
        co2eKg: 999.0,
        annualCo2eKg: 999.0,
      );
      final t3 = _makeTree(
        id: 't3',
        houseId: 'u1',
        status: TreeStatus.alive,
        co2eKg: 800.0,
        annualCo2eKg: 500.0,
        isModelled: true,
      );

      final unit = CarbonAggregation.aggregateUnit(
        houseId: 'u1',
        societyId: 'g1',
        houseNo: 'F-12',
        ownerName: 'Acme Textile',
        type: UnitType.factory,
        trees: [t1, t2, t3],
        parameters: params,
      );

      expect(unit.type, UnitType.factory);
      expect(unit.displayName, 'Factory F-12');
      expect(unit.aliveTreeCount, 2);
      expect(unit.totalTreeCount, 3);
      expect(unit.stockCo2eKg, closeTo(2000.0, 1e-6));
      expect(unit.stockCo2eTonnes, closeTo(2.0, 1e-6));
      expect(unit.annualCaptureKg, closeTo(1000.0, 1e-6));
      expect(unit.annualCaptureTonnes, closeTo(1.0, 1e-6));
      expect(unit.hasModelledFlux, isTrue);

      // 1.0 tCO2e/yr * (1 - 0.20) = 0.80 credits, range ±20% -> [0.64, 0.96]
      expect(unit.creditEstimate, isNotNull);
      expect(unit.creditEstimate!.estimatedCredits, closeTo(0.8, 1e-6));
      expect(unit.creditEstimate!.creditsRange.min, closeTo(0.64, 1e-6));
      expect(unit.creditEstimate!.creditsRange.max, closeTo(0.96, 1e-6));
    });

    test('aggregateGroup sums units and alive public trees and applies buffer rule', () {
      final unitHome = CarbonAggregation.aggregateUnit(
        houseId: 'u1',
        societyId: 'g1',
        houseNo: '14-B',
        ownerName: 'Ali',
        type: UnitType.home,
        trees: [
          _makeTree(
            id: 't1',
            houseId: 'u1',
            status: TreeStatus.alive,
            co2eKg: 1000.0,
            annualCo2eKg: 400.0,
          ),
        ],
        parameters: params,
      );
      final unitFactory = CarbonAggregation.aggregateUnit(
        houseId: 'u2',
        societyId: 'g1',
        houseNo: 'F-1',
        ownerName: 'Mill',
        type: UnitType.factory,
        trees: [
          _makeTree(
            id: 't2',
            houseId: 'u2',
            status: TreeStatus.alive,
            co2eKg: 3000.0,
            annualCo2eKg: 600.0,
          ),
        ],
        parameters: params,
      );
      final publicAlive = _makeTree(
        id: 'p1',
        houseId: '',
        status: TreeStatus.alive,
        co2eKg: 1000.0,
        annualCo2eKg: 1000.0,
      );
      final publicRemoved = _makeTree(
        id: 'p2',
        houseId: '',
        status: TreeStatus.removed,
        co2eKg: 5000.0,
        annualCo2eKg: 5000.0,
      );

      final group = CarbonAggregation.aggregateGroup(
        societyId: 'g1',
        name: 'Green Estate',
        city: 'Lahore',
        country: 'Pakistan',
        inviteCode: 'GE-1',
        poolId: 'pool-1',
        units: [unitHome, unitFactory],
        publicTrees: [publicAlive, publicRemoved],
        parameters: params,
      );

      expect(group.poolId, 'pool-1');
      expect(group.houseCount, 2);
      expect(group.aliveTreeCount, 3);
      expect(group.stockCo2eKg, closeTo(5000.0, 1e-6));
      expect(group.annualCaptureKg, closeTo(2000.0, 1e-6));
      expect(group.annualCaptureTonnes, closeTo(2.0, 1e-6));
      expect(group.creditEstimate.estimatedCredits, closeTo(1.6, 1e-6));
      expect(group.creditEstimate.creditsRange.min, closeTo(1.28, 1e-6));
      expect(group.creditEstimate.creditsRange.max, closeTo(1.92, 1e-6));
      expect(group.topHouses.first.houseId, 'u2');
    });

    test('aggregatePool sums groups and applies identical credit buffer rule', () {
      final g1 = CarbonAggregation.aggregateGroup(
        societyId: 'g1',
        name: 'Estate A',
        city: 'Lahore',
        country: 'Pakistan',
        inviteCode: 'A1',
        poolId: 'pool-1',
        units: [
          CarbonAggregation.aggregateUnit(
            houseId: 'u1',
            societyId: 'g1',
            houseNo: '1',
            ownerName: 'Owner 1',
            trees: [
              _makeTree(
                id: 't1',
                houseId: 'u1',
                status: TreeStatus.alive,
                co2eKg: 1500.0,
                annualCo2eKg: 500.0,
              ),
            ],
            parameters: params,
          ),
        ],
        parameters: params,
      );

      final g2 = CarbonAggregation.aggregateGroup(
        societyId: 'g2',
        name: 'Estate B',
        city: 'Karachi',
        country: 'Pakistan',
        inviteCode: 'B1',
        poolId: 'pool-1',
        units: [
          CarbonAggregation.aggregateUnit(
            houseId: 'u2',
            societyId: 'g2',
            houseNo: '2',
            ownerName: 'Owner 2',
            type: UnitType.factory,
            trees: [
              _makeTree(
                id: 't2',
                houseId: 'u2',
                status: TreeStatus.alive,
                co2eKg: 2500.0,
                annualCo2eKg: 1500.0,
              ),
            ],
            parameters: params,
          ),
          CarbonAggregation.aggregateUnit(
            houseId: 'u3',
            societyId: 'g2',
            houseNo: '3',
            ownerName: 'Owner 3',
            trees: const [],
            parameters: params,
          ),
        ],
        parameters: params,
      );

      final pool = CarbonAggregation.aggregatePool(
        poolId: 'pool-1',
        name: 'Pakistan Urban Pool',
        region: 'National',
        country: 'Pakistan',
        groups: [g1, g2],
        parameters: params,
      );

      expect(pool.groupCount, 2);
      expect(pool.unitCount, 3);
      expect(pool.aliveTreeCount, 2);
      expect(pool.stockCo2eKg, closeTo(4000.0, 1e-6));
      expect(pool.stockCo2eTonnes, closeTo(4.0, 1e-6));
      expect(pool.annualCaptureKg, closeTo(2000.0, 1e-6));
      expect(pool.annualCaptureTonnes, closeTo(2.0, 1e-6));
      expect(pool.creditEstimate.estimatedCredits, closeTo(1.6, 1e-6));
      expect(pool.creditEstimate.creditsRange.min, closeTo(1.28, 1e-6));
      expect(pool.creditEstimate.creditsRange.max, closeTo(1.92, 1e-6));
      expect(pool.groups.first.societyId, 'g2');
    });
  });

  group('PoolLocationFilter', () {
    test('filters societies by city (Lahore) and by region (Punjab / Sindh)', () {
      expect(
        PoolLocationFilter.matches(
          name: 'Model Green Society',
          city: 'Lahore',
          country: 'Pakistan',
          query: 'Lahore',
        ),
        isTrue,
      );
      expect(
        PoolLocationFilter.matches(
          name: 'Model Green Society',
          city: 'Lahore',
          country: 'Pakistan',
          query: 'Punjab',
        ),
        isTrue,
      );
      expect(
        PoolLocationFilter.matches(
          name: 'Clifton Canopy',
          city: 'Karachi',
          country: 'Pakistan',
          query: 'Punjab',
        ),
        isFalse,
      );
      expect(
        PoolLocationFilter.matches(
          name: 'Clifton Canopy',
          city: 'Karachi',
          country: 'Pakistan',
          query: 'Sindh',
        ),
        isTrue,
      );
    });
  });
}
