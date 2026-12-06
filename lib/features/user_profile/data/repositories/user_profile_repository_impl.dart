import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';

class UserProfileRepositoryImpl implements UserProfileRepository {
  const UserProfileRepositoryImpl({required UserProfileRemoteDataSource remote})
    : _remote = remote;

  final UserProfileRemoteDataSource _remote;

  static const _tag = 'UserProfileRepository';

  @override
  Future<Result<ProfileAccount>> getAccount() => _guard(_remote.getAccount);

  @override
  Future<Result<ProfileAccount>> updateAccount(ProfileAccount account) {
    return _guard(() => _remote.updateAccount(account));
  }

  @override
  Future<Result<void>> updateAvatar(ProfileAvatarChange change) {
    return _guard(() => _remote.updateAvatar(change));
  }

  @override
  Future<Result<void>> deleteAccount() => _guard(_remote.deleteAccount);

  @override
  Future<Result<NotificationPreferences>> getNotificationPreferences({
    required String? orgId,
  }) {
    return _guard(() => _remote.getNotificationPreferences(orgId: orgId));
  }

  @override
  Future<Result<NotificationPreferences>> updateNotificationPreferences({
    required String? orgId,
    required NotificationPreferences preferences,
  }) {
    return _guard(
      () => _remote.updateNotificationPreferences(
        orgId: orgId,
        preferences: preferences,
      ),
    );
  }

  @override
  Future<Result<List<SecuritySession>>> getSecuritySessions({
    required String userId,
  }) {
    return _guard(() => _remote.getSecuritySessions(userId: userId));
  }

  @override
  Future<Result<LoginAuditPage>> getLoginAudit({
    required String userId,
    int page = 1,
    int limit = 10,
  }) {
    return _guard(
      () => _remote.getLoginAudit(userId: userId, page: page, limit: limit),
    );
  }

  @override
  Future<Result<void>> revokeSession({
    required String userId,
    required String sessionId,
  }) {
    return _guard(
      () => _remote.revokeSession(userId: userId, sessionId: sessionId),
    );
  }

  @override
  Future<Result<void>> changePassword({
    required String currentPassword,
    required String newPassword,
  }) {
    return _guard(
      () => _remote.changePassword(
        currentPassword: currentPassword,
        newPassword: newPassword,
      ),
    );
  }

  @override
  Future<Result<OrganizationProfile>> getOrganization({String? orgId}) {
    return _guard(() => _remote.getOrganization(orgId: orgId));
  }

  @override
  Future<Result<OrganizationProfile>> createOrganization({
    required String name,
    required String type,
    required String country,
  }) {
    return _guard(
      () =>
          _remote.createOrganization(name: name, type: type, country: country),
    );
  }

  @override
  Future<Result<OrganizationProfile>> updateOrganization(
    OrganizationProfile organization, {
    String? orgId,
  }) {
    return _guard(() => _remote.updateOrganization(organization, orgId: orgId));
  }

  @override
  Future<Result<void>> deleteOrganization({required String orgId}) {
    return _guard(() => _remote.deleteOrganization(orgId: orgId));
  }

  @override
  Future<Result<List<TeamMember>>> getTeamMembers({String? orgId}) {
    return _guard(() => _remote.getTeamMembers(orgId: orgId));
  }

  @override
  Future<Result<TeamMember>> inviteMember({
    required String email,
    required String role,
    required String orgId,
  }) {
    return _guard(
      () => _remote.inviteMember(email: email, role: role, orgId: orgId),
    );
  }

  @override
  Future<Result<TeamMember>> updateMember(
    TeamMember member, {
    required String roleId,
    required String orgId,
  }) {
    return _guard(
      () => _remote.updateMember(member, roleId: roleId, orgId: orgId),
    );
  }

  @override
  Future<Result<void>> removeMember(String memberId, {required String orgId}) {
    return _guard(() => _remote.removeMember(memberId, orgId: orgId));
  }

  @override
  Future<Result<List<RolePermission>>> getRolesAndPermissions({String? orgId}) {
    return _guard(() => _remote.getRolesAndPermissions(orgId: orgId));
  }

  @override
  Future<Result<BillingInfo>> getBillingInfo({String? orgId}) {
    return _guard(() => _remote.getBillingInfo(orgId: orgId));
  }

  Future<Result<T>> _guard<T>(Future<T> Function() operation) async {
    try {
      return Success(await operation());
    } on ApiFailure catch (failure) {
      AppLogger.w('Profile request failed - ${failure.message}', tag: _tag);
      return Failure(failure);
    } catch (error) {
      AppLogger.e('Unexpected profile error', tag: _tag, error: error);
      return Failure(ApiFailure.unknown(error));
    }
  }
}
