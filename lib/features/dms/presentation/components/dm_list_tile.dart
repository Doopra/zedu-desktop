import 'dart:async';

import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';

class DmListTile extends ConsumerWidget {
  final DmConversation conversation;

  /// Whether this is the user's own space (a DM with themselves), shown with
  /// a "(you)" after the name.
  final bool isOwnSpace;

  const DmListTile({
    super.key,
    required this.conversation,
    this.isOwnSpace = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final selected = ref.watch(selectedDmProvider);
    final isSelected =
        selected?.conversationKey == conversation.conversationKey;
    final hasUnread = conversation.unreadCount > 0;
    final borderRadius = BorderRadius.circular(6);

    // Draft indicator: watch the store so the tile rebuilds when a draft is
    // created/edited/cleared. Kick off a one-shot load for entries not yet
    // cached (load() notifies listeners when done, which rebuilds this tile).
    final draftStore = ref.watch(dmDraftStoreProvider);
    final draftKey = conversation.conversationKey;
    final draftEntry = draftStore.peek(draftKey);
    if (draftEntry == null && !draftStore.hasLoaded(draftKey)) {
      scheduleMicrotask(() {
        if (context.mounted) {
          ref.read(dmDraftStoreProvider).load(draftKey);
        }
      });
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
      child: Ink(
        decoration: BoxDecoration(
          color: isSelected
              ? colors.onPrimary.withValues(alpha: 0.16)
              : Colors.transparent,
          borderRadius: borderRadius,
        ),
        child: InkWell(
          borderRadius: borderRadius,
          hoverColor: colors.onPrimary.withValues(alpha: 0.06),
          mouseCursor: SystemMouseCursors.click,
          onTap: () {
            ref.read(selectedDmProvider.notifier).select(conversation);
          },
          onSecondaryTapUp: (details) =>
              showDmRowMenu(context, ref, conversation, details.globalPosition),
          child: Stack(
            children: [
              if (isSelected)
                Positioned(
                  left: 0,
                  top: 0,
                  bottom: 0,
                  width: 3,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: colors.accent,
                      borderRadius: const BorderRadius.horizontal(
                        left: Radius.circular(6),
                      ),
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.all(12),
                child: _buildContent(context, colors, hasUnread, draftEntry),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildContent(
    BuildContext context,
    AppPalette colors,
    bool hasUnread,
    DraftEntry? draftEntry,
  ) {
    final emphasis = hasUnread ? FontWeight.w700 : FontWeight.w400;

    return Row(
      children: [
        Stack(
          clipBehavior: Clip.none,
          children: [
            CircleAvatar(
              radius: 18,
              backgroundColor: colors.primary,
              foregroundImage: conversation.effectiveAvatarUrl != null
                  ? NetworkImage(conversation.effectiveAvatarUrl!)
                  : null,
              onForegroundImageError: conversation.effectiveAvatarUrl != null
                  ? ignoreAvatarError
                  : null,
              child: Text(
                avatarInitial(conversation.displayName),
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                  fontSize: 14,
                ),
              ),
            ),
            if (!isOwnSpace &&
                !conversation.isGroupConversation &&
                !conversation.participantDeactivated)
              Positioned(
                right: -2,
                bottom: -2,
                child: PresenceDot(
                  online: conversation.participantOnline,
                  size: 10,
                ),
              ),
          ],
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      isOwnSpace
                          ? '${conversation.displayName} (you)'
                          : conversation.displayName,
                      style: TextStyle(
                        color: colors.onPrimary,
                        fontSize: 13,
                        fontWeight: hasUnread
                            ? FontWeight.w700
                            : FontWeight.w500,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (conversation.isGroupConversation) ...[
                    const SizedBox(width: 6),
                    Tooltip(
                      message:
                          '${conversation.memberCount} ${conversation.memberCount == 1 ? 'member' : 'members'}',
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: colors.onPrimary.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(9),
                        ),
                        child: Text(
                          '${conversation.memberCount}',
                          style: TextStyle(
                            color: colors.onPrimary,
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 2),
              if (draftEntry != null)
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: colors.primary,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        'Draft',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        draftEntry.text.trim(),
                        style: TextStyle(
                          color: colors.onPrimary,
                          fontSize: 11,
                          fontStyle: FontStyle.italic,
                          fontWeight: FontWeight.w500,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                )
              else
                Text(
                  previewText(conversation.previewMessage),
                  style: TextStyle(
                    color: hasUnread
                        ? colors.onPrimary
                        : colors.onPrimary.withValues(alpha: 0.72),
                    fontSize: 11,
                    fontWeight: emphasis,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            if (conversation.hasActivity)
              Text(
                dmListTimeLabel(context, conversation.lastActivityAt),
                style: TextStyle(
                  color: hasUnread
                      ? colors.onPrimary
                      : colors.onPrimary.withValues(alpha: 0.92),
                  fontSize: 11,
                  fontWeight: emphasis,
                ),
              ),
            if (hasUnread) ...[
              const SizedBox(height: 4),
              Container(
                constraints: const BoxConstraints(minWidth: 20, minHeight: 20),
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: colors.accent,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  conversation.unreadCount.unreadBadgeText,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }

  /// Previews arrive as message HTML (`<p>Hi</p>`), so the row shows the
  /// text on one line, without tags or entities.
  @visibleForTesting
  static String previewText(String message) =>
      htmlMessageToPlainText(message).replaceAll('\n', ' ');
}

const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// The time label of a DM row: today's time in the system's 12- or 24-hour
/// format, "Yesterday", or the date with the month spelled out (and the year
/// only when it isn't this year).
String dmListTimeLabel(BuildContext context, DateTime time, {DateTime? now}) {
  final today = now ?? DateTime.now();
  final day = DateTime(time.year, time.month, time.day);
  if (day == DateTime(today.year, today.month, today.day)) {
    return TimeOfDay.fromDateTime(time).format(context);
  }
  // By calendar date, so a day shortened by a DST change still counts.
  if (day == DateTime(today.year, today.month, today.day - 1)) {
    return 'Yesterday';
  }
  final date = '${_months[time.month - 1]} ${time.day}';
  return time.year == today.year ? date : '$date, ${time.year}';
}
