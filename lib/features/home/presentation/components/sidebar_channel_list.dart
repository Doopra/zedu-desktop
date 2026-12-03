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
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
          child: Row(
            children: [
              Icon(
                expanded ? Icons.arrow_drop_down : Icons.arrow_right,
                color: colors.onPrimary,
                size: 20,
              ),
              const SizedBox(width: 8),
              Text(
                'Private',
                style: TextStyle(
                  color: colors.onPrimary,
                  fontWeight: FontWeight.bold,
                  fontSize: 15,
                ),
              ),
            ],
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
    final borderRadius = BorderRadius.circular(6);
    // The open channel is being read, so it never shows a badge.
    final hasUnread = unreadCount > 0 && !selected;

    final markColor = selected
        ? colors.accent
        : colors.onPrimary.withValues(alpha: 0.54);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
      child: Ink(
        decoration: BoxDecoration(
          color: selected
              ? colors.onPrimary.withValues(alpha: 0.16)
              : Colors.transparent,
          borderRadius: borderRadius,
        ),
        child: InkWell(
          borderRadius: borderRadius,
          hoverColor: colors.onPrimary.withValues(alpha: 0.06),
          onTap: onTap,
          onSecondaryTapUp: (details) => onSecondaryTap(details.globalPosition),
          child: Stack(
            children: [
              if (selected)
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
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                child: Row(
                  children: [
                    if (isPrivate)
                      Icon(
                        Icons.lock_outline,
                        semanticLabel: 'Private channel',
                        color: markColor,
                        size: 16,
                      )
                    else
                      Text(
                        '#',
                        style: TextStyle(
                          color: markColor,
                          fontSize: 18,
                          fontWeight: selected
                              ? FontWeight.bold
                              : FontWeight.normal,
                        ),
                      ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colors.onPrimary,
                          fontSize: 15,
                          fontWeight: selected || hasUnread
                              ? FontWeight.w600
                              : null,
                        ),
                      ),
                    ),
                    if (hasUnread) ...[
                      const SizedBox(width: 8),
                      Container(
                        key: const Key('sidebar-channel-unread-badge'),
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
                          unreadCount.unreadBadgeText,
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
              ),
            ],
          ),
        ),
      ),
    );
  }
}
