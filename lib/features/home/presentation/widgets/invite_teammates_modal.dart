import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';

class InviteTeammatesModal extends ConsumerStatefulWidget {
  const InviteTeammatesModal({
    super.key,
    this.addToChannel = false,
    this.title,
  });

  /// Whether the dialog was opened from a channel, for example its welcome
  /// screen. Then people who are already in the organisation are added to the
  /// open channel instead of being invited again (Ziki #1543). Entries that
  /// are not about a channel, such as the People page, leave this false.
  final bool addToChannel;

  /// The heading. Defaults to "Add people to #channel", for the open channel
  /// (or #general); entries that aren't about a channel, such as the profile
  /// menu, pass their own.
  final String? title;

  @override
  ConsumerState<InviteTeammatesModal> createState() =>
      _InviteTeammatesModalState();
}

class _InviteTeammatesModalState extends ConsumerState<InviteTeammatesModal> {
  final _emailController = TextEditingController();
  final List<Map<String, String?>> _invites = [];
  List<TeamMember> _orgMembers = [];
  List<TeamMember> _filteredUsers = [];
  bool _isLoading = false;
  bool _isAddingEveryone = false;
  String? _emailError;

  /// The role picked for the invites; null until the user picks one, which
  /// means the member role ([_defaultRole]).
  String? _selectedRole;

  static const _defaultRole = 'User';

  /// Organisation roles a person can be invited with, by name. The notifier
  /// resolves the name to the role id from `/organisations/{id}/roles`.
  static List<String> _inviteRoles(List<RolePermission> roles) {
    final names = <String>{
      for (final role in roles)
        if (role.role.trim().isNotEmpty &&
            role.role != 'Owner' &&
            role.role != 'Bot')
          role.role.trim(),
    };
    return names.isEmpty ? const [_defaultRole] : names.toList();
  }

  String _roleFor(List<String> options) {
    final selected = _selectedRole;
    if (selected != null && options.contains(selected)) return selected;
    return options.contains(_defaultRole) ? _defaultRole : options.first;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadUsers();
    });
  }

  Future<void> _loadUsers() async {
    final notifier = ref.read(userProfileNotifierProvider.notifier);
    final members = await notifier.fetchOrganisationMembers();
    if (mounted) {
      setState(() {
        _orgMembers = members;
      });
    }
  }

  void _onSearchChanged(String query) {
    if (query.isEmpty) {
      setState(() => _filteredUsers = []);
      return;
    }
    setState(() {
      _filteredUsers = _orgMembers.where((u) {
        final email = u.email.toLowerCase();
        final name = (u.name ?? '').toLowerCase();
        final q = query.toLowerCase();
        return email.contains(q) || name.contains(q);
      }).toList();
    });
  }

  @override
  void dispose() {
    _emailController.dispose();
    super.dispose();
  }

  /// Adds the typed email as an invite. Returns false, and shows an error,
  /// when the box holds text that is not a valid email address.
  bool _addEmailFromInput() {
    final email = _emailController.text.trim();
    if (email.isEmpty) return true;
    if (Validators.validateEmail(context, email) != null) {
      setState(() => _emailError = 'Please enter a valid email address.');
      return false;
    }
    _addInvite(email, null);
    return true;
  }

  void _addInvite(String email, String? userId) {
    final key = email.toLowerCase();
    if (!_invites.any((invite) => invite['email']!.toLowerCase() == key)) {
      setState(() {
        _invites.add({'email': email, 'userId': userId});
        _filteredUsers = [];
      });
    }
    _emailController.clear();
    if (_emailError != null) setState(() => _emailError = null);
  }

  void _removeInvite(String email) {
    setState(() {
      _invites.removeWhere((invite) => invite['email'] == email);
    });
  }

  Future<void> _submit() async {
    // Catch any typed email not yet submitted
    if (!_addEmailFromInput()) return;

    if (_invites.isEmpty) {
      AppToastService.show(
        context,
        type: AppToastType.error,
        message: 'Please enter at least one email address.',
      );
      return;
    }

    setState(() {
      _isLoading = true;
    });

    final notifier = ref.read(userProfileNotifierProvider.notifier);
    final role = _roleFor(
      _inviteRoles(ref.read(userProfileNotifierProvider).rolesAndPermissions),
    );
    final failed = <Map<String, String?>>[];
    String? firstError;

    // Iterate over a snapshot so removing a chip mid-submit cannot
    // invalidate the loop (ConcurrentModificationError) or skip invites.
    final invites = List<Map<String, String?>>.of(_invites);

    // From a channel, organisation members picked from the suggestions are
    // added to the channel; typed addresses are still invited.
    final chat = ref.read(activeChatProvider);
    final channelName = openChannelName(chat);
    final toChannel = widget.addToChannel && chat.type == ActiveChatType.channel
        ? [
            for (final invite in invites)
              if ((invite['userId'] ?? '').isNotEmpty) invite,
          ]
        : const <Map<String, String?>>[];
    var addedCount = 0;
    if (toChannel.isNotEmpty) {
      final error = await _addToChannel(chat, [
        for (final invite in toChannel) invite['userId']!,
      ]);
      if (error == null) {
        addedCount = toChannel.length;
      } else {
        failed.addAll(toChannel);
        firstError ??= error;
      }
    }

    // Loop through and invite the rest
    for (final invite in invites) {
      if (toChannel.contains(invite)) continue;
      try {
        await notifier.inviteMember(
          email: invite['email']!,
          role: role,
          userId: invite['userId'],
        );
      } catch (_) {
        // A thrown invite must not abort the batch or leave Add loading.
        failed.add(invite);
        firstError ??= 'Invite failed for ${invite['email']}';
        continue;
      }
      final error = ref.read(userProfileNotifierProvider).error;
      if (error != null) {
        failed.add(invite);
        firstError ??= error;
      }
    }

    if (!mounted) return;

    final successCount = invites.length - failed.length;
    final invitedCount = successCount - addedCount;
    if (successCount > 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            [
              if (addedCount > 0)
                'Added $addedCount ${addedCount == 1 ? 'person' : 'people'} to #$channelName.',
              if (invitedCount > 0)
                "Successfully invited $invitedCount ${invitedCount == 1 ? 'teammate' : 'teammates'}.",
            ].join(' '),
          ),
          backgroundColor: context.colors.success,
        ),
      );
    }
    if (failed.isEmpty) {
      Navigator.pop(context);
      return;
    }

    // Keep only the addresses that failed, so sending again retries them.
    setState(() {
      _isLoading = false;
      _invites
        ..clear()
        ..addAll(failed);
    });
    final failedEmails = failed.map((invite) => invite['email']).join(', ');
    AppToastService.show(
      context,
      type: AppToastType.error,
      message: successCount > 0
          ? "Couldn't invite $failedEmails: $firstError"
          : firstError!,
    );
  }

  /// Adds [userIds] to the open channel. Returns the error to show, or null.
  Future<String?> _addToChannel(
    ActiveChatState chat,
    List<String> userIds,
  ) async {
    final channelName = openChannelName(chat);
    final repository = ref.read(channelRepositoryProvider);
    var channelId = chat.channelId;
    if (channelId == null || channelId.isEmpty) {
      // A channel picked by name only (e.g. the default #general): look it up.
      final orgId = ref.read(workspaceProvider).selectedWorkspace?.id;
      if (orgId == null) return 'No organisation is selected.';
      final channels = await repository.fetchChannels(orgId);
      channelId = switch (channels) {
        Success(:final value) =>
          value
              .where(
                (c) =>
                    !c.archived &&
                    c.name.toLowerCase() == channelName.toLowerCase(),
              )
              .firstOrNull
              ?.id,
        Failure() => null,
      };
      if (channelId == null) return 'Could not find #$channelName.';
    }

    final result = await repository.addMembersToChannel(
      channelId: channelId,
      userIds: userIds,
    );
    switch (result) {
      case Success():
        ref.invalidate(channelMembersProvider(channelId));
        return null;
      case Failure(:final error):
        final message = error.friendlyMessage.trim();
        return message.isNotEmpty
            ? message
            : "Couldn't add people to #$channelName.";
    }
  }

  Future<void> _addEveryone() async {
    setState(() => _isAddingEveryone = true);
    final result = await ref.read(addEveryoneToChannelProvider).call();
    if (!mounted) return;
    setState(() => _isAddingEveryone = false);

    switch (result) {
      case AddEveryoneAdded(:final count, :final channelName):
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Added $count ${count == 1 ? 'person' : 'people'} to #$channelName.',
            ),
            backgroundColor: context.colors.success,
          ),
        );
        Navigator.pop(context);
      case AddEveryoneNobodyToAdd(:final channelName):
        AppToastService.show(
          context,
          type: AppToastType.info,
          message: 'Everyone in your organisation is already in #$channelName.',
        );
      case AddEveryoneFailed(:final message):
        AppToastService.show(
          context,
          type: AppToastType.error,
          message: message,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final channelName = openChannelName(ref.watch(activeChatProvider));
    final roleOptions = _inviteRoles(
      ref.watch(
        userProfileNotifierProvider.select(
          (state) => state.rolesAndPermissions,
        ),
      ),
    );

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      backgroundColor: colors.background,
      // A smaller margin than the default 40px, so the dialog still fits a
      // narrow window; its content scrolls when the window is short.
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      widget.title ?? 'Add people to #$channelName',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  IconButton(
                    icon: Icon(Icons.close, color: colors.textHint),
                    tooltip: 'Close invitation dialog',
                    onPressed: () => Navigator.pop(context),
                    splashRadius: 20,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              Text(
                'Send to',
                style: TextStyle(
                  fontSize: 14,
                  color: colors.textPrimary,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 8),
              Container(
                decoration: BoxDecoration(
                  border: Border.all(
                    color: colors.primary.withValues(alpha: 0.5),
                  ),
                  borderRadius: BorderRadius.circular(6),
                ),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    ..._invites.map(
                      (invite) => Chip(
                        label: Text(invite['email']!),
                        labelStyle: TextStyle(
                          fontSize: 13,
                          color: colors.textPrimary,
                        ),
                        backgroundColor: colors.background,
                        deleteIcon: const Icon(Icons.close, size: 16),
                        onDeleted: _isLoading
                            ? null
                            : () => _removeInvite(invite['email']!),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(4),
                          side: BorderSide(color: colors.divider),
                        ),
                      ),
                    ),
                    IntrinsicWidth(
                      child: TextField(
                        controller: _emailController,
                        decoration: InputDecoration(
                          hintText: _invites.isEmpty
                              ? 'Enter name or email'
                              : '',
                          hintStyle: TextStyle(
                            color: colors.textHint.withValues(alpha: 0.7),
                          ),
                          border: InputBorder.none,
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            vertical: 8,
                          ),
                        ),
                        onChanged: (value) {
                          if (_emailError != null) {
                            setState(() => _emailError = null);
                          }
                          _onSearchChanged(value);
                        },
                        onSubmitted: (_) => _addEmailFromInput(),
                        onEditingComplete: _addEmailFromInput,
                      ),
                    ),
                  ],
                ),
              ),
              if (_emailError != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    _emailError!,
                    style: TextStyle(color: colors.error, fontSize: 12),
                  ),
                ),
              if (_filteredUsers.isNotEmpty)
                Container(
                  margin: const EdgeInsets.only(top: 4),
                  constraints: const BoxConstraints(maxHeight: 150),
                  child: Material(
                    color: colors.background,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(6),
                      side: BorderSide(color: colors.divider),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: _filteredUsers.length,
                      itemBuilder: (context, index) {
                        final user = _filteredUsers[index];
                        final email = user.email;
                        final name = user.name ?? email.split('@').first;
                        final userId = user.id.isEmpty ? null : user.id;
                        return ListTile(
                          title: Text(
                            name,
                            style: TextStyle(
                              color: colors.textPrimary,
                              fontSize: 13,
                            ),
                          ),
                          subtitle: Text(
                            email,
                            style: TextStyle(
                              color: colors.textHint,
                              fontSize: 11,
                            ),
                          ),
                          onTap: () {
                            if (email.isNotEmpty) _addInvite(email, userId);
                          },
                        );
                      },
                    ),
                  ),
                ),
              const SizedBox(height: 8),
              Text(
                'Search for people in your organisation and add them to #$channelName.',
                style: TextStyle(fontSize: 12, color: colors.textHint),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Text(
                    'Role',
                    style: TextStyle(
                      fontSize: 14,
                      color: colors.textPrimary,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(width: 12),
                  DropdownButton<String>(
                    key: const Key('invite_role_dropdown'),
                    value: _roleFor(roleOptions),
                    underline: const SizedBox(),
                    items: [
                      for (final role in roleOptions)
                        DropdownMenuItem(value: role, child: Text(role)),
                    ],
                    onChanged: _isLoading
                        ? null
                        : (value) => setState(() => _selectedRole = value),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              Divider(color: colors.divider.withValues(alpha: 0.5)),
              const SizedBox(height: 16),
              // Stacks the actions when they don't fit side by side.
              OverflowBar(
                alignment: MainAxisAlignment.spaceBetween,
                overflowSpacing: 8,
                overflowAlignment: OverflowBarAlignment.end,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: Icon(Icons.link, color: colors.textPrimary),
                        tooltip: 'Copy Invite Link',
                        onPressed: () async {
                          final notifier = ref.read(
                            userProfileNotifierProvider.notifier,
                          );
                          final link = await notifier.generateInviteLink();
                          if (link != null && context.mounted) {
                            await Clipboard.setData(ClipboardData(text: link));
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: const Text(
                                    'Invite link copied to clipboard!',
                                  ),
                                  backgroundColor: colors.success,
                                ),
                              );
                            }
                          } else if (context.mounted) {
                            AppToastService.show(
                              context,
                              type: AppToastType.error,
                              message: 'Failed to generate link',
                            );
                          }
                        },
                      ),
                      TextButton(
                        onPressed: _isLoading || _isAddingEveryone
                            ? null
                            : _addEveryone,
                        style: TextButton.styleFrom(
                          backgroundColor: colors.background,
                          foregroundColor: colors.textPrimary,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(6),
                          ),
                        ),
                        child: Text(
                          _isAddingEveryone ? 'Adding…' : 'Add everyone',
                          style: const TextStyle(fontWeight: FontWeight.w500),
                        ),
                      ),
                    ],
                  ),
                  ElevatedButton(
                    onPressed: _isLoading ? null : _submit,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: colors.primary,
                      foregroundColor: colors.onPrimary,
                      disabledBackgroundColor: colors.primary.withValues(
                        alpha: 0.5,
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 24,
                        vertical: 12,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(6),
                      ),
                      elevation: 0,
                    ),
                    child: _isLoading
                        ? SizedBox(
                            height: 16,
                            width: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              valueColor: AlwaysStoppedAnimation<Color>(
                                colors.onPrimary,
                              ),
                            ),
                          )
                        : const Text(
                            'Add',
                            style: TextStyle(fontWeight: FontWeight.w600),
                          ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
