import 'dart:math' as math;

import '../models/allometric_model.dart';
import '../models/carbon_calculation.dart';

/// Pure, dependency-free carbon calculation engine (Section 8).
///
/// Units:
/// - Circumference & DBH in centimetres (cm)
/// - Height in metres (m)
/// - Wood density (ρ) in g/cm³
/// - Biomass, Carbon, CO2e in kilograms (kg), plus tonnes (t = kg / 1000)
class CarbonCalculator {
  const CarbonCalculator({
    this.allometricModel = const Chave2014AllometricModel(),
    this.parameters = const CarbonParameters(),
  });

  final AllometricModel allometricModel;
  final CarbonParameters parameters;

  /// Converts trunk circumference at breast height (1.3 m) to DBH.
  static double circumferenceToDbh(double circumferenceCm) {
    if (circumferenceCm <= 0) {
      throw ArgumentError.value(
        circumferenceCm,
        'circumferenceCm',
        'Circumference must be greater than zero.',
      );
    }
    return circumferenceCm / math.pi;
  }

  static double dbhToCircumference(double dbhCm) {
    if (dbhCm <= 0) {
      throw ArgumentError.value(
        dbhCm,
        'dbhCm',
        'DBH must be greater than zero.',
      );
    }
    return dbhCm * math.pi;
  }

  /// Estimates tree height (m) from horizontal distance, elevation angle, and eye height:
  /// `H = d * tan(theta) + eyeHeightM`.
  static double estimateHeightFromAngle({
    required double distanceM,
    required double angleDeg,
    double eyeHeightM = 1.6,
  }) {
    final safeDistance = distanceM.isFinite && distanceM > 0 ? distanceM : 0.0;
    final clampedAngle =
        angleDeg.isFinite ? angleDeg.clamp(0.5, 89.0).toDouble() : 45.0;
    final safeEye = eyeHeightM.isFinite && eyeHeightM >= 0 ? eyeHeightM : 0.0;
    final rad = clampedAngle * math.pi / 180.0;
    return math.max(0.5, safeDistance * math.tan(rad) + safeEye);
  }

  /// Calculates biomass, carbon, and CO2e starting from trunk circumference (cm).
  CarbonCalculationResult calculateFromCircumference({
    required double circumferenceCm,
    required double heightM,
    double? woodDensityGPerCm3,
  }) {
    if (!circumferenceCm.isFinite || circumferenceCm <= 0) {
      throw ArgumentError.value(
        circumferenceCm,
        'circumferenceCm',
        'Circumference must be a positive finite number.',
      );
    }
    final dbhCm = circumferenceToDbh(circumferenceCm);
    return _calculate(
      circumferenceCm: circumferenceCm,
      dbhCm: dbhCm,
      heightM: heightM,
      woodDensityGPerCm3: woodDensityGPerCm3,
    );
  }

  /// Calculates biomass, carbon, and CO2e starting from DBH (cm).
  CarbonCalculationResult calculateFromDbh({
    required double dbhCm,
    required double heightM,
    double? woodDensityGPerCm3,
  }) {
    if (!dbhCm.isFinite || dbhCm <= 0) {
      throw ArgumentError.value(
        dbhCm,
        'dbhCm',
        'DBH must be a positive finite number.',
      );
    }
    return _calculate(
      circumferenceCm: dbhToCircumference(dbhCm),
      dbhCm: dbhCm,
      heightM: heightM,
      woodDensityGPerCm3: woodDensityGPerCm3,
    );
  }

  CarbonCalculationResult _calculate({
    required double circumferenceCm,
    required double dbhCm,
    required double heightM,
    double? woodDensityGPerCm3,
  }) {
    if (!heightM.isFinite || heightM <= 0) {
      throw ArgumentError.value(
        heightM,
        'heightM',
        'Height must be a positive finite number.',
      );
    }

    final bool usedDefaultDensity =
        woodDensityGPerCm3 == null ||
        !woodDensityGPerCm3.isFinite ||
        woodDensityGPerCm3 <= 0;
    final double rho = usedDefaultDensity
        ? parameters.defaultWoodDensity
        : woodDensityGPerCm3;

    final double agbKg = allometricModel.computeAbgKg(
      dbhCm: dbhCm,
      heightM: heightM,
      woodDensityGPerCm3: rho,
    );
    final double bgbKg = agbKg * parameters.rootShootRatio;
    final double totalBiomassKg = agbKg + bgbKg;
    final double carbonKg = totalBiomassKg * parameters.carbonFraction;
    final double co2eKg = carbonKg * parameters.co2Factor;
    final double co2eTonnes = co2eKg / 1000.0;

    return CarbonCalculationResult(
      circumferenceCm: circumferenceCm,
      dbhCm: dbhCm,
      heightM: heightM,
      woodDensityUsed: rho,
      usedDefaultDensity: usedDefaultDensity,
      agbKg: agbKg,
      bgbKg: bgbKg,
      totalBiomassKg: totalBiomassKg,
      carbonKg: carbonKg,
      co2eKg: co2eKg,
      co2eTonnes: co2eTonnes,
      co2eKgRange: CarbonEstimateRange.fromValue(
        co2eKg,
        parameters.uncertaintyPercent,
      ),
      co2eTonnesRange: CarbonEstimateRange.fromValue(
        co2eTonnes,
        parameters.uncertaintyPercent,
      ),
      formulaVersion: allometricModel.id,
      parameters: parameters,
    );
  }

  /// FR-20: Annual capture (flux) for a tree.
  ///
  /// Uses CO2e at latest valid measurement minus CO2e at the valid measurement
  /// closest to 12 months earlier, scaled to a per-year value (365.25 days).
  /// If no earlier measurement (>= 1 day prior) exists, falls back to the
  /// species growth-rate table and marks [FluxCalculationResult.isModelled] = true.
  FluxCalculationResult calculateAnnualFlux({
    required List<FluxMeasurementPoint> measurements,
    double? woodDensityGPerCm3,
    double fallbackDbhIncrementCmPerYear = 0.6,
  }) {
    final valid = measurements
        .where((m) => !m.isRejectedOrFlagged)
        .toList()
      ..sort((a, b) => a.measuredAt.compareTo(b.measuredAt));

    if (valid.isEmpty) {
      return const FluxCalculationResult(
        annualCo2eKg: 0,
        annualCo2eTonnes: 0,
        isModelled: true,
        daysBetweenMeasurements: null,
      );
    }

    final latest = valid.last;

    // Look for earlier valid measurements at least 1 day older than latest.
    final candidates = valid.where((m) {
      final diffHours = latest.measuredAt.difference(m.measuredAt).inHours;
      return diffHours >= 24;
    }).toList();

    if (candidates.isNotEmpty) {
      final targetEarlier = latest.measuredAt.subtract(const Duration(days: 365));
      FluxMeasurementPoint closest = candidates.first;
      var smallestDistance =
          (closest.measuredAt.difference(targetEarlier)).abs();

      for (final point in candidates.skip(1)) {
        final distance = (point.measuredAt.difference(targetEarlier)).abs();
        if (distance < smallestDistance) {
          closest = point;
          smallestDistance = distance;
        }
      }

      final days =
          latest.measuredAt.difference(closest.measuredAt).inHours / 24.0;
      if (days >= 1.0) {
        final deltaKg = latest.co2eKg - closest.co2eKg;
        final annualKg = deltaKg * (365.25 / days);
        return FluxCalculationResult(
          annualCo2eKg: annualKg,
          annualCo2eTonnes: annualKg / 1000.0,
          isModelled: false,
          daysBetweenMeasurements: days.round(),
        );
      }
    }

    // Fallback: modelled annual DBH increment using current height.
    final safeIncrement = fallbackDbhIncrementCmPerYear > 0
        ? fallbackDbhIncrementCmPerYear
        : 0.6;
    final currentResult = calculateFromDbh(
      dbhCm: latest.dbhCm,
      heightM: latest.heightM,
      woodDensityGPerCm3: woodDensityGPerCm3,
    );
    final nextYearResult = calculateFromDbh(
      dbhCm: latest.dbhCm + safeIncrement,
      heightM: latest.heightM,
      woodDensityGPerCm3: woodDensityGPerCm3,
    );
    final annualKg = math.max(0.0, nextYearResult.co2eKg - currentResult.co2eKg);

    return FluxCalculationResult(
      annualCo2eKg: annualKg,
      annualCo2eTonnes: annualKg / 1000.0,
      isModelled: true,
      daysBetweenMeasurements: null,
    );
  }

  /// FR-22: Estimated credits = annual capture in tCO2e, optionally reduced by
  /// a configurable non-permanence buffer (default 20%).
  CreditEstimateResult estimateCredits({
    required double annualCaptureTonnes,
    double? bufferPercent,
  }) {
    final safeTonnes = math.max(0.0, annualCaptureTonnes);
    final buffer =
        (bufferPercent ?? parameters.bufferPercent).clamp(0.0, 95.0);
    final deduction = safeTonnes * (buffer / 100.0);
    final netCredits = math.max(0.0, safeTonnes - deduction);

    return CreditEstimateResult(
      grossAnnualTonnes: safeTonnes,
      bufferPercent: buffer,
      bufferDeductionTonnes: deduction,
      estimatedCredits: netCredits,
      creditsRange: CarbonEstimateRange.fromValue(
        netCredits,
        parameters.uncertaintyPercent,
      ),
    );
  }
}
