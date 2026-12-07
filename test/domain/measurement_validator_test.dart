import 'package:carbon_credit/domain/services/measurement_validator.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('MeasurementValidator (FR-14)', () {
    const validator = MeasurementValidator();
    final now = DateTime(2026, 6, 1);

    test('accepts normal reference tree with zero issues', () {
      final result = validator.validate(
        circumferenceCm: 94.25,
        heightM: 12.0,
        measuredAt: now,
      );

      expect(result.canSave, isTrue);
      expect(result.hasErrors, isFalse);
      expect(result.hasWarnings, isFalse);
    });

    test('accepts exact boundary values (5 cm, 0.5 m) and (800 cm, 60 m)', () {
      final minResult = validator.validate(
        circumferenceCm: 5.0,
        heightM: 0.5,
        measuredAt: now,
      );
      expect(minResult.canSave, isTrue);
      expect(minResult.hasWarnings, isFalse);

      final maxResult = validator.validate(
        circumferenceCm: 800.0,
        heightM: 60.0,
        measuredAt: now,
      );
      expect(maxResult.canSave, isTrue);
      expect(maxResult.hasWarnings, isFalse);
    });

    test('warns but allows save on out-of-range circumference and height', () {
      final low = validator.validate(
        circumferenceCm: 4.0,
        heightM: 0.4,
        measuredAt: now,
      );
      expect(low.canSave, isTrue);
      expect(low.hasWarnings, isTrue);
      expect(
        low.issues.map((i) => i.code),
        containsAll(['circumference_too_small', 'height_too_small']),
      );

      final high = validator.validate(
        circumferenceCm: 850.0,
        heightM: 65.0,
        measuredAt: now,
      );
      expect(high.canSave, isTrue);
      expect(
        high.issues.map((i) => i.code),
        containsAll(['circumference_too_large', 'height_too_large']),
      );
    });

    test('warns on high height-to-DBH slenderness ratio (> 150:1)', () {
      // Circumference 15.7 cm -> DBH = 5 cm. Height 10 m = 1000 cm -> ratio 200 > 150.
      final result = validator.validate(
        circumferenceCm: 15.7,
        heightM: 10.0,
        measuredAt: now,
      );

      expect(result.canSave, isTrue);
      expect(
        result.issues.map((i) => i.code),
        contains('slenderness_ratio_high'),
      );
    });

    test('warns on implausible growth or shrinkage since last measurement', () {
      final prev = PreviousMeasurementSnapshot(
        measuredAt: now.subtract(const Duration(days: 365)),
        circumferenceCm: 60.0,
        dbhCm: 60.0 / 3.14159265,
        heightM: 8.0,
      );

      final tooFast = validator.validate(
        circumferenceCm: 120.0, // +19 cm DBH in 1 year
        heightM: 14.0, // +6 m in 1 year
        measuredAt: now,
        previous: prev,
      );
      expect(tooFast.canSave, isTrue);
      expect(
        tooFast.issues.map((i) => i.code),
        containsAll(['implausible_dbh_growth', 'implausible_height_growth']),
      );

      final shrunk = validator.validate(
        circumferenceCm: 50.0,
        heightM: 8.0,
        measuredAt: now,
        previous: prev,
      );
      expect(shrunk.canSave, isTrue);
      expect(
        shrunk.issues.map((i) => i.code),
        contains('circumference_shrank'),
      );
    });

    test('warns on palm/bamboo/multi-stem shrub', () {
      final result = validator.validate(
        circumferenceCm: 60.0,
        heightM: 8.0,
        measuredAt: now,
        isUnsupportedPlantForm: true,
      );

      expect(result.canSave, isTrue);
      expect(
        result.issues.map((i) => i.code),
        contains('unsupported_plant_form'),
      );
    });

    test('blocks zero or negative values with errors', () {
      final result = validator.validate(
        circumferenceCm: 0,
        heightM: -2,
        measuredAt: now,
      );

      expect(result.canSave, isFalse);
      expect(result.hasErrors, isTrue);
    });
  });
}
