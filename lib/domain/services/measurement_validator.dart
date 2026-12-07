import '../../core/constants/app_constants.dart';
import 'carbon_calculator.dart';

enum ValidationSeverity { warning, error }

class ValidationIssue {
  const ValidationIssue({
    required this.code,
    required this.message,
    this.severity = ValidationSeverity.warning,
  });

  final String code;
  final String message;
  final ValidationSeverity severity;
}

class PreviousMeasurementSnapshot {
  const PreviousMeasurementSnapshot({
    required this.measuredAt,
    required this.circumferenceCm,
    required this.dbhCm,
    required this.heightM,
  });

  final DateTime measuredAt;
  final double circumferenceCm;
  final double dbhCm;
  final double heightM;
}

class MeasurementValidationResult {
  const MeasurementValidationResult({
    required this.issues,
  });

  final List<ValidationIssue> issues;

  bool get hasErrors =>
      issues.any((i) => i.severity == ValidationSeverity.error);

  bool get hasWarnings =>
      issues.any((i) => i.severity == ValidationSeverity.warning);

  bool get canSave => !hasErrors;
}

/// Validates measurements according to Section 7.4 (FR-14) and Section 8.
///
/// Out-of-range measurements emit warnings rather than silently blocking saves,
/// while strictly non-positive or non-finite numbers produce errors.
class MeasurementValidator {
  const MeasurementValidator();

  static const double minCircumferenceCm = AppConstants.minCircumferenceCm;
  static const double maxCircumferenceCm = AppConstants.maxCircumferenceCm;
  static const double minHeightM = AppConstants.minHeightM;
  static const double maxHeightM = AppConstants.maxHeightM;
  static const double maxHeightToDbhSlendernessRatio =
      AppConstants.maxHeightToDbhRatio;
  static const double maxPlausibleAnnualDbhGrowthCm =
      AppConstants.maxPlausibleAnnualDbhGrowthCm;
  static const double maxPlausibleAnnualHeightGrowthM =
      AppConstants.maxPlausibleAnnualHeightGrowthM;

  MeasurementValidationResult validate({
    required double? circumferenceCm,
    required double? heightM,
    required DateTime measuredAt,
    PreviousMeasurementSnapshot? previous,
    bool isUnsupportedPlantForm = false,
  }) {
    final issues = <ValidationIssue>[];

    if (circumferenceCm == null ||
        !circumferenceCm.isFinite ||
        circumferenceCm <= 0) {
      issues.add(
        const ValidationIssue(
          code: 'invalid_circumference',
          message: 'Circumference must be greater than 0 cm.',
          severity: ValidationSeverity.error,
        ),
      );
    } else {
      if (circumferenceCm < minCircumferenceCm) {
        issues.add(
          const ValidationIssue(
            code: 'circumference_too_small',
            message:
                'Circumference is below 5 cm. Allometric estimate for saplings has high uncertainty.',
          ),
        );
      } else if (circumferenceCm > maxCircumferenceCm) {
        issues.add(
          const ValidationIssue(
            code: 'circumference_too_large',
            message:
                'Circumference is above 800 cm. Please double-check your tape measurement.',
          ),
        );
      }
    }

    if (heightM == null || !heightM.isFinite || heightM <= 0) {
      issues.add(
        const ValidationIssue(
          code: 'invalid_height',
          message: 'Height must be greater than 0 m.',
          severity: ValidationSeverity.error,
        ),
      );
    } else {
      if (heightM < minHeightM) {
        issues.add(
          const ValidationIssue(
            code: 'height_too_small',
            message:
                'Height is below 0.5 m. Verify tree height or mark as sapling.',
          ),
        );
      } else if (heightM > maxHeightM) {
        issues.add(
          const ValidationIssue(
            code: 'height_too_large',
            message:
                'Height exceeds 60 m. Please double-check the height reading.',
          ),
        );
      }
    }

    if (circumferenceCm != null &&
        circumferenceCm.isFinite &&
        circumferenceCm > 0 &&
        heightM != null &&
        heightM.isFinite &&
        heightM > 0) {
      final dbhCm = CarbonCalculator.circumferenceToDbh(circumferenceCm);
      // Height in cm / DBH in cm (metres-to-cm slenderness ratio)
      final slendernessRatio = (heightM * 100.0) / dbhCm;
      if (slendernessRatio > maxHeightToDbhSlendernessRatio) {
        issues.add(
          ValidationIssue(
            code: 'slenderness_ratio_high',
            message:
                'Height-to-DBH ratio (${slendernessRatio.toStringAsFixed(0)}:1) is above 150:1. Verify circumference and height units.',
          ),
        );
      }

      if (previous != null) {
        if (circumferenceCm < previous.circumferenceCm * 0.95) {
          issues.add(
            ValidationIssue(
              code: 'circumference_shrank',
              message:
                  'Circumference (${circumferenceCm.toStringAsFixed(1)} cm) is notably smaller than previous (${previous.circumferenceCm.toStringAsFixed(1)} cm).',
            ),
          );
        }

        final days = measuredAt.difference(previous.measuredAt).inHours / 24.0;
        if (days >= 1.0) {
          final years = days / 365.25;
          final dbhDelta = dbhCm - previous.dbhCm;
          final heightDelta = heightM - previous.heightM;

          if (years >= 0.08 && dbhDelta / years > maxPlausibleAnnualDbhGrowthCm) {
            issues.add(
              ValidationIssue(
                code: 'implausible_dbh_growth',
                message:
                    'Implied DBH growth (${(dbhDelta / years).toStringAsFixed(1)} cm/yr) appears unusually fast. Please verify.',
              ),
            );
          } else if (years < 0.08 && dbhDelta > 2.0) {
            issues.add(
              const ValidationIssue(
                code: 'implausible_short_term_growth',
                message:
                    'DBH increased by more than 2 cm in under a month. Please verify.',
              ),
            );
          }

          if (years >= 0.08 &&
              heightDelta / years > maxPlausibleAnnualHeightGrowthM) {
            issues.add(
              ValidationIssue(
                code: 'implausible_height_growth',
                message:
                    'Implied height growth (${(heightDelta / years).toStringAsFixed(1)} m/yr) appears unusually fast. Please verify.',
              ),
            );
          }
        }
      }
    }

    if (isUnsupportedPlantForm) {
      issues.add(
        const ValidationIssue(
          code: 'unsupported_plant_form',
          message:
              'Palms, bamboo, and multi-stem shrubs are out of scope for V1 Chave (2014) allometric equations; estimates may be inaccurate.',
        ),
      );
    }

    return MeasurementValidationResult(issues: issues);
  }
}
