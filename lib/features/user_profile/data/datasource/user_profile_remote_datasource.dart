import 'dart:convert';

import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';

abstract interface class UserProfileRemoteDataSource {
  Future<ProfileAccountModel> getAccount();
  Future<ProfileAccountModel> updateAccount(ProfileAccount account);

  /// Uploads a new profile photo or removes the current one.
  Future<void> updateAvatar(ProfileAvatarChange change);
  Future<void> deleteAccount();
  Future<NotificationPreferencesModel> getNotificationPreferences({
    required String? orgId,
  });
  Future<NotificationPreferencesModel> updateNotificationPreferences({
    required String? orgId,
    required NotificationPreferences preferences,
  });
  Future<List<SecuritySessionModel>> getSecuritySessions({
    required String userId,
  });
  Future<LoginAuditPage> getLoginAudit({
    required String userId,
    int page = 1,
    int limit = 10,
  });
  Future<void> revokeSession({
    required String userId,
    required String sessionId,
  });
  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  });
  Future<OrganizationProfileModel> getOrganization({String? orgId});
  Future<OrganizationProfileModel> createOrganization({
    required String name,
    required String type,
    required String country,
  });
  Future<OrganizationProfileModel> updateOrganization(
    OrganizationProfile organization, {
    String? orgId,
  });
  Future<void> deleteOrganization({required String orgId});
  Future<List<TeamMemberModel>> getTeamMembers({String? orgId});
  Future<TeamMemberModel> inviteMember({
    required String email,
    required String role,
    required String orgId,
  });

  /// Gives [member] the organisation role [roleId] in organisation [orgId].
  Future<TeamMemberModel> updateMember(
    TeamMember member, {
    required String roleId,
    required String orgId,
  });
  Future<void> removeMember(String memberId, {required String orgId});
  Future<List<RolePermissionModel>> getRolesAndPermissions({String? orgId});
  Future<BillingInfoModel> getBillingInfo({String? orgId});
}

class UserProfileRemoteDataSourceImpl implements UserProfileRemoteDataSource {
  const UserProfileRemoteDataSourceImpl({
    required AppConfig config,
    required ApiBaseService apiBaseService,
  }) : _config = config,
       _apiBaseService = apiBaseService;

  final AppConfig _config;
  final ApiBaseService _apiBaseService;

  static const _tag = 'UserProfileRemoteDataSource';

  @override
  Future<ProfileAccountModel> getAccount() async {
    if (_config.usesMockData) return ProfileAccountModel.fromJson(_account);
    final response = await _apiBaseService.get<Map<String, dynamic>>(
      path: '/profile',
    );
    return ProfileAccountModel.fromJson(
      response.data['data'] as Map<String, dynamic>,
    );
  }

  @override
  Future<ProfileAccountModel> updateAccount(ProfileAccount account) async {
    if (_config.usesMockData) {
      AppLogger.d('Using mock data for PATCH /profile', tag: _tag);
      return ProfileAccountModel.fromAccount(account);
    }
    // Same endpoint and multipart fields as Zedu web. Empty values are left
    // out so fields the user didn't change are never overwritten.
    // Same endpoint and multipart fields as Zedu web. Fields marked with
    // kUnchangedField (and empty required fields) are omitted from the
    // payload so they are not overwritten. Cleared optional fields (empty
    // strings) are sent so the backend clears them.
    final fields =
        <String, String>{
          'full_name': account.name,
          'display_name': account.displayName,
          'username': account.username,
          'phone': account.phoneNumber,
          'title': account.title,
          'timezone': account.timezone,
          'name_pronounciation': account.namePronunciation,
        }..removeWhere((key, value) {
          if (value == kUnchangedField) return true;
          if (value.isEmpty &&
              (key == 'full_name' || key == 'username' || key == 'timezone')) {
            return true;
          }
          return false;
        });
    await _apiBaseService.patch<Map<String, dynamic>>(
      path: '/profile',
      data: FormData.fromMap(fields),
    );
    return ProfileAccountModel.fromAccount(account);
  }

  @override
  Future<void> updateAvatar(ProfileAvatarChange change) async {
    if (_config.usesMockData) return;
    if (change.isRemoval) {
      await _apiBaseService.delete<Map<String, dynamic>>(
        path: '/profile/image',
      );
      return;
    }
    // zedu-be reads the photo from the `avatar_file` part of PATCH /profile
    // and ignores it unless the part's type is image/png or image/jpeg.
    await _apiBaseService.patch<Map<String, dynamic>>(
      path: '/profile',
      data: FormData.fromMap({
        'avatar_file': MultipartFile.fromBytes(
          change.bytes!,
          filename: change.fileName,
          contentType: DioMediaType.parse(change.mimeType),
        ),
      }),
    );
  }

  @override
  Future<void> deleteAccount() async {
    if (_config.usesMockData) return;
    // There is no DELETE /profile/account on the API; deactivating your own
    // account is DELETE /users/me (DeactivateSelfUser), so the old path 404'd
    // and the delete action could never succeed (Ziki #584).
    await _apiBaseService.delete<Map<String, dynamic>>(path: '/users/me');
  }

  @override
  Future<NotificationPreferencesModel> getNotificationPreferences({
    required String? orgId,
  }) async {
    if (_config.usesMockData) {
      return NotificationPreferencesModel.fromDeviceJson(
        _notifications,
        mobile: _notifications,
        timezone: _account['timezone'],
      );
    }
    final org = _requireOrg(orgId);
    final results = await Future.wait([
      _getDevicePreferences(org, 'desktop'),
      // Mobile and timezone only add detail, so the screen still loads
      // without them.
      _orNull(_getDevicePreferences(org, 'mobile')),
      _orNull(_getProfileTimezone()),
      _readMobileOverride(org),
    ]);
    final model = NotificationPreferencesModel.fromDeviceJson(
      results[0] as Map<String, dynamic>,
      mobile: results[1] as Map<String, dynamic>?,
      timezone: results[2] as String?,
    );
    if (results[3] != true || model.differentMobileSettings) return model;
    return model.copyWithModel(differentMobileSettings: true);
  }

  @override
  Future<NotificationPreferencesModel> updateNotificationPreferences({
    required String? orgId,
    required NotificationPreferences preferences,
  }) async {
    if (_config.usesMockData) {
      return NotificationPreferencesModel.fromDeviceJson(
        NotificationPreferencesModel.toDeviceJson(
          preferences,
          deviceType: 'desktop',
        ),
        timezone: preferences.timezone,
      ).copyWithModel(
        differentMobileSettings: preferences.differentMobileSettings,
      );
    }
    final org = _requireOrg(orgId);
    final desktop = await _saveDevicePreferences(org, 'desktop', preferences);
    // With one shared setting, the phone follows whatever is saved here.
    if (!preferences.differentMobileSettings) {
      await _saveDevicePreferences(org, 'mobile', preferences);
    }
    await _writeMobileOverride(org, preferences.differentMobileSettings);
    return NotificationPreferencesModel.fromDeviceJson(
      desktop,
      timezone: preferences.timezone,
    ).copyWithModel(
      differentMobileSettings: preferences.differentMobileSettings,
    );
  }

  Future<T?> _orNull<T>(Future<T> request) async {
    try {
      return await request;
    } catch (error) {
      AppLogger.w('Optional notification request failed - $error', tag: _tag);
      return null;
    }
  }

  String _requireOrg(String? orgId) {
    if (orgId == null || orgId.isEmpty) {
      throw const ApiFailure(
        message: 'Select a workspace to manage its notifications.',
        kind: ApiFailureKind.client,
      );
    }
    return orgId;
  }

  Future<Map<String, dynamic>> _getDevicePreferences(
    String orgId,
    String deviceType,
  ) async {
    final response = await _apiBaseService.get<Map<String, dynamic>>(
      path: '/organisations/$orgId/notification-preference',
      queryParameters: {'device_type': deviceType},
    );
    return response.data['data'] as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> _saveDevicePreferences(
    String orgId,
    String deviceType,
    NotificationPreferences preferences,
  ) async {
    final response = await _apiBaseService.post<Map<String, dynamic>>(
      path: '/organisations/$orgId/notification-preference',
      queryParameters: {'device_type': deviceType},
      data: NotificationPreferencesModel.toDeviceJson(
        preferences,
        deviceType: deviceType,
      ),
    );
    return response.data['data'] as Map<String, dynamic>;
  }

  /// The backend evaluates the schedule in the profile timezone.
  Future<String?> _getProfileTimezone() async {
    final response = await _apiBaseService.get<Map<String, dynamic>>(
      path: '/profile',
    );
    final data = response.data['data'];
    return data is Map<String, dynamic> ? data['timezone'] as String? : null;
  }

  // The backend has no field for "mobile has its own settings", so the choice
  // is remembered on this device. Mobile settings that differ also count.
  static String _mobileOverrideKey(String orgId) =>
      'notification_mobile_override_$orgId';

  // Users carry `full_name`; fall back to the username, then the email, so a
  // member without a profile name is still recognisable.
  static String _displayName(Map<String, dynamic> user) {
    String? nonEmpty(Object? value) {
      final text = value is String ? value.trim() : '';
      return text.isEmpty ? null : text;
    }

    final email = nonEmpty(user['email']);
    return nonEmpty(user['full_name']) ??
        nonEmpty(user['name']) ??
        nonEmpty(user['username']) ??
        email?.split('@').first ??
        'Unknown';
  }

  Future<bool> _readMobileOverride(String orgId) async {
    if (!locator.isRegistered<SecureStorageService>()) return false;
    try {
      final value = await locator<SecureStorageService>().readData(
        _mobileOverrideKey(orgId),
      );
      return value == 'true';
    } catch (_) {
      return false;
    }
  }

  Future<void> _writeMobileOverride(String orgId, bool value) async {
    if (!locator.isRegistered<SecureStorageService>()) return;
    try {
      await locator<SecureStorageService>().writeData(
        _mobileOverrideKey(orgId),
        '$value',
      );
    } catch (error) {
      AppLogger.w('Could not remember mobile override - $error', tag: _tag);
    }
  }

  @override
  Future<List<SecuritySessionModel>> getSecuritySessions({
    required String userId,
  }) async {
    if (_config.usesMockData) {
      return _sessions.map(SecuritySessionModel.fromJson).toList();
    }
    // zedu-be serves the sessions at GET /users/:user_id/sessions; there is
    // no /profile/security/sessions route.
    final response = await _apiBaseService.get<Map<String, dynamic>>(
      path: '/users/$userId/sessions',
    );
    // No sessions comes back as 204 with no data.
    final data = response.data['data'];
    if (data is! List) return const [];
    return data
        .cast<Map<String, dynamic>>()
        .map(SecuritySessionModel.fromJson)
        .toList();
  }

  @override
  Future<LoginAuditPage> getLoginAudit({
    required String userId,
    int page = 1,
    int limit = 10,
  }) async {
    if (_config.usesMockData) return const LoginAuditPage.empty();
    final response = await _apiBaseService.get<Map<String, dynamic>>(
      path: '/users/$userId/login-audit',
      queryParameters: {'page': page, 'limit': limit},
    );
    final body = response.data;
    final data = body['data'];
    final entries = data is List
        ? data
              .whereType<Map<dynamic, dynamic>>()
              .map(
                (entry) => LoginAuditEntryModel.fromJson(
                  entry.cast<String, dynamic>(),
                ),
              )
              .toList()
        : const <LoginAuditEntry>[];
    final pagination = body['pagination'];
    int? readInt(String key) {
      if (pagination is! Map) return null;
      final value = pagination[key];
      if (value is num) return value.toInt();
      return value is String ? int.tryParse(value) : null;
    }

    return LoginAuditPage(
      entries: entries,
      currentPage: readInt('current_page') ?? page,
      totalPages: readInt('total_pages_count') ?? (entries.isEmpty ? 0 : page),
    );
  }

  @override
  Future<void> revokeSession({
    required String userId,
    required String sessionId,
  }) async {
    if (_config.usesMockData) return;
    // zedu-be signs a session out with PUT /users/revoke-session. Without
    // access_token_id it would revoke the caller's own session instead, so
    // the id is always sent.
    await _apiBaseService.put<dynamic>(
      path: '/users/revoke-session',
      data: {'user_id': userId, 'access_token_id': sessionId},
    );
  }

  @override
  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    if (_config.usesMockData) {
      AppLogger.d('Using mock data for PUT /auth/change-password', tag: _tag);
      return;
    }
    await _apiBaseService.put<dynamic>(
      path: '/auth/change-password',
      data: {'old_password': currentPassword, 'new_password': newPassword},
    );
  }

  @override
  Future<OrganizationProfileModel> getOrganization({String? orgId}) async {
    if (_config.usesMockData) {
      return OrganizationProfileModel.fromJson(_organization);
    }
    // The selected workspace's own endpoint returns its real name, type and
    // country; /profile/organization fails for members of other workspaces.
    final response = await _apiBaseService.get<Map<String, dynamic>>(
      path: orgId == null ? '/profile/organization' : '/organisations/$orgId',
    );
    return OrganizationProfileModel.fromJson(
      response.data['data'] as Map<String, dynamic>,
    );
  }

  @override
  Future<OrganizationProfileModel> updateOrganization(
    OrganizationProfile organization, {
    String? orgId,
  }) async {
    if (_config.usesMockData) {
      return OrganizationProfileModel(
        id: organization.id,
        name: organization.name,
        natureOfBusiness: organization.natureOfBusiness,
        country: organization.country,
      );
    }
    final data = OrganizationProfileModel(
      id: organization.id,
      name: organization.name,
      natureOfBusiness: organization.natureOfBusiness,
      country: organization.country,
    ).toJson();
    // Like the load and the delete, save to the selected workspace's own
    // endpoint: /profile/organization is rejected for members of other
    // workspaces. That endpoint reads the business type from `type` (it
    // ignores `nature_of_business`), so send it under that name.
    final response = orgId == null
        ? await _apiBaseService.patch<Map<String, dynamic>>(
            path: '/profile/organization',
            data: data,
          )
        : await _apiBaseService.put<Map<String, dynamic>>(
            path: '/organisations/$orgId',
            data: {
              'id': organization.id,
              'name': organization.name,
              'type': organization.natureOfBusiness,
              'country': organization.country,
            },
          );
    return OrganizationProfileModel.fromJson(
      response.data['data'] as Map<String, dynamic>,
    );
  }

  @override
  Future<OrganizationProfileModel> createOrganization({
    required String name,
    required String type,
    required String country,
  }) async {
    if (_config.usesMockData) {
      return OrganizationProfileModel(
        id: '019700db-4e22-7f90-a20e-f9116291ef24',
        name: name,
        natureOfBusiness: type,
        country: country,
      );
    }
    try {
      final response = await _apiBaseService.post<Map<String, dynamic>>(
        path: '/organisations',
        data: {'name': name, 'type': type, 'country': country},
      );
      // Small delay to ensure the event loop has processed the request
      await Future<void>.delayed(const Duration(milliseconds: 100));
      return OrganizationProfileModel.fromJson(
        response.data['data'] as Map<String, dynamic>,
      );
    } catch (e) {
      if (e is DioException) {
        throw ApiFailure.fromDioException(e);
      }
      throw ApiFailure.unknown(e);
    }
  }

  @override
  Future<void> deleteOrganization({required String orgId}) async {
    if (_config.usesMockData) return;
    // The API has no /profile/organization route, so an organisation can only
    // be deleted by id.
    await _apiBaseService.delete<Map<String, dynamic>>(
      path: '/organisations/$orgId',
    );
  }

  @override
  @override
  Future<List<TeamMemberModel>> getTeamMembers({String? orgId}) async {
    if (_config.usesMockData) {
      List<TeamMemberModel> loadedTeamMembers = [];

      // Load persisted mock members if they exist
      if (orgId != null) {
        final storage = locator<SecureStorageService>();
        final data = await storage.readData('mock_team_members_$orgId');
        if (data != null) {
          try {
            final List<dynamic> decoded = jsonDecode(data) as List<dynamic>;
            loadedTeamMembers = decoded
                .map((e) => TeamMemberModel.fromJson(e as Map<String, dynamic>))
                .toList();
          } catch (error) {
            AppLogger.w(
              'Could not parse cached team members for org $orgId',
              tag: _tag,
              error: error,
            );
          }
        }
      }

      if (loadedTeamMembers.isNotEmpty) {
        return loadedTeamMembers;
      }

      final list = _members.map(TeamMemberModel.fromJson).toList();
      // Dynamically generate 1000+ mock members to demonstrate efficient search and scroll!
      if (list.length < 100) {
        final roles = ['User', 'Guess', 'Manager', 'Project Lead'];
        for (int i = 1; i <= 1000; i++) {
          list.add(
            TeamMemberModel(
              id: 'member-mock-$i',
              email: 'teammate$i@zedu.app',
              role: roles[i % roles.length],
              dateJoined: 'May ${i % 20 + 1}, 2026',
              status: TeamMemberStatus.active,
              name: 'Teammate $i',
              avatarUrl: null,
            ),
          );
        }
      }
      return list;
    }

    // With no workspace selected there are no members to show; never fall
    // back to another organisation's members (Ziki #1452).
    if (orgId == null || orgId.isEmpty) return [];

    // A failed request is reported (ApiBaseService throws an ApiFailure)
    // rather than turned into an empty team, so the screen can tell "no
    // members" apart from "couldn't load them" (Ziki #2918).
    final response = await _apiBaseService.get<Map<String, dynamic>>(
      path: '/organisations/$orgId/users',
    );
    final data = response.data['data'] as List<dynamic>?;
    if (data == null) return [];

    return data.cast<Map<String, dynamic>>().map((user) {
      // Map backend user to TeamMemberModel
      return TeamMemberModel(
        id: user['id'] as String? ?? '',
        email: user['email'] as String? ?? '',
        role: user['role'] as String? ?? 'User',
        dateJoined: user['created_at'] as String? ?? '',
        // Pending invites and deactivated members come back here too.
        status: TeamMemberModel.statusFromJson(user),
        name: _displayName(user),
        avatarUrl: user['avatar_url'] as String?,
      );
    }).toList();
  }

  @override
  Future<TeamMemberModel> inviteMember({
    required String email,
    required String role,
    required String orgId,
  }) async {
    if (_config.usesMockData) {
      return TeamMemberModel(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        email: email,
        role: role,
        dateJoined: 'Pending',
        status: TeamMemberStatus.pending,
        name: email.split('@').first,
      );
    }
    final response = await _apiBaseService.post<Map<String, dynamic>>(
      path: '/invite',
      data: {
        'org_id': orgId,
        'emails': [email],
        'role_id': role,
      },
      // zedu-be builds the emailed link as Referer + 'accept_org_invitation?..'.
      headers: {'Referer': '${_config.webBaseUrl}/'},
    );
    final body = response.data['data'];
    final data = body is Map<String, dynamic>
        ? body
        : const <String, dynamic>{};
    final invites = data['invitations'] as List<dynamic>? ?? [];
    if (invites.isNotEmpty) {
      final invite = invites.first as Map<String, dynamic>;
      return TeamMemberModel(
        id:
            invite['id'] as String? ??
            DateTime.now().millisecondsSinceEpoch.toString(),
        email: invite['email'] as String? ?? email,
        // Prefer the role name the backend echoes back so the member table
        // never has to fall back to the raw `role_id` UUID.
        role: invite['role_name'] as String? ?? role,
        dateJoined: invite['sent_at'] as String? ?? 'Pending',
        status: TeamMemberStatus.pending,
        name: email.split('@').first,
      );
    }
    // zedu-be answers 201 with only `errors`: one message for each email it
    // could not invite (and a 400 when it could invite nobody). This email
    // is invited unless one of those messages names it.
    final errors = data['errors'] as List<dynamic>? ?? const [];
    if (errors.any((error) => error.toString().contains(email))) {
      throw ApiFailure(
        message: 'Could not invite $email. Please try again.',
        kind: ApiFailureKind.client,
      );
    }
    return TeamMemberModel(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      email: email,
      role: role,
      dateJoined: 'Pending',
      status: TeamMemberStatus.pending,
      name: email.split('@').first,
    );
  }

  @override
  Future<TeamMemberModel> updateMember(
    TeamMember member, {
    required String roleId,
    required String orgId,
  }) async {
    final updated = TeamMemberModel(
      id: member.id,
      email: member.email,
      role: member.role,
      dateJoined: member.dateJoined,
      status: member.status,
      name: member.name,
      avatarUrl: member.avatarUrl,
    );
    if (_config.usesMockData) return updated;
    // zedu-be: PATCH /organisations/:org_id/users/:user_id/role with
    // UpdateMemberRoleRequest {role_id}. The response carries no member data.
    await _apiBaseService.patch<Map<String, dynamic>>(
      path: '/organisations/$orgId/users/${member.id}/role',
      data: {'role_id': roleId},
    );
    return updated;
  }

  @override
  Future<void> removeMember(String memberId, {required String orgId}) async {
    if (_config.usesMockData) return;
    // zedu-be: DELETE /organisations/:org_id/users/:user_id (#581). The old
    // /profile/organization/members/{id} route does not exist on the API.
    await _apiBaseService.delete<Map<String, dynamic>>(
      path: '/organisations/$orgId/users/$memberId',
    );
  }

  @override
  Future<List<RolePermissionModel>> getRolesAndPermissions({
    String? orgId,
  }) async {
    if (_config.usesMockData) {
      return _roles.map(RolePermissionModel.fromJson).toList();
    }
    // The API serves an organisation's roles at /organisations/{orgId}/roles;
    // /profile/organization/roles does not exist (#720).
    // With no organisation selected there are no roles to show.
    if (orgId == null || orgId.isEmpty) return const [];
    final response = await _apiBaseService.get<Map<String, dynamic>>(
      path: '/organisations/$orgId/roles',
    );
    final data = response.data['data'] as List<dynamic>? ?? const [];
    return data
        .whereType<Map<dynamic, dynamic>>()
        .map(
          (role) => RolePermissionModel.fromJson(role.cast<String, dynamic>()),
        )
        .toList();
  }

  @override
  Future<BillingInfoModel> getBillingInfo({String? orgId}) async {
    if (_config.usesMockData) {
      return BillingInfoModel.fromJson(_billing);
    }
    // There is no /profile/organization/billing. Zedu web reads the plan from
    // /subscriptions/current/{org} and the payments from
    // /subscriptions/list/{org}; a workspace with no paid plan gets a 404 from
    // the first and is on Free.
    if (orgId == null || orgId.isEmpty) return BillingInfoModel.free();
    Map<String, dynamic>? current;
    try {
      final response = await _apiBaseService.get<Map<String, dynamic>>(
        path: '/subscriptions/current/$orgId',
      );
      final data = response.data['data'];
      if (data is Map<String, dynamic>) current = data;
    } on ApiFailure catch (failure) {
      if (failure.kind != ApiFailureKind.notFound) rethrow;
    }
    final history = await _apiBaseService.get<Map<String, dynamic>>(
      path: '/subscriptions/list/$orgId',
    );
    final payments = history.data['data'];
    return BillingInfoModel.fromSubscriptions(
      current: current,
      payments: payments is List ? payments : const [],
    );
  }
}

const _account = {
  'name': 'Anonymous user',
  'email': 'anonymoususer@email.com',
  'timezone': 'Africa/Lagos',
};

const _notifications = <String, dynamic>{
  'notify_about': 'all_new_messages',
  'send_mail': false,
  'time_range': NotificationPreferencesModel.allDay,
};

const _organization = {
  'name': 'Anonymous user',
  'nature_of_business': 'Design agency',
  'country': 'Nigeria',
};

const _sessions = [
  {
    'id': 'session-mock-1',
    'device': 'Chrome',
    'location': 'Lagos',
    'date': 'May 8, 2026 1:07 PM',
    'last_active': 'May 8, 2026 3:07 PM',
    'status': 'Active',
  },
  {
    'id': 'session-mock-2',
    'device': 'Chrome',
    'location': 'Abuja',
    'date': 'May 8, 2026 1:07 PM',
    'last_active': 'May 8, 2026 3:07 PM',
    'status': 'Active',
  },
  {
    'id': 'session-mock-3',
    'device': 'Chrome',
    'location': 'Uyo',
    'date': 'May 8, 2026 1:07 PM',
    'last_active': 'May 8, 2026 3:07 PM',
    'status': 'Active',
  },
];

const _members = [
  {
    'id': 'member-1',
    'email': 'anonymoususer@gmail.com',
    'role': 'Administrator',
    'date_joined': 'May 3, 2026',
    'status': 'active',
    'name': 'Anonymoususer',
  },
  {
    'id': 'member-2',
    'email': 'ruby@zedu.app',
    'role': 'User',
    'date_joined': 'May 4, 2026',
    'status': 'active',
    'name': 'Ruby - Social Media Handler',
  },
  {
    'id': 'member-3',
    'email': 'alice@zedu.app',
    'role': 'User',
    'date_joined': 'May 5, 2026',
    'status': 'active',
    'name': 'Alice - Product Designer',
  },
  {
    'id': 'member-4',
    'email': 'bob@zedu.app',
    'role': 'User',
    'date_joined': 'May 6, 2026',
    'status': 'active',
    'name': 'Bob - Software Engineer',
  },
  {
    'id': 'member-5',
    'email': 'charlie@zedu.app',
    'role': 'Manager',
    'date_joined': 'May 7, 2026',
    'status': 'active',
    'name': 'Charlie - Product Lead',
  },
];

const _roles = [
  {
    'role': 'Administrator',
    'description': 'Full access, control',
    'permissions': [
      'Remove members from organization',
      'Invite members',
      'Create custom roles',
      'Create channels',
      'Comment on threads',
      'View billing',
      'Create webhooks',
      'View channels',
      'Change user organization role',
    ],
  },
  {
    'role': 'Guess',
    'description': 'Read-only access',
    'permissions': ['View channels'],
  },
  {
    'role': 'User',
    'description': 'Read, write, update',
    'permissions': [
      'Remove members from organization',
      'Comment on threads',
      'Create channels',
      'View channels',
    ],
  },
  {
    'role': 'Manager',
    'description': 'Read, write, approve',
    'permissions': [
      'Remove members from organization',
      'Invite members',
      'Create custom roles',
      'Create channels',
      'Comment on threads',
      'View billing',
      'Create webhooks',
      'View channels',
      'Change user organization role',
    ],
  },
  {
    'role': 'Project Lead',
    'description': 'Manage, coordinate, oversee',
    'permissions': [
      'Remove members from organization',
      'Invite members',
      'Create custom roles',
      'Create channels',
      'Comment on threads',
      'View billing',
      'Create webhooks',
      'View channels',
      'Change user organization role',
    ],
  },
];

const _billing = {
  'plan': 'Zedu Free',
  'description':
      'You are enjoying the full Zedu experience with the ability to add as many users to your organisation.',
  'payment_history': <Map<String, dynamic>>[],
};
