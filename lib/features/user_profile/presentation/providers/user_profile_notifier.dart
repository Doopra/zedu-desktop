import 'dart:convert';

import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';

class UserProfileNotifier extends Notifier<UserProfileState> {
  late final UserProfileRepository _repository;

  /// Identifies the latest [load]. A load that is no longer the latest drops
  /// its result, even when the selected workspace is the same one again
  /// (switching A to B and back to A).
  int _loadCounter = 0;

  /// The workspace whose organisation and notification data the state holds,
  /// and whether any load has filled it yet.
  String? _loadedOrgId;
  bool _hasLoaded = false;

  @override
  UserProfileState build() {
    _repository = ref.read(userProfileRepositoryProvider);
    // The profile can stay open while the workspace is switched, so reload
    // the workspace-dependent details (organization, members) for the new one.
    ref.listen(
      workspaceProvider.select((state) => state.selectedWorkspace?.id),
      (previous, next) {
        if (previous != next) load();
      },
    );
    // load() reads and writes state, which is not available until build()
    // returns, so it starts right after, unless the provider was disposed.
    Future.microtask(() {
      if (ref.mounted) load();
    });
    return const UserProfileState(isLoading: true);
  }

  void selectSection(UserProfileSection section) {
    state = state.copyWith(
      section: section,
      clearError: true,
      clearSuccess: true,
    );
  }

  Future<void> updateAccount(ProfileAccount account) async {
    state = state.copyWith(
      isSaving: true,
      clearError: true,
      clearSuccess: true,
    );
    final current = state.account ?? ProfileAccount.empty();
    final changes = _changedFields(account, current);
    final result = await _repository.updateAccount(changes);
    switch (result) {
      case Success<ProfileAccount>():
        state = state.copyWith(
          account: _savedAccount(state.account ?? current, changes),
          isSaving: false,
          successMessage: 'Account information saved successfully.',
        );
        // The rest of the app (sidebar, avatar menu, top bar) shows the
        // signed-in user from auth, so fetch the saved profile there too.
        if (ref.exists(authNotifierProvider)) {
          await ref.read(authNotifierProvider.notifier).refreshCurrentUser();
        }
      case Failure<ProfileAccount>():
        state = state.copyWith(
          isSaving: false,
          error: result.error.friendlyMessage,
        );
    }
  }

  /// Uploads or removes the profile photo, then reloads the account so the
  /// new photo shows. Returns an error message, or null on success.
  Future<String?> updateAvatar(ProfileAvatarChange change) async {
    state = state.copyWith(
      isSaving: true,
      clearError: true,
      clearSuccess: true,
    );
    final result = await _repository.updateAvatar(change);
    if (!ref.mounted) return null;
    if (result case Failure(:final error)) {
      state = state.copyWith(isSaving: false, error: error.friendlyMessage);
      return error.friendlyMessage;
    }
    final refreshed = await _repository.getAccount();
    if (!ref.mounted) return null;
    final current = state.account ?? ProfileAccount.empty();
    state = state.copyWith(
      account: switch (refreshed) {
        Success(:final value) => value,
        // The photo was saved; without the new link, at least drop the old one.
        Failure() =>
          change.isRemoval ? current.copyWith(avatarUrl: '') : current,
      },
      isSaving: false,
      successMessage: change.isRemoval
          ? 'Profile photo removed.'
          : 'Profile photo updated.',
    );
    // The sidebar button, profile menu and top bar read the signed-in user
    // from auth, so refresh it too. Without this the new photo only appeared
    // after the next profile save (Ziki #34232).
    if (ref.exists(authNotifierProvider)) {
      await ref.read(authNotifierProvider.notifier).refreshCurrentUser();
    }
    return null;
  }

  /// Keeps only the fields the user edited. Unchanged fields are set to
  /// [kUnchangedField] so they are not sent to the server. Explicitly cleared
  /// optional fields are preserved as empty strings so they can be cleared.
  ProfileAccount _changedFields(
    ProfileAccount updated,
    ProfileAccount current,
  ) {
    String changed(String now, String was) =>
        now == was ? kUnchangedField : now;
    return ProfileAccount(
      name: changed(updated.name, current.name),
      email: changed(updated.email, current.email),
      timezone: changed(updated.timezone, current.timezone),
      avatarUrl: updated.avatarUrl,
      displayName: changed(updated.displayName, current.displayName),
      username: changed(updated.username, current.username),
      phoneNumber: changed(updated.phoneNumber, current.phoneNumber),
      title: changed(updated.title, current.title),
      namePronunciation: changed(
        updated.namePronunciation,
        current.namePronunciation,
      ),
      country: changed(updated.country, current.country),
    );
  }

  /// The profile as the server now holds it. `PATCH /profile` doesn't take
  /// email, country or avatar. Unchanged fields (marked with [kUnchangedField])
  /// keep their current values, while cleared or updated fields are updated in state.
  ProfileAccount _savedAccount(ProfileAccount current, ProfileAccount changes) {
    String saved(String sent, String was) =>
        sent == kUnchangedField ? was : sent;
    return current.copyWith(
      name: saved(changes.name, current.name),
      timezone: saved(changes.timezone, current.timezone),
      displayName: saved(changes.displayName, current.displayName),
      username: saved(changes.username, current.username),
      phoneNumber: saved(changes.phoneNumber, current.phoneNumber),
      title: saved(changes.title, current.title),
      namePronunciation: saved(
        changes.namePronunciation,
        current.namePronunciation,
      ),
    );
  }

  Future<void> deleteAccount() async {
    state = state.copyWith(
      isSaving: true,
      clearError: true,
      clearSuccess: true,
    );
    final result = await _repository.deleteAccount();
    switch (result) {
      case Success<void>():
        state = state.copyWith(
          isSaving: false,
          successMessage: 'Account deleted successfully.',
        );
        // The account no longer exists, so end the session too: clear the
        // token and return to the login screen instead of staying signed in.
        if (!ref.mounted) return;
        await ref.read(authNotifierProvider.notifier).logout();
      case Failure<void>():
        state = state.copyWith(
          isSaving: false,
          error: result.error.friendlyMessage,
        );
    }
  }

  /// Signs out the session [sessionId]; on success its row shows as signed
  /// out.
  Future<void> revokeSession(String sessionId) async {
    final userId = ref.exists(authNotifierProvider)
        ? ref.read(authNotifierProvider).user?.id
        : null;
    if (userId == null || userId.isEmpty) return;
    state = state.copyWith(
      isSaving: true,
      clearError: true,
      clearSuccess: true,
    );
    final result = await _repository.revokeSession(
      userId: userId,
      sessionId: sessionId,
    );
    if (!ref.mounted) return;
    switch (result) {
      case Success<void>():
        state = state.copyWith(
          isSaving: false,
          securitySessions: [
            for (final session in state.securitySessions)
              if (session.id == sessionId)
                SecuritySession(
                  id: session.id,
                  device: session.device,
                  location: session.location,
                  date: session.date,
                  lastActive: session.lastActive,
                  status: 'Signed out',
                )
              else
                session,
          ],
          successMessage: 'Session signed out.',
        );
      case Failure<void>():
        state = state.copyWith(
          isSaving: false,
          error: result.error.friendlyMessage,
        );
    }
  }

  /// Saves [preferences] and makes them the new saved baseline on success.
  /// A failed save leaves the baseline alone, so the screen keeps the edits.
  Future<void> updateNotificationPreferences(
    NotificationPreferences preferences,
  ) async {
    if (state.isSaving) return;
    state = state.copyWith(
      isSaving: true,
      clearError: true,
      clearSuccess: true,
    );
    final orgId = ref.read(workspaceProvider).selectedWorkspace?.id;
    final result = await _repository.updateNotificationPreferences(
      orgId: orgId,
      preferences: preferences,
    );
    // The user may have switched workspace while the save was in flight. Its
    // answer belongs to the old workspace, so it must not replace what the new
    // workspace shows or announce a save for it.
    if (!ref.mounted) return;
    if (ref.read(workspaceProvider).selectedWorkspace?.id != orgId) {
      state = state.copyWith(isSaving: false);
      return;
    }
    switch (result) {
      case Success<NotificationPreferences>():
        state = state.copyWith(
          notifications: result.value,
          isSaving: false,
          successMessage: 'Notification preferences saved successfully.',
        );
        // Desktop pop-ups read their own copy; refresh it to the saved values.
        ref.invalidate(desktopNotificationPreferencesProvider);
      case Failure<NotificationPreferences>():
        state = state.copyWith(
          isSaving: false,
          error: result.error.friendlyMessage,
        );
    }
  }

  /// Returns the outcome so the change password dialog can stay open and show
  /// a failure itself, which is why a failure doesn't also set the state error.
  Future<Result<void>> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    state = state.copyWith(
      isSaving: true,
      clearError: true,
      clearSuccess: true,
    );
    final result = await _repository.changePassword(
      currentPassword: currentPassword,
      newPassword: newPassword,
    );
    switch (result) {
      case Success<void>():
        state = state.copyWith(
          isSaving: false,
          successMessage: 'Password updated successfully.',
        );
      case Failure<void>():
        state = state.copyWith(isSaving: false);
    }
    return result;
  }

  Future<void> updateOrganization(OrganizationProfile organization) async {
    state = state.copyWith(
      isSaving: true,
      clearError: true,
      clearSuccess: true,
    );
    final orgId = ref.read(workspaceProvider).selectedWorkspace?.id;
    final result = await _repository.updateOrganization(
      organization,
      orgId: orgId,
    );
    if (!ref.mounted) return;
    // The workspace changed while saving, so this response isn't about the
    // organization on screen any more.
    if (ref.read(workspaceProvider).selectedWorkspace?.id != orgId) {
      state = state.copyWith(isSaving: false);
      return;
    }
    switch (result) {
      case Success<OrganizationProfile>():
        state = state.copyWith(
          organization: result.value,
          isSaving: false,
          successMessage: 'Organization information saved successfully.',
        );
        if (orgId != null) {
          ref
              .read(workspaceProvider.notifier)
              .renameWorkspace(orgId, result.value.name);
        }
      case Failure<OrganizationProfile>():
        state = state.copyWith(
          isSaving: false,
          error: result.error.friendlyMessage,
        );
    }
  }

  Future<void> createOrganization({
    required String name,
    required String type,
    required String country,
  }) async {
    state = state.copyWith(
      isSaving: true,
      clearError: true,
      clearSuccess: true,
    );
    final result = await _repository.createOrganization(
      name: name,
      type: type,
      country: country,
    );
    switch (result) {
      case Success<OrganizationProfile>():
        state = state.copyWith(
          organization: result.value,
          isSaving: false,
          successMessage: 'Organization created successfully.',
        );
        ref
            .read(workspaceProvider.notifier)
            .addWorkspace(
              Workspace(
                id: result.value.id,
                name: result.value.name,
                avatar: '',
                unreadCount: 0,
                membersCount: 0,
              ),
            );
      case Failure<OrganizationProfile>():
        state = state.copyWith(
          isSaving: false,
          error: result.error.friendlyMessage,
        );
    }
  }

  Future<void> deleteOrganization() async {
    final orgId = ref.read(workspaceProvider).selectedWorkspace?.id;
    if (orgId == null) {
      state = state.copyWith(error: 'No organisation is selected.');
      return;
    }
    state = state.copyWith(
      isSaving: true,
      clearError: true,
      clearSuccess: true,
    );
    final result = await _repository.deleteOrganization(orgId: orgId);
    switch (result) {
      case Success<void>():
        ref.read(workspaceProvider.notifier).removeWorkspace(orgId);
        state = state.copyWith(
          isSaving: false,
          successMessage: 'Organization deleted successfully.',
        );
      case Failure<void>():
        state = state.copyWith(
          isSaving: false,
          error: result.error.friendlyMessage,
        );
    }
  }

  Future<void> leaveOrganization() async {
    state = state.copyWith(
      isSaving: true,
      clearError: true,
      clearSuccess: true,
    );
    try {
      final orgId = ref.read(workspaceProvider).selectedWorkspace?.id;
      final userId = ref.read(authNotifierProvider).user?.id;
      if (orgId == null || userId == null) {
        throw Exception('Missing orgId or userId');
      }

      final api = locator<ApiBaseService>();
      await api.delete<Map<String, dynamic>>(
        path: '/organisations/$orgId/users/$userId',
      );

      // Now remove workspace from local state
      ref.read(workspaceProvider.notifier).removeWorkspace(orgId);

      state = state.copyWith(
        isSaving: false,
        successMessage: 'You left the workspace.',
      );
    } catch (e) {
      state = state.copyWith(
        isSaving: false,
        error: 'Failed to leave workspace. Please try again.',
      );
    }
  }

  /// Fetches the organisation's roles from `/organisations/{orgId}/roles`.
  ///
  /// Returns the raw role records so callers can resolve a role the user picked
  /// in the UI to its backend `id` *and* keep the human-readable `name` for
  /// display. The backend returns records shaped like
  /// `{"id": "<uuid>", "name": "Manager", ...}`.
  Future<List<Map<String, dynamic>>> _fetchOrganisationRoles(
    String? orgId,
  ) async {
    if (orgId == null || orgId.isEmpty) return const [];
    try {
      final api = locator<ApiBaseService>();
      final response = await api.get<Map<String, dynamic>>(
        path: '/organisations/$orgId/roles',
      );
      final data = response.data['data'] as List<dynamic>?;
      if (data == null) return const [];
      return data
          .whereType<Map<dynamic, dynamic>>()
          .map((role) => role.cast<String, dynamic>())
          .toList();
    } catch (e) {
      return const [];
    }
  }

  /// Resolves the role the user picked in the invite dialog to the backend
  /// role `id`, without discarding the selected role name.
  ///
  /// Matching order:
  /// 1. exact `id` (selection already carries an id),
  /// 2. case-insensitive `name` (the invite dialog passes a role label),
  /// 3. in mock mode only, the role stored in local state that shares the
  ///    label (mock roles have no ids and the mock invite never sends one).
  ///
  /// Returns `null` when nothing matches so callers can surface a visible error
  /// instead of silently assigning an arbitrary role.
  String? _resolveRoleId(
    List<Map<String, dynamic>> roles,
    String selectedRole,
  ) {
    final trimmed = selectedRole.trim();
    if (trimmed.isEmpty) return null;

    for (final role in roles) {
      if (role['id']?.toString() == trimmed) return trimmed;
    }

    final lower = trimmed.toLowerCase();
    for (final role in roles) {
      final name = role['name']?.toString();
      if (name != null && name.toLowerCase() == lower) {
        return role['id']?.toString();
      }
    }

    // Outside mock mode a label is never a role id: sending it as role_id
    // fails or assigns nothing (Ziki #3056).
    if (locator<AppConfig>().usesMockData) {
      for (final role in state.rolesAndPermissions) {
        if (role.role.toLowerCase() == lower) return role.role;
      }
    }

    return null;
  }

  /// The role a general invite link grants: the organisation's default
  /// "User" role, the one the backend gives new members and the web invite
  /// picks. Null when the organisation has no such role, so no link is made
  /// with whichever role happens to be listed last.
  Future<String?> _defaultInviteRoleId(String? orgId) async {
    final roles = await _fetchOrganisationRoles(orgId);
    for (final role in roles) {
      if (role['name']?.toString().trim().toLowerCase() != 'user') continue;
      final id = role['id']?.toString();
      if (id != null && id.isNotEmpty) return id;
    }
    return null;
  }

  Future<String?> generateInviteLink() async {
    try {
      final api = locator<ApiBaseService>();
      var orgId = ref.read(workspaceProvider).selectedWorkspace?.id;
      if (locator<AppConfig>().usesMockData &&
          (orgId == null || orgId.length < 36)) {
        orgId = '019700db-4e22-7f90-a20e-f9116291ef24';
      }
      final roleId = await _defaultInviteRoleId(orgId);
      if (roleId == null) return null;
      final response = await api.post<Map<String, dynamic>>(
        path: '/invite/general',
        data: {'organisation_id': orgId, 'role_id': roleId},
        // zedu-be builds the link as Referer + 'accept_general_invitation?..'.
        headers: {'Referer': '${locator<AppConfig>().webBaseUrl}/'},
      );
      final data = response.data['data'] as Map<String, dynamic>?;
      return data?['invitation_link'] as String?;
    } catch (e) {
      return null;
    }
  }

  /// Members of the selected organisation, for people pickers. Unlike
  /// `GET /users`, this never includes accounts from other organisations.
  Future<List<TeamMember>> fetchOrganisationMembers() async {
    final orgId = ref.read(workspaceProvider).selectedWorkspace?.id;
    if (orgId == null) return const [];
    final result = await _repository.getTeamMembers(orgId: orgId);
    return switch (result) {
      Success<List<TeamMember>>() => result.value,
      Failure<List<TeamMember>>() => const [],
    };
  }

  Future<void> inviteMember({
    required String email,
    required String role,
    String? userId,
  }) async {
    state = state.copyWith(
      isSaving: true,
      clearError: true,
      clearSuccess: true,
    );
    var orgId = ref.read(workspaceProvider).selectedWorkspace?.id;
    if (locator<AppConfig>().usesMockData &&
        (orgId == null || orgId.length < 36)) {
      orgId = '019700db-4e22-7f90-a20e-f9116291ef24';
    }

    if (orgId == null) {
      state = state.copyWith(
        isSaving: false,
        error: 'No active workspace selected to invite members.',
      );
      return;
    }

    // Resolve the role the user actually selected to the backend role id.
    // `role` is the human-readable label from the invite dialog; the request
    // contract requires a role UUID (`role_id`).
    final roles = await _fetchOrganisationRoles(orgId);
    final roleName = role.trim();
    final roleId = _resolveRoleId(roles, roleName);

    if (roleId == null) {
      state = state.copyWith(
        isSaving: false,
        error: roleName.isEmpty
            ? 'Select a role before inviting a member.'
            : 'Could not assign the selected role. Refresh roles and try again.',
      );
      return;
    }

    final result = await _repository.inviteMember(
      email: email,
      role: roleId,
      orgId: orgId,
    );
    switch (result) {
      case Success<TeamMember>():
        final newTeamMembers = [
          ...state.teamMembers,
          // Keep the human-readable role name for the table instead of the
          // backend UUID returned by the invitation response.
          result.value.copyWith(role: roleName.isEmpty ? roleId : roleName),
        ];
        state = state.copyWith(
          teamMembers: newTeamMembers,
          isSaving: false,
          successMessage: 'Invite sent successfully.',
        );

        // Persist the mock state across restarts if we are using mock data
        final config = locator<AppConfig>();
        if (config.usesMockData) {
          final storage = locator<SecureStorageService>();
          final jsonList = newTeamMembers
              .map(
                (m) => {
                  'id': m.id,
                  'email': m.email,
                  'role': m.role,
                  'name': m.name,
                  'avatar_url': m.avatarUrl,
                  'date_joined': m.dateJoined,
                  'status': m.status.name,
                },
              )
              .toList();
          await storage.writeData(
            'mock_team_members_$orgId',
            jsonEncode(jsonList),
          );
        }

      case Failure<TeamMember>():
        state = state.copyWith(
          isSaving: false,
          error: result.error.friendlyMessage,
        );
    }
  }

  /// Sequential requests bound concurrency and preserve per-address outcomes.
  /// A null outcome means success. The backend remains authoritative for access.
  Future<Map<String, String?>> inviteMembers({
    required List<String> emails,
    required String role,
    required String orgId,
  }) async {
    final userId = ref.read(authNotifierProvider).user?.id;
    bool current() =>
        ref.mounted &&
        userId != null &&
        ref.read(authNotifierProvider).user?.id == userId &&
        ref.read(workspaceProvider).selectedWorkspace?.id == orgId;
    if (!current() || state.isSaving) {
      return {
        for (final email in emails)
          email: 'Workspace changed or a save is in progress.',
      };
    }
    state = state.copyWith(
      isSaving: true,
      clearError: true,
      clearSuccess: true,
    );
    final outcomes = <String, String?>{};
    try {
      final api = locator<ApiBaseService>();
      final response = await api.get<Map<String, dynamic>>(
        path: '/organisations/$orgId',
      );
      final org = response.data['data'];
      final userRole = org is Map ? org['user_role'] : null;
      final roleName =
          (userRole is Map
                  ? userRole['role_name']
                  : org is Map
                  ? org['role']
                  : null)
              ?.toString()
              .toLowerCase();
      final permissions = [
        if (userRole is Map && userRole['permissions'] is List)
          ...userRole['permissions'] as List,
      ];
      final allowed =
          ['owner', 'administrator', 'manager'].contains(roleName) ||
          permissions.contains('invite:members') ||
          permissions.contains('can_invite_members');
      if (!allowed) {
        return {
          for (final email in emails)
            email: 'You do not have permission to invite members.',
        };
      }
      final roles = await _fetchOrganisationRoles(orgId);
      final resolved = _resolveRoleId(roles, role);
      final roleId = roles.any((r) => r['id']?.toString() == resolved)
          ? resolved
          : null;
      for (final email in emails.toSet()) {
        if (!current()) {
          outcomes[email] =
              'Workspace changed. This address was not submitted.';
          continue;
        }
        if (!BulkInvitation.valid(email)) {
          outcomes[email] = 'Invalid email address.';
          continue;
        }
        if (roleId == null) {
          outcomes[email] =
              'Could not resolve the selected role. Refresh and try again.';
          continue;
        }
        final result = await _repository.inviteMember(
          email: email,
          role: roleId,
          orgId: orgId,
        );
        outcomes[email] = switch (result) {
          Success<TeamMember>() => null,
          Failure<TeamMember>() => result.error.friendlyMessage,
        };
        if (current() && result is Success<TeamMember>) {
          state = state.copyWith(
            teamMembers: [
              ...state.teamMembers.where(
                (m) => m.email.toLowerCase() != email.toLowerCase(),
              ),
              result.value.copyWith(role: role),
            ],
          );
        }
      }
      return outcomes;
    } finally {
      if (ref.mounted) state = state.copyWith(isSaving: false);
    }
  }

  Future<void> updateMember(TeamMember member) async {
    state = state.copyWith(
      isSaving: true,
      clearError: true,
      clearSuccess: true,
    );
    var orgId = ref.read(workspaceProvider).selectedWorkspace?.id;
    if (locator<AppConfig>().usesMockData &&
        (orgId == null || orgId.length < 36)) {
      orgId = '019700db-4e22-7f90-a20e-f9116291ef24';
    }
    if (orgId == null) {
      state = state.copyWith(
        isSaving: false,
        error: 'No active workspace selected to update members.',
      );
      return;
    }

    // `member.role` is the role name picked in the dialog; the backend needs
    // the role id, resolved the same way as for invites.
    final roleName = member.role.trim();
    final roles = await _fetchOrganisationRoles(orgId);
    final roleId = _resolveRoleId(roles, roleName);
    if (roleId == null) {
      state = state.copyWith(
        isSaving: false,
        error:
            'Could not assign the selected role. Refresh roles and try again.',
      );
      return;
    }

    final result = await _repository.updateMember(
      member,
      roleId: roleId,
      orgId: orgId,
    );
    switch (result) {
      case Success<TeamMember>():
        final updated = result.value.copyWith(role: roleName);
        state = state.copyWith(
          teamMembers: [
            for (final current in state.teamMembers)
              current.id == updated.id ? updated : current,
          ],
          isSaving: false,
          successMessage: 'Team member updated successfully.',
        );
      case Failure<TeamMember>():
        state = state.copyWith(
          isSaving: false,
          error: result.error.friendlyMessage,
        );
    }
  }

  Future<void> removeMember(String memberId) async {
    state = state.copyWith(
      isSaving: true,
      clearError: true,
      clearSuccess: true,
    );
    final orgId = ref.read(workspaceProvider).selectedWorkspace?.id;
    if (orgId == null) {
      state = state.copyWith(
        isSaving: false,
        error: 'No active workspace selected to remove members.',
      );
      return;
    }
    final result = await _repository.removeMember(memberId, orgId: orgId);
    switch (result) {
      case Success<void>():
        state = state.copyWith(
          teamMembers: [
            for (final member in state.teamMembers)
              if (member.id != memberId) member,
          ],
          isSaving: false,
          successMessage: 'Team member removed successfully.',
        );
      case Failure<void>():
        state = state.copyWith(
          isSaving: false,
          error: result.error.friendlyMessage,
        );
    }
  }

  bool _isObsoleteLoad(int loadId, String? orgId) {
    if (!ref.mounted) return true;
    final currentOrgId = ref.read(workspaceProvider).selectedWorkspace?.id;
    return loadId != _loadCounter || currentOrgId != orgId;
  }

  Future<void> load() async {
    final loadId = ++_loadCounter;
    state = state.copyWith(isLoading: true, clearError: true);
    final orgId = ref.read(workspaceProvider).selectedWorkspace?.id;
    try {
      await _loadProfile(loadId, orgId);
    } catch (_) {
      if (_isObsoleteLoad(loadId, orgId)) return;
      state = state.copyWith(
        isLoading: false,
        error: 'Could not load your profile. Please try again.',
      );
    }
  }

  Future<void> _loadProfile(int loadId, String? orgId) async {
    // Auth is already running whenever someone is signed in; reading it only
    // then means a profile load never starts it.
    final userId = ref.exists(authNotifierProvider)
        ? ref.read(authNotifierProvider).user?.id
        : null;
    final results = await Future.wait([
      _repository.getAccount(),
      _repository.getNotificationPreferences(orgId: orgId),
      // Sessions belong to a user; with nobody signed in there are none.
      userId == null || userId.isEmpty
          ? Future.value(const Success<List<SecuritySession>>([]))
          : _repository.getSecuritySessions(userId: userId),
      _repository.getOrganization(orgId: orgId),
      _repository.getTeamMembers(orgId: orgId),
      _repository.getRolesAndPermissions(orgId: orgId),
      _repository.getBillingInfo(orgId: orgId),
    ]);

    // A newer load started, or the workspace changed, while this was loading:
    // drop the stale result, the newer load will fill the screen.
    if (_isObsoleteLoad(loadId, orgId)) return;

    final accountResult = results[0] as Result<ProfileAccount>;
    final notificationResult = results[1] as Result<NotificationPreferences>;
    final securityResult = results[2] as Result<List<SecuritySession>>;
    final organizationResult = results[3] as Result<OrganizationProfile>;
    final teamResult = results[4] as Result<List<TeamMember>>;
    final rolesResult = results[5] as Result<List<RolePermission>>;
    final billingResult = results[6] as Result<BillingInfo>;

    final error = _getError(results);

    var loadedTeamMembers = _valueOrNull(teamResult) ?? const [];

    // Persisted mock members belong to mock mode only: outside it the API list
    // is the truth, and a key left behind by an earlier mock run would replace
    // the real team members every time the profile loads.
    if (orgId != null && locator<AppConfig>().usesMockData) {
      final storage = locator<SecureStorageService>();
      final data = await storage.readData('mock_team_members_$orgId');
      if (data != null) {
        try {
          final List<dynamic> decoded = jsonDecode(data) as List<dynamic>;
          final savedMembers = decoded.map((e) {
            final map = e as Map<String, dynamic>;
            return TeamMember(
              id: (map['id'] as String?) ?? '',
              email: (map['email'] as String?) ?? '',
              role: (map['role'] as String?) ?? '',
              name: map['name'] as String?,
              avatarUrl: map['avatar_url'] as String?,
              dateJoined: (map['date_joined'] as String?) ?? '',
              status: TeamMemberStatus.values.firstWhere(
                (s) => s.name == (map['status'] as String?),
                orElse: () => TeamMemberStatus.active,
              ),
            );
          }).toList();
          loadedTeamMembers = savedMembers;
        } catch (error) {
          // Keep the members already loaded; a bad cache entry shouldn't
          // block the profile.
          AppLogger.w(
            'Could not parse cached team members for org $orgId',
            tag: 'UserProfileNotifier',
            error: error,
          );
        }
      }
    }

    // The secure-storage read above can take long enough for another load to
    // start, so check again right before writing the state.
    if (_isObsoleteLoad(loadId, orgId)) return;

    // copyWith keeps the old value for a null, which is right for a retry on
    // the same workspace. After switching workspace the old organisation and
    // notification choices belong to another workspace, so a failed load must
    // clear them instead of showing (and later saving) them under this one.
    final switchedWorkspace = !_hasLoaded || _loadedOrgId != orgId;
    final notifications = _valueOrNull(notificationResult);
    final organization = _valueOrNull(organizationResult);
    _loadedOrgId = orgId;
    _hasLoaded = true;

    state = state.copyWith(
      account: _valueOrNull(accountResult),
      notifications: notifications,
      securitySessions: _valueOrNull(securityResult) ?? const [],
      organization: organization,
      teamMembers: loadedTeamMembers,
      teamMembersError: switch (teamResult) {
        Failure<List<TeamMember>>() => teamResult.error.friendlyMessage,
        Success<List<TeamMember>>() => null,
      },
      clearTeamMembersError: teamResult is Success<List<TeamMember>>,
      rolesAndPermissions: _valueOrNull(rolesResult) ?? const [],
      billing: _valueOrNull(billingResult),
      isLoading: false,
      error: error,
      clearNotifications: switchedWorkspace && notifications == null,
      clearOrganization: switchedWorkspace && organization == null,
    );
  }

  String? _getError(List<dynamic> results) {
    for (final result in results) {
      if (result is Failure) {
        return result.error.friendlyMessage;
      }
    }
    return null;
  }

  T? _valueOrNull<T>(Result<T> result) {
    return switch (result) {
      Success<T>() => result.value,
      Failure<T>() => null,
    };
  }
}
