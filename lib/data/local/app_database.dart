import 'package:drift/drift.dart';

import '../../core/constants/app_constants.dart';
import '../../domain/models/seed_species.dart';

part 'app_database.g.dart';

class Pools extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get region => text().withDefault(const Constant(''))();
  TextColumn get country => text().withDefault(const Constant('Pakistan'))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get archivedAt => dateTime().nullable()();
  BoolColumn get synced => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

class Societies extends Table {
  TextColumn get id => text()();
  TextColumn get poolId => text().nullable()();
  TextColumn get name => text()();
  TextColumn get city => text()();
  TextColumn get region => text().withDefault(const Constant(''))();
  TextColumn get district => text().withDefault(const Constant(''))();
  TextColumn get country => text().withDefault(const Constant('Pakistan'))();
  BoolColumn get isGovernmentRegion =>
      boolean().withDefault(const Constant(false))();
  TextColumn get inviteCode => text()();
  TextColumn get status => text().withDefault(const Constant('approved'))();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  BoolColumn get synced => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

class Users extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get username => text().withDefault(const Constant(''))();
  TextColumn get emailOrPhone => text()();
  TextColumn get phone => text().withDefault(const Constant(''))();
  TextColumn get role => text().withDefault(const Constant('resident'))();
  TextColumn get societyId => text().nullable()();
  TextColumn get poolId => text().nullable()();
  TextColumn get status => text().withDefault(const Constant('active'))();
  BoolColumn get emailVerified =>
      boolean().withDefault(const Constant(false))();
  TextColumn get organizationName => text().withDefault(const Constant(''))();
  TextColumn get businessType => text().withDefault(const Constant(''))();
  TextColumn get buyerType =>
      text().withDefault(const Constant('individual'))();
  TextColumn get country => text().withDefault(const Constant('Pakistan'))();
  TextColumn get region => text().withDefault(const Constant(''))();
  TextColumn get district => text().withDefault(const Constant(''))();
  TextColumn get city => text().withDefault(const Constant(''))();
  TextColumn get jurisdictionType =>
      text().withDefault(const Constant('society'))();
  TextColumn get address => text().withDefault(const Constant(''))();
  TextColumn get contactPerson => text().withDefault(const Constant(''))();
  BoolColumn get buyerVerified =>
      boolean().withDefault(const Constant(false))();
  BoolColumn get registrationCompleted =>
      boolean().withDefault(const Constant(true))();
  BoolColumn get testingIdentityUnverified =>
      boolean().withDefault(const Constant(false))();
  TextColumn get passwordHash => text().withDefault(const Constant(''))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  BoolColumn get synced => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

class ResidentProfiles extends Table {
  TextColumn get userId => text()();
  TextColumn get societyId => text()();
  TextColumn get houseId => text().nullable()();
  TextColumn get nationalIdRef => text().withDefault(const Constant(''))();
  TextColumn get verificationStatus =>
      text().withDefault(const Constant('verified'))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  BoolColumn get synced => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {userId};
}

class Houses extends Table {
  TextColumn get id => text()();
  TextColumn get societyId => text()();
  TextColumn get houseNo => text()();
  TextColumn get block => text().withDefault(const Constant(''))();
  TextColumn get streetNo => text().withDefault(const Constant(''))();
  TextColumn get propertyAddress => text().withDefault(const Constant(''))();
  TextColumn get ownerName => text()();
  TextColumn get type => text().withDefault(const Constant('home'))();
  TextColumn get ownershipStatus =>
      text().withDefault(const Constant('owner'))();
  TextColumn get verificationStatus =>
      text().withDefault(const Constant('pending_verification'))();
  TextColumn get rejectionReason => text().nullable()();
  BoolColumn get testingIdentitySkipped =>
      boolean().withDefault(const Constant(false))();
  TextColumn get createdBy => text().nullable()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  BoolColumn get synced => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

class HouseMembers extends Table {
  TextColumn get houseId => text()();
  TextColumn get userId => text()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  BoolColumn get synced => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {houseId, userId};
}

class SocietyAreas extends Table {
  TextColumn get id => text()();
  TextColumn get societyId => text()();
  TextColumn get name => text()();
  TextColumn get areaType => text().withDefault(const Constant('park'))();
  RealColumn get areaHectares => real().withDefault(const Constant(0.0))();
  TextColumn get description => text().withDefault(const Constant(''))();
  TextColumn get assignedOfficerId => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  BoolColumn get synced => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('SpeciesRecord')
class SpeciesTable extends Table {
  TextColumn get id => text()();
  TextColumn get commonName => text()();
  TextColumn get localName => text().withDefault(const Constant(''))();
  TextColumn get scientificName => text()();
  RealColumn get woodDensity => real()();
  TextColumn get source => text()();
  BoolColumn get active => boolean().withDefault(const Constant(true))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  BoolColumn get synced => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

class Trees extends Table {
  TextColumn get id => text()();
  TextColumn get societyId => text().nullable()();
  TextColumn get houseId => text().nullable()();
  TextColumn get areaId => text().nullable()();
  TextColumn get speciesId => text()();
  TextColumn get label => text()();
  TextColumn get ownershipType =>
      text().withDefault(const Constant('private_resident'))();
  IntColumn get plantedYear => integer().nullable()();
  IntColumn get estimatedAgeYears => integer().nullable()();
  RealColumn get lat => real().nullable()();
  RealColumn get lng => real().nullable()();
  TextColumn get photoUrl => text().nullable()();
  TextColumn get notes => text().withDefault(const Constant(''))();
  TextColumn get status => text().withDefault(const Constant('alive'))();
  TextColumn get healthStatus =>
      text().withDefault(const Constant('healthy'))();
  TextColumn get verificationStatus =>
      text().withDefault(const Constant('pending_verification'))();
  TextColumn get verifiedBy => text().nullable()();
  DateTimeColumn get lastMeasuredAt => dateTime().nullable()();
  DateTimeColumn get nextDueAt => dateTime().nullable()();
  BoolColumn get isUnsupportedForm =>
      boolean().withDefault(const Constant(false))();
  BoolColumn get isDemoData => boolean().withDefault(const Constant(false))();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  TextColumn get createdBy => text()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  BoolColumn get synced => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

class TreeRequests extends Table {
  TextColumn get id => text()();
  TextColumn get societyId => text()();
  TextColumn get houseId => text().nullable()();
  TextColumn get areaId => text().nullable()();
  TextColumn get requestedBy => text()();
  TextColumn get speciesId => text()();
  TextColumn get label => text()();
  TextColumn get ownershipType =>
      text().withDefault(const Constant('private_resident'))();
  IntColumn get plantedYear => integer().nullable()();
  RealColumn get estimatedCircumferenceCm => real()();
  RealColumn get estimatedHeightM => real()();
  RealColumn get lat => real().nullable()();
  RealColumn get lng => real().nullable()();
  TextColumn get photoUrl => text().nullable()();
  TextColumn get notes => text().withDefault(const Constant(''))();
  TextColumn get status => text().withDefault(const Constant('pending'))();
  TextColumn get officerNotes => text().withDefault(const Constant(''))();
  DateTimeColumn get inspectionDate => dateTime().nullable()();
  TextColumn get reviewedBy => text().nullable()();
  TextColumn get approvedTreeId => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  BoolColumn get synced => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

/// Officer re-verification of an existing tree.
///
/// A row is created when an admin asks for re-verification (status
/// `requested`) or when an officer starts one directly (`pending`). The tree
/// keeps its previous verification status until the officer records a decision;
/// approved re-verifications add a new measurement and never issue credits.
class TreeReverifications extends Table {
  TextColumn get id => text()();
  TextColumn get treeId => text()();
  TextColumn get societyId => text()();
  TextColumn get requestedBy => text().nullable()();
  TextColumn get reason => text().withDefault(const Constant(''))();
  TextColumn get status => text().withDefault(const Constant('pending'))();
  TextColumn get photoUrl => text().nullable()();
  RealColumn get circumferenceCm => real().nullable()();
  RealColumn get heightM => real().nullable()();
  TextColumn get officerNotes => text().withDefault(const Constant(''))();
  TextColumn get reviewedBy => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  BoolColumn get synced => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

class TreeInspections extends Table {
  TextColumn get id => text()();
  TextColumn get treeId => text()();
  TextColumn get societyId => text()();
  TextColumn get inspectorId => text()();
  DateTimeColumn get inspectedAt => dateTime()();
  TextColumn get healthStatus =>
      text().withDefault(const Constant('healthy'))();
  RealColumn get observedCircumferenceCm => real().nullable()();
  RealColumn get observedHeightM => real().nullable()();
  TextColumn get notes => text().withDefault(const Constant(''))();
  TextColumn get photoUrl => text().nullable()();
  BoolColumn get followUpRequired =>
      boolean().withDefault(const Constant(false))();
  DateTimeColumn get createdAt => dateTime()();
  BoolColumn get synced => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

class Measurements extends Table {
  TextColumn get id => text()();
  TextColumn get treeId => text()();
  DateTimeColumn get measuredAt => dateTime()();
  RealColumn get circumferenceCm => real()();
  RealColumn get dbhCm => real()();
  RealColumn get heightM => real()();
  TextColumn get method => text().withDefault(const Constant('tape'))();
  TextColumn get photoUrl => text().nullable()();
  RealColumn get lat => real().nullable()();
  RealColumn get lng => real().nullable()();
  RealColumn get agbKg => real()();
  RealColumn get bgbKg => real()();
  RealColumn get biomassKg => real()();
  RealColumn get carbonKg => real()();
  RealColumn get co2eKg => real()();
  TextColumn get formulaVersion => text()();
  TextColumn get paramsJson => text().withDefault(const Constant('{}'))();
  TextColumn get flag => text().withDefault(const Constant('none'))();
  TextColumn get flagReason => text().nullable()();

  /// pending | approved | rejected. Source of truth for whether the row counts.
  TextColumn get status => text().withDefault(const Constant('approved'))();

  /// User who submitted the field reading (created_by is kept for audit).
  TextColumn get submittedBy => text().withDefault(const Constant(''))();
  TextColumn get verifiedBy => text().nullable()();
  TextColumn get createdBy => text()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  BoolColumn get synced => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

/// Append-only per-tree credit ledger.
///
/// Each row records a credit issuance and the cumulative approved CO2e at the
/// moment of issuance, which is the "highest CO2e already credited" used to
/// prevent double counting on later measurements.
class TreeCreditLedger extends Table {
  TextColumn get id => text()();
  TextColumn get treeId => text()();
  TextColumn get societyId => text().nullable()();
  TextColumn get measurementId => text().nullable()();
  RealColumn get creditedCo2eKg => real()();
  RealColumn get cumulativeCo2eKg => real()();
  TextColumn get issuedBy => text()();
  TextColumn get notes => text().withDefault(const Constant(''))();
  DateTimeColumn get issuedAt => dateTime()();
  DateTimeColumn get createdAt => dateTime()();
  BoolColumn get synced => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

class CarbonCalculations extends Table {
  TextColumn get id => text()();
  TextColumn get societyId => text()();
  TextColumn get treeId => text()();
  TextColumn get measurementId => text()();
  RealColumn get stockCo2eKg => real()();
  RealColumn get annualFluxKg => real()();
  TextColumn get methodologyVersion => text()();
  RealColumn get uncertaintyPercent =>
      real().withDefault(const Constant(20.0))();
  BoolColumn get isVerifiedRemoval =>
      boolean().withDefault(const Constant(false))();
  DateTimeColumn get calculatedAt => dateTime()();
  BoolColumn get synced => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

class PlantationCampaigns extends Table {
  TextColumn get id => text()();
  TextColumn get societyId => text()();
  TextColumn get areaId => text().nullable()();
  TextColumn get title => text()();
  TextColumn get description => text().withDefault(const Constant(''))();
  TextColumn get photoUrl => text().nullable()();
  TextColumn get locationText => text().withDefault(const Constant(''))();
  IntColumn get targetTrees => integer().withDefault(const Constant(50))();
  IntColumn get plantedTrees => integer().withDefault(const Constant(0))();
  DateTimeColumn get startDate => dateTime()();
  DateTimeColumn get endDate => dateTime()();
  TextColumn get status => text().withDefault(const Constant('active'))();
  TextColumn get createdBy => text()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  BoolColumn get synced => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

class TreeAdoptions extends Table {
  TextColumn get id => text()();
  TextColumn get campaignId => text().nullable()();
  TextColumn get treeId => text()();
  TextColumn get societyId => text()();
  TextColumn get userId => text()();
  TextColumn get notes => text().withDefault(const Constant(''))();
  TextColumn get status => text().withDefault(const Constant('pending'))();
  TextColumn get approvedBy => text().nullable()();
  DateTimeColumn get approvedAt => dateTime().nullable()();
  TextColumn get rejectionReason => text().nullable()();
  DateTimeColumn get careStartDate => dateTime().nullable()();
  DateTimeColumn get nextCareDue => dateTime().nullable()();
  DateTimeColumn get lastCareAt => dateTime().nullable()();
  DateTimeColumn get adoptedAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime().nullable()();
  BoolColumn get synced => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

class TreeCareLogs extends Table {
  TextColumn get id => text()();
  TextColumn get adoptionId => text()();
  TextColumn get treeId => text()();
  TextColumn get performedBy => text()();
  TextColumn get careType => text().withDefault(const Constant('watering'))();
  TextColumn get notes => text().withDefault(const Constant(''))();
  TextColumn get photoUrl => text().nullable()();
  DateTimeColumn get performedAt => dateTime()();
  TextColumn get status => text().withDefault(const Constant('logged'))();
  TextColumn get verifiedBy => text().nullable()();
  DateTimeColumn get verifiedAt => dateTime().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  BoolColumn get synced => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

class EmissionRecords extends Table {
  TextColumn get id => text()();
  TextColumn get societyId => text()();
  IntColumn get periodYear => integer()();
  IntColumn get periodMonth => integer()();
  TextColumn get category => text()();
  RealColumn get activityAmount => real()();
  TextColumn get activityUnit => text()();
  RealColumn get emissionFactor => real()();
  RealColumn get co2eKg => real()();
  TextColumn get notes => text().withDefault(const Constant(''))();
  TextColumn get recordedBy => text()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  BoolColumn get synced => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

class CarbonProjects extends Table {
  TextColumn get id => text()();
  TextColumn get societyId => text()();
  TextColumn get title => text()();
  TextColumn get description => text().withDefault(const Constant(''))();
  TextColumn get category =>
      text().withDefault(const Constant('urban_forestry'))();
  TextColumn get locationBoundary => text().withDefault(const Constant(''))();
  TextColumn get ownershipDocUrl => text().nullable()();
  TextColumn get baselineSummary => text().withDefault(const Constant(''))();
  TextColumn get additionalityNotes => text().withDefault(const Constant(''))();
  TextColumn get methodology =>
      text().withDefault(const Constant('Chave et al. (2014) + IPCC'))();
  TextColumn get monitoringPlan => text().withDefault(const Constant(''))();
  TextColumn get permanenceLeakageNotes =>
      text().withDefault(const Constant(''))();
  TextColumn get registryName => text().withDefault(const Constant(''))();
  TextColumn get registryProjectId => text().withDefault(const Constant(''))();
  IntColumn get vintageYear => integer()();
  RealColumn get estimatedTonnes => real().withDefault(const Constant(0.0))();
  RealColumn get verifiedTonnes => real().withDefault(const Constant(0.0))();
  RealColumn get issuedCredits => real().withDefault(const Constant(0.0))();
  RealColumn get availableCredits => real().withDefault(const Constant(0.0))();
  RealColumn get pricePerCreditUsd =>
      real().withDefault(const Constant(15.0))();
  TextColumn get status => text().withDefault(const Constant('draft'))();
  BoolColumn get isOfficiallyVerified =>
      boolean().withDefault(const Constant(false))();
  BoolColumn get isDemoData => boolean().withDefault(const Constant(false))();
  TextColumn get createdBy => text()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  BoolColumn get synced => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

class ProjectMonitorings extends Table {
  TextColumn get id => text()();
  TextColumn get projectId => text()();
  TextColumn get societyId => text()();
  DateTimeColumn get monitoredAt => dateTime()();
  TextColumn get monitoredBy => text()();
  RealColumn get observedStockTonnes => real()();
  RealColumn get observedSequestrationTonnes => real()();
  TextColumn get notes => text().withDefault(const Constant(''))();
  TextColumn get documentUrl => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  BoolColumn get synced => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

class VerificationRecords extends Table {
  TextColumn get id => text()();
  TextColumn get projectId => text()();
  TextColumn get verifierName => text()();
  TextColumn get standardName => text()();
  TextColumn get reportUrl => text().nullable()();
  RealColumn get verifiedTonnes => real()();
  TextColumn get status => text().withDefault(const Constant('pending'))();
  DateTimeColumn get verifiedAt => dateTime()();
  TextColumn get notes => text().withDefault(const Constant(''))();
  DateTimeColumn get createdAt => dateTime()();
  BoolColumn get synced => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

class CarbonCredits extends Table {
  TextColumn get id => text()();
  TextColumn get projectId => text()();
  TextColumn get serialPrefix => text()();
  IntColumn get vintageYear => integer()();
  RealColumn get totalCredits => real()();
  RealColumn get availableCredits => real()();
  RealColumn get retiredCredits => real().withDefault(const Constant(0.0))();
  TextColumn get status => text().withDefault(const Constant('issued'))();
  DateTimeColumn get createdAt => dateTime()();
  BoolColumn get synced => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

class MarketplaceListings extends Table {
  TextColumn get id => text()();
  TextColumn get projectId => text()();
  TextColumn get societyId => text()();
  IntColumn get vintageYear => integer()();
  TextColumn get standardName => text()();
  RealColumn get availableCredits => real()();
  RealColumn get pricePerCreditUsd => real()();
  TextColumn get currency => text().withDefault(const Constant('USD'))();
  TextColumn get status => text().withDefault(const Constant('active'))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  BoolColumn get synced => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

class Purchases extends Table {
  TextColumn get id => text()();
  TextColumn get listingId => text()();
  TextColumn get projectId => text()();
  TextColumn get societyId => text()();
  TextColumn get buyerId => text()();
  RealColumn get quantity => real()();
  RealColumn get unitPriceUsd => real()();
  RealColumn get totalAmountUsd => real()();
  TextColumn get status => text().withDefault(const Constant('requested'))();
  TextColumn get invoiceNumber => text()();
  TextColumn get paymentReference => text().nullable()();
  TextColumn get beneficiaryName => text().withDefault(const Constant(''))();
  TextColumn get retirementReason => text().withDefault(const Constant(''))();
  TextColumn get disputeNotes => text().nullable()();
  BoolColumn get isDemoData => boolean().withDefault(const Constant(false))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  BoolColumn get synced => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

class CreditTransactions extends Table {
  TextColumn get id => text()();
  TextColumn get purchaseId => text()();
  TextColumn get projectId => text()();
  TextColumn get fromEntity => text()();
  TextColumn get toBuyerId => text()();
  RealColumn get quantity => real()();
  TextColumn get txType => text()();
  TextColumn get referenceCode => text()();
  DateTimeColumn get createdAt => dateTime()();
  BoolColumn get synced => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

class CreditRetirements extends Table {
  TextColumn get id => text()();
  TextColumn get purchaseId => text()();
  TextColumn get projectId => text()();
  TextColumn get buyerId => text()();
  RealColumn get quantity => real()();
  TextColumn get serialRange => text()();
  TextColumn get beneficiary => text()();
  TextColumn get reason => text().withDefault(const Constant(''))();
  TextColumn get certificateCode => text()();
  DateTimeColumn get retiredAt => dateTime()();
  BoolColumn get synced => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

class Notifications extends Table {
  TextColumn get id => text()();
  TextColumn get userId => text().nullable()();
  TextColumn get societyId => text().nullable()();
  TextColumn get title => text()();
  TextColumn get body => text()();
  TextColumn get category => text().withDefault(const Constant('general'))();
  TextColumn get entityId => text().nullable()();
  BoolColumn get isRead => boolean().withDefault(const Constant(false))();
  DateTimeColumn get createdAt => dateTime()();
  BoolColumn get synced => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

class Documents extends Table {
  TextColumn get id => text()();
  TextColumn get societyId => text().nullable()();
  TextColumn get projectId => text().nullable()();
  TextColumn get title => text()();
  TextColumn get docType => text().withDefault(const Constant('general'))();
  TextColumn get fileUrl => text()();
  TextColumn get uploadedBy => text()();
  DateTimeColumn get createdAt => dateTime()();
  BoolColumn get synced => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

class Complaints extends Table {
  TextColumn get id => text()();
  TextColumn get societyId => text()();
  TextColumn get submittedBy => text()();
  TextColumn get treeId => text().nullable()();
  TextColumn get areaId => text().nullable()();
  TextColumn get title => text()();
  TextColumn get description => text()();
  TextColumn get category =>
      text().withDefault(const Constant('tree_damage'))();
  TextColumn get status => text().withDefault(const Constant('open'))();
  TextColumn get resolutionNotes => text().nullable()();
  TextColumn get resolvedBy => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  BoolColumn get synced => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

class GrowthRates extends Table {
  TextColumn get speciesId => text()();
  RealColumn get dbhIncrementCmPerYear => real()();
  TextColumn get source => text()();
  BoolColumn get isAssumption => boolean().withDefault(const Constant(true))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  BoolColumn get synced => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {speciesId};
}

class Settings extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();
  DateTimeColumn get updatedAt => dateTime()();
  BoolColumn get synced => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {key};
}

class Reports extends Table {
  TextColumn get id => text()();
  TextColumn get scope => text()();
  TextColumn get scopeId => text()();
  DateTimeColumn get generatedAt => dateTime()();
  TextColumn get fileUrl => text()();
  TextColumn get createdBy => text()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  BoolColumn get synced => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

class AuditLogs extends Table {
  TextColumn get id => text()();
  TextColumn get userId => text()();
  TextColumn get action => text()();
  TextColumn get entity => text()();
  TextColumn get entityId => text()();
  TextColumn get details => text().withDefault(const Constant('{}'))();
  DateTimeColumn get timestamp => dateTime()();
  BoolColumn get synced => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

@DriftDatabase(
  tables: [
    Pools,
    Societies,
    Users,
    ResidentProfiles,
    Houses,
    HouseMembers,
    SocietyAreas,
    SpeciesTable,
    Trees,
    TreeRequests,
    TreeReverifications,
    TreeInspections,
    Measurements,
    TreeCreditLedger,
    CarbonCalculations,
    PlantationCampaigns,
    TreeAdoptions,
    TreeCareLogs,
    EmissionRecords,
    CarbonProjects,
    ProjectMonitorings,
    VerificationRecords,
    CarbonCredits,
    MarketplaceListings,
    Purchases,
    CreditTransactions,
    CreditRetirements,
    Notifications,
    Documents,
    Complaints,
    GrowthRates,
    Settings,
    Reports,
    AuditLogs,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.e);

  @override
  int get schemaVersion => 17;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
      await _seedReferenceData();
    },
    onUpgrade: (m, from, to) async {
      if (from < 2) {
        await m.addColumn(societies, societies.status);
        await m.addColumn(users, users.status);
        await m.addColumn(users, users.emailVerified);
        await m.addColumn(users, users.organizationName);
        await m.addColumn(users, users.buyerVerified);
        await m.addColumn(trees, trees.societyId);
        await m.addColumn(trees, trees.areaId);
        await m.addColumn(trees, trees.ownershipType);
        await m.addColumn(trees, trees.estimatedAgeYears);
        await m.addColumn(trees, trees.healthStatus);
        await m.addColumn(trees, trees.verificationStatus);
        await m.addColumn(trees, trees.verifiedBy);
        await m.addColumn(measurements, measurements.verifiedBy);

        await m.createTable(residentProfiles);
        await m.createTable(societyAreas);
        await m.createTable(treeRequests);
        await m.createTable(treeInspections);
        await m.createTable(carbonCalculations);
        await m.createTable(plantationCampaigns);
        await m.createTable(treeAdoptions);
        await m.createTable(emissionRecords);
        await m.createTable(carbonProjects);
        await m.createTable(projectMonitorings);
        await m.createTable(verificationRecords);
        await m.createTable(carbonCredits);
        await m.createTable(marketplaceListings);
        await m.createTable(purchases);
        await m.createTable(creditTransactions);
        await m.createTable(creditRetirements);
        await m.createTable(notifications);
        await m.createTable(documents);
        await m.createTable(complaints);
      }
      if (from < 3) {
        await m.addColumn(users, users.phone);
        await m.addColumn(users, users.buyerType);
        await m.addColumn(users, users.country);
        await m.addColumn(users, users.address);
        await m.addColumn(users, users.contactPerson);
        await m.addColumn(users, users.testingIdentityUnverified);
        await m.addColumn(users, users.passwordHash);

        await m.addColumn(houses, houses.streetNo);
        await m.addColumn(houses, houses.propertyAddress);
        await m.addColumn(houses, houses.ownershipStatus);
        await m.addColumn(houses, houses.verificationStatus);
        await m.addColumn(houses, houses.rejectionReason);
        await m.addColumn(houses, houses.testingIdentitySkipped);
        await m.addColumn(houses, houses.createdBy);

        await m.addColumn(carbonProjects, carbonProjects.isDemoData);
        await m.addColumn(purchases, purchases.isDemoData);
      }
      if (from < 4) {
        await m.alterTable(TableMigration(trees));
      }
      if (from < 5) {
        await m.addColumn(users, users.username);
        await m.addColumn(trees, trees.isDemoData);
      }
      if (from < 6) {
        await m.createTable(pools);
        await m.addColumn(societies, societies.poolId);
        await m.addColumn(users, users.poolId);
        await m.addColumn(houses, houses.type);
      }
      if (from < 7) {
        await m.addColumn(users, users.businessType);
      }
      if (from < 8) {
        await m.addColumn(treeAdoptions, treeAdoptions.status);
        await m.addColumn(treeAdoptions, treeAdoptions.approvedBy);
        await m.addColumn(treeAdoptions, treeAdoptions.approvedAt);
        await m.addColumn(treeAdoptions, treeAdoptions.rejectionReason);
        await m.addColumn(treeAdoptions, treeAdoptions.careStartDate);
        await m.addColumn(treeAdoptions, treeAdoptions.nextCareDue);
        await m.addColumn(treeAdoptions, treeAdoptions.lastCareAt);
        await m.addColumn(treeAdoptions, treeAdoptions.updatedAt);
        await m.createTable(treeCareLogs);
      }
      if (from < 9) {
        await m.addColumn(societies, societies.deletedAt);
        await m.addColumn(houses, houses.deletedAt);
      }
      if (from < 10) {
        await m.addColumn(users, users.registrationCompleted);
      }
      if (from < 11) {
        await m.addColumn(measurements, measurements.status);
        await m.addColumn(measurements, measurements.submittedBy);
        await m.createTable(treeCreditLedger);
        // Existing rows: legacy "none" counts, "flagged"/"rejected" don't.
        await customStatement(
          "UPDATE measurements SET status = CASE "
          "WHEN flag = 'none' THEN 'approved' "
          "WHEN flag = 'rejected' THEN 'rejected' "
          "ELSE 'pending' END "
          "WHERE status IS NULL OR status = 'approved'",
        );
        await customStatement(
          'UPDATE measurements SET submitted_by = created_by '
          "WHERE submitted_by = ''",
        );
      }
      if (from < 12) {
        await m.createTable(treeReverifications);
      }
      if (from < 13) {
        await m.addColumn(plantationCampaigns, plantationCampaigns.photoUrl);
        await m.addColumn(
          plantationCampaigns,
          plantationCampaigns.locationText,
        );
      }
      if (from < 14) {
        await m.addColumn(trees, trees.lastMeasuredAt);
        await m.addColumn(trees, trees.nextDueAt);
      }
      if (from < 15) {
        await m.addColumn(pools, pools.archivedAt);
        await m.addColumn(societies, societies.region);
        await m.addColumn(societies, societies.isGovernmentRegion);
        await m.addColumn(users, users.region);
        await m.addColumn(users, users.jurisdictionType);
      }
      if (from < 16) {
        await m.addColumn(users, users.district);
        await m.addColumn(users, users.city);
      }
      if (from < 17) {
        await m.addColumn(societies, societies.district);
      }
    },
  );

  Future<void> _seedReferenceData() async {
    final now = DateTime.now().toUtc();
    await batch((b) {
      b.insertAll(
        speciesTable,
        kSeedSpecies
            .map(
              (s) => SpeciesTableCompanion.insert(
                id: s.id,
                commonName: s.commonName,
                localName: Value(s.localName),
                scientificName: s.scientificName,
                woodDensity: s.woodDensity,
                source: s.source,
                createdAt: now,
                updatedAt: now,
                synced: const Value(true),
              ),
            )
            .toList(),
        mode: InsertMode.insertOrIgnore,
      );

      b.insertAll(
        growthRates,
        kSeedSpecies
            .map(
              (s) => GrowthRatesCompanion.insert(
                speciesId: s.id,
                dbhIncrementCmPerYear: s.dbhIncrementCmPerYear,
                source: s.growthSource,
                isAssumption: const Value(true),
                createdAt: now,
                updatedAt: now,
                synced: const Value(true),
              ),
            )
            .toList(),
        mode: InsertMode.insertOrIgnore,
      );

      final defaultSettings = <String, String>{
        'root_shoot_ratio': AppConstants.defaultRootShootRatio.toString(),
        'carbon_fraction': AppConstants.defaultCarbonFraction.toString(),
        'co2_factor': AppConstants.co2ToCarbonFactor.toString(),
        'uncertainty_percent': AppConstants.defaultUncertaintyPercent
            .toString(),
        'buffer_percent': AppConstants.defaultBufferPercent.toString(),
        'formula_version': AppConstants.formulaVersion,
      };

      b.insertAll(
        settings,
        defaultSettings.entries
            .map(
              (e) => SettingsCompanion.insert(
                key: e.key,
                value: e.value,
                updatedAt: now,
                synced: const Value(true),
              ),
            )
            .toList(),
        mode: InsertMode.insertOrIgnore,
      );
    });
  }
}
