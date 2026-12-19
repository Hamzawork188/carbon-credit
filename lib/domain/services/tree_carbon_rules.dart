import 'dart:math' as math;

import '../models/domain_enums.dart';
import '../models/tree_summary.dart';

/// Pure business rules for per-tree growth and carbon accounting.
///
/// Keeping these rules free of Flutter/Drift lets the same implementation drive
/// the UI, the repository aggregations and the unit tests:
///
/// * Only [MeasurementStatus.approved] measurements count.
/// * Increase = current approved CO2e - previous approved CO2e.
/// * New credits = increase above the highest CO2e already credited.
/// * A drop in DBH, height or CO2e must be flagged for officer review.
class TreeCarbonRules {
  const TreeCarbonRules._();

  /// AGB is multiplied by 1.26 (root:shoot 0.26) to obtain total biomass.
  static const double totalBiomassMultiplier = 1.26;

  static List<MeasurementSummaryItem> approvedOldestFirst(
    Iterable<MeasurementSummaryItem> measurements,
  ) {
    final approved = measurements
        .where((m) => m.status.isApproved)
        .toList()
      ..sort((a, b) => a.measuredAt.compareTo(b.measuredAt));
    return approved;
  }

  static MeasurementSummaryItem? latestApproved(
    Iterable<MeasurementSummaryItem> measurements,
  ) {
    final approved = approvedOldestFirst(measurements);
    return approved.isEmpty ? null : approved.last;
  }

  static MeasurementSummaryItem? previousApproved(
    Iterable<MeasurementSummaryItem> measurements,
  ) {
    final approved = approvedOldestFirst(measurements);
    return approved.length < 2 ? null : approved[approved.length - 2];
  }

  /// Current approved stock minus the previous approved stock.
  ///
  /// Returns the full current stock for the first approved measurement, and a
  /// negative value when the newest approved measurement is smaller.
  static double increaseSincePreviousApproved({
    required double currentApprovedCo2eKg,
    double? previousApprovedCo2eKg,
  }) {
    if (!currentApprovedCo2eKg.isFinite) return 0;
    final previous = previousApprovedCo2eKg;
    if (previous == null || !previous.isFinite) return currentApprovedCo2eKg;
    return currentApprovedCo2eKg - previous;
  }

  /// Credits only the part of the current stock that has not been credited
  /// before. Never negative, so a falling tree can never create credits.
  static double creditableIncrease({
    required double currentApprovedCo2eKg,
    required double highestCreditedCo2eKg,
  }) {
    if (!currentApprovedCo2eKg.isFinite) return 0;
    final highest = highestCreditedCo2eKg.isFinite
        ? highestCreditedCo2eKg
        : 0.0;
    return math.max(0.0, currentApprovedCo2eKg - highest);
  }

  /// True when any physical value dropped versus the previous approved reading.
  static bool isValueDrop({
    required double currentDbhCm,
    required double currentHeightM,
    required double currentCo2eKg,
    double? previousDbhCm,
    double? previousHeightM,
    double? previousCo2eKg,
    double tolerance = 0.0001,
  }) {
    if (previousDbhCm != null &&
        currentDbhCm < previousDbhCm - tolerance) {
      return true;
    }
    if (previousHeightM != null &&
        currentHeightM < previousHeightM - tolerance) {
      return true;
    }
    if (previousCo2eKg != null &&
        currentCo2eKg < previousCo2eKg - tolerance) {
      return true;
    }
    return false;
  }

  static String dropReason({
    required double currentDbhCm,
    required double currentHeightM,
    required double currentCo2eKg,
    double? previousDbhCm,
    double? previousHeightM,
    double? previousCo2eKg,
  }) {
    final parts = <String>[];
    if (previousDbhCm != null && currentDbhCm < previousDbhCm) {
      parts.add(
        'DBH ${currentDbhCm.toStringAsFixed(2)} cm < '
        '${previousDbhCm.toStringAsFixed(2)} cm',
      );
    }
    if (previousHeightM != null && currentHeightM < previousHeightM) {
      parts.add(
        'height ${currentHeightM.toStringAsFixed(2)} m < '
        '${previousHeightM.toStringAsFixed(2)} m',
      );
    }
    if (previousCo2eKg != null && currentCo2eKg < previousCo2eKg) {
      parts.add(
        'CO₂e ${currentCo2eKg.toStringAsFixed(1)} kg < '
        '${previousCo2eKg.toStringAsFixed(1)} kg',
      );
    }
    final detail = parts.isEmpty ? 'a recorded value decreased' : parts.join(', ');
    return 'Value dropped versus the last approved reading: $detail. '
        'Flagged for Environmental Officer review.';
  }

  /// Status a newly submitted measurement should have.
  static MeasurementStatus statusForNewMeasurement({
    required bool submittedByStaff,
    required bool hasValueDrop,
  }) {
    // Officer/admin field measurements are self-verified, but a decrease always
    // needs a second look before it can affect totals.
    if (submittedByStaff && !hasValueDrop) {
      return MeasurementStatus.approved;
    }
    return MeasurementStatus.pending;
  }
}
