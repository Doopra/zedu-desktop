import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';

abstract interface class UserProfileRepository {
  Future<Result<ProfileAccount>> getAccount();
  Future<Result<ProfileAccount>> updateAccount(ProfileAccount account);
  Future<Result<void>> updateAvatar(ProfileAvatarChange change);
  Future<Result<void>> deleteAccount();

  Future<Result<NotificationPreferences>> getNotificationPreferences({
    required String? orgId,
  });
  Future<Result<NotificationPreferences>> updateNotificationPreferences({
    required String? orgId,
    required NotificationPreferences preferences,
  });

  /// The signed-in user's sessions ([userId] is their user id).
  Future<Result<List<SecuritySession>>> getSecuritySessions({
    required String userId,
  });

  /// One page of the user's sign-in history, newest first.
  Future<Result<LoginAuditPage>> getLoginAudit({
    required String userId,
    int page = 1,
    int limit = 10,
  });

  /// Signs out the session [sessionId] (an access token id) of [userId].
  Future<Result<void>> revokeSession({
    required String userId,
    required String sessionId,
  });
  Future<Result<void>> changePassword({
    required String currentPassword,
    required String newPassword,
  });

  Future<Result<OrganizationProfile>> getOrganization({String? orgId});
  Future<Result<OrganizationProfile>> createOrganization({
    required String name,
    required String type,
    required String country,
  });
  Future<Result<OrganizationProfile>> updateOrganization(
    OrganizationProfile organization, {
    String? orgId,
  });
  Future<Result<void>> deleteOrganization({required String orgId});

  Future<Result<List<TeamMember>>> getTeamMembers({String? orgId});
  Future<Result<TeamMember>> inviteMember({
    required String email,
    required String role,
    required String orgId,
  });
  Future<Result<TeamMember>> updateMember(
    TeamMember member, {
    required String roleId,
    required String orgId,
  });
  Future<Result<void>> removeMember(String memberId, {required String orgId});
  Future<Result<List<RolePermission>>> getRolesAndPermissions({String? orgId});

  /// The workspace's plan and its subscription payments.
  Future<Result<BillingInfo>> getBillingInfo({String? orgId});
}
