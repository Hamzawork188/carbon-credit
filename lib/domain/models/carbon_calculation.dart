import '../../core/constants/app_constants.dart';

/// Configurable parameters used for biomass, carbon, CO2e, and credits.
class CarbonParameters {
  const CarbonParameters({
    this.rootShootRatio = AppConstants.defaultRootShootRatio,
    this.carbonFraction = AppConstants.defaultCarbonFraction,
    this.co2Factor = AppConstants.co2ToCarbonFactor,
    this.uncertaintyPercent = AppConstants.defaultUncertaintyPercent,
    this.bufferPercent = AppConstants.defaultBufferPercent,
    this.defaultWoodDensity = AppConstants.defaultWoodDensityGPerCm3,
    this.formulaVersion = AppConstants.formulaVersion,
  });

  final double rootShootRatio;
  final double carbonFraction;
  final double co2Factor;
  final double uncertaintyPercent;
  final double bufferPercent;
  final double defaultWoodDensity;
  final String formulaVersion;

  Map<String, dynamic> toJson() => {
        'root_shoot_ratio': rootShootRatio,
        'carbon_fraction': carbonFraction,
        'co2_factor': co2Factor,
        'uncertainty_percent': uncertaintyPercent,
        'buffer_percent': bufferPercent,
        'default_wood_density': defaultWoodDensity,
        'formula_version': formulaVersion,
      };
}

class CarbonEstimateRange {
  const CarbonEstimateRange({
    required this.value,
    required this.min,
    required this.max,
    required this.uncertaintyPercent,
  });

  final double value;
  final double min;
  final double max;
  final double uncertaintyPercent;

  factory CarbonEstimateRange.fromValue(
    double value,
    double uncertaintyPercent,
  ) {
    final ratio = (uncertaintyPercent / 100.0).clamp(0.0, 0.95);
    return CarbonEstimateRange(
      value: value,
      min: value * (1.0 - ratio),
      max: value * (1.0 + ratio),
      uncertaintyPercent: uncertaintyPercent,
    );
  }
}

class CarbonCalculationResult {
  const CarbonCalculationResult({
    required this.circumferenceCm,
    required this.dbhCm,
    required this.heightM,
    required this.woodDensityUsed,
    required this.usedDefaultDensity,
    required this.agbKg,
    required this.bgbKg,
    required this.totalBiomassKg,
    required this.carbonKg,
    required this.co2eKg,
    required this.co2eTonnes,
    required this.co2eKgRange,
    required this.co2eTonnesRange,
    required this.formulaVersion,
    required this.parameters,
  });

  final double circumferenceCm;
  final double dbhCm;
  final double heightM;
  final double woodDensityUsed;
  final bool usedDefaultDensity;
  final double agbKg;
  final double bgbKg;
  final double totalBiomassKg;
  final double carbonKg;
  final double co2eKg;
  final double co2eTonnes;
  final CarbonEstimateRange co2eKgRange;
  final CarbonEstimateRange co2eTonnesRange;
  final String formulaVersion;
  final CarbonParameters parameters;
}

class FluxMeasurementPoint {
  const FluxMeasurementPoint({
    required this.measuredAt,
    required this.dbhCm,
    required this.heightM,
    required this.co2eKg,
    this.isRejectedOrFlagged = false,
  });

  final DateTime measuredAt;
  final double dbhCm;
  final double heightM;
  final double co2eKg;
  final bool isRejectedOrFlagged;
}

class FluxCalculationResult {
  const FluxCalculationResult({
    required this.annualCo2eKg,
    required this.annualCo2eTonnes,
    required this.isModelled,
    required this.daysBetweenMeasurements,
  });

  final double annualCo2eKg;
  final double annualCo2eTonnes;
  final bool isModelled;
  final int? daysBetweenMeasurements;
}

class CreditEstimateResult {
  const CreditEstimateResult({
    required this.grossAnnualTonnes,
    required this.bufferPercent,
    required this.bufferDeductionTonnes,
    required this.estimatedCredits,
    required this.creditsRange,
  });

  final double grossAnnualTonnes;
  final double bufferPercent;
  final double bufferDeductionTonnes;
  final double estimatedCredits;
  final CarbonEstimateRange creditsRange;
}
