import '../models/domain_enums.dart';

/// Centralized, reusable authorization rules for UI, navigation, and repository checks.
///
///Note: Client-side checks are for UX and defense-in-depth; Supabase RLS and
/// SECURITY DEFINER RPCs are the authoritative security boundary in cloud mode.
class AuthorizationService {
  const AuthorizationService._();

  /// Approved application roles:
  /// 6 core roles (super_admin, society_admin, environmental_officer, resident,
  /// commercial, carbon_credit_buyer) + 1 explicitly approved hierarchical role
  /// (pool_admin).
  static bool isReadOnly(UserRole role) => role == UserRole.poolAdmin;

  static bool canManagePlatform(UserRole role) => role == UserRole.superAdmin;

  static bool canViewPool(UserRole role) =>
      role == UserRole.poolAdmin || role == UserRole.superAdmin;

  static bool canViewGroupDashboard(UserRole role) =>
      role == UserRole.societyAdmin ||
      role == UserRole.environmentalOfficer ||
      role == UserRole.poolAdmin ||
      role == UserRole.superAdmin;

  static bool canManageSociety(UserRole role) =>
      role == UserRole.societyAdmin || role == UserRole.superAdmin;

  /// Only Society Admin and Super Admin can approve/reject house ownership.
  /// Environmental Officers cannot approve house ownership.
  static bool canApproveHouse(UserRole role) =>
      role == UserRole.societyAdmin || role == UserRole.superAdmin;

  /// Officers and administrators can soft-remove trees in their authorized
  /// society; the database RPC enforces the same scope.
  static bool canDeleteTree(UserRole role) =>
      role == UserRole.environmentalOfficer ||
      role == UserRole.societyAdmin ||
      role == UserRole.superAdmin;

  /// Only Environmental Officers verify trees, tree requests, and measurements.
  static bool canVerifyTrees(UserRole role) =>
      role == UserRole.environmentalOfficer;

  /// All private trees must be submitted as requests from inside an approved house
  /// and verified by an Environmental Officer. Nobody bypasses verification.
  static bool canAddInventoryTreeDirectly(UserRole role) => false;

  static bool canRecordOfficialMeasurement(UserRole role) =>
      role == UserRole.environmentalOfficer;

  /// Only the resident/commercial owner may edit & resubmit unverified/rejected trees.
  /// Officers, admins, buyers, and pool admins cannot edit or resubmit submissions.
  static bool canEditTree(UserRole role, {required bool isVerified}) {
    if (!role.isResidentLike) {
      return false;
    }
    return !isVerified;
  }

  static bool canSubmitHouseApplication(UserRole role) =>
      role.isResidentLike ||
      role == UserRole.societyAdmin ||
      role == UserRole.superAdmin;

  /// Residents and commercial members submit tree requests from inside an approved house.
  /// Officers cannot submit or resubmit tree requests.
  static bool canSubmitTreeRequest(UserRole role) => role.isResidentLike;

  static bool canManageListings(UserRole role) =>
      role == UserRole.societyAdmin || role == UserRole.superAdmin;

  static bool canVerifyBuyerPayment(UserRole role) =>
      role == UserRole.societyAdmin || role == UserRole.superAdmin;

  static bool canManageUsers(UserRole role) => role == UserRole.superAdmin;

  static bool canRecordOfficialVerification(UserRole role) =>
      role == UserRole.superAdmin;

  static bool canPurchaseCredits(UserRole role, {required bool buyerVerified}) {
    // Super Admin never buys credits: separation of duties.
    return role == UserRole.carbonCreditBuyer && buyerVerified;
  }

  static bool canViewHouse(UserRole role) => role != UserRole.carbonCreditBuyer;

  /// Route-level guard used by GoRouter. Returns true if [role] may open [location].
  static bool canAccessRoute(UserRole role, String location) {
    if (location == '/' ||
        location == '/landing' ||
        location == '/login' ||
        location == '/society-onboarding' ||
        location == '/credits-info') {
      return true;
    }

    if (location.startsWith('/pool/')) {
      return canViewPool(role);
    }
    if (location.startsWith('/group/')) {
      return canViewGroupDashboard(role);
    }
    if (location.startsWith('/house/')) {
      if (!canViewHouse(role)) return false;
      if (location.contains('/add-tree')) {
        return canSubmitTreeRequest(role);
      }
      if (location.contains('/edit-tree/') ||
          location.contains('/edit-request/')) {
        return role.isResidentLike;
      }
      return true;
    }
    if (location.startsWith('/tree/')) {
      if (!canViewHouse(role)) return false;
      if (location.endsWith('/measure')) {
        // Residents/commercial members may submit a reading for their own tree
        // (it stays pending until an officer approves it). Officers/admins
        // record self-verified readings.
        return canRecordOfficialMeasurement(role) || role.isResidentLike;
      }
      return true;
    }
    return true;
  }
}
