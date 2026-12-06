import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';

/// The thread beside a channel, as in Slack: the parent message, a
/// "N replies" rule, the replies oldest first, and a reply composer.
class ThreadPanel extends ConsumerWidget {
  const ThreadPanel({
    super.key,
    required this.thread,
    required this.onClose,
    this.participants = const [],
    this.fill = false,
  });

  final OpenThread thread;
  final VoidCallback onClose;

  /// The channel's members, for @mentions in the reply composer.
  final List<DmParticipant> participants;

  /// Takes the whole chat area instead of sitting beside the channel.
  final bool fill;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final channelId = thread.channelId;
    final key = (channelId: channelId, threadId: thread.threadId);
    final replies = ref.watch(threadRepliesProvider(key));

    // The channel's copy of the parent is newer than the one the thread
    // opened with: it carries edits and the latest reply count.
    var parent = thread.parent;
    final channelMessages =
        ref.watch(channelHistoryProvider(channelId)).value?.messages ??
        const <ChannelMessage>[];
    for (final message in channelMessages) {
      if ((message.threadId ?? message.id) == thread.threadId) {
        parent = message;
        break;
      }
    }

    final me = ref.read(chatHistoryProvider(channelId)).currentUserId;
    bool mine(ChannelMessage message) =>
        me.isNotEmpty && message.userId == me && message.status == null;

    Widget tile(ChannelMessage message, {bool compact = false}) =>
        ChannelMessageTile(
          channelId: channelId,
          message: message,
          compact: compact,
          showDate: true,
          onEdit: mine(message)
              ? () => promptEditChannelMessage(context, ref, channelId, message)
              : null,
          onDelete: mine(message)
              ? () => confirmDeleteChannelMessage(
                  context,
                  ref,
                  channelId,
                  message,
                )
              : null,
        );

    final loaded = replies.value;
    final count = loaded?.length ?? parent.replyCount;
    final children = <Widget>[
      tile(parent),
      if (count > 0) _RepliesRule(count: count),
      if (loaded != null)
        for (var i = 0; i < loaded.length; i++)
          tile(
            loaded[i],
            compact: i > 0 && channelMessagesGroup(loaded[i - 1], loaded[i]),
          )
      else if (replies.hasError)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.s12),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  "Couldn't load the replies.",
                  style: AppTextStyles.secondary.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
              ),
              TextButton(
                onPressed: () => ref.invalidate(threadRepliesProvider(key)),
                child: const Text('Try again'),
              ),
            ],
          ),
        )
      else
        const Padding(
          padding: EdgeInsets.symmetric(vertical: AppSpacing.s12),
          child: Center(
            child: SizedBox.square(
              dimension: AppSizes.icon20,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          ),
        ),
    ];

    return Container(
      key: const Key('thread_panel'),
      width: fill ? null : AppSizes.threadPanel,
      decoration: BoxDecoration(
        color: colors.background,
        // Slack sets the panel apart with a soft shadow, not a line.
        boxShadow: [
          if (!fill)
            BoxShadow(
              color: colors.textPrimary.withValues(alpha: 0.08),
              blurRadius: AppSpacing.s16,
              offset: const Offset(-AppSpacing.s2, 0),
            ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: AppSizes.conversationHeader,
            child: Padding(
              padding: const EdgeInsets.only(
                left: AppSpacing.s16,
                right: AppSpacing.s12,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Thread',
                      maxLines: 1,
                      style: AppTextStyles.titleView.copyWith(
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: onClose,
                    tooltip: 'Close thread',
                    iconSize: AppSizes.icon20,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints.tightFor(
                      width: AppSizes.hit28,
                      height: AppSizes.hit28,
                    ),
                    icon: Icon(Icons.close, color: colors.textSecondary),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.s16,
                AppSpacing.s12,
                AppSpacing.s16,
                AppSpacing.s8,
              ),
              children: children,
            ),
          ),
          DmMessageComposer(
            key: ValueKey('thread-composer-${thread.threadId}'),
            recipientName: 'thread',
            hintText: 'Reply…',
            channelId: channelId,
            draftKey: 'thread:${thread.threadId}',
            participants: participants,
            isChannel: true,
            onSubmitReply: (text, files, mentions) => sendThreadReply(
              ref,
              thread: key,
              content: text,
              files: files,
              mentions: mentions,
            ),
          ),
        ],
      ),
    );
  }
}

/// "N replies" followed by a rule to the panel's edge, between the parent
/// and its replies.
class _RepliesRule extends StatelessWidget {
  const _RepliesRule({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.s2),
      child: Row(
        children: [
          Text(
            count.countLabel('reply', 'replies'),
            style: AppTextStyles.secondary.copyWith(
              color: colors.textSecondary,
            ),
          ),
          const SizedBox(width: AppSpacing.s8),
          Expanded(child: Container(height: 1, color: colors.divider)),
        ],
      ),
    );
  }
}
