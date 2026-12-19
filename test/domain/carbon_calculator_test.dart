import 'package:carbon_credit/domain/models/allometric_model.dart';
import 'package:carbon_credit/domain/models/carbon_calculation.dart';
import 'package:carbon_credit/domain/services/carbon_calculator.dart';
import 'package:flutter_test/flutter_test.dart';

class _StubLinearAllometricModel implements AllometricModel {
  @override
  String get id => 'stub_linear';

  @override
  String get name => 'Stub Linear';

  @override
  String get citation => 'Test';

  @override
  double computeAbgKg({
    required double dbhCm,
    required double heightM,
    required double woodDensityGPerCm3,
  }) =>
      dbhCm * heightM * woodDensityGPerCm3;
}

void main() {
  group('CarbonCalculator', () {
    const calculator = CarbonCalculator();

    test('passes Section 8 reference test case (94.25 cm, 12 m, rho 0.60)', () {
      final result = calculator.calculateFromCircumference(
        circumferenceCm: 94.25,
        heightM: 12.0,
        woodDensityGPerCm3: 0.60,
      );

      expect(result.dbhCm, closeTo(30.0, 0.01));
      expect(result.agbKg, closeTo(353.3, 1.0));
      expect(result.bgbKg, closeTo(91.9, 1.0));
      expect(result.totalBiomassKg, closeTo(445.1, 1.0));
      expect(result.carbonKg, closeTo(209.2, 1.0));
      expect(result.co2eKg, closeTo(767.1, 1.5));
      expect(result.co2eTonnes, closeTo(0.7671, 0.0015));
      expect(result.usedDefaultDensity, isFalse);
      expect(result.formulaVersion, 'chave_2014_v1');

      // Default ±20% range
      expect(result.co2eKgRange.min, closeTo(result.co2eKg * 0.8, 0.01));
      expect(result.co2eKgRange.max, closeTo(result.co2eKg * 1.2, 0.01));
    });

    test('handles very small tree accurately', () {
      final result = calculator.calculateFromCircumference(
        circumferenceCm: 5.0,
        heightM: 1.0,
        woodDensityGPerCm3: 0.60,
      );

      expect(result.dbhCm, closeTo(1.5915, 0.001));
      expect(result.agbKg, greaterThan(0));
      expect(result.co2eKg, lessThan(2.0));
    });

    test('handles very large tree accurately', () {
      final result = calculator.calculateFromCircumference(
        circumferenceCm: 628.32, // DBH ~ 200 cm
        heightM: 45.0,
        woodDensityGPerCm3: 0.75,
      );

      expect(result.dbhCm, closeTo(200.0, 0.05));
      expect(result.co2eTonnes, greaterThan(50.0));
      expect(result.co2eKg.isFinite, isTrue);
    });

    test('uses default wood density (0.60) when species density is missing', () {
      final withNull = calculator.calculateFromCircumference(
        circumferenceCm: 94.25,
        heightM: 12.0,
        woodDensityGPerCm3: null,
      );
      final withExplicit = calculator.calculateFromCircumference(
        circumferenceCm: 94.25,
        heightM: 12.0,
        woodDensityGPerCm3: 0.60,
      );

      expect(withNull.usedDefaultDensity, isTrue);
      expect(withNull.woodDensityUsed, 0.60);
      expect(withNull.co2eKg, closeTo(withExplicit.co2eKg, 1e-9));
    });

    test('supports swappable AllometricModel strategy', () {
      final customCalc = CarbonCalculator(
        allometricModel: _StubLinearAllometricModel(),
      );
      final result = customCalc.calculateFromDbh(
        dbhCm: 10.0,
        heightM: 5.0,
        woodDensityGPerCm3: 0.50,
      );

      expect(result.agbKg, closeTo(25.0, 1e-9));
      expect(result.formulaVersion, 'stub_linear');
    });

    test('throws ArgumentError for non-positive dimensions', () {
      expect(
        () => calculator.calculateFromCircumference(
          circumferenceCm: 0,
          heightM: 5,
        ),
        throwsArgumentError,
      );
      expect(
        () => calculator.calculateFromCircumference(
          circumferenceCm: 50,
          heightM: -1,
        ),
        throwsArgumentError,
      );
    });

    test('calculates annual flux from repeated measurements closest to 12 months', () {
      final baseDate = DateTime(2025, 1, 1);
      final flux = calculator.calculateAnnualFlux(
        measurements: [
          FluxMeasurementPoint(
            measuredAt: baseDate,
            dbhCm: 20.0,
            heightM: 10.0,
            co2eKg: 300.0,
          ),
          FluxMeasurementPoint(
            measuredAt: baseDate.add(const Duration(days: 180)),
            dbhCm: 20.5,
            heightM: 10.2,
            co2eKg: 320.0,
          ),
          FluxMeasurementPoint(
            measuredAt: baseDate.add(const Duration(days: 365)),
            dbhCm: 21.0,
            heightM: 10.5,
            co2eKg: 345.0,
          ),
        ],
      );

      expect(flux.isModelled, isFalse);
      // Closest to 12 months earlier from day 365 is day 0 (365 days span -> delta 45 kg * 365.25/365)
      expect(flux.annualCo2eKg, closeTo(45.03, 0.1));
      expect(flux.daysBetweenMeasurements, 365);
    });

    test('falls back to modelled growth when only one measurement exists', () {
      final flux = calculator.calculateAnnualFlux(
        measurements: [
          FluxMeasurementPoint(
            measuredAt: DateTime(2026, 1, 1),
            dbhCm: 30.0,
            heightM: 12.0,
            co2eKg: 755.0,
          ),
        ],
        woodDensityGPerCm3: 0.60,
        fallbackDbhIncrementCmPerYear: 1.0,
      );

      expect(flux.isModelled, isTrue);
      expect(flux.annualCo2eKg, greaterThan(40.0));
      expect(flux.daysBetweenMeasurements, isNull);
    });

    test('excludes flagged/rejected measurements from flux calculation', () {
      final flux = calculator.calculateAnnualFlux(
        measurements: [
          FluxMeasurementPoint(
            measuredAt: DateTime(2025, 1, 1),
            dbhCm: 20.0,
            heightM: 10.0,
            co2eKg: 300.0,
          ),
          FluxMeasurementPoint(
            measuredAt: DateTime(2026, 1, 1),
            dbhCm: 80.0,
            heightM: 30.0,
            co2eKg: 9999.0,
            isRejectedOrFlagged: true,
          ),
        ],
        woodDensityGPerCm3: 0.60,
        fallbackDbhIncrementCmPerYear: 0.8,
      );

      // Only one valid measurement remains -> modelled fallback
      expect(flux.isModelled, isTrue);
      expect(flux.annualCo2eKg, lessThan(100.0));
    });

    test('estimates credits with non-permanence buffer and range', () {
      final credits = calculator.estimateCredits(
        annualCaptureTonnes: 10.0,
        bufferPercent: 20.0,
      );

      expect(credits.grossAnnualTonnes, 10.0);
      expect(credits.bufferDeductionTonnes, closeTo(2.0, 1e-9));
      expect(credits.estimatedCredits, closeTo(8.0, 1e-9));
      expect(credits.creditsRange.min, closeTo(6.4, 1e-9));
      expect(credits.creditsRange.max, closeTo(9.6, 1e-9));
    });

    test('calculateFromDbh matches calculateFromCircumference', () {
      final fromCirc = calculator.calculateFromCircumference(
        circumferenceCm: 94.2477796,
        heightM: 12.0,
        woodDensityGPerCm3: 0.60,
      );
      final fromDbh = calculator.calculateFromDbh(
        dbhCm: 30.0,
        heightM: 12.0,
        woodDensityGPerCm3: 0.60,
      );

      expect(fromDbh.co2eKg, closeTo(fromCirc.co2eKg, 1e-5));
      expect(fromDbh.agbKg, closeTo(fromCirc.agbKg, 1e-5));
    });

    test('estimates height from distance, elevation angle, and eye height', () {
      final height = CarbonCalculator.estimateHeightFromAngle(
        distanceM: 10.0,
        angleDeg: 45.0,
        eyeHeightM: 1.6,
      );
      expect(height, closeTo(11.6, 1e-6));

      final minHeight = CarbonCalculator.estimateHeightFromAngle(
        distanceM: 0.0,
        angleDeg: 10.0,
        eyeHeightM: 0.0,
      );
      expect(minHeight, 0.5);
    });
  });
}
