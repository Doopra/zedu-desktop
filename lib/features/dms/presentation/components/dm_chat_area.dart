import 'dart:async';
import 'dart:math' as math;

import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';

/// A direct message. A DM with someone you haven't messaged yet has no
/// channel, so it is created first (as the web does) and then opened.
class DmChatArea extends ConsumerStatefulWidget {
  final DmConversation conversation;

  const DmChatArea({super.key, required this.conversation});

  @override
  ConsumerState<DmChatArea> createState() => _DmChatAreaStarterState();
}

class _DmChatAreaStarterState extends ConsumerState<DmChatArea> {
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_startIfNeeded());
  }

  @override
  void didUpdateWidget(covariant DmChatArea oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.conversation.conversationKey !=
        widget.conversation.conversationKey) {
      _failed = false;
      unawaited(_startIfNeeded());
    }
  }

  Future<void> _startIfNeeded() async {
    final conversation = widget.conversation;
    if (conversation.channelId.isNotEmpty) return;
    final key = conversation.conversationKey;
    try {
      final orgId = ref.read(currentOrgIdProvider);
      if (orgId.isEmpty || conversation.participantId.isEmpty) {
        throw StateError('No organisation or participant to start the DM');
      }
      final opened = await ref
          .read(dmRepositoryProvider)
          .openConversation(
            orgId: orgId,
            participantId: conversation.participantId,
          );
      if (!mounted || widget.conversation.conversationKey != key) return;
      final started = conversation.withChannel(opened.channelId);
      ref.read(dmListProvider.notifier).replaceStarted(started);
      ref.read(selectedDmProvider.notifier).select(started);
      if (ref.read(activeChatProvider).type == ActiveChatType.directMessage) {
        ref
            .read(activeChatProvider.notifier)
            .selectDirectMessage(opened.channelId);
      }
    } catch (error, stackTrace) {
      AppLogger.e(
        'Failed to start the direct message',
        tag: 'DmChatArea',
        error: error,
        stackTrace: stackTrace,
      );
      if (mounted && widget.conversation.conversationKey == key) {
        setState(() => _failed = true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.conversation.channelId.isNotEmpty) {
      return _DmConversationView(
        key: ValueKey(widget.conversation.channelId),
        conversation: widget.conversation,
      );
    }
    final colors = context.colors;
    return ColoredBox(
      key: const Key('dm_starting'),
      color: colors.background,
      child: Center(
        child: _failed
            ? _HistoryLoadError(
                message: "Couldn't start this conversation.",
                onRetry: () {
                  setState(() => _failed = false);
                  unawaited(_startIfNeeded());
                },
              )
            : const SizedBox.square(
                dimension: AppSizes.icon20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
      ),
    );
  }
}

class _DmConversationView extends ConsumerStatefulWidget {
  final DmConversation conversation;

  const _DmConversationView({super.key, required this.conversation});

  @override
  ConsumerState<_DmConversationView> createState() => _DmChatAreaState();
}

class _DmChatAreaState extends ConsumerState<_DmConversationView> {
  bool _isDragging = false;
  bool _searchOpen = false;
  final _composerKey = GlobalKey<DmMessageComposerState>();
  final _scrollController = ScrollController();
  final _days = DayPinController();
  final _jumpTargetKey = GlobalKey();
  int _searchSequence = 0;
  int _scrollSequence = 0;
  String? _highlightedId;
  Timer? _highlightTimer;

  // A conversation opened with this many unread messages offers "Jump to
  // first unread".
  static const _jumpToUnreadThreshold = 10;

  /// When the user last read this conversation, while the "Jump to first
  /// unread" button is offered; null once it is used or dismissed.
  DateTime? _unreadSince;

  @override
  void initState() {
    super.initState();
    _unreadSince = _unreadSinceFor(widget.conversation);
    ref.listenManual(messageSearchTargetProvider, (_, target) {
      if (target == null) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            ref
                .read(messageSearchTargetProvider.notifier)
                .take(target, widget.conversation.channelId)) {
          unawaited(
            _jumpToSearchHit(
              ConversationSearchHit(
                messageId: target.messageId,
                text: '',
                userName: '',
              ),
            ),
          );
        }
      });
    }, fireImmediately: true);
  }

  @override
  void didUpdateWidget(covariant _DmConversationView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.conversation.channelId != widget.conversation.channelId) {
      _unreadSince = _unreadSinceFor(widget.conversation);
      _searchSequence++;
      _scrollSequence++;
      _highlightTimer?.cancel();
      _highlightedId = null;
    }
  }

  static DateTime? _unreadSinceFor(DmConversation conversation) =>
      conversation.unreadCount >= _jumpToUnreadThreshold
      ? conversation.lastReadAt
      : null;

  @override
  void dispose() {
    _highlightTimer?.cancel();
    _scrollController.dispose();
    _days.dispose();
    super.dispose();
  }

  final _searchPanelKey = GlobalKey<SearchPanelState>();

  /// The other person's real `@username`, or null when their participant
  /// record has not loaded. Mentions match `DmParticipant.username`, so a
  /// handle built from the display name would mention nobody.
  String? get _recipientUsernameHandle {
    final conversation = widget.conversation;
    for (final participant in conversation.participants) {
      if (participant.userId != conversation.participantId) continue;
      final username = participant.username.trim();
      return username.isEmpty ? null : '@$username';
    }
    return null;
  }

  String get _recipientHandle =>
      _recipientUsernameHandle ?? widget.conversation.displayName;

  bool get _isOwnSpace {
    final userId = ref.read(authNotifierProvider).user?.id;
    return widget.conversation.isOwnSpaceFor(userId);
  }

  bool _isOwnSpaceSystemEvent(Map<String, dynamic> message) {
    final type =
        (message['type'] ??
                message['message_type'] ??
                message['event_type'] ??
                '')
            .toString()
            .toLowerCase();
    final isSystemEvent =
        message['is_system'] == true ||
        const {'system', 'event', 'notification'}.contains(type);
    final content = (message['content'] ?? '').toString();
    return isSystemEvent &&
        RegExp(
          r'\bstarted a conversation with yourself\b',
          caseSensitive: false,
        ).hasMatch(content);
  }

  Future<void> _editOwnProfile() async {
    final notifier = ref.read(userProfileNotifierProvider.notifier);
    if (ref.read(userProfileNotifierProvider).account == null) {
      await notifier.load();
    }
    if (!mounted) return;

    final account = ref.read(userProfileNotifierProvider).account;
    if (account == null) {
      _showActionNotice('Could not load your profile. Try again.');
      return;
    }

    await showEditProfileDialog(context, account, (updated) async {
      await notifier.updateAccount(updated);
      // updateAccount clears the error when it starts and sets it on failure.
      return ref.read(userProfileNotifierProvider).error;
    }, onSaveAvatar: notifier.updateAvatar);
  }

  Future<void> _handleMenuAction(String action) async {
    final conversation = widget.conversation;
    switch (action) {
      case 'view_profile':
        await showDialog<void>(
          context: context,
          builder: (context) => _ParticipantProfileDialog(
            conversation: conversation,
            handle: _recipientUsernameHandle,
          ),
        );
      case 'mute_notifications':
        final settings = ref.read(notificationSettingsProvider);
        final notifier = ref.read(notificationSettingsProvider.notifier);
        if (settings.isMuted(conversation.participantId)) {
          notifier.unmuteParticipant(conversation.participantId);
        } else {
          notifier.muteParticipant(conversation.participantId);
        }
      case 'pin_conversation':
        ref
            .read(dmConversationActionsProvider.notifier)
            .togglePinned(conversation.channelId);
      case 'pinned_messages':
        await _showPinnedMessages();
      case 'saved_items':
        await _showSavedItems();
      case 'search_in_conversation':
        await _showConversationSearch();
      case 'view_files':
        await _showConversationFiles();

      case 'export_transcript':
        await _showExportTranscript();

      case 'view_links':
        await _showConversationLinks();

      case 'clear_history':
        final confirmed = await _confirmConversationAction(
          title: 'Clear history?',
          message:
              'Clear the message history with ${conversation.displayName} on '
              'this device? ${conversation.displayName} can still see it, and '
              'new messages will still appear.',
          confirmLabel: 'Clear history',
        );
        if (confirmed && mounted) {
          ref
              .read(chatHistoryProvider(conversation.channelId))
              .clearLocalHistory();
          _showActionNotice('History cleared on this device.');
        }
      case 'report_user':
        await reportContent(
          context,
          subject: 'Report: ${conversation.displayName}',
          details:
              'Reported user: ${conversation.displayName}\n'
              'User ID: ${conversation.participantId}',
        );
      case 'delete_conversation':
        final confirmed = await _confirmConversationAction(
          title: 'Delete conversation?',
          message:
              'This removes the conversation from your DM list. ${conversation.displayName} can still see it.',
          confirmLabel: 'Delete conversation',
          destructive: true,
        );
        if (!confirmed || !mounted) return;
        final deleted = await ref
            .read(dmConversationActionsProvider.notifier)
            .delete(conversation.channelId);
        if (!deleted && mounted) {
          _showActionNotice("Couldn't delete the conversation. Try again.");
        }
    }
  }

  Future<bool> _confirmConversationAction({
    required String title,
    required String message,
    required String confirmLabel,
    bool destructive = false,
  }) async {
    return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(title),
            content: Text(message),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context, true),
                style: destructive
                    ? TextButton.styleFrom(
                        foregroundColor: context.colors.error,
                      )
                    : null,
                child: Text(confirmLabel),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<void> _showPinnedMessages() async {
    final history = ref.read(
      chatHistoryProvider(widget.conversation.channelId),
    );
    final pinned = history.messages
        .where(
          (message) =>
              message['is_pinned'] == true || message['pinned'] == true,
        )
        .toList();
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('${widget.conversation.displayName} pinned messages'),
        content: SizedBox(
          width: 420,
          child: pinned.isEmpty
              ? const Padding(
                  padding: EdgeInsets.symmetric(vertical: 24),
                  child: Center(
                    child: Text('Pinned messages are not available yet'),
                  ),
                )
              : ListView.builder(
                  shrinkWrap: true,
                  itemCount: pinned.length,
                  itemBuilder: (context, index) {
                    final msg = pinned[index];
                    return ListTile(
                      title: Text(msg['content']?.toString() ?? ''),
                    );
                  },
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _showConversationSearch() async {
    setState(() => _searchOpen = true);
  }

  /// Cmd/Ctrl+F: opens the search panel, or puts the cursor back in its
  /// field when it is already open (Ziki #3441).
  void _findInConversation() {
    if (!_searchOpen) {
      setState(() => _searchOpen = true);
      // The field's autofocus is skipped while the message box holds focus,
      // so move the cursor once the panel is built.
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _searchPanelKey.currentState?.focusField(),
      );
      return;
    }
    _searchPanelKey.currentState?.focusField();
  }

  void _closeConversationSearch() {
    setState(() => _searchOpen = false);
    _composerKey.currentState?.focusInput();
  }

  Future<void> _showConversationFiles() async {
    final history = ref.read(
      chatHistoryProvider(widget.conversation.channelId),
    );
    await showDialog<void>(
      context: context,
      builder: (context) => ConversationFilesDialog(
        title: '${widget.conversation.displayName} files',
        history: history,
      ),
    );
  }

  Future<void> _showConversationLinks() async {
    final history = ref.read(
      chatHistoryProvider(widget.conversation.channelId),
    );
    List<ConversationLinkSource> sources() => [
      for (final message in history.messages)
        ConversationLinkSource(
          content: message['content']?.toString() ?? '',
          author: history.isMyMessage(message)
              ? history.currentUserName
              : (message['sender_name'] ??
                        message['username'] ??
                        widget.conversation.displayName)
                    .toString(),
          sharedAt: DateTime.tryParse(message['created_at']?.toString() ?? ''),
        ),
    ];

    await showDialog<void>(
      context: context,
      builder: (context) => ConversationLinksDialog(
        title: '${widget.conversation.displayName} links',
        messages: sources(),
        loadMessages: () async {
          await history.loadAll();
          return sources();
        },
      ),
    );
  }

  Future<void> _showExportTranscript() async {
    final history = ref.read(
      chatHistoryProvider(widget.conversation.channelId),
    );
    await showDialog<void>(
      context: context,
      builder: (context) => ExportTranscriptDialog(
        conversationName: widget.conversation.displayName,
        history: history,
      ),
    );
  }

  Future<void> _showSavedItems() async {
    await showDialog<void>(
      context: context,
      builder: (context) => const SavedItemsDialog(),
    );
  }

  void _showActionNotice(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  List<Map<String, dynamic>> _visibleMessages(List<Map<String, dynamic>> all) {
    if (!_isOwnSpace) return all;
    return all.where((message) => !_isOwnSpaceSystemEvent(message)).toList();
  }

  /// Opens a search hit: loads back to its message, scrolls to it and
  /// highlights it for a moment.
  Future<void> _jumpToSearchHit(ConversationSearchHit hit) async {
    final sequence = ++_searchSequence;
    final history = ref.read(
      chatHistoryProvider(widget.conversation.channelId),
    );
    final loaded = await history.loadUntilMessage(hit.messageId);
    if (!mounted || sequence != _searchSequence) return;

    final index = _visibleMessages(
      history.messages,
    ).indexWhere((message) => message['id']?.toString() == hit.messageId);
    if (!loaded || index < 0) {
      _showActionNotice("Couldn't find that message in this conversation.");
      return;
    }

    unawaited(_highlightAndScrollTo(hit.messageId));
  }

  /// Loads back to the first message that arrived since the user last read
  /// this conversation, scrolls to it and highlights it for a moment.
  Future<void> _jumpToFirstUnread() async {
    final since = _unreadSince;
    if (since == null) return;
    setState(() => _unreadSince = null);

    final channelId = widget.conversation.channelId;
    final history = ref.read(chatHistoryProvider(channelId));
    final messageId = await history.loadUntilFirstUnread(since);
    if (!mounted || widget.conversation.channelId != channelId) return;

    final index = messageId == null
        ? -1
        : _visibleMessages(
            history.messages,
          ).indexWhere((message) => message['id']?.toString() == messageId);
    if (index < 0) {
      _showActionNotice("Couldn't find the first unread message.");
      return;
    }

    unawaited(_highlightAndScrollTo(messageId!));
  }

  Future<void> _highlightAndScrollTo(String messageId) async {
    final sequence = ++_scrollSequence;
    bool isCurrent() => mounted && sequence == _scrollSequence;
    _highlightTimer?.cancel();
    setState(() => _highlightedId = messageId);
    await WidgetsBinding.instance.endOfFrame;
    if (!isCurrent() || !_scrollController.hasClients) return;
    _scrollController.jumpTo(_scrollController.position.minScrollExtent);
    await WidgetsBinding.instance.endOfFrame;
    while (isCurrent() &&
        _scrollController.hasClients &&
        _jumpTargetKey.currentContext == null) {
      final position = _scrollController.position;
      final next = math.min(
        position.pixels + position.viewportDimension,
        position.maxScrollExtent,
      );
      if (next <= position.pixels) break;
      _scrollController.jumpTo(next);
      await WidgetsBinding.instance.endOfFrame;
    }
    if (!isCurrent()) return;
    final target = _jumpTargetKey.currentContext;
    if (target != null && target.mounted) {
      await Scrollable.ensureVisible(
        target,
        alignment: 0.5,
        duration: const Duration(milliseconds: 250),
      );
    }
    if (!isCurrent()) return;
    _highlightTimer = Timer(const Duration(seconds: 2), () {
      if (isCurrent()) setState(() => _highlightedId = null);
    });
  }

  /// Floats the "Jump to first unread" button over the message list while it
  /// is offered. The Stack stays either way so the list keeps its scroll.
  /// The local time a message was sent, or null when it has none.
  static DateTime? _messageDay(Map<String, dynamic> message) =>
      DateTime.tryParse(message['created_at']?.toString() ?? '')?.toLocal();

  Widget _withJumpToUnread(Widget list) {
    return Stack(
      fit: StackFit.expand,
      children: [
        list,
        // The day being read stays pinned at the top while its divider is
        // scrolled away, as in Slack. The jump button takes its place.
        if (_unreadSince == null)
          Positioned(
            top: AppSpacing.s8,
            left: 0,
            right: 0,
            child: PinnedDayLabel(controller: _days),
          ),
        if (_unreadSince != null)
          Positioned(
            top: 12,
            left: 0,
            right: 0,
            child: Center(
              child: _JumpToUnreadButton(
                onJump: _jumpToFirstUnread,
                onDismiss: () => setState(() => _unreadSince = null),
              ),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final selected = widget.conversation;
    final conversation =
        selected.isGroupConversation && selected.channelId.isNotEmpty
        ? ref.watch(
                dmListProvider.select(
                  (state) => state.value
                      ?.where(
                        (item) =>
                            item.channelId == selected.channelId &&
                            item.isGroupConversation,
                      )
                      .firstOrNull,
                ),
              ) ??
              selected
        : selected;

    final colors = context.colors;
    final isMuted = ref.watch(
      notificationSettingsProvider.select(
        (settings) => settings.isMuted(widget.conversation.participantId),
      ),
    );
    final isPinned = ref.watch(
      dmConversationActionsProvider.select(
        (actions) => actions.pinnedIds.contains(widget.conversation.channelId),
      ),
    );

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyF, meta: true):
            _findInConversation,
        const SingleActivator(LogicalKeyboardKey.keyF, control: true):
            _findInConversation,
      },
      child: DropTarget(
        onDragDone: (detail) {
          _composerKey.currentState?.addFiles(detail.files);
          setState(() => _isDragging = false);
        },
        onDragEntered: (detail) {
          setState(() => _isDragging = true);
        },
        onDragExited: (detail) {
          setState(() => _isDragging = false);
        },
        child: Container(
          color: colors.background,
          child: Stack(
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: Column(
                      children: [
                        _DmChatHeader(
                          conversation: conversation,
                          isOwnSpace: _isOwnSpace,
                          isMuted: isMuted,
                          isPinned: isPinned,
                          onMenuAction: _handleMenuAction,
                        ),
                        Expanded(
                          child: _withJumpToUnread(
                            Consumer(
                              builder: (context, ref, child) {
                                final historyState = ref.watch(
                                  chatHistoryProvider(
                                    widget.conversation.channelId,
                                  ),
                                );
                                final isOwnSpace = _isOwnSpace;
                                final messages = _visibleMessages(
                                  historyState.messages,
                                );

                                return NotificationListener<ScrollNotification>(
                                  onNotification:
                                      (ScrollNotification scrollInfo) {
                                        _days.scheduleUpdate();
                                        if (!historyState.isLoading &&
                                            historyState.hasMore &&
                                            !historyState.loadFailed &&
                                            !historyState.loadMoreFailed &&
                                            scrollInfo.metrics.pixels >=
                                                scrollInfo
                                                        .metrics
                                                        .maxScrollExtent *
                                                    0.8) {
                                          ref
                                              .read(
                                                chatHistoryProvider(
                                                  widget.conversation.channelId,
                                                ),
                                              )
                                              .loadMore();
                                        }
                                        return false;
                                      },
                                  // Drag selects text across bubbles and Ctrl/Cmd+C
                                  // copies it. No selection toolbar: a right-click
                                  // on a bubble opens its message menu instead.
                                  child: SelectionArea(
                                    contextMenuBuilder: null,
                                    child: CustomScrollView(
                                      key: _days.viewportKey,
                                      controller: _scrollController,
                                      reverse: true,
                                      slivers: [
                                        SliverPadding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: AppSpacing.s20,
                                            vertical: AppSpacing.s8,
                                          ),
                                          sliver: SliverList(
                                            delegate: SliverChildBuilderDelegate((
                                              context,
                                              index,
                                            ) {
                                              final msg = messages[index];
                                              // Newest first: the next item is the older one. A day
                                              // starts at the oldest message or after another day's.
                                              final day = _messageDay(msg);
                                              final olderDay =
                                                  index + 1 < messages.length
                                                  ? _messageDay(
                                                      messages[index + 1],
                                                    )
                                                  : null;
                                              final startsDay =
                                                  day != null &&
                                                  (index + 1 ==
                                                          messages.length ||
                                                      (olderDay != null &&
                                                          !DateUtils.isSameDay(
                                                            day,
                                                            olderDay,
                                                          )));
                                              final isTarget =
                                                  _highlightedId != null &&
                                                  msg['id']?.toString() ==
                                                      _highlightedId;
                                              final bubble = Container(
                                                key: isTarget
                                                    ? _jumpTargetKey
                                                    : null,
                                                color: isTarget
                                                    ? context.colors.primary
                                                          .withValues(
                                                            alpha: 0.12,
                                                          )
                                                    : null,
                                                child: _MessageBubble(
                                                  compact:
                                                      index + 1 <
                                                          messages.length &&
                                                      dmMessagesGroup(
                                                        messages[index + 1],
                                                        msg,
                                                        isMine: ref
                                                            .read(
                                                              chatHistoryProvider(
                                                                widget
                                                                    .conversation
                                                                    .channelId,
                                                              ),
                                                            )
                                                            .isMyMessage,
                                                      ),
                                                  message: msg,
                                                  conversation:
                                                      widget.conversation,
                                                  channelId: widget
                                                      .conversation
                                                      .channelId,
                                                  onEdit: (id, text) =>
                                                      _composerKey.currentState
                                                          ?.enterEditMode(
                                                            id,
                                                            text,
                                                          ),
                                                ),
                                              );
                                              return DayTrackedItem(
                                                controller: _days,
                                                label: day == null
                                                    ? null
                                                    : channelDayLabel(day),
                                                startsDay: startsDay,
                                                child: startsDay
                                                    ? Column(
                                                        crossAxisAlignment:
                                                            CrossAxisAlignment
                                                                .stretch,
                                                        mainAxisSize:
                                                            MainAxisSize.min,
                                                        children: [
                                                          ChannelDayDivider(
                                                            label:
                                                                channelDayLabel(
                                                                  day,
                                                                ),
                                                          ),
                                                          bubble,
                                                        ],
                                                      )
                                                    : bubble,
                                              );
                                            }, childCount: messages.length),
                                          ),
                                        ),
                                        if (historyState.isLoading)
                                          const SliverToBoxAdapter(
                                            child: Padding(
                                              padding: EdgeInsets.symmetric(
                                                vertical: 16,
                                              ),
                                              child: Center(
                                                child:
                                                    CircularProgressIndicator(),
                                              ),
                                            ),
                                          ),
                                        if (!historyState.isLoading &&
                                            historyState.loadFailed)
                                          SliverToBoxAdapter(
                                            child: _HistoryLoadError(
                                              message:
                                                  "Couldn't load messages.",
                                              onRetry: historyState.retryLoad,
                                            ),
                                          )
                                        else if (!historyState.isLoading &&
                                            historyState.loadMoreFailed)
                                          SliverToBoxAdapter(
                                            child: _HistoryLoadError(
                                              message:
                                                  "Couldn't load older messages.",
                                              onRetry: historyState.loadMore,
                                            ),
                                          ),
                                        if (!historyState.hasMore)
                                          SliverToBoxAdapter(
                                            child: historyState.historyCleared
                                                ? const _HistoryClearedNote()
                                                : isOwnSpace
                                                ? OwnSpaceIntro(
                                                    conversation:
                                                        widget.conversation,
                                                    onEditProfile:
                                                        _editOwnProfile,
                                                  )
                                                : DmProfileCard(
                                                    conversation:
                                                        widget.conversation,
                                                    onViewProfile: () =>
                                                        _handleMenuAction(
                                                          'view_profile',
                                                        ),
                                                  ),
                                          ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
                        DmMessageComposer(
                          key: _composerKey,
                          recipientName: _recipientHandle,
                          hintText: _isOwnSpace
                              ? 'Write a note to yourself'
                              : null,
                          channelId: widget.conversation.channelId,
                          draftKey: widget.conversation.conversationKey,
                          participants: conversation.participants,
                        ),
                      ],
                    ),
                  ),
                  if (_searchOpen)
                    KeyedSubtree(
                      key: ValueKey(widget.conversation.channelId),
                      child: SearchPanel(
                        key: _searchPanelKey,
                        channelId: widget.conversation.channelId,
                        onClose: _closeConversationSearch,
                        onResultSelected: _jumpToSearchHit,
                      ),
                    ),
                ],
              ),

              // FULL PAGE MODE INJECTION
              Consumer(
                builder: (context, ref, child) {
                  final activeCall = ref.watch(activeCallProvider);
                  if (activeCall.state.status == CallStatus.active &&
                      activeCall.state.isFullPage) {
                    return const Positioned.fill(child: BuzzMeetingView());
                  }
                  return const SizedBox.shrink();
                },
              ),

              // FLOATING / PIP INJECTION
              Consumer(
                builder: (context, ref, child) {
                  final activeCall = ref.watch(activeCallProvider);
                  if (activeCall.state.status == CallStatus.active &&
                      !activeCall.state.isFullPage) {
                    return const BuzzMeetingView();
                  }
                  return const SizedBox.shrink();
                },
              ),

              // INCOMING CALL MODAL
              const IncomingCallModal(),

              // RINGING STATE OVERLAY (Caller)
              Consumer(
                builder: (context, ref, child) {
                  final activeCall = ref.watch(activeCallProvider);
                  if (activeCall.state.status == CallStatus.calling) {
                    return Positioned(
                      top: 24,
                      right: 24,
                      child: Material(
                        color: Colors.transparent,
                        elevation: 8,
                        borderRadius: BorderRadius.circular(12),
                        child: Container(
                          width: 320,
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: colors.background,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: colors.divider),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.2),
                                blurRadius: 16,
                                offset: const Offset(0, 4),
                              ),
                            ],
                          ),
                          child: Row(
                            children: [
                              const CircularProgressIndicator(),
                              const SizedBox(width: 16),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      'Calling...',
                                      style: TextStyle(
                                        color: colors.textHint,
                                        fontSize: 12,
                                      ),
                                    ),
                                    Text(
                                      activeCall.state.remoteUserName ??
                                          'Unknown',
                                      style: TextStyle(
                                        color: colors.textPrimary,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 16,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                icon: const Icon(Icons.call_end),
                                tooltip: 'Cancel call',
                                color: Colors.red,
                                onPressed: () {
                                  ref
                                      .read(activeCallProvider.notifier)
                                      .cancelCall();
                                },
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }
                  return const SizedBox.shrink();
                },
              ),

              if (_isDragging)
                Positioned.fill(
                  child: Container(
                    color: colors.primary.withValues(alpha: 0.2),
                    child: Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 24,
                          vertical: 12,
                        ),
                        decoration: BoxDecoration(
                          color: colors.primary,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Text(
                          'Drop files to attach',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Shown at the top of a cleared conversation instead of [DmProfileCard],
/// which is meant for the real start of a conversation.
class _JumpToUnreadButton extends StatelessWidget {
  const _JumpToUnreadButton({required this.onJump, required this.onDismiss});

  final VoidCallback onJump;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final radius = BorderRadius.circular(20);
    return Material(
      color: colors.primary,
      borderRadius: radius,
      elevation: 2,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
            onTap: onJump,
            borderRadius: radius,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 4, 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.arrow_upward, size: 16, color: colors.onPrimary),
                  const SizedBox(width: 6),
                  Text(
                    'Jump to first unread',
                    style: TextStyle(
                      color: colors.onPrimary,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
          IconButton(
            tooltip: 'Dismiss',
            onPressed: onDismiss,
            visualDensity: VisualDensity.compact,
            icon: Icon(Icons.close, size: 16, color: colors.onPrimary),
          ),
        ],
      ),
    );
  }
}

class _HistoryClearedNote extends StatelessWidget {
  const _HistoryClearedNote();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24),
      child: Center(
        child: Text(
          'History cleared on this device',
          style: TextStyle(color: context.colors.textHint, fontSize: 12),
        ),
      ),
    );
  }
}

/// Shown when message history fails to load, with a way to try again.
class _HistoryLoadError extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const _HistoryLoadError({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Column(
        children: [
          Text(
            message,
            textAlign: TextAlign.center,
            style: context.textTheme.bodyMedium?.copyWith(
              color: colors.textHint,
            ),
          ),
          const SizedBox(height: 8),
          TextButton(onPressed: onRetry, child: const Text('Retry')),
        ],
      ),
    );
  }
}

/// The other person's profile, opened from the header's "View profile".
class _ParticipantProfileDialog extends StatelessWidget {
  final DmConversation conversation;
  final String? handle;

  const _ParticipantProfileDialog({
    required this.conversation,
    required this.handle,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = context.textTheme;
    final name = conversation.displayName.trim();
    final avatarUrl = conversation.effectiveAvatarUrl;
    final email = conversation.participantEmail?.trim() ?? '';

    return Dialog(
      backgroundColor: colors.background,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: SizedBox(
        width: 360,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 28, 24, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircleAvatar(
                radius: 36,
                backgroundColor: colors.primary,
                backgroundImage: avatarUrl != null
                    ? NetworkImage(avatarUrl)
                    : null,
                child: avatarUrl == null
                    ? Text(
                        avatarInitial(name),
                        style: textTheme.headlineSmall?.copyWith(
                          color: colors.onPrimary,
                          fontWeight: FontWeight.bold,
                        ),
                      )
                    : null,
              ),
              const SizedBox(height: 16),
              Text(
                conversation.displayName,
                textAlign: TextAlign.center,
                style: textTheme.titleMedium?.copyWith(
                  color: colors.textPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (handle case final handle?) ...[
                const SizedBox(height: 4),
                Text(
                  handle,
                  style: textTheme.bodyMedium?.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
              ],
              if (email.isNotEmpty) ...[
                const SizedBox(height: 20),
                Divider(height: 1, color: colors.divider),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Icon(Icons.mail_outline, size: 18, color: colors.textHint),
                    const SizedBox(width: 10),
                    Expanded(
                      child: SelectableText(
                        email,
                        style: textTheme.bodyMedium?.copyWith(
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 16),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Close'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DmChatHeader extends StatelessWidget {
  final DmConversation conversation;
  final bool isOwnSpace;
  final bool isMuted;
  final bool isPinned;
  final ValueChanged<String> onMenuAction;

  const _DmChatHeader({
    required this.conversation,
    required this.isOwnSpace,
    required this.isMuted,
    required this.isPinned,
    required this.onMenuAction,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final menuTextStyle = AppTypography.textTheme.bodyLarge!.copyWith(
      color: colors.textPrimary,
    );
    PopupMenuItem<String> menuItem(
      String value,
      String label, {
      bool destructive = false,
    }) => PopupMenuItem<String>(
      value: value,
      height: 48,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Text(
        label,
        style: destructive
            ? menuTextStyle.copyWith(color: colors.error)
            : menuTextStyle,
      ),
    );

    final participantInitial = avatarInitial(conversation.displayName);

    return Container(
      height: AppSizes.conversationHeader,
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s20),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: colors.divider)),
      ),
      child: Row(
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              AppAvatar(
                size: AppSizes.avatar24,
                initials: participantInitial,
                imageUrl: conversation.effectiveAvatarUrl,
              ),
              if (!isOwnSpace &&
                  !conversation.isGroupConversation &&
                  !conversation.participantDeactivated)
                Positioned(
                  right: -3,
                  bottom: -3,
                  child: PresenceDot(
                    online: conversation.participantOnline,
                    size: 10,
                  ),
                ),
            ],
          ),
          const SizedBox(width: AppSpacing.s8),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (isOwnSpace)
                  RichText(
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    text: TextSpan(
                      style: AppTextStyles.titleView.copyWith(
                        color: colors.textPrimary,
                      ),
                      children: [
                        TextSpan(text: conversation.displayName),
                        TextSpan(
                          text: ' (you)',
                          style: TextStyle(
                            color: colors.textHint,
                            fontWeight: FontWeight.w400,
                          ),
                        ),
                      ],
                    ),
                  )
                else
                  Text(
                    conversation.displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.titleView.copyWith(
                      color: colors.textPrimary,
                    ),
                  ),
                if (conversation.isGroupConversation)
                  Text(
                    '${conversation.memberCount} ${conversation.memberCount == 1 ? 'member' : 'members'}',
                    style: AppTextStyles.meta.copyWith(
                      color: colors.textSecondary.withValues(alpha: 0.7),
                    ),
                  )
                else if (!isOwnSpace)
                  Text(
                    conversation.participantDeactivated
                        ? 'Deactivated'
                        : conversation.participantOnline
                        ? 'Active'
                        : 'Inactive',
                    style: AppTextStyles.meta.copyWith(
                      color:
                          conversation.participantOnline &&
                              !conversation.participantDeactivated
                          ? colors.presenceActive
                          : colors.textSecondary.withValues(alpha: 0.7),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (conversation.isGroupConversation) ...[
            IconButton(
              tooltip: 'Group members',
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints.tightFor(
                width: AppSizes.hit28,
                height: AppSizes.hit28,
              ),
              style: IconButton.styleFrom(
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              icon: Icon(
                Icons.group_outlined,
                size: AppSizes.icon16,
                color: colors.textPrimary,
              ),
              onPressed: () => showDialog<void>(
                context: context,
                builder: (context) => AlertDialog(
                  title: const Text('Group members'),
                  content: SizedBox(
                    width: 360,
                    child: conversation.participants.isEmpty
                        ? const Text('No member information available.')
                        : ListView(
                            shrinkWrap: true,
                            children: [
                              for (final member in conversation.participants)
                                ListTile(
                                  title: Text(
                                    member.username.isNotEmpty
                                        ? member.username
                                        : member.email.isNotEmpty
                                        ? member.email
                                        : 'Unknown member',
                                  ),
                                  subtitle: Text(
                                    member.deactivated
                                        ? 'Deactivated'
                                        : member.online
                                        ? 'Active'
                                        : 'Inactive',
                                  ),
                                ),
                            ],
                          ),
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Close'),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 8),
          ],
          Consumer(
            builder: (context, ref, child) {
              return InkWell(
                onTap: () {
                  ref
                      .read(activeCallProvider.notifier)
                      .initiateCall(
                        remoteUserId: conversation.participantId,
                        remoteUserName: conversation.displayName,
                        channelId: conversation.channelId,
                        remoteAvatarUrl: conversation.effectiveAvatarUrl,
                      );
                },
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  width: AppSizes.hit28,
                  height: AppSizes.hit28,
                  decoration: BoxDecoration(
                    border: Border.all(color: colors.borderOutline),
                    borderRadius: BorderRadius.circular(AppRadii.r8),
                  ),
                  child: Icon(
                    Icons.headphones_outlined,
                    size: AppSizes.icon16,
                    color: colors.textPrimary,
                  ),
                ),
              );
            },
          ),
          const SizedBox(width: 12),
          PopupMenuButton<String>(
            tooltip: 'More options',
            position: PopupMenuPosition.under,
            offset: const Offset(0, 8),
            color: colors.onPrimary,
            surfaceTintColor: Colors.transparent,
            elevation: 8,
            shadowColor: colors.textPrimary.withValues(alpha: 0.16),
            menuPadding: const EdgeInsets.symmetric(vertical: 4),
            constraints: const BoxConstraints.tightFor(width: 240),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
              side: BorderSide(color: colors.divider),
            ),
            style: IconButton.styleFrom(
              backgroundColor: colors.background,
              foregroundColor: colors.textPrimary,
              fixedSize: const Size(40, 40),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
                side: BorderSide(color: colors.divider),
              ),
            ),
            icon: const Icon(Icons.more_vert),
            onSelected: onMenuAction,
            itemBuilder: (context) => [
              menuItem('view_profile', 'View profile'),
              menuItem(
                'mute_notifications',
                isMuted ? 'Unmute notifications' : 'Mute notifications',
              ),
              menuItem(
                'pin_conversation',
                isPinned ? 'Unpin conversation' : 'Pin conversation',
              ),
              menuItem('pinned_messages', 'Pinned messages'),
              menuItem('saved_items', 'Saved items'),
              menuItem('search_in_conversation', 'Search in conversation'),
              menuItem('view_links', 'View links'),
              menuItem('view_files', 'View files'),
              menuItem('export_transcript', 'Export transcript'),
              const PopupMenuDivider(height: 1),
              menuItem('clear_history', 'Clear history'),
              menuItem('report_user', 'Report ${conversation.displayName}'),
              menuItem(
                'delete_conversation',
                'Delete conversation',
                destructive: true,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Whether [newer] continues [older]'s group in a DM: the same sender, on
/// the same day and less than 5 minutes later. A follow-up shows no avatar
/// or name, as in Slack. The list is newest first, so [older] is the next
/// item down. [isMine] tells the user's own messages apart, since a message
/// still sending carries no server user id.
bool dmMessagesGroup(
  Map<String, dynamic> older,
  Map<String, dynamic> newer, {
  required bool Function(Map<String, dynamic>) isMine,
}) {
  final a = DateTime.tryParse(older['created_at']?.toString() ?? '')?.toLocal();
  final b = DateTime.tryParse(newer['created_at']?.toString() ?? '')?.toLocal();
  if (a == null || b == null) return false;
  if (a.year != b.year || a.month != b.month || a.day != b.day) return false;
  if (b.difference(a).abs() >= const Duration(minutes: 5)) return false;
  final mine = isMine(older);
  if (mine != isMine(newer)) return false;
  if (mine) return true;
  final olderId = older['user_id'] ?? older['userId'];
  final newerId = newer['user_id'] ?? newer['userId'];
  return olderId != null && olderId == newerId;
}

/// The text of a DM as people read it, without the Markdown marks, for
/// "Copy text".
String dmMessagePlainText(String text) =>
    buildInlineMarkdownSpan(text, const TextStyle()).toPlainText();

class _MessageBubble extends ConsumerStatefulWidget {
  final Map<String, dynamic> message;
  final DmConversation conversation;
  final String channelId;
  final void Function(String messageId, String content) onEdit;

  /// A follow-up from the same sender (see [dmMessagesGroup]): no avatar and
  /// no name line, as in Slack.
  final bool compact;

  const _MessageBubble({
    required this.message,
    required this.conversation,
    required this.channelId,
    required this.onEdit,
    this.compact = false,
  });

  @override
  ConsumerState<_MessageBubble> createState() => _MessageBubbleState();
}

class _MessageBubbleState extends ConsumerState<_MessageBubble> {
  final _menuKey = GlobalKey<PopupMenuButtonState<Object>>();
  bool _hovered = false;

  /// Whether the "…" menu is open. The hover toolbar stays up while it is,
  /// since the menu's barrier takes the pointer off the message.
  bool _menuOpen = false;

  Map<String, dynamic> get message => widget.message;
  DmConversation get conversation => widget.conversation;
  String get channelId => widget.channelId;
  void Function(String messageId, String content) get onEdit => widget.onEdit;

  TextSpan _parseRichText(
    String text,
    TextStyle defaultStyle,
    MessageLinks links,
    MentionHighlight mentions,
  ) => buildInlineMarkdownSpan(
    text,
    defaultStyle,
    plainText: links.span,
    link: links.link,
    mentions: mentions,
  );

  /// Splits [text] around Markdown thematic breaks: a line that is exactly
  /// `---` at the start of the message or after a blank line. A `---` right
  /// under a line of text is a setext heading in Markdown, so it stays text.
  static List<String> _splitOnDividers(String text) {
    final parts = <String>[];
    final current = <String>[];
    String joined() => current.join('\n').replaceAll(RegExp(r'^\n+|\n+$'), '');

    for (final line in text.split('\n')) {
      final afterBlank = current.isEmpty || current.last.trim().isEmpty;
      if (line.trim() == '---' && afterBlank) {
        parts.add(joined());
        current.clear();
      } else {
        current.add(line);
      }
    }
    parts.add(joined());
    return parts;
  }

  Widget _buildMessageText(
    String content,
    TextStyle style,
    MentionHighlight mentions,
  ) {
    return MessageLinkScope(
      builder: (context, links) =>
          _buildLinkedText(context, content, style, links, mentions),
    );
  }

  Widget _buildLinkedText(
    BuildContext context,
    String content,
    TextStyle style,
    MessageLinks links,
    MentionHighlight mentions,
  ) {
    // Registers with the list's SelectionArea so the text can be selected.
    Widget richText(String text) => RichText(
      text: _parseRichText(text, style, links, mentions),
      selectionRegistrar: SelectionContainer.maybeOf(context),
      selectionColor: DefaultSelectionStyle.of(context).selectionColor,
    );

    final parts = _splitOnDividers(content);
    if (parts.length == 1) {
      return richText(content);
    }

    final divider = Divider(
      height: 16,
      thickness: 1,
      color: style.color?.withValues(alpha: 0.4),
    );
    // The rule spans the bubble's text width, with a floor so a message that
    // is only a divider still shows a visible line.
    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 120),
      child: IntrinsicWidth(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < parts.length; i++) ...[
              if (i > 0) divider,
              if (parts[i].isNotEmpty) richText(parts[i]),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _pin(
    BuildContext context,
    WidgetRef ref,
    String messageId,
  ) async {
    final overlay = Overlay.of(context, rootOverlay: true);
    final pinned = await ref
        .read(chatHistoryProvider(channelId))
        .pinMessage(messageId);
    AppToastService.showWith(
      overlay,
      type: pinned ? AppToastType.success : AppToastType.error,
      message: pinned
          ? 'Message pinned'
          : "Couldn't pin the message. Try again.",
    );
  }

  Future<void> _confirmDelete(
    BuildContext context,
    WidgetRef ref,
    String messageId,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete message?'),
        content: const Text(
          'This deletes the message for everyone and cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await ref.read(chatHistoryProvider(channelId)).deleteMessage(messageId);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final history = ref.watch(chatHistoryProvider(channelId));
    final isMe = history.isMyMessage(message);
    // Web and mobile send HTML; show it as the Markdown this bubble renders.
    // A voice note or file sent without text carries an empty paragraph
    // (`<p></p>`), which becomes no text bubble.
    final text = htmlMessageToMarkdown(message['content'] as String? ?? '');
    final content = text.trim().isEmpty ? '' : text;
    final createdAt =
        DateTime.tryParse(message['created_at']?.toString() ?? '')?.toLocal() ??
        DateTime.now();
    final status = message['status'] as String?;
    final messageId = message['id'] as String? ?? '';

    final hour = createdAt.hour > 12
        ? createdAt.hour - 12
        : (createdAt.hour == 0 ? 12 : createdAt.hour);
    final minute = createdAt.minute.toString().padLeft(2, '0');
    final period = createdAt.hour >= 12 ? 'PM' : 'AM';
    // The day divider above each day's first message carries the date.
    final timeString = '$hour:$minute $period';

    final senderName = isMe
        ? history.currentUserName
        : conversation.displayName;

    final senderAvatarUrl = isMe
        ? history.currentUserAvatarUrl
        : conversation.effectiveAvatarUrl;

    final senderInitial = avatarInitial(senderName);

    final List<dynamic> media = (message['media'] as List<dynamic>?) ?? [];

    void openForward([Map<dynamic, dynamic>? attachment]) {
      final workspaceId = ref.read(currentOrgIdProvider);
      final original = ChannelMessage(
        id: messageId,
        threadId: message['thread_id']?.toString(),
        senderName: senderName,
        text: content,
        rawContent: message['content']?.toString() ?? '',
        media: media,
        mentions: message['mentions'] is List
            ? message['mentions'] as List<dynamic>
            : const [],
      );
      showDialog<void>(
        context: context,
        builder: (_) => ForwardContentDialog(
          workspaceId: workspaceId,
          sourceChannelId: channelId,
          message: original,
          attachment: attachment,
        ),
      );
    }

    final attachments = media.whereType<Map<dynamic, dynamic>>().toList();

    final savedMessages = ref.watch(savedMessagesStoreProvider);
    final isSaved = savedMessages.isSaved(channelId, messageId);

    Future<void> toggleSaved() async {
      await savedMessages.toggle(
        SavedMessage(
          messageId: messageId,
          channelId: channelId,
          conversationName: conversation.displayName,
          senderName: senderName,
          content: content.isNotEmpty ? content : 'Sent an attachment',
          messageCreatedAt: createdAt,
          savedAt: DateTime.now(),
        ),
      );
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isSaved ? 'Removed from Saved items.' : 'Saved to Saved items.',
          ),
        ),
      );
    }

    final menuEnabled = messageId.isNotEmpty && status == null;
    final menu = _MessageMenu(
      menuKey: _menuKey,
      onOpenChanged: (open) => setState(() => _menuOpen = open),
      isSaved: isSaved,
      onPin: () => _pin(context, ref, messageId),
      onToggleSave: toggleSaved,
      onForward: openForward,
      attachments: attachments,
      onCopy: content.isEmpty
          ? null
          : () => copyMessageText(context, dmMessagePlainText(content)),
      onEdit: isMe && content.isNotEmpty
          ? () => onEdit(messageId, content)
          : null,
      onDelete: isMe ? () => _confirmDelete(context, ref, messageId) : null,
      onReport: isMe || content.isEmpty
          ? null
          : () => reportContent(
              context,
              subject: 'Report: message from $senderName',
              details: 'Message from $senderName:\n"$content"',
            ),
    );

    final header = SizedBox(
      height: 22,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Text(
            senderName,
            style: AppTextStyles.bodyStrong.copyWith(color: colors.textPrimary),
          ),
          const SizedBox(width: AppSpacing.s8),
          Text(
            timeString,
            style: AppTextStyles.meta.copyWith(
              color: colors.textSecondary.withValues(alpha: 0.7),
            ),
          ),
          if (messageWasEdited(message)) ...[
            const SizedBox(width: AppSpacing.s4),
            Text(
              '(edited)',
              style: AppTextStyles.meta.copyWith(color: colors.textHint),
            ),
          ],
          if (isSaved) ...[
            const SizedBox(width: 4),
            Tooltip(
              message: 'Saved',
              child: Icon(Icons.bookmark, size: 12, color: colors.textHint),
            ),
          ],
        ],
      ),
    );

    // The avatar column: the avatar on a group's first message; on a
    // follow-up, its time on hover, without AM/PM so it fits (Slack).
    final gutter = SizedBox(
      width: AppSizes.avatar36,
      child: widget.compact
          ? (_hovered
                ? Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.s4),
                    child: Text(
                      TimeOfDay.fromDateTime(
                        createdAt,
                      ).format(context).replaceAll(RegExp(r'\s?[AP]M$'), ''),
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.visible,
                      style: AppTextStyles.meta.copyWith(
                        color: colors.textHint,
                        fontSize: 10,
                      ),
                    ),
                  )
                : null)
          // Slack's measurements: the name's letters start level with the
          // avatar's top.
          : Padding(
              padding: const EdgeInsets.only(top: 5),
              child: AppAvatar(
                size: AppSizes.avatar36,
                initials: senderInitial,
                imageUrl: senderAvatarUrl,
              ),
            ),
    );

    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!widget.compact) ...[header, const SizedBox(height: AppSpacing.s2)],
        if (content.isNotEmpty)
          _buildMessageText(
            content,
            AppTextStyles.body.copyWith(color: colors.textPrimary),
            MentionHighlight(
              colors: colors,
              // Only a message with an @ needs the user.
              selfUsername: content.contains('@')
                  ? ref.watch(authNotifierProvider).user?.username
                  : null,
            ),
          ),
        // A follow-up has no name line to carry the mark, so it goes under
        // the text.
        if (widget.compact && messageWasEdited(message))
          Text(
            '(edited)',
            style: AppTextStyles.meta.copyWith(color: colors.textHint),
          ),
        if (media.isNotEmpty)
          Padding(
            padding: EdgeInsets.only(top: content.isNotEmpty ? 8 : 0),
            child: _AttachmentBubbleList(media: media),
          ),
        if (isMe && status != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: status == 'failed'
                ? GestureDetector(
                    onTap: () {
                      ref
                          .read(chatHistoryProvider(channelId))
                          .retryMessage(messageId);
                    },
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.error_outline,
                          size: 13,
                          color: colors.error,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          'Failed – Tap to retry',
                          style: TextStyle(
                            color: colors.error,
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  )
                : Text(
                    status == 'sending' ? 'Sending...' : '',
                    style: TextStyle(color: colors.textHint, fontSize: 11),
                  ),
          ),
      ],
    );

    // Every message is a flat row, the sender's avatar on the left
    // (docs/STYLE_GUIDE.md 6.5), the user's own included. Its actions sit
    // in a toolbar floating over the row's top-right corner on hover.
    final row = Container(
      color: _hovered ? colors.textPrimary.withValues(alpha: 0.04) : null,
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.s4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          gutter,
          const SizedBox(width: AppSpacing.s8),
          Expanded(child: body),
        ],
      ),
    );

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onSecondaryTap: menuEnabled
            ? () => _menuKey.currentState?.showButtonMenu()
            : null,
        onLongPress: menuEnabled
            ? () => _menuKey.currentState?.showButtonMenu()
            : null,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            row,
            if (menuEnabled)
              Positioned(
                top: -AppSpacing.s8,
                right: AppSpacing.s8,
                // Kept in the tree at rest so right-click and long press can
                // still open the menu; Offstage takes no room.
                child: Offstage(
                  offstage: !(_hovered || _menuOpen),
                  child: Material(
                    color: colors.background,
                    elevation: 1,
                    borderRadius: BorderRadius.circular(AppRadii.r6),
                    child: Container(
                      key: const Key('dm_message_hover_toolbar'),
                      padding: const EdgeInsets.all(2),
                      decoration: BoxDecoration(
                        border: Border.all(color: colors.divider),
                        borderRadius: BorderRadius.circular(AppRadii.r6),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SaveLaterButton(
                            channelId: channelId,
                            threadId:
                                message['thread_id']?.toString() ?? messageId,
                          ),
                          menu,
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

typedef _AttachmentBubbleList = MessageAttachmentList;

class MessageAttachmentList extends StatelessWidget {
  final List<dynamic> media;
  final bool isMe;

  const MessageAttachmentList({
    super.key,
    required this.media,
    this.isMe = false,
  });

  void _openImage(BuildContext context, String imageUrl, String fileName) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) =>
            ImageAttachmentViewer(imageUrl: imageUrl, fileName: fileName),
      ),
    );
  }

  Widget _buildGenericFile(
    String fileName,
    String fileLink,
    bool isImage,
    BuildContext context,
  ) {
    final colors = context.colors;
    // The sender supplies the link, so only web links open (see
    // [messageLinkUri]); any other scheme leaves the file not clickable.
    final canOpen = messageLinkUri(fileLink) != null;
    return GestureDetector(
      onTap: canOpen ? () => openMessageLink(fileLink) : null,
      child: Container(
        width: 120,
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: isMe
              ? colors.primary.withValues(alpha: 0.15)
              : colors.onPrimary.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: isMe
                ? colors.primary.withValues(alpha: 0.3)
                : colors.divider,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              isImage ? Icons.image_rounded : Icons.insert_drive_file_rounded,
              color: isMe ? colors.primary : colors.textPrimary,
              size: 28,
            ),
            const SizedBox(height: 6),
            Text(
              fileName,
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 11,
                fontWeight: FontWeight.w500,
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      alignment: isMe ? WrapAlignment.end : WrapAlignment.start,
      children: media.map((item) {
        if (item is! Map) return const SizedBox.shrink();
        final map = item is Map<String, dynamic>
            ? item
            : Map<String, dynamic>.from(item);
        final String fileName =
            (map['file_name'] ?? map['name'] ?? map['title'] ?? 'Attachment')
                .toString();
        final String fileLink =
            (map['file_link'] ??
                    map['url'] ??
                    map['file_url'] ??
                    map['link'] ??
                    '')
                .toString();
        String fileType = (map['file_type'] ?? map['type'] ?? '')
            .toString()
            .toLowerCase();
        if (fileType.isEmpty && fileName.contains('.')) {
          fileType = fileName.split('.').last.toLowerCase();
        }
        final isImage = [
          'png',
          'jpg',
          'jpeg',
          'gif',
          'webp',
          'bmp',
        ].contains(fileType);

        if (isImage && fileLink.isNotEmpty) {
          final isNetwork = fileLink.startsWith('http');

          return GestureDetector(
            onTap: () => _openImage(context, fileLink, fileName),
            child: Container(
              width: 250,
              height: 200,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: context.colors.divider),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: isNetwork
                    ? Image.network(
                        fileLink,
                        fit: BoxFit.cover,
                        errorBuilder: (context, error, stackTrace) =>
                            _buildGenericFile(
                              fileName,
                              fileLink,
                              isImage,
                              context,
                            ),
                      )
                    : Image.asset(
                        fileLink,
                        fit: BoxFit.cover,
                        errorBuilder: (context, error, stackTrace) =>
                            _buildGenericFile(
                              fileName,
                              fileLink,
                              isImage,
                              context,
                            ),
                      ),
              ),
            ),
          );
        }

        return _buildGenericFile(fileName, fileLink, isImage, context);
      }).toList(),
    );
  }
}

/// Shows a "more" button on hover, and a right-click or long-press menu, for
/// a message: Copy text when it has text, Pin and Save on every message, and
/// Edit and Delete on your own.
/// The long press is for touch input, where there is no hover or right click.
///
/// Your own messages keep a fixed gutter for the button so the bubble never
/// moves; incoming messages only grow one while hovered so the conversation
/// keeps its alignment when the pointer is elsewhere.
/// The "…" button with a message's actions. Its [menuKey] lets a
/// right-click or long press on the row open the same menu.
class _MessageMenu extends StatelessWidget {
  const _MessageMenu({
    required this.menuKey,
    required this.onOpenChanged,
    required this.isSaved,
    required this.onPin,
    required this.onToggleSave,
    required this.onCopy,
    required this.onEdit,
    required this.onDelete,
    this.onReport,
    required this.onForward,
    required this.attachments,
  });

  final GlobalKey<PopupMenuButtonState<Object>> menuKey;
  final ValueChanged<bool> onOpenChanged;
  final bool isSaved;
  final VoidCallback onPin;
  final VoidCallback onToggleSave;

  /// Null when the message has no text to copy (attachments only).
  final VoidCallback? onCopy;

  /// Null on other people's messages, which can't be edited or deleted.
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  /// Null on your own messages; shown on other people's messages.
  final VoidCallback? onReport;
  final void Function([Map<dynamic, dynamic>?]) onForward;
  final List<Map<dynamic, dynamic>> attachments;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: AppSizes.hit28,
      child: PopupMenuButton<Object>(
        key: menuKey,
        tooltip: 'Message actions',
        padding: EdgeInsets.zero,
        iconSize: 18,
        icon: Icon(
          Icons.more_horiz,
          size: 18,
          color: context.colors.textSecondary,
        ),
        onOpened: () => onOpenChanged(true),
        onCanceled: () => onOpenChanged(false),
        onSelected: (value) {
          onOpenChanged(false);
          switch (value) {
            case 'copy':
              onCopy?.call();
            case 'pin':
              onPin();
            case 'edit':
              onEdit?.call();
            case 'save':
              onToggleSave();
            case 'report':
              onReport?.call();
            case 'forward':
              onForward();
            case final Map<dynamic, dynamic> attachment:
              onForward(attachment);
            case 'delete':
              onDelete?.call();
          }
        },
        itemBuilder: (_) => [
          if (onCopy != null)
            const PopupMenuItem(value: 'copy', child: Text('Copy text')),
          const PopupMenuItem(value: 'forward', child: Text('Forward message')),
          for (final attachment in attachments)
            PopupMenuItem(
              value: attachment,
              child: Text(
                'Forward ${attachment['file_name'] ?? attachment['name'] ?? 'attachment'}',
                overflow: TextOverflow.ellipsis,
              ),
            ),
          const PopupMenuItem(value: 'pin', child: Text('Pin message')),
          if (onEdit != null)
            const PopupMenuItem(value: 'edit', child: Text('Edit message')),
          PopupMenuItem(
            value: 'save',
            child: Text(
              isSaved ? 'Remove from Saved items' : 'Save to Saved items',
            ),
          ),
          if (onDelete != null)
            const PopupMenuItem(value: 'delete', child: Text('Delete message')),
          if (onReport != null)
            const PopupMenuItem(value: 'report', child: Text('Report message')),
        ],
      ),
    );
  }
}
