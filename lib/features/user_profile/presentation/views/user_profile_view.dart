import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';

class UserProfileView extends ConsumerStatefulWidget {
  const UserProfileView({super.key});

  @override
  ConsumerState<UserProfileView> createState() => _UserProfileViewState();
}

class _UserProfileViewState extends ConsumerState<UserProfileView> {
  final _notificationsKey = GlobalKey<NotificationsSectionState>();

  /// Leaving Notifications disposes its unsaved edits, so it gets to ask first.
  Future<void> _selectSection(UserProfileSection section) async {
    final current = ref.read(userProfileNotifierProvider).section;
    if (current == UserProfileSection.notifications &&
        section != current &&
        !(await _notificationsKey.currentState?.confirmLeave() ?? true)) {
      return;
    }
    if (!mounted) return;
    ref.read(userProfileNotifierProvider.notifier).selectSection(section);
  }

  /// Escape closes settings. Unsaved notification edits get to ask first,
  /// the same as switching section.
  Future<void> _dismiss() async {
    final current = ref.read(userProfileNotifierProvider).section;
    if (current == UserProfileSection.notifications &&
        !(await _notificationsKey.currentState?.confirmLeave() ?? true)) {
      return;
    }
    if (!mounted) return;
    context.go(AppRouter.home);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<UserProfileState>(userProfileNotifierProvider, (previous, next) {
      if (next.error != null && previous?.error != next.error) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!context.mounted) return;
          AppToastService.show(
            context,
            type: AppToastType.error,
            message: next.error!,
          );
        });
      }
      if (next.successMessage != null &&
          previous?.successMessage != next.successMessage) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!context.mounted) return;
          AppToastService.show(
            context,
            type: AppToastType.success,
            message: next.successMessage!,
          );
        });
      }
    });

    final state = ref.watch(userProfileNotifierProvider);
    final notifier = ref.read(userProfileNotifierProvider.notifier);
    final authenticatedUser = ref.watch(authNotifierProvider).user;
    final workspaceName = ref.watch(
      workspaceProvider.select((s) => s.selectedWorkspace?.name),
    );

    return ProfileSettingsShell(
      selectedSection: state.section,
      onSectionSelected: _selectSection,
      onDismiss: _dismiss,
      child: _ProfileContent(
        state: state,
        notifier: notifier,
        authenticatedUser: authenticatedUser,
        notificationsKey: _notificationsKey,
        workspaceName: workspaceName,
        onSaveAccount: _saveAccount,
      ),
    );
  }

  /// Saves the Edit profile dialog and returns the error to show in it, or
  /// null when the save succeeded.
  Future<String?> _saveAccount(ProfileAccount account) async {
    await ref.read(userProfileNotifierProvider.notifier).updateAccount(account);
    // updateAccount clears the error when it starts and sets it on failure.
    if (!mounted) return null;
    return ref.read(userProfileNotifierProvider).error;
  }
}

class _ProfileContent extends StatelessWidget {
  const _ProfileContent({
    required this.state,
    required this.notifier,
    required this.authenticatedUser,
    required this.notificationsKey,
    required this.workspaceName,
    required this.onSaveAccount,
  });

  final UserProfileState state;
  final UserProfileNotifier notifier;
  final User? authenticatedUser;
  final GlobalKey<NotificationsSectionState> notificationsKey;
  final String? workspaceName;
  final EditProfileSave onSaveAccount;

  static const padding = EdgeInsets.fromLTRB(28, 32, 40, 48);
  static const maxContentWidth = 1000.0;

  @override
  Widget build(BuildContext context) {
    final organization = state.organization;
    // Notifications scrolls on its own so its unsaved-changes bar can stay
    // pinned below the scrolling content.
    if (state.section == UserProfileSection.notifications) {
      final notifications = state.notifications;
      // Defaults shown as if saved would be written back on the first
      // toggle, overwriting the real settings: offer a retry instead.
      if (notifications == null) {
        return Padding(
          padding: padding,
          child: Align(
            alignment: Alignment.topLeft,
            child: _SectionLoadError(
              title: "We couldn't load your notification settings.",
              isLoading: state.isLoading,
              onRetry: notifier.load,
            ),
          ),
        );
      }
      return NotificationsSection(
        key: notificationsKey,
        preferences: notifications,
        isSaving: state.isSaving,
        onSave: notifier.updateNotificationPreferences,
        workspaceName: workspaceName,
        padding: padding,
        maxContentWidth: maxContentWidth,
      );
    }
    return SingleChildScrollView(
      padding: padding,
      child: Align(
        alignment: Alignment.topLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: maxContentWidth),
          child: switch (state.section) {
            UserProfileSection.account => AccountSection(
              account: accountForAuthenticatedUser(
                state.account ??
                    (authenticatedUser != null
                        ? profileAccountFromAuthUser(authenticatedUser!)
                        : ProfileAccount.empty()),
                authenticatedUser,
              ),
              isSaving: state.isSaving,
              onSave: onSaveAccount,
              // Saves a photo chosen or removed in the Edit profile dialog.
              onSaveAvatar: notifier.updateAvatar,
              onDelete: notifier.deleteAccount,
              status: authenticatedUser?.status,
              onEditStatus: () => showDialog<void>(
                context: context,
                builder: (_) => const SetStatusDialog(),
              ),
            ),
            UserProfileSection.notifications => const SizedBox.shrink(),
            UserProfileSection.appearance => const AppearanceSection(),
            UserProfileSection.desktop => DesktopSection(
              controller: locator<WindowHotkeyController>(),
            ),
            UserProfileSection.security => SecuritySection(
              sessions: state.securitySessions,
              isSaving: state.isSaving,
              onChangePassword: notifier.changePassword,
              onRevoke: notifier.revokeSession,
            ),
            UserProfileSection.organization =>
              organization == null
                  ? _SectionLoadError(
                      title: "We couldn't load your organization details.",
                      isLoading: state.isLoading,
                      onRetry: notifier.load,
                    )
                  : OrganizationSection(
                      organization: organization,
                      onSave: notifier.updateOrganization,
                      onDelete: notifier.deleteOrganization,
                      onLeave: notifier.leaveOrganization,
                    ),
            UserProfileSection.userManagement => UserManagementSection(
              members: state.teamMembers,
              membersError: state.teamMembersError,
              onRetry: notifier.load,
              isSaving: state.isSaving,
              onInvite: notifier.inviteMember,
              onUpdate: notifier.updateMember,
              onRemove: notifier.removeMember,
              roles: [for (final r in state.rolesAndPermissions) r.role],
            ),
            UserProfileSection.rolesAndPermissions =>
              RolesAndPermissionsSection(roles: state.rolesAndPermissions),
            UserProfileSection.webhooks => const WebhooksSection(),
            UserProfileSection.channelManagement =>
              const ChannelManagementSection(),
            UserProfileSection.billing => BillingSection(
              billing: state.billing ?? BillingInfo.empty(),
              onInvite: notifier.inviteMember,
              onComparePlans: () => context.go(AppRouter.buyCredits),
            ),
          },
        ),
      ),
    );
  }
}

/// Shown instead of made-up values when a section's data can't be loaded.
class _SectionLoadError extends StatelessWidget {
  const _SectionLoadError({
    required this.title,
    required this.isLoading,
    required this.onRetry,
  });

  final String title;
  final bool isLoading;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    if (isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        const Text('Check your connection and try again.'),
        const SizedBox(height: 16),
        TextButton(onPressed: onRetry, child: const Text('Try again')),
      ],
    );
  }
}

/// Builds a [ProfileAccount] from the authenticated user's data, avoiding
/// placeholder "Anonymous user" values. Used when the profile account hasn't
/// been loaded from the server yet.
@visibleForTesting
ProfileAccount profileAccountFromAuthUser(User authenticatedUser) {
  final name = authenticatedUser.fullname.trim().isNotEmpty
      ? authenticatedUser.fullname.trim()
      : authenticatedUser.username;
  return ProfileAccount(
    name: name.isNotEmpty ? name : 'User',
    email: authenticatedUser.email,
    timezone: '',
    avatarUrl: authenticatedUser.avatarUrl,
    username: authenticatedUser.username,
  );
}

/// Populates an account with the authenticated user's credentials if the
/// loaded account still contains placeholder values.
@visibleForTesting
ProfileAccount accountForAuthenticatedUser(ProfileAccount account, User? user) {
  if (user == null) return account;
  return account.copyWith(
    name: _firstNonPlaceholder([account.name, user.fullname, user.username]),
    email: _firstNonPlaceholder([account.email, user.email]),
    username: _firstNonPlaceholder([account.username, user.username]),
    avatarUrl:
        (account.avatarUrl != null && account.avatarUrl!.trim().isNotEmpty)
        ? account.avatarUrl
        : user.avatarUrl,
  );
}

String _firstNonPlaceholder(List<String> values) {
  const placeholders = {
    'anonymous user',
    'anonymoususer',
    'anonymoususer@email.com',
  };
  for (final val in values) {
    final trimmed = val.trim();
    if (trimmed.isNotEmpty && !placeholders.contains(trimmed.toLowerCase())) {
      return trimmed;
    }
  }
  return values.firstWhere((v) => v.trim().isNotEmpty, orElse: () => '');
}
