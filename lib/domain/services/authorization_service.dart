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

  static bool canVerifyTrees(UserRole role) =>
      role == UserRole.environmentalOfficer ||
      role == UserRole.societyAdmin ||
      role == UserRole.superAdmin;

  /// Residents must submit a tree request; they cannot insert verified inventory trees directly.
  static bool canAddInventoryTreeDirectly(UserRole role) =>
      role == UserRole.environmentalOfficer ||
      role == UserRole.societyAdmin ||
      role == UserRole.superAdmin;

  static bool canRecordOfficialMeasurement(UserRole role) =>
      role == UserRole.environmentalOfficer ||
      role == UserRole.societyAdmin ||
      role == UserRole.superAdmin;

  static bool canEditTree(UserRole role, {required bool isVerified}) {
    if (role == UserRole.poolAdmin || role == UserRole.carbonCreditBuyer) {
      return false;
    }
    if (role.isResidentLike) {
      return !isVerified;
    }
    return true;
  }

  static bool canSubmitHouseApplication(UserRole role) =>
      role.isResidentLike ||
      role == UserRole.societyAdmin ||
      role == UserRole.superAdmin;

  static bool canSubmitTreeRequest(UserRole role) =>
      role.isResidentLike ||
      role == UserRole.environmentalOfficer ||
      role == UserRole.societyAdmin ||
      role == UserRole.superAdmin;

  static bool canManageListings(UserRole role) =>
      role == UserRole.societyAdmin || role == UserRole.superAdmin;

  static bool canRecordOfficialVerification(UserRole role) =>
      role == UserRole.superAdmin;

  static bool canPurchaseCredits(
    UserRole role, {
    required bool buyerVerified,
  }) {
    // Super Admin never buys credits: separation of duties.
    return role == UserRole.carbonCreditBuyer && buyerVerified;
  }

  static bool canViewHouse(UserRole role) =>
      role != UserRole.carbonCreditBuyer;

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
      if (location.contains('/edit-tree/')) {
        return role != UserRole.poolAdmin && role != UserRole.carbonCreditBuyer;
      }
      return true;
    }
    if (location.startsWith('/tree/')) {
      if (!canViewHouse(role)) return false;
      if (location.endsWith('/measure')) {
        return canRecordOfficialMeasurement(role);
      }
      return true;
    }
    return true;
  }
}
