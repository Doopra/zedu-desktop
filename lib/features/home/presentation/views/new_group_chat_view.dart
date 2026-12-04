import 'dart:async';

import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';

/// One row under the recipient field: a person to add, or a channel to open.
class _Suggestion {
  const _Suggestion.member(TeamMember this.member) : channel = null;
  const _Suggestion.channel(Channel this.channel) : member = null;

  final TeamMember? member;
  final Channel? channel;
}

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

  /// The search sent to the server, set once typing pauses. '' lists everyone.
  String _query = '';
  Timer? _searchDebounce;
  bool _showDropdown = false;

  /// The suggestion Up/Down moved to, which Enter picks.
  int _highlighted = 0;
  final GlobalKey _highlightedRowKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _searchController.addListener(_onSearchChanged);
    _focusNode.addListener(_onFocusChanged);
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.removeListener(_onSearchChanged);
    _focusNode.removeListener(_onFocusChanged);
    _searchController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _onSearchChanged() {
    setState(() => _highlighted = 0);
    final query = _peopleQuery(_searchController.text);
    _searchDebounce?.cancel();
    if (query == _query) return;
    if (query.isEmpty) {
      setState(() => _query = '');
      return;
    }
    // Members are searched on the server, as on the People page.
    _searchDebounce = Timer(const Duration(milliseconds: 300), () {
      if (mounted) setState(() => _query = query);
    });
  }

  void _onFocusChanged() {
    setState(() {
      _showDropdown = _focusNode.hasFocus;
    });
  }

  /// The group DM and the chips work with [TeamMember]s.
  static TeamMember _teamMemberFrom(OrgMember member) {
    final name = member.name.isNotEmpty ? member.name : member.username;
    return TeamMember(
      id: member.id,
      email: member.email,
      role: 'member',
      dateJoined: '',
      status: member.deactivated
          ? TeamMemberStatus.inactive
          : TeamMemberStatus.active,
      name: name.isEmpty ? null : name,
      avatarUrl: member.photoUrl.isEmpty ? null : member.photoUrl,
      online: member.online,
      deactivated: member.deactivated,
    );
  }

  /// The text sent to the member search: the typed text without a leading
  /// @, or nothing for a # (channels only) search.
  static String _peopleQuery(String text) {
    final query = text.trim();
    if (query.startsWith('#')) return '';
    return query.startsWith('@') ? query.substring(1).trim() : query;
  }

  /// People (not you, not already picked) and channels matching the typed
  /// text. A leading @ looks for people only, a leading # for channels only.
  List<_Suggestion> _suggestions(
    List<TeamMember> members,
    List<Channel> channels,
  ) {
    var query = _searchController.text.trim().toLowerCase();
    var wantPeople = true;
    var wantChannels = true;
    if (query.startsWith('@')) {
      wantChannels = false;
      query = query.substring(1);
    } else if (query.startsWith('#')) {
      wantPeople = false;
      query = query.substring(1);
    }
    final currentUserId = ref.read(authNotifierProvider).user?.id;

    return [
      if (wantPeople)
        for (final m in members)
          // The member search already matched the typed text on the server.
          if (m.id != currentUserId &&
              !_selectedMembers.any((s) => s.id == m.id))
            _Suggestion.member(m),
      if (wantChannels)
        for (final c in channels)
          if (!c.archived && c.name.toLowerCase().contains(query))
            _Suggestion.channel(c),
    ];
  }

  void _moveHighlight(int delta, int count) {
    if (count == 0) return;
    setState(() {
      _highlighted = (_highlighted + delta).clamp(0, count - 1);
    });
    // Keep the highlighted row inside the list's scroll view.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final rowContext = _highlightedRowKey.currentContext;
      if (rowContext != null) {
        Scrollable.ensureVisible(
          rowContext,
          alignmentPolicy: delta > 0
              ? ScrollPositionAlignmentPolicy.keepVisibleAtEnd
              : ScrollPositionAlignmentPolicy.keepVisibleAtStart,
        );
      }
    });
  }

  void _pick(_Suggestion suggestion) {
    final member = suggestion.member;
    if (member != null) {
      _toggleMemberSelection(member);
      return;
    }
    // A channel isn't a DM recipient, so picking one opens it.
    final channel = suggestion.channel!;
    ref
        .read(activeChatProvider.notifier)
        .selectChannel(channel.name, channelId: channel.id);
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
      _highlighted = 0;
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
    // Watched from the start so the members load as the page opens.
    final members = ref.watch(peopleListProvider(_query));
    final channels = ref.watch(channelProvider);
    final suggestions = _suggestions([
      for (final m in members.value?.members ?? const <OrgMember>[])
        _teamMemberFrom(m),
    ], channels.value ?? const []);
    final isLoadingSuggestions =
        (members.isLoading && !members.hasValue) ||
        (channels.isLoading && !channels.hasValue);
    final highlighted = suggestions.isEmpty
        ? -1
        : _highlighted.clamp(0, suggestions.length - 1);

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
                            _buildSearchInputContainer(
                              colors,
                              suggestions,
                              highlighted,
                            ),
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
                        if (_showDropdown)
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
                                  child: _buildSuggestions(
                                    colors,
                                    suggestions,
                                    highlighted,
                                    members,
                                    isLoading: isLoadingSuggestions,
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

  Widget _buildSuggestionsFooter(AppPalette colors, PeopleListState list) {
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Center(
        child: list.isLoadingMore
            ? SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: colors.primary,
                ),
              )
            // Scrolling near the end loads more; the button also covers a
            // page too short to scroll.
            : TextButton(
                onPressed: () =>
                    ref.read(peopleListProvider(_query).notifier).loadMore(),
                child: Text(
                  list.loadMoreFailed
                      ? 'Could not load more. Retry'
                      : 'Load more',
                ),
              ),
      ),
    );
  }

  Widget _buildSuggestionMessage(
    AppPalette colors,
    String text, {
    Widget? leading,
    Widget? action,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          if (leading != null) ...[leading, const SizedBox(width: 12)],
          Expanded(
            child: Text(
              text,
              style: TextStyle(color: colors.textSecondary, fontSize: 13),
            ),
          ),
          ?action,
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

  /// People from the workspace member search and channels matching the
  /// typed text, without yourself or anyone already selected. More members
  /// page in as the list scrolls.
  Widget _buildSuggestions(
    AppPalette colors,
    List<_Suggestion> suggestions,
    int highlighted,
    AsyncValue<PeopleListState> members, {
    required bool isLoading,
  }) {
    final list = members.value;
    final showFooter =
        list != null &&
        !_searchController.text.trim().startsWith('#') &&
        (list.hasMore || list.isLoadingMore);
    if (suggestions.isEmpty && !showFooter) {
      if (members.hasError && !members.hasValue) {
        return _buildSuggestionMessage(
          colors,
          'Could not load members',
          action: TextButton(
            onPressed: () => ref.invalidate(peopleListProvider(_query)),
            child: const Text('Retry'),
          ),
        );
      }
      final query = _searchController.text.trim();
      final String text;
      if (isLoading) {
        text = 'Loading people and channels...';
      } else if (query.isEmpty) {
        text = 'No people or channels to suggest yet';
      } else {
        text = 'No people or channels match "$query"';
      }
      return _buildSuggestionMessage(
        colors,
        text,
        leading: isLoading
            ? SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: colors.primary,
                ),
              )
            : null,
      );
    }
    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (showFooter && notification.metrics.extentAfter < 200) {
          ref.read(peopleListProvider(_query).notifier).loadMore();
        }
        return false;
      },
      child: ListView.builder(
        shrinkWrap: true,
        itemCount: suggestions.length + (showFooter ? 1 : 0),
        itemBuilder: (context, index) {
          if (index == suggestions.length) {
            return _buildSuggestionsFooter(colors, list!);
          }
          final suggestion = suggestions[index];
          final isHighlighted = index == highlighted;
          final member = suggestion.member;
          final row = member != null
              ? _buildMemberRow(colors, member, onTap: () => _pick(suggestion))
              : _buildChannelRow(
                  colors,
                  suggestion.channel!,
                  onTap: () => _pick(suggestion),
                );
          return Container(
            key: isHighlighted ? _highlightedRowKey : null,
            color: isHighlighted
                ? colors.primary.withValues(alpha: 0.08)
                : null,
            child: row,
          );
        },
      ),
    );
  }

  Widget _buildChannelRow(
    AppPalette colors,
    Channel channel, {
    required VoidCallback onTap,
  }) {
    final description = channel.description.trim();
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: colors.divider, width: 0.5)),
        ),
        child: Row(
          children: [
            CircleAvatar(
              radius: 16,
              backgroundColor: colors.primary.withValues(alpha: 0.1),
              child: Icon(
                channel.isPrivate ? Icons.lock_outline : Icons.tag,
                size: 16,
                color: colors.primary,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '#${channel.name}',
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    description.isEmpty ? 'Channel' : description,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: colors.textHint, fontSize: 12),
                  ),
                ],
              ),
            ),
            // Picking a channel opens it rather than adding it.
            Icon(Icons.arrow_forward, color: colors.primary, size: 20),
          ],
        ),
      ),
    );
  }

  Widget _buildMemberRow(
    AppPalette colors,
    TeamMember member, {
    required VoidCallback onTap,
  }) {
    final name = _getMemberDisplayName(member);
    final initials = _getMemberInitials(name);
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: colors.divider, width: 0.5)),
        ),
        child: Row(
          children: [
            // Avatar and presence
            Stack(
              clipBehavior: Clip.none,
              children: [
                CircleAvatar(
                  radius: 16,
                  backgroundColor: colors.primary.withValues(alpha: 0.1),
                  child: Text(
                    initials,
                    style: TextStyle(
                      color: colors.primary,
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                if (!member.deactivated)
                  Positioned(
                    right: -2,
                    bottom: -2,
                    child: PresenceDot(online: member.online, size: 9),
                  ),
              ],
            ),
            const SizedBox(width: 12),

            // Text
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    member.email,
                    style: TextStyle(color: colors.textHint, fontSize: 12),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    member.deactivated
                        ? 'Deactivated'
                        : member.online
                        ? 'Active'
                        : 'Inactive',
                    style: TextStyle(
                      color: member.online && !member.deactivated
                          ? colors.presenceActive
                          : colors.textHint,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),

            // Checkbox / Add icon
            Icon(Icons.add_circle_outline, color: colors.primary, size: 20),
          ],
        ),
      ),
    );
  }

  Widget _buildSearchInputContainer(
    AppPalette colors,
    List<_Suggestion> suggestions,
    int highlighted,
  ) {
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
            // Up and Down move through the suggestions and Enter picks the
            // highlighted one.
            child: CallbackShortcuts(
              bindings: {
                const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
                    _moveHighlight(1, suggestions.length),
                const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
                    _moveHighlight(-1, suggestions.length),
                const SingleActivator(LogicalKeyboardKey.enter): () {
                  if (highlighted >= 0) _pick(suggestions[highlighted]);
                },
              },
              child: TextField(
                controller: _searchController,
                focusNode: _focusNode,
                autofocus: true,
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
