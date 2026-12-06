import 'dart:async';
import 'dart:math' as math;

import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';

/// The messages of a channel, newest at the bottom. Shows [empty] when the
/// channel has no messages yet.
///
/// [unreadCount] is how many messages were unread when the channel was opened
/// (opening it marks it read, so it is remembered here once). A divider marks
/// where they start, and when there are [manyUnread] or more a "Jump to first
/// unread" button scrolls to that point.
class ChannelMessageList extends ConsumerStatefulWidget {
  const ChannelMessageList({
    super.key,
    required this.channelId,
    required this.empty,
    this.unreadCount = 0,
  });

  final String channelId;
  final Widget empty;
  final int unreadCount;

  /// From this many unread messages on, the jump button is offered.
  static const manyUnread = 10;

  @override
  ConsumerState<ChannelMessageList> createState() => _ChannelMessageListState();
}

class _ChannelMessageListState extends ConsumerState<ChannelMessageList> {
  late final int _unreadAtOpen = widget.unreadCount;
  final _firstUnreadKey = GlobalKey();
  final _scroll = ScrollController();
  final _days = DayPinController();
  bool _jumped = false;
  final _searchKey = GlobalKey();
  ChannelMessage? _searchMessage;
  Timer? _searchHighlight;
  int _searchSequence = 0;

  @override
  void initState() {
    super.initState();
    ref.listenManual(messageSearchTargetProvider, (_, target) {
      if (target == null || target.channelId != channelId) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            ref
                .read(messageSearchTargetProvider.notifier)
                .take(target, channelId)) {
          unawaited(_jumpToSearchMessage(target.messageId));
        }
      });
    }, fireImmediately: true);
  }

  Future<void> _jumpToSearchMessage(String messageId) async {
    final sequence = ++_searchSequence;
    bool isCurrent() => mounted && sequence == _searchSequence;
    final provider = channelHistoryProvider(channelId);
    ChannelMessage? match;
    try {
      var history = await ref.read(provider.future);
      for (var page = 0; isCurrent(); page++) {
        match = history.messages
            .where(
              (message) =>
                  message.id == messageId || message.threadId == messageId,
            )
            .firstOrNull;
        if (match != null || !history.hasMore || page == 50) break;
        await ref.read(provider.notifier).loadMore();
        if (!isCurrent()) return;
        final next = ref.read(provider).value;
        if (next == null || next.nextPage == history.nextPage) break;
        history = next;
      }
    } catch (_) {
      // The channel history view provides its normal retry action.
    }
    if (!mounted || sequence != _searchSequence) return;
    if (match == null) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(
          content: Text("Couldn't find that message in this channel."),
        ),
      );
      return;
    }

    _searchHighlight?.cancel();
    setState(() => _searchMessage = match);
    await WidgetsBinding.instance.endOfFrame;
    if (!isCurrent() || !_scroll.hasClients) return;
    _scroll.jumpTo(_scroll.position.minScrollExtent);
    await WidgetsBinding.instance.endOfFrame;
    await _scrollTo(_searchKey, isCurrent);
    if (!isCurrent()) return;
    _searchHighlight = Timer(const Duration(seconds: 2), () {
      if (isCurrent()) setState(() => _searchMessage = null);
    });
  }

  @override
  void dispose() {
    _searchHighlight?.cancel();
    _scroll.dispose();
    _days.dispose();
    super.dispose();
  }

  String get channelId => widget.channelId;

  @override
  Widget build(BuildContext context) {
    final chatHistory = ref.watch(chatHistoryProvider(channelId));
    final pendingMessages = chatHistory.messages
        .where(
          (m) =>
              m['status'] != null &&
              (m['channel_id'] == channelId || m['is_channel'] == true),
        )
        .map(
          (m) => ChannelMessage(
            id: m['id']?.toString(),
            senderName: (m['sender_name'] as String?)?.isNotEmpty == true
                ? m['sender_name'] as String
                : chatHistory.currentUserName,
            avatarUrl: (m['avatar_url'] as String?)?.isNotEmpty == true
                ? m['avatar_url'] as String
                : chatHistory.currentUserAvatarUrl,
            text: m['content']?.toString() ?? '',
            createdAt: DateTime.tryParse(
              m['created_at']?.toString() ?? '',
            )?.toLocal(),
            status: m['status']?.toString(),
            media: ChannelMessage.mediaFrom(m['media'] ?? m['files']),
          ),
        )
        .toList();

    return ref
        .watch(channelHistoryProvider(channelId))
        .when(
          loading: () => pendingMessages.isEmpty
              ? const Center(child: CircularProgressIndicator())
              : _buildList(context, pendingMessages, 0),
          error: (_, _) => pendingMessages.isEmpty
              ? Center(
                  child: TextButton(
                    onPressed: () =>
                        ref.invalidate(channelHistoryProvider(channelId)),
                    child: const Text("Couldn't load messages. Retry"),
                  ),
                )
              : _buildList(context, pendingMessages, 0),
          data: (history) {
            final allMessages = [...pendingMessages, ...history.messages];
            return allMessages.isEmpty
                ? widget.empty
                : _buildList(
                    context,
                    allMessages,
                    // Unread messages are the newest of the server's, so they
                    // sit right after the messages still being sent.
                    pendingMessages.length,
                    serverCount: history.messages.length,
                    history: history,
                  );
          },
        );
  }

  /// Where the unread run starts in [messages] (newest first), or null when
  /// there is nothing to mark. When more messages are unread than were loaded,
  /// the start is not on screen, so the oldest loaded one is used.
  int? _firstUnreadIndex(int offset, int serverCount) {
    if (_unreadAtOpen <= 0 || serverCount == 0) return null;
    final unread = _unreadAtOpen < serverCount ? _unreadAtOpen : serverCount;
    return offset + unread - 1;
  }

  /// Scrolls to the first unread message. It may be far from what is built,
  /// so this steps toward the older messages until it exists, then centres it.
  Future<void> _jump() async {
    setState(() => _jumped = true);
    await _scrollTo(_firstUnreadKey, () => mounted);
  }

  Future<void> _scrollTo(GlobalKey key, bool Function() isCurrent) async {
    while (isCurrent() && key.currentContext == null) {
      if (!_scroll.hasClients) return;
      final position = _scroll.position;
      if (position.pixels >= position.maxScrollExtent) break;
      _scroll.jumpTo(
        math.min(
          position.pixels + position.viewportDimension,
          position.maxScrollExtent,
        ),
      );
      await WidgetsBinding.instance.endOfFrame;
    }
    if (!isCurrent()) return;
    final target = key.currentContext;
    if (target != null && target.mounted) {
      await Scrollable.ensureVisible(
        target,
        alignment: 0.5,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
      );
    }
  }

  Widget _buildList(
    BuildContext context,
    List<ChannelMessage> messages,
    int pendingCount, {
    int serverCount = 0,
    ChannelHistoryState? history,
  }) {
    final firstUnread = _firstUnreadIndex(pendingCount, serverCount);
    final openThread = ref.watch(openThreadProvider);
    final openThreadId = openThread?.channelId == channelId
        ? openThread!.threadId
        : null;
    final offerJump =
        firstUnread != null &&
        !_jumped &&
        _unreadAtOpen >= ChannelMessageList.manyUnread;

    // Read only when a message names its sender, so lists without sender ids
    // never touch the signed-in user.
    String? me;
    bool isMine(ChannelMessage message) {
      final sender = message.userId;
      if (sender == null || message.threadId == null) return false;
      if (message.status != null) return false;
      me ??= ref.read(chatHistoryProvider(channelId)).currentUserId;
      return me!.isNotEmpty && sender == me;
    }

    // The footer sits after the oldest message, which is the top of this
    // reversed list. Older pages are appended behind the reader, so the
    // scroll offset (measured from the newest end) holds.
    final showFooter =
        history != null && (history.hasMore || history.loadMoreError != null);

    final list = ListView.builder(
      key: _days.viewportKey,
      reverse: true,
      controller: _scroll,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.s20,
        vertical: AppSpacing.s8,
      ),
      itemCount: messages.length + (showFooter ? 1 : 0),
      itemBuilder: (context, index) {
        if (index == messages.length) {
          return _OlderMessagesFooter(channelId: channelId);
        }
        final message = messages[index];
        // Newest first, so the next index is the older neighbour. A day
        // starts at the oldest message or where the older one is another day.
        final time = message.createdAt;
        final isOldest = index == messages.length - 1;
        final older = isOldest ? null : messages[index + 1];
        final olderTime = older?.createdAt;
        final dayLabel =
            time != null &&
                (isOldest ||
                    (olderTime != null &&
                        !DateUtils.isSameDay(time, olderTime)))
            ? channelDayLabel(time)
            : null;
        final startsUnread = index == firstUnread;
        // As in Slack, a message right after one from the same sender, within
        // five minutes, joins it without repeating the avatar and name.
        final compact =
            dayLabel == null &&
            !startsUnread &&
            older != null &&
            channelMessagesGroup(older, message);
        // Only the sender's own, already sent messages can be changed.
        final own = !message.isSystem && isMine(message);
        Widget tile = message.isSystem
            ? ChannelSystemNotice(
                message: message,
                onMentionTap: (person) {
                  final userId = person.userId;
                  if (userId == null) return;
                  openMemberChat(
                    context,
                    ref,
                    OrgMember(id: userId, username: person.text),
                  );
                },
              )
            : ChannelMessageTile(
                channelId: channelId,
                message: message,
                compact: compact,
                onOpenThread: message.status == null && !message.isSystem
                    ? () => ref
                          .read(openThreadProvider.notifier)
                          .open(channelId, message)
                    : null,
                threadOpen:
                    openThreadId != null &&
                    (message.threadId ?? message.id) == openThreadId,
                saveAction:
                    message.status == null &&
                        (message.threadId ?? message.id) != null
                    ? SaveLaterButton(
                        channelId: channelId,
                        threadId: message.threadId ?? message.id!,
                      )
                    : null,
                onRetry: message.id != null
                    ? () => ref
                          .read(chatHistoryProvider(channelId))
                          .retryMessage(message.id!)
                    : null,
                onEdit: own
                    ? () => promptEditChannelMessage(
                        context,
                        ref,
                        channelId,
                        message,
                      )
                    : null,
                onDelete: own
                    ? () => confirmDeleteChannelMessage(
                        context,
                        ref,
                        channelId,
                        message,
                      )
                    : null,
              );
        if (_searchMessage != null &&
            message.dedupeKey == _searchMessage!.dedupeKey) {
          tile = ColoredBox(
            key: _searchKey,
            color: context.colors.primary.withValues(alpha: 0.12),
            child: tile,
          );
        }
        final item = dayLabel == null && !startsUnread
            ? tile
            : Column(
                key: startsUnread ? _firstUnreadKey : null,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (dayLabel != null) ChannelDayDivider(label: dayLabel),
                  if (startsUnread) const _UnreadDivider(),
                  tile,
                ],
              );
        return DayTrackedItem(
          controller: _days,
          label: time == null ? null : channelDayLabel(time),
          startsDay: dayLabel != null,
          child: item,
        );
      },
    );

    // Always a Stack, so hiding the button never rebuilds the list underneath.
    return Stack(
      fit: StackFit.expand,
      children: [
        NotificationListener<ScrollNotification>(
          onNotification: (_) {
            _days.scheduleUpdate();
            return false;
          },
          child: list,
        ),
        // The day being read stays pinned at the top while its divider is
        // scrolled away, as in Slack. The jump button takes its place.
        if (!offerJump)
          Positioned(
            top: AppSpacing.s8,
            left: 0,
            right: 0,
            child: PinnedDayLabel(controller: _days),
          ),
        if (offerJump)
          Positioned(
            top: 8,
            left: 0,
            right: 0,
            child: Center(
              child: FilledButton.tonalIcon(
                key: const ValueKey('jump-to-first-unread'),
                onPressed: _jump,
                icon: const Icon(Icons.arrow_upward, size: 16),
                label: Text('Jump to first unread · $_unreadAtOpen new'),
              ),
            ),
          ),
      ],
    );
  }
}

/// Whether [newer] continues [older] in one group: both ordinary messages
/// from the same sender, sent less than five minutes apart.
bool channelMessagesGroup(ChannelMessage older, ChannelMessage newer) {
  if (older.isSystem || newer.isSystem) return false;
  final a = older.createdAt;
  final b = newer.createdAt;
  if (a == null || b == null) return false;
  if (b.difference(a).abs() >= const Duration(minutes: 5)) return false;
  final olderId = older.userId;
  final newerId = newer.userId;
  if (olderId != null && newerId != null) return olderId == newerId;
  return older.senderName.isNotEmpty && older.senderName == newer.senderName;
}

/// The line shown above the first message that was unread when the channel
/// was opened.
class _UnreadDivider extends StatelessWidget {
  const _UnreadDivider();

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          Expanded(child: Divider(color: colors.error)),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Text(
              'New messages',
              style: TextStyle(
                color: colors.error,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Expanded(child: Divider(color: colors.error)),
        ],
      ),
    );
  }
}

const _weekdays = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];

// Slack spells the month out in its day dividers.
const _months = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

/// The label of the divider above a day's first message: "Today",
/// "Yesterday", the weekday within the last week, otherwise the date, with
/// the year only when it isn't this year.
String channelDayLabel(DateTime day, {DateTime? now}) {
  final today = now ?? DateTime.now();
  // Whole days between the calendar dates, unaffected by DST changes.
  final daysAgo = DateTime.utc(
    today.year,
    today.month,
    today.day,
  ).difference(DateTime.utc(day.year, day.month, day.day)).inDays;
  if (daysAgo == 0) return 'Today';
  if (daysAgo == 1) return 'Yesterday';
  final weekday = _weekdays[day.weekday - 1];
  if (daysAgo > 1 && daysAgo < 7) return weekday;
  final date = '$weekday, ${_months[day.month - 1]} ${day.day}';
  return day.year == today.year ? date : '$date, ${day.year}';
}

/// The top of the list while older messages remain: loads the next page once
/// it scrolls into view, and offers a retry when that fails.
class _OlderMessagesFooter extends ConsumerWidget {
  const _OlderMessagesFooter({required this.channelId});

  final String channelId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = ref.watch(channelHistoryProvider(channelId)).value;
    final notifier = ref.read(channelHistoryProvider(channelId).notifier);

    if (history?.loadMoreError != null) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Center(
          child: TextButton(
            onPressed: notifier.loadMore,
            child: const Text("Couldn't load older messages. Retry"),
          ),
        ),
      );
    }

    if (history != null && history.hasMore && !history.isLoadingMore) {
      // Built means visible: the list only builds what is on screen. Retries
      // are left to the button above so a failing request cannot loop.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) notifier.loadMore();
      });
    }

    return const Padding(
      padding: EdgeInsets.only(bottom: 16),
      child: Center(
        child: SizedBox(
          width: 20,
          height: 20,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            semanticsLabel: 'Loading older messages',
          ),
        ),
      ),
    );
  }
}

/// The text of a channel message as people read it, without the Markdown
/// marks, for "Copy text".
String channelMessagePlainText(String text) =>
    buildInlineMarkdownSpan(text, const TextStyle()).toPlainText();

class ChannelMessageTile extends ConsumerStatefulWidget {
  const ChannelMessageTile({
    super.key,
    required this.channelId,
    required this.message,
    this.onRetry,
    this.onEdit,
    this.onDelete,
    this.saveAction,
    this.compact = false,
    this.onOpenThread,
    this.threadOpen = false,
    this.showDate = false,
  });

  final String channelId;
  final ChannelMessage message;

  /// Opens the message's thread. Set for messages in the channel itself:
  /// it adds "Reply in thread" to the hover toolbar, and the "N replies" row.
  final VoidCallback? onOpenThread;

  /// Whether this message's thread is open beside the list; Slack tints it.
  final bool threadOpen;

  /// Shows the date with the time, as Slack does in a thread.
  final bool showDate;

  /// Continues the message above from the same sender: no avatar or name,
  /// and the time shows in the avatar's place on hover.
  final bool compact;
  final VoidCallback? onRetry;

  /// Set for the current user's own messages; shows Edit in the menu.
  final VoidCallback? onEdit;

  /// Set for the current user's own messages; shows Delete in the menu.
  final VoidCallback? onDelete;
  final Widget? saveAction;

  @override
  ConsumerState<ChannelMessageTile> createState() => _ChannelMessageTileState();
}

class _ChannelMessageTileState extends ConsumerState<ChannelMessageTile> {
  bool _hovered = false;

  /// Whether the "…" menu is open. The hover toolbar stays up while it is,
  /// since the menu's barrier takes the pointer off the message.
  bool _menuOpen = false;

  /// Emojis with a toggle request still in flight, to block double taps.
  final Set<String> _busyEmojis = {};

  ChannelMessage get _message => widget.message;

  Future<void> _toggleReaction(String emoji, {String? reactionId}) async {
    final messageId = _message.id;
    if (messageId == null || messageId.isEmpty) return;
    if (_busyEmojis.contains(emoji)) return;

    setState(() => _busyEmojis.add(emoji));
    final scaffoldMessenger = ScaffoldMessenger.maybeOf(context);
    // A reply is reacted to through its thread, named by its own id.
    final parentId = _message.parentId;
    try {
      final result = await ref
          .read(channelRepositoryProvider)
          .toggleReaction(
            channelId: widget.channelId,
            threadId: parentId ?? messageId,
            emoji: emoji,
            messageId: parentId != null ? messageId : null,
          );
      switch (result) {
        case Success<bool>():
          ref.invalidate(channelHistoryProvider(widget.channelId));
          if (parentId != null) {
            ref.invalidate(
              threadRepliesProvider((
                channelId: widget.channelId,
                threadId: parentId,
              )),
            );
          }
          if (reactionId != null && reactionId.isNotEmpty) {
            ref.invalidate(
              reactionUsersProvider((
                reactionId: reactionId,
                threadId: parentId ?? messageId,
              )),
            );
          }
        case Failure<bool>(:final error):
          scaffoldMessenger?.showSnackBar(
            SnackBar(content: Text(error.message)),
          );
      }
    } finally {
      if (mounted) setState(() => _busyEmojis.remove(emoji));
    }
  }

  void _openForward([Map<dynamic, dynamic>? attachment]) {
    final workspaceId = ref.read(currentOrgIdProvider);
    final sourceChannelId = widget.channelId;
    final message = _message;
    showDialog<void>(
      context: context,
      builder: (_) => ForwardContentDialog(
        workspaceId: workspaceId,
        sourceChannelId: sourceChannelId,
        message: message,
        attachment: attachment,
      ),
    );
  }

  void _openEmojiPicker() {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog(
        backgroundColor: Colors.transparent,
        elevation: 0,
        child: DmEmojiPicker(
          onEmojiSelected: (emoji) {
            Navigator.of(dialogContext).pop();
            _toggleReaction(emoji);
          },
          onClose: () => Navigator.of(dialogContext).pop(),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final avatarUrl = _message.avatarUrl;
    final time = _message.createdAt;
    final initial = avatarInitial(_message.senderName);
    final status = _message.status;
    final hasReactions = _message.reactions.isNotEmpty;
    final canReact =
        _message.id != null && _message.id!.isNotEmpty && status == null;
    final canForward = canReact && !_message.isSystem;

    // Slack shows a message's actions in a small toolbar on hover, not on
    // every message.
    final actions = <Widget>[
      // Until the message has reactions, add-reaction sits in the toolbar.
      if (canReact && !hasReactions)
        IconButton(
          onPressed: _openEmojiPicker,
          tooltip: 'Add reaction',
          iconSize: 18,
          style: IconButton.styleFrom(
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints.tightFor(width: 28, height: 28),
          icon: Icon(Icons.add_reaction_outlined, color: colors.textSecondary),
        ),
      if (widget.onOpenThread != null && canForward)
        IconButton(
          onPressed: widget.onOpenThread,
          tooltip: 'Reply in thread',
          iconSize: 18,
          style: IconButton.styleFrom(
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints.tightFor(width: 28, height: 28),
          icon: Icon(Icons.mode_comment_outlined, color: colors.textSecondary),
        ),
      ?widget.saveAction,
      if (canForward || widget.onEdit != null || widget.onDelete != null)
        _ChannelMessageMenu(
          onForward: canForward ? _openForward : null,
          onForwardAttachment: canForward
              ? (attachment) => _openForward(attachment)
              : null,
          attachments: _message.media
              .whereType<Map<dynamic, dynamic>>()
              .toList(),
          onEdit: widget.onEdit,
          onDelete: widget.onDelete,
          onOpenChanged: (open) => setState(() => _menuOpen = open),
        ),
    ];

    final header = Text.rich(
      TextSpan(
        text: _message.senderName,
        style: AppTextStyles.bodyStrong.copyWith(color: colors.textPrimary),
        children: [
          if (time != null) ...[
            const WidgetSpan(child: SizedBox(width: AppSpacing.s8)),
            TextSpan(
              text: widget.showDate
                  ? threadTimeLabel(context, time)
                  : TimeOfDay.fromDateTime(time).format(context),
              style: AppTextStyles.meta.copyWith(
                color: colors.textSecondary.withValues(alpha: 0.7),
              ),
            ),
          ],
          if (_message.edited)
            TextSpan(
              text: '  (edited)',
              style: AppTextStyles.meta.copyWith(color: colors.textHint),
            ),
        ],
      ),
    );

    // The avatar column: the avatar, or in a grouped message the time, shown
    // on hover. The avatar sits 5 px down so its top lines up with the top of
    // the name's letters, as in Slack.
    final gutter = SizedBox(
      width: AppSizes.avatar36,
      child: widget.compact
          ? (_hovered && time != null
                ? Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.s4),
                    // Slack drops AM/PM here so the time fits the column.
                    child: Text(
                      TimeOfDay.fromDateTime(
                        time,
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
          : Padding(
              padding: const EdgeInsets.only(top: 5),
              child: AppAvatar(
                size: AppSizes.avatar36,
                initials: initial,
                imageUrl: avatarUrl,
              ),
            ),
    );

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            color: widget.threadOpen
                ? colors.mentionHighlightBg.withValues(alpha: 0.4)
                : _hovered
                ? colors.textPrimary.withValues(alpha: 0.04)
                : Colors.transparent,
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.s4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                gutter,
                const SizedBox(width: AppSpacing.s8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (!widget.compact) ...[
                        header,
                        const SizedBox(height: AppSpacing.s2),
                      ],
                      if (_message.text.isNotEmpty || _message.media.isEmpty)
                        ReportMessageMenu(
                          senderName: _message.senderName,
                          messageText: _message.text,
                          copyText: channelMessagePlainText(_message.text),
                          child: MessageLinkScope(
                            builder: (context, links) => SelectableText.rich(
                              // On desktop a right-click opens the text's own menu
                              // (Select all, Copy), so "Copy text" is added to it.
                              contextMenuBuilder:
                                  (context, editableTextState) =>
                                      AdaptiveTextSelectionToolbar.buttonItems(
                                        anchors: editableTextState
                                            .contextMenuAnchors,
                                        buttonItems: [
                                          ContextMenuButtonItem(
                                            label: 'Copy text',
                                            onPressed: () {
                                              editableTextState.hideToolbar();
                                              copyMessageText(
                                                this.context,
                                                channelMessagePlainText(
                                                  _message.text,
                                                ),
                                              );
                                            },
                                          ),
                                          ...editableTextState
                                              .contextMenuButtonItems,
                                        ],
                                      ),
                              buildInlineMarkdownSpan(
                                _message.text,
                                AppTextStyles.body.copyWith(
                                  color: colors.textPrimary,
                                ),
                                plainText: links.span,
                                mentions: MentionHighlight(
                                  colors: colors,
                                  // Only a message with an @ needs the user.
                                  selfUsername: _message.text.contains('@')
                                      ? ref
                                            .watch(authNotifierProvider)
                                            .user
                                            ?.username
                                      : null,
                                ),
                              ),
                            ),
                          ),
                        ),
                      if (_message.media.isNotEmpty) ...[
                        if (_message.text.isNotEmpty) const SizedBox(height: 8),
                        MessageAttachmentList(
                          media: _message.media,
                          isMe: false,
                        ),
                      ],
                      if (hasReactions)
                        Padding(
                          padding: const EdgeInsets.only(top: AppSpacing.s4),
                          child: Wrap(
                            spacing: AppSpacing.s4,
                            runSpacing: AppSpacing.s4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              for (final reaction in _message.reactions)
                                _ReactionPill(
                                  reaction: reaction,
                                  reacted: _didUserReact(reaction),
                                  busy: _busyEmojis.contains(reaction.emoji),
                                  onTap: () => _toggleReaction(
                                    reaction.emoji,
                                    reactionId: reaction.reactionId,
                                  ),
                                ),
                              if (canReact)
                                IconButton(
                                  onPressed: _openEmojiPicker,
                                  icon: Icon(
                                    Icons.add_reaction_outlined,
                                    size: AppSizes.icon16,
                                    color: colors.textSecondary,
                                  ),
                                  tooltip: 'Add reaction',
                                  style: IconButton.styleFrom(
                                    backgroundColor: colors.textPrimary
                                        .withValues(alpha: 0.05),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(
                                        AppRadii.r12,
                                      ),
                                    ),
                                  ),
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints.tightFor(
                                    width: 36,
                                    height: 24,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      if (widget.onOpenThread != null &&
                          _message.replyCount > 0)
                        ThreadRepliesRow(
                          message: _message,
                          onTap: widget.onOpenThread!,
                        ),
                      if (status != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: status == 'failed'
                              ? GestureDetector(
                                  onTap: widget.onRetry,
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
                                  style: TextStyle(
                                    color: colors.textHint,
                                    fontSize: 11,
                                  ),
                                ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if ((_hovered || _menuOpen) && actions.isNotEmpty)
            Positioned(
              top: -AppSpacing.s8,
              right: AppSpacing.s8,
              child: Material(
                color: colors.background,
                elevation: 1,
                borderRadius: BorderRadius.circular(AppRadii.r6),
                child: Container(
                  key: const Key('channel_message_hover_toolbar'),
                  padding: const EdgeInsets.all(AppSpacing.s2),
                  decoration: BoxDecoration(
                    border: Border.all(color: colors.divider),
                    borderRadius: BorderRadius.circular(AppRadii.r6),
                  ),
                  child: Row(mainAxisSize: MainAxisSize.min, children: actions),
                ),
              ),
            ),
        ],
      ),
    );
  }

  bool _didUserReact(ChannelReaction reaction) {
    final messageId = _message.parentId ?? _message.id ?? '';
    final authState = ref.watch(authNotifierProvider);
    final user = authState.user;
    final String? myUsername = user == null
        ? null
        : (user.username.isEmpty ? user.email.split('@').first : user.username)
              .toLowerCase();
    if (myUsername == null) return false;
    final users = ref
        .watch(
          reactionUsersProvider((
            reactionId: reaction.reactionId,
            threadId: messageId,
          )),
        )
        .value;
    return users?.any((u) => u.toLowerCase() == myUsername) ?? false;
  }
}

/// "N replies" under a message with a thread: the latest repliers' avatars
/// and a link-coloured count, as in Slack. Hovering shows when the last
/// reply came.
class ThreadRepliesRow extends StatefulWidget {
  const ThreadRepliesRow({
    super.key,
    required this.message,
    required this.onTap,
  });

  final ChannelMessage message;
  final VoidCallback onTap;

  /// Slack shows at most this many avatars.
  static const maxAvatars = 4;

  @override
  State<ThreadRepliesRow> createState() => _ThreadRepliesRowState();
}

class _ThreadRepliesRowState extends State<ThreadRepliesRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final message = widget.message;
    final count = message.replyCount;
    final last = message.lastReplyAt;
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.s4),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          key: const Key('thread_replies_row'),
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: SizedBox(
            height: 28,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final replier in message.repliers.take(
                  ThreadRepliesRow.maxAvatars,
                )) ...[
                  AppAvatar(
                    size: AppSizes.avatar24,
                    initials: avatarInitial(replier.name),
                    imageUrl: replier.avatarUrl,
                  ),
                  const SizedBox(width: AppSpacing.s4),
                ],
                const SizedBox(width: AppSpacing.s4),
                Text(
                  count.countLabel('reply', 'replies'),
                  style: AppTextStyles.secondaryStrong.copyWith(
                    color: colors.mention,
                    decoration: _hovered ? TextDecoration.underline : null,
                    decorationColor: colors.mention,
                  ),
                ),
                if (_hovered && last != null) ...[
                  const SizedBox(width: AppSpacing.s8),
                  Text(
                    'Last reply ${lastReplyLabel(last)}',
                    style: AppTextStyles.secondary.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// How long ago a thread's last reply came, in Slack's words.
String lastReplyLabel(DateTime time, {DateTime? now}) {
  final diff = (now ?? DateTime.now()).difference(time);
  if (diff.inMinutes < 1) return 'just now';
  if (diff.inMinutes < 60) {
    return '${diff.inMinutes.countLabel('minute')} ago';
  }
  if (diff.inHours < 24) return '${diff.inHours.countLabel('hour')} ago';
  if (diff.inDays < 30) return '${diff.inDays.countLabel('day')} ago';
  final months = diff.inDays ~/ 30;
  if (months < 12) return '${months.countLabel('month')} ago';
  return '${(diff.inDays ~/ 365).countLabel('year')} ago';
}

/// A message's time in a thread, with its day, as Slack shows it there:
/// "Today at 5:59 PM", "Yesterday at …", or "Sep 28 at …".
String threadTimeLabel(BuildContext context, DateTime time, {DateTime? now}) {
  final clock = TimeOfDay.fromDateTime(time).format(context);
  final today = DateUtils.dateOnly(now ?? DateTime.now());
  final day = DateUtils.dateOnly(time);
  final days = today.difference(day).inDays;
  if (days == 0) return 'Today at $clock';
  if (days == 1) return 'Yesterday at $clock';
  final month = _months[time.month - 1].substring(0, 3);
  final year = time.year == today.year ? '' : ', ${time.year}';
  return '$month ${time.day}$year at $clock';
}

class _ReactionPill extends StatelessWidget {
  const _ReactionPill({
    required this.reaction,
    required this.reacted,
    required this.busy,
    required this.onTap,
  });

  final ChannelReaction reaction;
  final bool reacted;
  final bool busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final background = reacted
        ? colors.primaryBg
        : colors.textPrimary.withValues(alpha: 0.05);
    final foreground = reacted ? colors.primary : colors.textSecondary;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppRadii.r12),
      side: reacted ? BorderSide(color: colors.primary) : BorderSide.none,
    );

    return Material(
      color: background,
      shape: shape,
      child: InkWell(
        onTap: busy ? null : onTap,
        customBorder: shape,
        child: Container(
          height: 24,
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(reaction.emoji, style: const TextStyle(fontSize: 14)),
              const SizedBox(width: AppSpacing.s4),
              Text(
                '${reaction.count}',
                style: AppTextStyles.badge.copyWith(color: foreground),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Asks for the new text of [message] and saves it (Ziki #2839).
/// Asks for the new text of [message], a channel message or a thread reply,
/// and saves it.
Future<void> promptEditChannelMessage(
  BuildContext context,
  WidgetRef ref,
  String channelId,
  ChannelMessage message,
) async {
  final threadId = message.threadId;
  if (threadId == null) return;
  final replyId = message.isReply ? message.id : null;
  if (message.isReply && replyId == null) return;
  final edited = await showDialog<String>(
    context: context,
    builder: (_) => _EditChannelMessageDialog(initialText: message.text),
  );
  if (!context.mounted || edited == null) return;
  final text = edited.trim();
  if (text.isEmpty || text == message.text) return;
  final repository = ref.read(channelRepositoryProvider);
  final result = replyId != null
      ? await repository.editThreadReply(
          channelId: channelId,
          threadId: threadId,
          messageId: replyId,
          content: text,
        )
      : await repository.editChannelMessage(
          channelId: channelId,
          threadId: threadId,
          content: text,
        );
  if (!context.mounted) return;
  switch (result) {
    case Success():
      ref.invalidate(channelHistoryProvider(channelId));
      ref.invalidate(
        threadRepliesProvider((channelId: channelId, threadId: threadId)),
      );
    case Failure():
      AppToastService.show(
        context,
        type: AppToastType.error,
        message: "Couldn't edit the message. Please try again.",
      );
  }
}

/// Confirms, then deletes [message], a channel message or a thread reply,
/// for everyone (Ziki #2839).
Future<void> confirmDeleteChannelMessage(
  BuildContext context,
  WidgetRef ref,
  String channelId,
  ChannelMessage message,
) async {
  final threadId = message.threadId;
  if (threadId == null) return;
  final replyId = message.isReply ? message.id : null;
  if (message.isReply && replyId == null) return;
  final colors = context.colors;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Delete message?'),
      content: const Text('It will be removed for everyone in the channel.'),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          style: TextButton.styleFrom(foregroundColor: colors.error),
          child: const Text('Delete'),
        ),
      ],
    ),
  );
  if (!context.mounted || confirmed != true) return;
  final repository = ref.read(channelRepositoryProvider);
  final result = replyId != null
      ? await repository.deleteThreadReply(
          channelId: channelId,
          messageId: replyId,
        )
      : await repository.deleteChannelMessage(
          channelId: channelId,
          threadId: threadId,
        );
  if (!context.mounted) return;
  switch (result) {
    case Success():
      ref.invalidate(channelHistoryProvider(channelId));
      ref.invalidate(
        threadRepliesProvider((channelId: channelId, threadId: threadId)),
      );
      // A deleted message takes its thread with it.
      final open = ref.read(openThreadProvider);
      if (replyId == null &&
          open?.channelId == channelId &&
          open?.threadId == threadId) {
        ref.read(openThreadProvider.notifier).close();
      }
    case Failure():
      AppToastService.show(
        context,
        type: AppToastType.error,
        message: "Couldn't delete the message. Please try again.",
      );
  }
}

class _ChannelMessageMenu extends StatelessWidget {
  const _ChannelMessageMenu({
    this.onEdit,
    this.onDelete,
    this.onForward,
    this.onForwardAttachment,
    required this.attachments,
    required this.onOpenChanged,
  });

  final ValueChanged<bool> onOpenChanged;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;
  final VoidCallback? onForward;
  final ValueChanged<Map<dynamic, dynamic>>? onForwardAttachment;
  final List<Map<dynamic, dynamic>> attachments;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return SizedBox(
      width: 28,
      height: 20,
      child: PopupMenuButton<Object>(
        key: const ValueKey('channel-message-actions'),
        tooltip: 'Channel message options',
        padding: EdgeInsets.zero,
        iconSize: 18,
        icon: Icon(Icons.more_horiz, color: colors.textSecondary),
        onOpened: () => onOpenChanged(true),
        onCanceled: () => onOpenChanged(false),
        onSelected: (value) {
          onOpenChanged(false);
          if (value == 'edit') onEdit?.call();
          if (value == 'delete') onDelete?.call();
          if (value == 'forward') onForward?.call();
          if (value is Map<dynamic, dynamic>) onForwardAttachment?.call(value);
        },
        itemBuilder: (_) => [
          if (onForward != null)
            const PopupMenuItem(
              value: 'forward',
              child: Text('Forward message'),
            ),
          if (onForwardAttachment != null)
            for (final attachment in attachments)
              PopupMenuItem(
                value: attachment,
                child: Text(
                  'Forward ${attachment['file_name'] ?? attachment['name'] ?? 'attachment'}',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          if (onEdit != null)
            const PopupMenuItem(value: 'edit', child: Text('Edit message')),
          if (onDelete != null)
            PopupMenuItem(
              value: 'delete',
              child: Text(
                'Delete message',
                style: TextStyle(color: colors.error),
              ),
            ),
        ],
      ),
    );
  }
}

/// Edits a channel message's text; pops the new text, or null on Cancel.
class _EditChannelMessageDialog extends StatefulWidget {
  const _EditChannelMessageDialog({required this.initialText});

  final String initialText;

  @override
  State<_EditChannelMessageDialog> createState() =>
      _EditChannelMessageDialogState();
}

class _EditChannelMessageDialogState extends State<_EditChannelMessageDialog> {
  late final _controller = TextEditingController(text: widget.initialText);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Edit message'),
      content: SizedBox(
        width: 420,
        child: TextField(
          key: const ValueKey('channel-message-edit-field'),
          controller: _controller,
          autofocus: true,
          minLines: 1,
          maxLines: 6,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        ValueListenableBuilder<TextEditingValue>(
          valueListenable: _controller,
          builder: (context, value, _) => FilledButton(
            onPressed: value.text.trim().isEmpty
                ? null
                : () => Navigator.of(context).pop(_controller.text),
            child: const Text('Save'),
          ),
        ),
      ],
    );
  }
}
