enum UserRole {
  superAdmin('super_admin', 'Super Admin'),
  societyAdmin('society_admin', 'Group / Estate Admin'),
  poolAdmin('pool_admin', 'Pool Admin'),
  resident('resident', 'Resident'),
  commercial('commercial', 'Commercial'),
  environmentalOfficer('environmental_officer', 'Environmental Officer'),
  carbonCreditBuyer('carbon_credit_buyer', 'Carbon Credit Buyer');

  const UserRole(this.dbValue, this.label);
  final String dbValue;
  final String label;

  bool get isSuperAdmin => this == superAdmin;
  bool get isSocietyAdmin => this == societyAdmin;
  bool get isPoolAdmin => this == poolAdmin;
  bool get isAdmin => this == societyAdmin || this == superAdmin;
  bool get isOfficer => this == environmentalOfficer;
  bool get isResident => this == resident;
  bool get isCommercial => this == commercial;

  /// Residents and commercial businesses follow the same society-bound
  /// submission flow (unit application, tree requests, complaints).
  bool get isResidentLike => this == resident || this == commercial;
  bool get isBuyer => this == carbonCreditBuyer;

  /// Whether the user belongs to a specific Group / Estate (Super Admin, Pool Admin & Buyer are not bound to one society).
  bool get requiresSociety =>
      this == societyAdmin ||
      this == resident ||
      this == commercial ||
      this == environmentalOfficer;

  /// Whether the user is scoped to a Pool.
  bool get requiresPool => this == poolAdmin;

  bool get isSocietyStaff =>
      this == environmentalOfficer ||
      this == societyAdmin ||
      this == superAdmin;

  /// Only Environmental Officers verify trees and tree measurements.
  bool get canVerifyTrees => this == environmentalOfficer;

  /// Only Environmental Officers record/verify official measurements.
  bool get canManageVerifiedMeasurements => this == environmentalOfficer;

  bool get canManageSociety =>
      this == societyAdmin || this == superAdmin;

  bool get canManageEmissions =>
      this == environmentalOfficer ||
      this == societyAdmin ||
      this == superAdmin;

  bool get canManageProjects =>
      this == societyAdmin || this == superAdmin;

  bool get canVerifyBuyerPayments =>
      this == societyAdmin || this == superAdmin;

  bool get canBrowseMarketplace => true;

  /// Only verified Carbon Credit Buyers may buy credits. Super Admin governs
  /// the platform and must not hold a commercial interest in its marketplace.
  bool get canPurchaseCredits => this == carbonCreditBuyer;

  /// Only Residents and Carbon Credit Buyers have public self-registration.
  /// Society Admins and Environmental Officers are created exclusively by Super Admin.
  bool get canPublicSelfRegister =>
      this == resident || this == commercial || this == carbonCreditBuyer;

  static UserRole fromDb(String value) {
    return UserRole.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => UserRole.resident,
    );
  }
}

enum UnitType {
  home('home', 'Home'),
  shop('shop', 'Shop'),
  office('office', 'Office'),
  factory('factory', 'Factory');

  const UnitType(this.dbValue, this.label);
  final String dbValue;
  final String label;

  static UnitType fromDb(String value) {
    return UnitType.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => UnitType.home,
    );
  }
}

enum UserAccountStatus {
  active('active', 'Active'),
  suspended('suspended', 'Suspended');

  const UserAccountStatus(this.dbValue, this.label);
  final String dbValue;
  final String label;

  static UserAccountStatus fromDb(String value) {
    return UserAccountStatus.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => UserAccountStatus.active,
    );
  }
}

enum SocietyStatus {
  pending('pending', 'Pending Approval'),
  approved('approved', 'Approved'),
  suspended('suspended', 'Suspended');

  const SocietyStatus(this.dbValue, this.label);
  final String dbValue;
  final String label;

  static SocietyStatus fromDb(String value) {
    return SocietyStatus.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => SocietyStatus.approved,
    );
  }
}

enum AreaType {
  park('park', 'Park'),
  road('road', 'Road / Avenue'),
  greenBelt('green_belt', 'Green Belt'),
  plot('plot', 'Residential Plot / Block');

  const AreaType(this.dbValue, this.label);
  final String dbValue;
  final String label;

  static AreaType fromDb(String value) {
    return AreaType.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => AreaType.park,
    );
  }
}

enum TreeStatus {
  alive('alive', 'Alive'),
  dead('dead', 'Dead'),
  removed('removed', 'Removed');

  const TreeStatus(this.dbValue, this.label);
  final String dbValue;
  final String label;

  static TreeStatus fromDb(String value) {
    return TreeStatus.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => TreeStatus.alive,
    );
  }
}

enum TreeOwnershipType {
  privateResident('private_resident', 'Private Resident'),
  publicSociety('public_society', 'Public Society');

  const TreeOwnershipType(this.dbValue, this.label);
  final String dbValue;
  final String label;

  static TreeOwnershipType fromDb(String value) {
    return TreeOwnershipType.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => TreeOwnershipType.privateResident,
    );
  }
}

enum TreeHealthStatus {
  healthy('healthy', 'Healthy'),
  stressed('stressed', 'Stressed'),
  diseased('diseased', 'Diseased'),
  damaged('damaged', 'Damaged'),
  dead('dead', 'Dead');

  const TreeHealthStatus(this.dbValue, this.label);
  final String dbValue;
  final String label;

  static TreeHealthStatus fromDb(String value) {
    return TreeHealthStatus.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => TreeHealthStatus.healthy,
    );
  }
}

enum TreeVerificationStatus {
  pending('pending', 'Pending'),
  verified('verified', 'Verified'),
  rejected('rejected', 'Rejected');

  const TreeVerificationStatus(this.dbValue, this.label);
  final String dbValue;
  final String label;

  static TreeVerificationStatus fromDb(String value) {
    return TreeVerificationStatus.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => TreeVerificationStatus.verified,
    );
  }
}

enum TreeRequestStatus {
  pending('pending', 'Pending'),
  needsInfo('needs_info', 'Needs Info'),
  inspectionScheduled('inspection_scheduled', 'Inspection Scheduled'),
  approved('approved', 'Approved'),
  rejected('rejected', 'Rejected');

  const TreeRequestStatus(this.dbValue, this.label);
  final String dbValue;
  final String label;

  static TreeRequestStatus fromDb(String value) {
    return TreeRequestStatus.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => TreeRequestStatus.pending,
    );
  }
}

enum MeasurementMethod {
  manual('manual', 'Manual'),
  tape('tape', 'Tape'),
  angle('angle', 'Angle Tool'),
  guided('guided', 'Guided Camera'),
  ar('ar', 'AR'),
  ai('ai', 'AI');

  const MeasurementMethod(this.dbValue, this.label);
  final String dbValue;
  final String label;

  static MeasurementMethod fromDb(String value) {
    return MeasurementMethod.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => MeasurementMethod.manual,
    );
  }
}

/// Lifecycle of a tree measurement.
///
/// Only [approved] measurements feed carbon stock, growth, house totals and
/// society totals. [pending] submissions wait for an officer review, and
/// [rejected] rows are kept permanently for audit (measurements are append-only).
enum MeasurementStatus {
  pending('pending', 'Pending review'),
  approved('approved', 'Approved'),
  rejected('rejected', 'Rejected');

  const MeasurementStatus(this.dbValue, this.label);
  final String dbValue;
  final String label;

  bool get isApproved => this == MeasurementStatus.approved;

  /// Maps the legacy [MeasurementFlag] storage to the new lifecycle.
  static MeasurementStatus fromFlagDb(String value) {
    switch (value) {
      case 'none':
      case 'approved':
        return MeasurementStatus.approved;
      case 'rejected':
        return MeasurementStatus.rejected;
      case 'flagged':
      case 'pending':
      default:
        return MeasurementStatus.pending;
    }
  }

  MeasurementFlag get flag {
    switch (this) {
      case MeasurementStatus.approved:
        return MeasurementFlag.none;
      case MeasurementStatus.pending:
        return MeasurementFlag.pending;
      case MeasurementStatus.rejected:
        return MeasurementFlag.rejected;
    }
  }

  static MeasurementStatus fromDb(String value) {
    return MeasurementStatus.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => MeasurementStatus.pending,
    );
  }
}

enum MeasurementFlag {
  none('none', 'Approved'),
  pending('pending', 'Pending review'),
  flagged('flagged', 'Flagged'),
  rejected('rejected', 'Rejected');

  const MeasurementFlag(this.dbValue, this.label);
  final String dbValue;
  final String label;

  /// Pending, flagged and rejected rows never contribute to carbon totals.
  bool get isExcludedFromTotals => this != none;

  bool get isApproved => this == none;

  MeasurementStatus get status {
    switch (this) {
      case MeasurementFlag.none:
        return MeasurementStatus.approved;
      case MeasurementFlag.pending:
      case MeasurementFlag.flagged:
        return MeasurementStatus.pending;
      case MeasurementFlag.rejected:
        return MeasurementStatus.rejected;
    }
  }

  static MeasurementFlag fromDb(String value) {
    return MeasurementFlag.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => MeasurementFlag.pending,
    );
  }
}

enum CampaignStatus {
  upcoming('upcoming', 'Upcoming'),
  active('active', 'Active'),
  completed('completed', 'Completed'),
  cancelled('cancelled', 'Cancelled / Removed');

  const CampaignStatus(this.dbValue, this.label);
  final String dbValue;
  final String label;

  static CampaignStatus fromDb(String value) {
    return CampaignStatus.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => CampaignStatus.active,
    );
  }
}

enum EmissionCategory {
  electricity('electricity', 'Grid Electricity', 'kWh', 0.52),
  dieselGenerator('diesel_generator', 'Diesel Generators', 'L', 2.68),
  vehicles('vehicles', 'Society Vehicles / Fuel', 'L', 2.31),
  waste('waste', 'Solid Waste', 'kg', 0.45),
  waterPumping('water_pumping', 'Water Pumping', 'kWh', 0.52),
  other('other', 'Other Sources', 'unit', 1.0);

  const EmissionCategory(
    this.dbValue,
    this.label,
    this.defaultUnit,
    this.defaultFactorKgPerUnit,
  );
  final String dbValue;
  final String label;
  final String defaultUnit;
  final double defaultFactorKgPerUnit;

  static EmissionCategory fromDb(String value) {
    return EmissionCategory.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => EmissionCategory.other,
    );
  }
}

enum HouseVerificationStatus {
  pending('pending_verification', 'Pending Society Verification'),
  needsInfo('needs_info', 'Additional Info Required'),
  approved('approved', 'Approved'),
  rejected('rejected', 'Rejected'),
  suspended('suspended', 'Suspended by Admin'),
  removed('removed', 'Removed by Admin');

  const HouseVerificationStatus(this.dbValue, this.label);
  final String dbValue;
  final String label;

  static HouseVerificationStatus fromDb(String value) {
    return HouseVerificationStatus.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => HouseVerificationStatus.pending,
    );
  }
}

enum PropertyOwnershipStatus {
  owner('owner', 'Owner'),
  tenant('tenant', 'Tenant');

  const PropertyOwnershipStatus(this.dbValue, this.label);
  final String dbValue;
  final String label;

  static PropertyOwnershipStatus fromDb(String value) {
    return PropertyOwnershipStatus.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => PropertyOwnershipStatus.owner,
    );
  }
}

enum BuyerType {
  individual('individual', 'Individual Buyer'),
  company('company', 'Company'),
  organization('organization', 'Organization');

  const BuyerType(this.dbValue, this.label);
  final String dbValue;
  final String label;

  static BuyerType fromDb(String value) {
    return BuyerType.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => BuyerType.individual,
    );
  }
}

enum SimulatedPaymentOutcome {
  success('paid', 'Simulated Payment: Success'),
  pending('requested', 'Simulated Payment: Pending'),
  failed('failed', 'Simulated Payment: Failed');

  const SimulatedPaymentOutcome(this.dbValue, this.label);
  final String dbValue;
  final String label;
}

enum CarbonProjectStatus {
  draft('draft', 'Draft'),
  underReview('under_review', 'Under Review'),
  documentationRequired('documentation_required', 'Documentation Required'),
  submittedForValidation(
      'submitted_for_validation', 'Submitted for Validation'),
  validated('validated', 'Validated'),
  underVerification('under_verification', 'Under Verification'),
  verified('verified', 'Verified'),
  creditsIssued('credits_issued', 'Credits Issued'),
  listedForSale('listed_for_sale', 'Listed for Sale'),
  completed('completed', 'Completed'),
  rejected('rejected', 'Rejected');

  const CarbonProjectStatus(this.dbValue, this.label);
  final String dbValue;
  final String label;

  static CarbonProjectStatus fromDb(String value) {
    if (value == 'submitted') return CarbonProjectStatus.submittedForValidation;
    if (value == 'listed') return CarbonProjectStatus.listedForSale;
    if (value == 'suspended') return CarbonProjectStatus.rejected;
    return CarbonProjectStatus.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => CarbonProjectStatus.draft,
    );
  }
}

enum PurchaseStatus {
  requested('requested', 'Requested'),
  approved('approved', 'Approved'),
  paid('paid', 'Paid'),
  transferred('transferred', 'Credits Transferred'),
  retired('retired', 'Retired'),
  disputed('disputed', 'Disputed'),
  cancelled('cancelled', 'Cancelled');

  const PurchaseStatus(this.dbValue, this.label);
  final String dbValue;
  final String label;

  static PurchaseStatus fromDb(String value) {
    return PurchaseStatus.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => PurchaseStatus.requested,
    );
  }
}

enum ComplaintStatus {
  open('open', 'Open'),
  inReview('in_review', 'In Review'),
  resolved('resolved', 'Resolved'),
  dismissed('dismissed', 'Dismissed');

  const ComplaintStatus(this.dbValue, this.label);
  final String dbValue;
  final String label;

  static ComplaintStatus fromDb(String value) {
    return ComplaintStatus.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => ComplaintStatus.open,
    );
  }
}
