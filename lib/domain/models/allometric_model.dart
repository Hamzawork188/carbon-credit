import 'dart:math' as math;

/// Swappable strategy interface for allometric above-ground biomass equations.
///
/// Section 8 requires designing the biomass formula as a swappable strategy so
/// local South Asian equations can replace the generic pantropical equation later.
abstract class AllometricModel {
  String get id;
  String get name;
  String get citation;

  /// Computes above-ground dry biomass in kilograms.
  /// [dbhCm] in centimetres, [heightM] in metres, [woodDensityGPerCm3] in g/cm³.
  double computeAbgKg({
    required double dbhCm,
    required double heightM,
    required double woodDensityGPerCm3,
  });
}

/// Chave et al. (2014) pantropical allometric equation:
/// AGB_kg = 0.0673 * (rho * DBH^2 * H)^0.976
class Chave2014AllometricModel implements AllometricModel {
  const Chave2014AllometricModel();

  @override
  String get id => 'chave_2014_v1';

  @override
  String get name => 'Chave et al. (2014) Pantropical';

  @override
  String get citation =>
      'Chave et al. (2014), Global Change Biology — AGB = 0.0673 × (ρ × DBH² × H)^0.976';

  @override
  double computeAbgKg({
    required double dbhCm,
    required double heightM,
    required double woodDensityGPerCm3,
  }) {
    final factor = woodDensityGPerCm3 * dbhCm * dbhCm * heightM;
    if (factor <= 0) return 0;
    return 0.0673 * math.pow(factor, 0.976);
  }
}
