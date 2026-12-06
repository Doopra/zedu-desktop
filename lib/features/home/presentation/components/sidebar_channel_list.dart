import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';

/// The workspace's channels in the home sidebar. Tapping a row opens it.
/// Private channels are listed apart, under a "Private" heading that can be
/// collapsed.
class SidebarChannelList extends ConsumerStatefulWidget {
  const SidebarChannelList({super.key, this.embedded = false, this.onNavigate});

  /// Let the surrounding sidebar scroll these rows along with its other items.
  final bool embedded;
  final VoidCallback? onNavigate;

  @override
  ConsumerState<SidebarChannelList> createState() => _SidebarChannelListState();
}

class _SidebarChannelListState extends ConsumerState<SidebarChannelList> {
  bool _privateExpanded = true;

  @override
  Widget build(BuildContext context) {
    final channelState = ref.watch(channelProvider);
    final colors = context.colors;
    final orgId = ref.watch(
      workspaceProvider.select((s) => s.selectedWorkspace?.id),
    );
    // Right after a workspace switch, and when the new workspace's load
    // failed, the state still holds the previous workspace's channels. Show
    // only channels of the selected workspace, and none after a failed load.
    // A channel without an organisation id is kept, since we can't tell.
    final channels =
        (channelState.hasError
                ? const <Channel>[]
                : channelState.value ?? const <Channel>[])
            .where(
              (c) =>
                  !c.archived &&
                  c.hasAccess &&
                  (c.organisationId.isEmpty || c.organisationId == orgId),
            )
            .toList();
    final activeChat = ref.watch(activeChatProvider);
    final privateChannels = channels.where((c) => c.isPrivate).toList();

    Widget item(Channel channel) => _SidebarChannelItem(
      label: channel.name,
      unreadCount: channel.unreadCount,
      isPrivate: channel.isPrivate,
      selected:
          !widget.embedded &&
          activeChat.type == ActiveChatType.channel &&
          (activeChat.channelId == channel.id ||
              (activeChat.channelId == null && activeChat.id == channel.name)),
      onTap: () {
        ref
            .read(activeChatProvider.notifier)
            .selectChannel(channel.name, channelId: channel.id);
        widget.onNavigate?.call();
      },
      onSecondaryTap: (position) =>
          showChannelRowMenu(context, ref, channel, position),
    );

    final rows = <Widget>[
      if (channelState.hasError)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Unable to load channels.',
                  style: TextStyle(color: colors.error, fontSize: 13),
                ),
              ),
              TextButton(
                onPressed: channelState.isLoading
                    ? null
                    : () => ref.read(channelProvider.notifier).retryLoad(),
                child: const Text('Retry'),
              ),
            ],
          ),
        ),
      for (final channel in channels)
        if (!channel.isPrivate) item(channel),
      if (privateChannels.isNotEmpty) ...[
        _PrivateHeading(
          expanded: _privateExpanded,
          onToggle: () => setState(() => _privateExpanded = !_privateExpanded),
        ),
        if (_privateExpanded) ...privateChannels.map(item),
      ],
    ];
    if (widget.embedded) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: rows,
      );
    }
    return ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 240),
      child: ListView(
        shrinkWrap: true,
        padding: EdgeInsets.zero,
        children: rows,
      ),
    );
  }
}

/// The "Private" heading; clicking it collapses or expands the private
/// channels under it.
class _PrivateHeading extends StatelessWidget {
  final bool expanded;
  final VoidCallback onToggle;

  const _PrivateHeading({required this.expanded, required this.onToggle});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Semantics(
      button: true,
      expanded: expanded,
      label: expanded ? 'Collapse private channels' : 'Expand private channels',
      excludeSemantics: true,
      child: InkWell(
        onTap: onToggle,
        child: Padding(
          padding: const EdgeInsets.only(
            left: AppSpacing.s8 + 6,
            right: AppSpacing.s16,
            top: AppSpacing.s12,
          ),
          child: SizedBox(
            height: AppSizes.sidebarRow,
            child: Row(
              children: [
                SizedBox.square(
                  dimension: AppSizes.icon20,
                  child: Icon(
                    expanded ? Icons.arrow_drop_down : Icons.arrow_right,
                    color: colors.onPrimary.withValues(alpha: 0.7),
                    size: AppSizes.icon20,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  'Private',
                  style: AppTextStyles.body.copyWith(
                    color: colors.onPrimary.withValues(alpha: 0.7),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SidebarChannelItem extends StatelessWidget {
  final String label;
  final int unreadCount;
  final bool isPrivate;
  final bool selected;
  final VoidCallback onTap;

  /// Called with the global position of a right-click on the row.
  final ValueChanged<Offset> onSecondaryTap;

  const _SidebarChannelItem({
    required this.label,
    required this.unreadCount,
    required this.isPrivate,
    required this.selected,
    required this.onTap,
    required this.onSecondaryTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final borderRadius = BorderRadius.circular(AppRadii.r6);
    // The open channel is being read, so it never shows a badge.
    final hasUnread = unreadCount > 0 && !selected;
    final emphasised = selected || hasUnread;
    final foreground = colors.onPrimary.withValues(alpha: emphasised ? 1 : 0.7);
    final labelStyle =
        (emphasised ? AppTextStyles.bodyStrong : AppTextStyles.body).copyWith(
          color: foreground,
        );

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
                    child: Icon(
                      isPrivate ? Icons.lock_outline : Icons.tag,
                      semanticLabel: isPrivate ? 'Private channel' : null,
                      color: foreground,
                      size: AppSizes.sidebarIconBox,
                    ),
                  ),
                ),
                const SizedBox(width: AppSizes.sidebarIconGap),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: labelStyle,
                  ),
                ),
                if (hasUnread) ...[
                  const SizedBox(width: AppSpacing.s8),
                  Container(
                    key: const Key('sidebar-channel-unread-badge'),
                    height: AppSizes.badge,
                    constraints: const BoxConstraints(minWidth: AppSizes.badge),
                    alignment: Alignment.center,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    decoration: BoxDecoration(
                      color: colors.accent,
                      borderRadius: BorderRadius.circular(AppSizes.badge / 2),
                    ),
                    child: Text(
                      unreadCount.unreadBadgeText,
                      style: AppTextStyles.badge.copyWith(
                        color: colors.textPrimary,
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
