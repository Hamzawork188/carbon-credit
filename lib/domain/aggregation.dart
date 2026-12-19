import 'models/carbon_calculation.dart';
import 'models/domain_enums.dart';
import 'models/tree_summary.dart';
import 'services/carbon_calculator.dart';

/// Pure domain aggregation for the three-level hierarchy:
/// Unit (House: home | factory) -> Group / Estate (Society) -> Pool.
///
/// All totals, ranges, and estimated credits at every level are computed here
/// so UI screens never perform their own sums.
class CarbonAggregation {
  CarbonAggregation._();

  /// Estimates non-certified credits from annual capture (tCO2e/yr) using the
  /// configured buffer percentage and uncertainty range.
  static CreditEstimateResult estimateCredits({
    required double annualCaptureTonnes,
    CarbonParameters parameters = const CarbonParameters(),
  }) {
    return CarbonCalculator(parameters: parameters).estimateCredits(
      annualCaptureTonnes: annualCaptureTonnes,
      bufferPercent: parameters.bufferPercent,
    );
  }

  /// Aggregates alive [trees] into a Unit ([HouseSummary]).
  static HouseSummary aggregateUnit({
    required String houseId,
    required String societyId,
    required String houseNo,
    String block = '',
    String streetNo = '',
    String propertyAddress = '',
    required String ownerName,
    UnitType type = UnitType.home,
    PropertyOwnershipStatus ownershipStatus = PropertyOwnershipStatus.owner,
    HouseVerificationStatus verificationStatus =
        HouseVerificationStatus.approved,
    String? rejectionReason,
    bool testingIdentitySkipped = false,
    String? createdBy,
    required List<TreeSummary> trees,
    CarbonParameters parameters = const CarbonParameters(),
  }) {
    final houseCounts = verificationStatus == HouseVerificationStatus.approved;
    final aliveTrees = houseCounts
        ? trees
              .where(
                (t) =>
                    t.status == TreeStatus.alive &&
                    t.verificationStatus == TreeVerificationStatus.verified,
              )
              .toList()
        : <TreeSummary>[];
    final stockKg = aliveTrees.fold<double>(0.0, (s, t) => s + t.stockCo2eKg);
    final fluxKg = aliveTrees.fold<double>(
      0.0,
      (s, t) => s + t.annualCaptureKg,
    );
    final stockTonnes = stockKg / 1000.0;
    final fluxTonnes = fluxKg / 1000.0;
    final hasModelled = aliveTrees.any((t) => t.annualFlux.isModelled);

    return HouseSummary(
      houseId: houseId,
      societyId: societyId,
      houseNo: houseNo,
      block: block,
      streetNo: streetNo,
      propertyAddress: propertyAddress,
      ownerName: ownerName,
      type: type,
      ownershipStatus: ownershipStatus,
      verificationStatus: verificationStatus,
      rejectionReason: rejectionReason,
      testingIdentitySkipped: testingIdentitySkipped,
      createdBy: createdBy,
      aliveTreeCount: aliveTrees.length,
      totalTreeCount: trees.length,
      stockCo2eKg: stockKg,
      stockCo2eTonnes: stockTonnes,
      stockRangeTonnes: CarbonEstimateRange.fromValue(
        stockTonnes,
        parameters.uncertaintyPercent,
      ),
      annualCaptureKg: fluxKg,
      annualCaptureTonnes: fluxTonnes,
      hasModelledFlux: hasModelled,
      creditEstimate: estimateCredits(
        annualCaptureTonnes: fluxTonnes,
        parameters: parameters,
      ),
      trees: trees,
    );
  }

  /// Aggregates [units] and [publicTrees] into a Group / Estate ([SocietySummary]).
  static SocietySummary aggregateGroup({
    required String societyId,
    required String name,
    required String city,
    required String country,
    required String inviteCode,
    String? poolId,
    SocietyStatus status = SocietyStatus.approved,
    required List<HouseSummary> units,
    List<TreeSummary> publicTrees = const [],
    Map<String, int> speciesMix = const {},
    List<TreeSummary> treesNeedingRemeasurement = const [],
    int flaggedMeasurementsCount = 0,
    double annualEmissionsKg = 0.0,
    int? publicTreeCount,
    int? privateTreeCount,
    int pendingRequestsCount = 0,
    int openComplaintsCount = 0,
    CarbonParameters parameters = const CarbonParameters(),
  }) {
    final alivePublicTrees = publicTrees
        .where(
          (t) =>
              t.status == TreeStatus.alive &&
              t.verificationStatus == TreeVerificationStatus.verified,
        )
        .toList();

    final unitStockKg = units.fold<double>(0.0, (s, u) => s + u.stockCo2eKg);
    final publicStockKg = alivePublicTrees.fold<double>(
      0.0,
      (s, t) => s + t.stockCo2eKg,
    );
    final stockKg = unitStockKg + publicStockKg;

    final unitFluxKg = units.fold<double>(0.0, (s, u) => s + u.annualCaptureKg);
    final publicFluxKg = alivePublicTrees.fold<double>(
      0.0,
      (s, t) => s + t.annualCaptureKg,
    );
    final fluxKg = unitFluxKg + publicFluxKg;

    final stockTonnes = stockKg / 1000.0;
    final fluxTonnes = fluxKg / 1000.0;
    final aliveTrees =
        units.fold<int>(0, (s, u) => s + u.aliveTreeCount) +
        alivePublicTrees.length;
    final hasModelled =
        units.any((u) => u.hasModelledFlux) ||
        alivePublicTrees.any((t) => t.annualFlux.isModelled);

    final topHouses = [...units]
      ..sort((a, b) => b.stockCo2eKg.compareTo(a.stockCo2eKg));

    final annualEmissionsTonnes = annualEmissionsKg / 1000.0;
    final netEmissionsTonnes = annualEmissionsTonnes - fluxTonnes;

    return SocietySummary(
      societyId: societyId,
      name: name,
      city: city,
      country: country,
      inviteCode: inviteCode,
      poolId: poolId,
      status: status,
      // Pending/rejected units stay visible in topHouses for admins but do
      // not count toward the society's approved house total.
      houseCount: units
          .where(
            (u) => u.verificationStatus == HouseVerificationStatus.approved,
          )
          .length,
      aliveTreeCount: aliveTrees,
      stockCo2eKg: stockKg,
      stockCo2eTonnes: stockTonnes,
      stockRangeTonnes: CarbonEstimateRange.fromValue(
        stockTonnes,
        parameters.uncertaintyPercent,
      ),
      annualCaptureKg: fluxKg,
      annualCaptureTonnes: fluxTonnes,
      annualEmissionsKg: annualEmissionsKg,
      annualEmissionsTonnes: annualEmissionsTonnes,
      netEmissionsTonnes: netEmissionsTonnes,
      hasModelledFlux: hasModelled,
      creditEstimate: estimateCredits(
        annualCaptureTonnes: fluxTonnes,
        parameters: parameters,
      ),
      topHouses: topHouses,
      speciesMix: speciesMix,
      treesNeedingRemeasurement: treesNeedingRemeasurement,
      flaggedMeasurementsCount: flaggedMeasurementsCount,
      units: units,
      publicTrees: alivePublicTrees,
      publicTreeCount: publicTreeCount ?? alivePublicTrees.length,
      privateTreeCount:
          privateTreeCount ??
          units.fold<int>(0, (s, u) => s + u.aliveTreeCount),
      pendingRequestsCount: pendingRequestsCount,
      openComplaintsCount: openComplaintsCount,
    );
  }

  /// Aggregates [groups] into a Pool ([PoolSummary]).
  static PoolSummary aggregatePool({
    required String poolId,
    required String name,
    String region = '',
    String country = 'Pakistan',
    required List<SocietySummary> groups,
    CarbonParameters parameters = const CarbonParameters(),
  }) {
    final unitCount = groups.fold<int>(0, (s, g) => s + g.houseCount);
    final aliveTreeCount = groups.fold<int>(0, (s, g) => s + g.aliveTreeCount);
    final stockKg = groups.fold<double>(0.0, (s, g) => s + g.stockCo2eKg);
    final fluxKg = groups.fold<double>(0.0, (s, g) => s + g.annualCaptureKg);
    final stockTonnes = stockKg / 1000.0;
    final fluxTonnes = fluxKg / 1000.0;
    final hasModelled = groups.any((g) => g.hasModelledFlux);

    final sortedGroups = [...groups]
      ..sort((a, b) => b.stockCo2eKg.compareTo(a.stockCo2eKg));

    return PoolSummary(
      poolId: poolId,
      name: name,
      region: region,
      country: country,
      groupCount: groups.length,
      unitCount: unitCount,
      aliveTreeCount: aliveTreeCount,
      stockCo2eKg: stockKg,
      stockCo2eTonnes: stockTonnes,
      stockRangeTonnes: CarbonEstimateRange.fromValue(
        stockTonnes,
        parameters.uncertaintyPercent,
      ),
      annualCaptureKg: fluxKg,
      annualCaptureTonnes: fluxTonnes,
      hasModelledFlux: hasModelled,
      creditEstimate: estimateCredits(
        annualCaptureTonnes: fluxTonnes,
        parameters: parameters,
      ),
      groups: sortedGroups,
    );
  }
}
