import '../../core/constants/app_constants.dart';
import 'carbon_calculation.dart';
import 'domain_enums.dart';
import '../services/carbon_calculator.dart';

class MeasurementSummaryItem {
  const MeasurementSummaryItem({
    required this.id,
    required this.treeId,
    required this.measuredAt,
    required this.circumferenceCm,
    required this.dbhCm,
    required this.heightM,
    required this.method,
    required this.agbKg,
    required this.bgbKg,
    required this.biomassKg,
    required this.carbonKg,
    required this.co2eKg,
    required this.formulaVersion,
    required this.flag,
    this.status = MeasurementStatus.pending,
    this.submittedBy,
    this.verifiedBy,
    this.flagReason,
    this.photoUrl,
    this.lat,
    this.lng,
  });

  final String id;
  final String treeId;
  final DateTime measuredAt;
  final double circumferenceCm;
  final double dbhCm;
  final double heightM;
  final MeasurementMethod method;
  final double agbKg;
  final double bgbKg;
  final double biomassKg;
  final double carbonKg;
  final double co2eKg;
  final String formulaVersion;
  final MeasurementFlag flag;
  final MeasurementStatus status;
  final String? submittedBy;
  final String? verifiedBy;
  final String? flagReason;
  final String? photoUrl;
  final double? lat;
  final double? lng;

  bool get isApproved => status.isApproved;

  bool get hasPhoto => photoUrl != null && photoUrl!.trim().isNotEmpty;
}

class TreeSummary {
  const TreeSummary({
    required this.treeId,
    required this.houseId,
    required this.speciesId,
    required this.speciesName,
    required this.scientificName,
    required this.label,
    required this.status,
    required this.isUnsupportedForm,
    required this.latestValidMeasurement,
    required this.allMeasurements,
    required this.annualFlux,
    required this.needsRemeasurement,
    required this.hasFlaggedMeasurements,
    this.previousApprovedMeasurement,
    this.highestCreditedCo2eKg = 0.0,
    this.pendingMeasurementsCount = 0,
    this.societyId,
    this.areaId,
    this.ownershipType = TreeOwnershipType.privateResident,
    this.healthStatus = TreeHealthStatus.healthy,
    this.verificationStatus = TreeVerificationStatus.verified,
    this.verifiedBy,
    this.estimatedAgeYears,
    this.plantedYear,
    this.lat,
    this.lng,
    this.photoUrl,
    this.notes = '',
    this.lastMeasuredAt,
    this.nextDueAt,
    this.remeasurementRejectionReason,
  });

  final String treeId;
  final String? houseId;
  final String speciesId;
  final String speciesName;
  final String scientificName;
  final String label;
  final TreeStatus status;
  final bool isUnsupportedForm;
  final MeasurementSummaryItem? latestValidMeasurement;
  final MeasurementSummaryItem? previousApprovedMeasurement;
  final List<MeasurementSummaryItem> allMeasurements;
  final FluxCalculationResult annualFlux;
  final bool needsRemeasurement;
  final bool hasFlaggedMeasurements;
  final double highestCreditedCo2eKg;
  final int pendingMeasurementsCount;
  final String? societyId;
  final String? areaId;
  final TreeOwnershipType ownershipType;
  final TreeHealthStatus healthStatus;
  final TreeVerificationStatus verificationStatus;
  final String? verifiedBy;
  final int? estimatedAgeYears;
  final int? plantedYear;
  final double? lat;
  final double? lng;
  final String? photoUrl;
  final String notes;
  final DateTime? lastMeasuredAt;
  final DateTime? nextDueAt;
  final String? remeasurementRejectionReason;

  bool get isMeasurementLocked =>
      needsRemeasurement ||
      (nextDueAt != null &&
          !nextDueAt!.toUtc().isAfter(DateTime.now().toUtc()));

  double get stockCo2eKg => status == TreeStatus.alive && !isMeasurementLocked
      ? (latestValidMeasurement?.co2eKg ?? 0.0)
      : 0.0;

  double get stockCo2eTonnes => stockCo2eKg / 1000.0;

  double get annualCaptureKg =>
      status == TreeStatus.alive && !isMeasurementLocked
      ? annualFlux.annualCo2eKg
      : 0.0;

  double get annualCaptureTonnes => annualCaptureKg / 1000.0;

  /// Current approved stock minus the previous approved stock.
  double get changeSinceLastReadingKg {
    if (status != TreeStatus.alive || isMeasurementLocked) return 0.0;
    final current = latestValidMeasurement?.co2eKg;
    if (current == null) return 0.0;
    return current - (previousApprovedMeasurement?.co2eKg ?? 0.0);
  }

  double get changeSinceLastReadingTonnes => changeSinceLastReadingKg / 1000.0;

  /// Percentage change against the previous approved reading. Null when there
  /// is no previous reading (or it was zero).
  double? get changeSinceLastReadingPercent {
    final previous = previousApprovedMeasurement?.co2eKg;
    if (previous == null || previous <= 0) return null;
    return (changeSinceLastReadingKg / previous) * 100.0;
  }

  bool get hasValueDrop => changeSinceLastReadingKg < 0;

  /// Part of the approved stock that has not already been issued as credits.
  double get creditableIncreaseKg {
    final current = stockCo2eKg;
    final remaining = current - highestCreditedCo2eKg;
    return remaining > 0 ? remaining : 0.0;
  }

  double get creditableIncreaseTonnes => creditableIncreaseKg / 1000.0;
}

class HouseSummary {
  const HouseSummary({
    required this.houseId,
    required this.societyId,
    required this.houseNo,
    required this.block,
    required this.ownerName,
    required this.aliveTreeCount,
    required this.totalTreeCount,
    required double stockCo2eKg,
    required double stockCo2eTonnes,
    required CarbonEstimateRange stockRangeTonnes,
    required double annualCaptureKg,
    required double annualCaptureTonnes,
    this.hasModelledFlux = false,
    required this.trees,
    this.type = UnitType.home,
    CreditEstimateResult? creditEstimate,
    this.streetNo = '',
    this.propertyAddress = '',
    this.ownershipStatus = PropertyOwnershipStatus.owner,
    this.verificationStatus = HouseVerificationStatus.approved,
    this.rejectionReason,
    this.testingIdentitySkipped = false,
    this.createdBy,
  }) : _stockCo2eKg = stockCo2eKg,
       _stockRangeTonnes = stockRangeTonnes,
       _annualCaptureKg = annualCaptureKg,
       _creditEstimate = creditEstimate;

  final String houseId;
  final String societyId;
  final String houseNo;
  final String block;
  final String ownerName;
  final int aliveTreeCount;
  final int totalTreeCount;
  final double _stockCo2eKg;
  final CarbonEstimateRange _stockRangeTonnes;
  final double _annualCaptureKg;
  double get stockCo2eKg =>
      verificationStatus == HouseVerificationStatus.approved && trees.isNotEmpty
      ? trees.fold<double>(0, (sum, tree) => sum + tree.stockCo2eKg)
      : _stockCo2eKg;
  double get stockCo2eTonnes => stockCo2eKg / 1000.0;
  CarbonEstimateRange get stockRangeTonnes => CarbonEstimateRange.fromValue(
    stockCo2eTonnes,
    _stockRangeTonnes.uncertaintyPercent,
  );
  double get annualCaptureKg =>
      verificationStatus == HouseVerificationStatus.approved && trees.isNotEmpty
      ? trees.fold<double>(0, (sum, tree) => sum + tree.annualCaptureKg)
      : _annualCaptureKg;
  double get annualCaptureTonnes => annualCaptureKg / 1000.0;
  final bool hasModelledFlux;
  final List<TreeSummary> trees;
  final UnitType type;
  final CreditEstimateResult? _creditEstimate;
  final String streetNo;
  final String propertyAddress;
  final PropertyOwnershipStatus ownershipStatus;
  final HouseVerificationStatus verificationStatus;
  final String? rejectionReason;
  final bool testingIdentitySkipped;
  final String? createdBy;

  CreditEstimateResult? get creditEstimate {
    final template = _creditEstimate;
    if (template == null) return null;
    return CarbonCalculator(
      parameters: CarbonParameters(
        bufferPercent: template.bufferPercent,
        uncertaintyPercent: template.creditsRange.uncertaintyPercent,
      ),
    ).estimateCredits(annualCaptureTonnes: annualCaptureTonnes);
  }

  double get stockCarbonKg => stockCo2eKg / AppConstants.co2ToCarbonFactor;
  double get stockCarbonTonnes => stockCarbonKg / 1000.0;

  String get displayName {
    final prefix = type == UnitType.factory ? 'Factory' : 'House';
    return block.trim().isEmpty
        ? '$prefix $houseNo'
        : '$prefix $houseNo, $block';
  }
}

class SocietySummary {
  const SocietySummary({
    required this.societyId,
    required this.name,
    required this.city,
    required this.country,
    required this.inviteCode,
    this.poolId,
    required this.houseCount,
    required this.aliveTreeCount,
    required double stockCo2eKg,
    required double stockCo2eTonnes,
    required CarbonEstimateRange stockRangeTonnes,
    required double annualCaptureKg,
    required double annualCaptureTonnes,
    required this.hasModelledFlux,
    required CreditEstimateResult creditEstimate,
    required this.topHouses,
    required this.speciesMix,
    required List<TreeSummary> treesNeedingRemeasurement,
    required this.flaggedMeasurementsCount,
    this.status = SocietyStatus.approved,
    this.annualEmissionsKg = 0.0,
    this.annualEmissionsTonnes = 0.0,
    double netEmissionsTonnes = 0.0,
    this.publicTreeCount = 0,
    this.privateTreeCount = 0,
    this.pendingRequestsCount = 0,
    this.openComplaintsCount = 0,
    this.units = const [],
    this.publicTrees = const [],
  }) : _stockCo2eKg = stockCo2eKg,
       _stockRangeTonnes = stockRangeTonnes,
       _annualCaptureKg = annualCaptureKg,
       _initialCreditEstimate = creditEstimate,
       _initialTreesNeedingRemeasurement = treesNeedingRemeasurement;

  final String societyId;
  final String name;
  final String city;
  final String country;
  final String inviteCode;
  final String? poolId;
  final int houseCount;
  final int aliveTreeCount;
  final double _stockCo2eKg;
  final CarbonEstimateRange _stockRangeTonnes;
  final double _annualCaptureKg;
  final CreditEstimateResult _initialCreditEstimate;
  final List<TreeSummary> _initialTreesNeedingRemeasurement;
  final List<HouseSummary> units;
  final List<TreeSummary> publicTrees;
  double get stockCo2eKg => units.isEmpty && publicTrees.isEmpty
      ? _stockCo2eKg
      : units.fold<double>(0, (sum, unit) => sum + unit.stockCo2eKg) +
            publicTrees.fold<double>(0, (sum, tree) => sum + tree.stockCo2eKg);
  double get stockCo2eTonnes => stockCo2eKg / 1000.0;
  CarbonEstimateRange get stockRangeTonnes => CarbonEstimateRange.fromValue(
    stockCo2eTonnes,
    _stockRangeTonnes.uncertaintyPercent,
  );
  double get annualCaptureKg => units.isEmpty && publicTrees.isEmpty
      ? _annualCaptureKg
      : units.fold<double>(0, (sum, unit) => sum + unit.annualCaptureKg) +
            publicTrees.fold<double>(
              0,
              (sum, tree) => sum + tree.annualCaptureKg,
            );
  double get annualCaptureTonnes => annualCaptureKg / 1000.0;
  CreditEstimateResult get creditEstimate => CarbonCalculator(
    parameters: CarbonParameters(
      bufferPercent: _initialCreditEstimate.bufferPercent,
      uncertaintyPercent:
          _initialCreditEstimate.creditsRange.uncertaintyPercent,
    ),
  ).estimateCredits(annualCaptureTonnes: annualCaptureTonnes);
  List<TreeSummary> get treesNeedingRemeasurement =>
      units.isEmpty && publicTrees.isEmpty
      ? _initialTreesNeedingRemeasurement
      : [
          for (final unit in units)
            for (final tree in unit.trees)
              if (tree.isMeasurementLocked) tree,
          for (final tree in publicTrees)
            if (tree.isMeasurementLocked) tree,
        ];
  final bool hasModelledFlux;
  final List<HouseSummary> topHouses;
  final Map<String, int> speciesMix;
  final int flaggedMeasurementsCount;
  final SocietyStatus status;
  final double annualEmissionsKg;
  final double annualEmissionsTonnes;
  double get netEmissionsTonnes => annualEmissionsTonnes - annualCaptureTonnes;
  final int publicTreeCount;
  final int privateTreeCount;
  final int pendingRequestsCount;
  final int openComplaintsCount;

  double get stockCarbonKg => stockCo2eKg / AppConstants.co2ToCarbonFactor;
  double get stockCarbonTonnes => stockCarbonKg / 1000.0;
}

class PoolSummary {
  const PoolSummary({
    required this.poolId,
    required this.name,
    required this.region,
    required this.country,
    required this.groupCount,
    required this.unitCount,
    required this.aliveTreeCount,
    required double stockCo2eKg,
    required double stockCo2eTonnes,
    required CarbonEstimateRange stockRangeTonnes,
    required double annualCaptureKg,
    required double annualCaptureTonnes,
    required this.hasModelledFlux,
    required CreditEstimateResult creditEstimate,
    required this.groups,
  }) : _stockCo2eKg = stockCo2eKg,
       _stockRangeTonnes = stockRangeTonnes,
       _annualCaptureKg = annualCaptureKg,
       _initialCreditEstimate = creditEstimate;

  final String poolId;
  final String name;
  final String region;
  final String country;
  final int groupCount;
  final int unitCount;
  final int aliveTreeCount;
  final double _stockCo2eKg;
  final CarbonEstimateRange _stockRangeTonnes;
  final double _annualCaptureKg;
  final CreditEstimateResult _initialCreditEstimate;
  double get stockCo2eKg => groups.isEmpty
      ? _stockCo2eKg
      : groups.fold<double>(0, (sum, group) => sum + group.stockCo2eKg);
  double get stockCo2eTonnes => stockCo2eKg / 1000.0;
  CarbonEstimateRange get stockRangeTonnes => CarbonEstimateRange.fromValue(
    stockCo2eTonnes,
    _stockRangeTonnes.uncertaintyPercent,
  );
  double get annualCaptureKg => groups.isEmpty
      ? _annualCaptureKg
      : groups.fold<double>(0, (sum, group) => sum + group.annualCaptureKg);
  double get annualCaptureTonnes => annualCaptureKg / 1000.0;
  final bool hasModelledFlux;
  CreditEstimateResult get creditEstimate => CarbonCalculator(
    parameters: CarbonParameters(
      bufferPercent: _initialCreditEstimate.bufferPercent,
      uncertaintyPercent:
          _initialCreditEstimate.creditsRange.uncertaintyPercent,
    ),
  ).estimateCredits(annualCaptureTonnes: annualCaptureTonnes);
  final List<SocietySummary> groups;

  double get stockCarbonKg => stockCo2eKg / AppConstants.co2ToCarbonFactor;
  double get stockCarbonTonnes => stockCarbonKg / 1000.0;
}
