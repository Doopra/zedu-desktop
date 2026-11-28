import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';

class NewGroupChatView extends ConsumerStatefulWidget {
  const NewGroupChatView({super.key});

  @override
  ConsumerState<NewGroupChatView> createState() => _NewGroupChatViewState();
}

class _NewGroupChatViewState extends ConsumerState<NewGroupChatView> {
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  final List<TeamMember> _selectedMembers = [];
  bool _isLoading = false;
  String? _errorMessage;

  /// Set once the person changes the selection, so the helper stays neutral
  /// until then and only turns red for an incomplete selection afterwards.
  bool _touched = false;

  // Filtered members list
  List<TeamMember> _filteredMembers = [];
  bool _showDropdown = false;

  @override
  void initState() {
    super.initState();
    _searchController.addListener(_onSearchChanged);
    _focusNode.addListener(_onFocusChanged);
  }

  @override
  void dispose() {
    _searchController.removeListener(_onSearchChanged);
    _focusNode.removeListener(_onFocusChanged);
    _searchController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _onSearchChanged() {
    final query = _searchController.text.trim().toLowerCase();
    final allMembers = ref.read(userProfileNotifierProvider).teamMembers;
    final currentUserId = ref.read(authNotifierProvider).user?.id;

    setState(() {
      if (query.isEmpty) {
        // Show all members that are not already selected and not the current user
        _filteredMembers = allMembers
            .where(
              (m) =>
                  m.id != currentUserId &&
                  !_selectedMembers.any((s) => s.id == m.id),
            )
            .toList();
      } else {
        _filteredMembers = allMembers.where((m) {
          if (m.id == currentUserId) return false;
          final isSelected = _selectedMembers.any((s) => s.id == m.id);
          if (isSelected) return false;

          final name = (m.name ?? '').toLowerCase();
          final email = m.email.toLowerCase();
          return name.contains(query) || email.contains(query);
        }).toList();
      }
    });
  }

  void _onFocusChanged() {
    setState(() {
      _showDropdown = _focusNode.hasFocus;
      if (_showDropdown) {
        _onSearchChanged(); // Refresh items
      }
    });
  }

  void _toggleMemberSelection(TeamMember member) {
    setState(() {
      _touched = true;
      if (_selectedMembers.any((m) => m.id == member.id)) {
        _selectedMembers.removeWhere((m) => m.id == member.id);
      } else {
        _selectedMembers.add(member);
      }
      _searchController.clear();
      _onSearchChanged(); // Refresh
    });
  }

  String _getMemberDisplayName(TeamMember member) {
    final name = member.name?.trim();
    if (name != null && name.isNotEmpty) {
      return name;
    }
    final emailPrefix = member.email.split('@').first.trim();
    if (emailPrefix.isNotEmpty) {
      return emailPrefix;
    }
    return 'Member';
  }

  String _getComposerPlaceholder() {
    if (_selectedMembers.isEmpty) {
      return 'Select a recipient above to start messaging...';
    }
    if (_selectedMembers.length == 1) {
      final name = _getMemberDisplayName(_selectedMembers.first);
      return 'Message @$name';
    }
    return 'Message group (${_selectedMembers.length} members)...';
  }

  String _getMemberInitials(String displayName) {
    return avatarInitials(displayName);
  }

  Future<void> _handleCreate() async {
    if (_selectedMembers.isEmpty) return;
    if (_selectedMembers.length == 1) {
      await _openDirectMessage(_selectedMembers.single);
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    // createGroupDm adds a brand-new group to the list before returning it, so
    // whether the group already existed has to be read before the call.
    final existingGroupIds = ref.read(groupDmProvider).map((g) => g.id).toSet();

    final result = await ref
        .read(groupDmProvider.notifier)
        .createGroupDm(_selectedMembers);

    if (!mounted) return;

    setState(() {
      _isLoading = false;
    });

    switch (result) {
      case Success<GroupDM>():
        final newGroup = result.value;

        if (existingGroupIds.contains(newGroup.id)) {
          // If the group DM was already in the sidebar list, we show a SnackBar and open it
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Row(
                children: [
                  const Icon(Icons.info_outline, color: Colors.white),
                  const SizedBox(width: 8),
                  Text(
                    'Opening existing conversation with ${newGroup.name}...',
                  ),
                ],
              ),
              backgroundColor: context.colors.primary,
              duration: const Duration(seconds: 2),
            ),
          );
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Row(
                children: [
                  const Icon(Icons.check_circle_outline, color: Colors.white),
                  const SizedBox(width: 8),
                  Text('Group DM "${newGroup.name}" created successfully!'),
                ],
              ),
              backgroundColor: context.colors.success,
            ),
          );
        }

        // Navigate to the newly created/existing Group DM!
        ref.read(activeChatProvider.notifier).selectGroupDm(newGroup.id);

      case Failure<GroupDM>():
        setState(() {
          _errorMessage = result.error.friendlyMessage;
        });
    }
  }

  /// One recipient is a 1:1 DM, opened the same way as from People.
  /// Selecting it in the DMs tab closes this page.
  Future<void> _openDirectMessage(TeamMember member) async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    final opened = await ref
        .read(peopleActionsProvider.notifier)
        .openChat(
          OrgMember(
            id: member.id,
            name: member.name?.trim() ?? '',
            email: member.email,
            avatarUrl: member.avatarUrl ?? '',
          ),
        );

    if (!mounted) return;
    setState(() {
      _isLoading = false;
      if (!opened) {
        _errorMessage = "Couldn't open chat. Please try again.";
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Container(
      color: colors.background,
      child: Stack(
        children: [
          Column(
            children: [
              // 1. Header
              _buildHeader(colors),

              // 2. Main Search and Chips Section
              Expanded(
                child: SingleChildScrollView(
                  child: Padding(
                    padding: const EdgeInsets.all(24.0),
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Input container
                            _buildSearchInputContainer(colors),
                            const SizedBox(height: 12),

                            // Selected Member Chips
                            if (_selectedMembers.isNotEmpty) ...[
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: _selectedMembers.map((member) {
                                  final name = _getMemberDisplayName(member);
                                  final initials = _getMemberInitials(name);
                                  return Chip(
                                    avatar: CircleAvatar(
                                      backgroundColor: colors.primary
                                          .withValues(alpha: 0.15),
                                      child: Text(
                                        initials,
                                        style: TextStyle(
                                          color: colors.primary,
                                          fontSize: 10,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                    label: Text(
                                      name,
                                      style: TextStyle(
                                        color: colors.textPrimary,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                    deleteIcon: Icon(
                                      Icons.close,
                                      size: 14,
                                      color: colors.textHint,
                                    ),
                                    onDeleted: () =>
                                        _toggleMemberSelection(member),
                                    backgroundColor: colors.divider.withValues(
                                      alpha: 0.5,
                                    ),
                                    side: BorderSide.none,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(20),
                                    ),
                                  );
                                }).toList(),
                              ),
                              const SizedBox(height: 16),
                            ],

                            // Validation Helper Text
                            _buildValidationHelper(colors),

                            const SizedBox(
                              height: 120,
                            ), // Spacer so the suggestion box isn't clipped
                          ],
                        ),

                        // Suggestions Dropdown Card (Inline Layer overlay)
                        if (_showDropdown && _filteredMembers.isNotEmpty)
                          Positioned(
                            top: 60,
                            left: 0,
                            right: 0,
                            // Inside the field's tap region so pressing a row
                            // doesn't unfocus the field (and hide the list)
                            // before the tap completes.
                            child: TextFieldTapRegion(
                              child: Material(
                                elevation: 8,
                                shadowColor: colors.textPrimary.withValues(
                                  alpha: 0.1,
                                ),
                                borderRadius: BorderRadius.circular(8),
                                child: Container(
                                  constraints: const BoxConstraints(
                                    maxHeight: 250,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(color: colors.divider),
                                  ),
                                  child: ListView.builder(
                                    shrinkWrap: true,
                                    itemCount: _filteredMembers.length,
                                    itemBuilder: (context, index) {
                                      final member = _filteredMembers[index];
                                      final name = _getMemberDisplayName(
                                        member,
                                      );
                                      final initials = _getMemberInitials(name);
                                      return InkWell(
                                        onTap: () =>
                                            _toggleMemberSelection(member),
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 16,
                                            vertical: 12,
                                          ),
                                          decoration: BoxDecoration(
                                            border: Border(
                                              bottom: BorderSide(
                                                color: colors.divider,
                                                width: 0.5,
                                              ),
                                            ),
                                          ),
                                          child: Row(
                                            children: [
                                              // Avatar
                                              CircleAvatar(
                                                radius: 16,
                                                backgroundColor: colors.primary
                                                    .withValues(alpha: 0.1),
                                                child: Text(
                                                  initials,
                                                  style: TextStyle(
                                                    color: colors.primary,
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.bold,
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(width: 12),

                                              // Text
                                              Expanded(
                                                child: Column(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.start,
                                                  children: [
                                                    Text(
                                                      name,
                                                      style: TextStyle(
                                                        color:
                                                            colors.textPrimary,
                                                        fontWeight:
                                                            FontWeight.bold,
                                                        fontSize: 14,
                                                      ),
                                                    ),
                                                    const SizedBox(height: 2),
                                                    Text(
                                                      member.email,
                                                      style: TextStyle(
                                                        color: colors.textHint,
                                                        fontSize: 12,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),

                                              // Checkbox / Add icon
                                              Icon(
                                                Icons.add_circle_outline,
                                                color: colors.primary,
                                                size: 20,
                                              ),
                                            ],
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),

              // 3. Bottom Message Editor (Mock UI replicating home message editor)
              _buildBottomMessageEditor(colors),
            ],
          ),

          // 4. Loading/Saving Spinner Overlay
          if (_isLoading)
            Container(
              color: Colors.white.withValues(alpha: 0.7),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircularProgressIndicator(color: colors.primary),
                    const SizedBox(height: 16),
                    Text(
                      _selectedMembers.length == 1
                          ? 'Opening conversation...'
                          : 'Creating private group conversation...',
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                      ),
                    ),
                  ],
                ),
              ),
            ),

          // 5. Error & Retry Full Overlay
          if (_errorMessage != null)
            Container(
              color: Colors.white.withValues(alpha: 0.95),
              padding: const EdgeInsets.all(32),
              child: Center(
                child: Container(
                  constraints: const BoxConstraints(maxWidth: 500),
                  padding: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    border: Border.all(
                      color: colors.error.withValues(alpha: 0.3),
                    ),
                    borderRadius: BorderRadius.circular(12),
                    boxShadow: [
                      BoxShadow(
                        color: colors.textPrimary.withValues(alpha: 0.05),
                        blurRadius: 20,
                        offset: const Offset(0, 10),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.error_outline, size: 64, color: colors.error),
                      const SizedBox(height: 16),
                      Text(
                        'Creation Failed',
                        style: TextStyle(
                          color: colors.error,
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        _errorMessage!,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontSize: 14,
                          height: 1.5,
                        ),
                      ),
                      const SizedBox(height: 24),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          TextButton(
                            onPressed: () {
                              setState(() {
                                _errorMessage = null;
                              });
                            },
                            child: Text(
                              'Cancel',
                              style: TextStyle(color: colors.textHint),
                            ),
                          ),
                          const SizedBox(width: 12),
                          ElevatedButton(
                            onPressed: () {
                              setState(() {
                                _errorMessage = null;
                              });
                              _handleCreate();
                            },
                            style: ElevatedButton.styleFrom(
                              backgroundColor: colors.primary,
                              foregroundColor: Colors.white,
                            ),
                            child: const Text('Retry'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildHeader(AppPalette colors) {
    return Container(
      height: 60,
      padding: const EdgeInsets.symmetric(horizontal: 24),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: colors.divider)),
      ),
      child: Row(
        children: [
          Text(
            'New message',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: colors.textPrimary,
            ),
          ),
          const Spacer(),
        ],
      ),
    );
  }

  Widget _buildSearchInputContainer(AppPalette colors) {
    return Container(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: colors.divider, width: 1)),
      ),
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Text(
            'To: ',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.bold,
              color: colors.textPrimary,
            ),
          ),
          Expanded(
            child: TextField(
              controller: _searchController,
              focusNode: _focusNode,
              decoration: InputDecoration(
                hintText: '#a-channel, @somebody, or somebody',
                hintStyle: TextStyle(color: colors.textHint),
                border: InputBorder.none,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 8),
              ),
              style: TextStyle(color: colors.textPrimary, fontSize: 15),
            ),
          ),
          const SizedBox(width: 12),
          ElevatedButton(
            onPressed: _selectedMembers.isNotEmpty ? _handleCreate : null,
            style: ElevatedButton.styleFrom(
              backgroundColor: colors.primary,
              foregroundColor: Colors.white,
              disabledBackgroundColor: colors.divider,
              disabledForegroundColor: colors.textHint,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(6),
              ),
            ),
            child: const Text('Create'),
          ),
        ],
      ),
    );
  }

  Widget _buildValidationHelper(AppPalette colors) {
    final count = _selectedMembers.length;
    final IconData icon;
    final Color color;
    final String text;

    if (count >= 2) {
      icon = Icons.check_circle;
      color = colors.success;
      text = 'Ready to create conversation! (Selected: $count members)';
    } else if (count == 1) {
      icon = Icons.check_circle;
      color = colors.success;
      text =
          'Ready to message ${_getMemberDisplayName(_selectedMembers.first)}. '
          'Add more people to start a group DM.';
    } else {
      icon = Icons.info_outline;
      color = (_touched || _errorMessage != null)
          ? colors.error
          : colors.textSecondary;
      text = 'Select a person to message, or 2 or more for a group DM';
    }

    return Row(
      children: [
        Icon(icon, size: 16, color: color),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              color: color,
              fontSize: 13,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildBottomMessageEditor(AppPalette colors) {
    final placeholder = _getComposerPlaceholder();
    return Container(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
      decoration: BoxDecoration(color: colors.onPrimary),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: colors.onPrimary,
          border: Border.all(color: colors.divider),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          children: [
            Row(
              children: [
                Icon(Icons.format_bold, size: 20, color: colors.textHint),
                const SizedBox(width: 16),
                Icon(Icons.format_italic, size: 20, color: colors.textHint),
                const SizedBox(width: 16),
                Icon(Icons.link, size: 20, color: colors.textHint),
                const SizedBox(width: 16),
                Icon(Icons.list, size: 20, color: colors.textHint),
                const SizedBox(width: 16),
                Icon(Icons.code, size: 20, color: colors.textHint),
              ],
            ),
            Divider(height: 24, color: colors.divider),
            TextField(
              enabled: false, // Disabled during creation screen
              decoration: InputDecoration(
                hintText: placeholder,
                hintStyle: TextStyle(color: colors.textHint),
                border: InputBorder.none,
                isDense: true,
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Icon(Icons.add, color: colors.textHint.withValues(alpha: 0.75)),
                const SizedBox(width: 12),
                Icon(
                  Icons.emoji_emotions_outlined,
                  color: colors.textHint.withValues(alpha: 0.75),
                ),
                const SizedBox(width: 12),
                Icon(
                  Icons.alternate_email,
                  color: colors.textHint.withValues(alpha: 0.75),
                ),
                const SizedBox(width: 12),
                Icon(
                  Icons.videocam_outlined,
                  color: colors.textHint.withValues(alpha: 0.75),
                ),
                const SizedBox(width: 12),
                Icon(
                  Icons.mic_none_outlined,
                  color: colors.textHint.withValues(alpha: 0.75),
                ),
                const Spacer(),
                Icon(
                  Icons.send_rounded,
                  color: colors.textHint.withValues(alpha: 0.5),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
