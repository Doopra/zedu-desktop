import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';

/// The Direct messages section of the Home sidebar: a heading with a compose
/// button, then the user's own space as "[Name] (you)", then their other
/// conversations in the same order as the DMs tab, and "View all DMs".
/// Selecting one opens it on the right, beside the same sidebar.
class SidebarDmSection extends ConsumerWidget {
  const SidebarDmSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        SidebarSectionHeader(
          label: 'Direct messages',
          icon: const Icon(Icons.chat_bubble_outline),
          // Opens the same new-message flow as the compose button in the
          // workspace header.
          trailing: IconButton(
            tooltip: 'New message',
            onPressed: () {
              ref.read(selectedDmProvider.notifier).select(null);
              ref.read(activeChatProvider.notifier).selectNewGroupChat();
            },
            icon: Icon(
              Icons.edit_note,
              semanticLabel: 'New message',
              color: colors.onPrimary.withValues(alpha: 0.7),
              size: 20,
            ),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(
              width: AppSizes.hit28,
              height: AppSizes.hit28,
            ),
          ),
        ),
        const SidebarDmList(),
        SidebarViewAllButton(
          key: const Key('sidebar_view_all_dms'),
          label: 'View all DMs',
          onTap: () => ref
              .read(homeSidebarProvider.notifier)
              .setType(HomeSidebarType.dms),
        ),
      ],
    );
  }
}

/// Orders conversations for the Home sidebar: deleted ones hidden, the
/// user's own space first, then pinned ones, then the most recent, as in the
/// DMs tab.
List<DmConversation> homeSidebarDmOrder(
  List<DmConversation> conversations, {
  required DmConversationActions actions,
  required String? ownUserId,
}) {
  final visible =
      conversations
          .where((c) => !actions.deletedIds.contains(c.channelId))
          .toList()
        ..sort((a, b) {
          final aPinned = actions.pinnedIds.contains(a.channelId);
          final bPinned = actions.pinnedIds.contains(b.channelId);
          if (aPinned != bPinned) return aPinned ? -1 : 1;
          return b.lastActivityAt.compareTo(a.lastActivityAt);
        });
  final ownIndex = visible.indexWhere((c) => c.isOwnSpaceFor(ownUserId));
  if (ownIndex > 0) visible.insert(0, visible.removeAt(ownIndex));
  return visible;
}

/// The conversations under the Direct messages heading.
class SidebarDmList extends ConsumerWidget {
  const SidebarDmList({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final dmState = ref.watch(dmListProvider);
    final actions = ref.watch(dmConversationActionsProvider);
    final userId = ref.watch(authNotifierProvider.select((s) => s.user?.id));
    final selected = ref.watch(selectedDmProvider);
    final dmOpen = ref.watch(
      activeChatProvider.select((c) => c.type == ActiveChatType.directMessage),
    );

    Widget message(String text) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Text(
        text,
        style: TextStyle(
          color: colors.onPrimary.withValues(alpha: 0.6),
          fontSize: 13,
        ),
      ),
    );

    final conversations = dmState.value;
    if (conversations == null) {
      return message(
        dmState.hasError
            ? "Couldn't load direct messages"
            : 'Loading direct messages…',
      );
    }

    final ordered = homeSidebarDmOrder(
      conversations,
      actions: actions,
      ownUserId: userId,
    );
    if (ordered.isEmpty) return message('No direct messages yet');

    return ConstrainedBox(
      key: const Key('sidebar_dm_list'),
      constraints: const BoxConstraints(maxHeight: 200),
      // Transparent Material so each row's hover and selected ink paints
      // above the sidebar colour.
      child: Material(
        type: MaterialType.transparency,
        child: ListView(
          shrinkWrap: true,
          padding: EdgeInsets.zero,
          children: [
            for (final (index, conversation) in ordered.indexed)
              _SidebarDmItem(
                key: Key('sidebar_dm_row_$index'),
                conversation: conversation,
                isOwnSpace: conversation.isOwnSpaceFor(userId),
                // Only while a DM is open is a DM row the open one.
                selected:
                    dmOpen &&
                    selected?.conversationKey == conversation.conversationKey,
                // Opens the conversation on the right; the sidebar stays on
                // Home, as in Slack.
                onTap: () {
                  ref.read(selectedDmProvider.notifier).select(conversation);
                  ref
                      .read(activeChatProvider.notifier)
                      .selectDirectMessage(conversation.channelId);
                  ref
                      .read(homeSidebarProvider.notifier)
                      .setType(HomeSidebarType.home);
                },
                onSecondaryTap: (position) =>
                    showDmRowMenu(context, ref, conversation, position),
              ),
          ],
        ),
      ),
    );
  }
}

class _SidebarDmItem extends StatelessWidget {
  final DmConversation conversation;
  final bool isOwnSpace;
  final bool selected;
  final VoidCallback onTap;

  /// Called with the global position of a right-click on the row.
  final ValueChanged<Offset> onSecondaryTap;

  const _SidebarDmItem({
    super.key,
    required this.conversation,
    required this.isOwnSpace,
    required this.selected,
    required this.onTap,
    required this.onSecondaryTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final borderRadius = BorderRadius.circular(AppRadii.r6);
    final name = conversation.displayName;
    final label = isOwnSpace ? '$name (you)' : name;
    final avatarUrl = conversation.effectiveAvatarUrl;
    final hasAvatar = avatarUrl != null && avatarUrl.isNotEmpty;
    final emphasised = selected || conversation.isUnread;
    final showBadge = conversation.isGroupConversation && conversation.isUnread;
    final foreground = colors.onPrimary.withValues(alpha: emphasised ? 1 : 0.7);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s8),
      child: Ink(
        height: AppSizes.sidebarRow,
        decoration: BoxDecoration(
          color: selected ? colors.primary : Colors.transparent,
          borderRadius: borderRadius,
        ),
        child: InkWell(
          borderRadius: borderRadius,
          hoverColor: colors.onPrimary.withValues(alpha: 0.1),
          onTap: onTap,
          onSecondaryTapUp: (details) => onSecondaryTap(details.globalPosition),
          child: Padding(
            // Slack's measurements: badge 6 px from the row's right edge.
            padding: const EdgeInsets.only(
              left: AppSizes.sidebarRowLead,
              right: 6,
            ),
            child: Row(
              children: [
                SizedBox.square(
                  dimension: AppSizes.sidebarIconBox,
                  child: Center(
                    child: Container(
                      width: AppSizes.avatar16,
                      height: AppSizes.avatar16,
                      alignment: Alignment.center,
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(
                        color: colors.primary,
                        borderRadius: BorderRadius.circular(
                          AppRadii.avatar(AppSizes.avatar16),
                        ),
                        image: hasAvatar
                            ? DecorationImage(
                                image: NetworkImage(avatarUrl),
                                fit: BoxFit.cover,
                              )
                            : null,
                      ),
                      child: hasAvatar
                          ? null
                          : Text(
                              avatarInitial(name),
                              style: AppTextStyles.badge.copyWith(
                                color: colors.onPrimary,
                                fontSize: 9,
                                height: 1,
                              ),
                            ),
                    ),
                  ),
                ),
                const SizedBox(width: AppSizes.sidebarIconGap),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style:
                        (emphasised
                                ? AppTextStyles.bodyStrong
                                : AppTextStyles.body)
                            .copyWith(color: foreground),
                  ),
                ),
                if (showBadge) ...[
                  const SizedBox(width: 8),
                  Semantics(
                    label: '${conversation.unreadCount} unread messages',
                    excludeSemantics: true,
                    child: Container(
                      constraints: const BoxConstraints(
                        minWidth: 20,
                        minHeight: 20,
                      ),
                      alignment: Alignment.center,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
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
