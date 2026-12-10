import '../../core/constants/app_constants.dart';
import 'carbon_calculation.dart';
import 'domain_enums.dart';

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
  final String? flagReason;
  final String? photoUrl;
  final double? lat;
  final double? lng;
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
  final List<MeasurementSummaryItem> allMeasurements;
  final FluxCalculationResult annualFlux;
  final bool needsRemeasurement;
  final bool hasFlaggedMeasurements;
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

  double get stockCo2eKg =>
      status == TreeStatus.alive ? (latestValidMeasurement?.co2eKg ?? 0.0) : 0.0;

  double get stockCo2eTonnes => stockCo2eKg / 1000.0;

  double get annualCaptureKg =>
      status == TreeStatus.alive ? annualFlux.annualCo2eKg : 0.0;

  double get annualCaptureTonnes => annualCaptureKg / 1000.0;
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
    required this.stockCo2eKg,
    required this.stockCo2eTonnes,
    required this.stockRangeTonnes,
    required this.annualCaptureKg,
    required this.annualCaptureTonnes,
    this.hasModelledFlux = false,
    required this.trees,
    this.type = UnitType.home,
    this.creditEstimate,
    this.streetNo = '',
    this.propertyAddress = '',
    this.ownershipStatus = PropertyOwnershipStatus.owner,
    this.verificationStatus = HouseVerificationStatus.approved,
    this.rejectionReason,
    this.testingIdentitySkipped = false,
  });

  final String houseId;
  final String societyId;
  final String houseNo;
  final String block;
  final String ownerName;
  final int aliveTreeCount;
  final int totalTreeCount;
  final double stockCo2eKg;
  final double stockCo2eTonnes;
  final CarbonEstimateRange stockRangeTonnes;
  final double annualCaptureKg;
  final double annualCaptureTonnes;
  final bool hasModelledFlux;
  final List<TreeSummary> trees;
  final UnitType type;
  final CreditEstimateResult? creditEstimate;
  final String streetNo;
  final String propertyAddress;
  final PropertyOwnershipStatus ownershipStatus;
  final HouseVerificationStatus verificationStatus;
  final String? rejectionReason;
  final bool testingIdentitySkipped;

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
    required this.stockCo2eKg,
    required this.stockCo2eTonnes,
    required this.stockRangeTonnes,
    required this.annualCaptureKg,
    required this.annualCaptureTonnes,
    required this.hasModelledFlux,
    required this.creditEstimate,
    required this.topHouses,
    required this.speciesMix,
    required this.treesNeedingRemeasurement,
    required this.flaggedMeasurementsCount,
    this.status = SocietyStatus.approved,
    this.annualEmissionsKg = 0.0,
    this.annualEmissionsTonnes = 0.0,
    this.netEmissionsTonnes = 0.0,
    this.publicTreeCount = 0,
    this.privateTreeCount = 0,
    this.pendingRequestsCount = 0,
    this.openComplaintsCount = 0,
  });

  final String societyId;
  final String name;
  final String city;
  final String country;
  final String inviteCode;
  final String? poolId;
  final int houseCount;
  final int aliveTreeCount;
  final double stockCo2eKg;
  final double stockCo2eTonnes;
  final CarbonEstimateRange stockRangeTonnes;
  final double annualCaptureKg;
  final double annualCaptureTonnes;
  final bool hasModelledFlux;
  final CreditEstimateResult creditEstimate;
  final List<HouseSummary> topHouses;
  final Map<String, int> speciesMix;
  final List<TreeSummary> treesNeedingRemeasurement;
  final int flaggedMeasurementsCount;
  final SocietyStatus status;
  final double annualEmissionsKg;
  final double annualEmissionsTonnes;
  final double netEmissionsTonnes;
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
    required this.stockCo2eKg,
    required this.stockCo2eTonnes,
    required this.stockRangeTonnes,
    required this.annualCaptureKg,
    required this.annualCaptureTonnes,
    required this.hasModelledFlux,
    required this.creditEstimate,
    required this.groups,
  });

  final String poolId;
  final String name;
  final String region;
  final String country;
  final int groupCount;
  final int unitCount;
  final int aliveTreeCount;
  final double stockCo2eKg;
  final double stockCo2eTonnes;
  final CarbonEstimateRange stockRangeTonnes;
  final double annualCaptureKg;
  final double annualCaptureTonnes;
  final bool hasModelledFlux;
  final CreditEstimateResult creditEstimate;
  final List<SocietySummary> groups;

  double get stockCarbonKg => stockCo2eKg / AppConstants.co2ToCarbonFactor;
  double get stockCarbonTonnes => stockCarbonKg / 1000.0;
}
