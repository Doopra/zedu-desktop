import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';

class AppSidebarRail extends ConsumerStatefulWidget {
  const AppSidebarRail({
    super.key,
    required this.activeType,
    this.onTypeSelected,
    this.settingsSelected = false,
    this.notificationsSelected = false,
  });

  static const double width = 70;

  final HomeSidebarType? activeType;
  final ValueChanged<HomeSidebarType>? onTypeSelected;
  final bool settingsSelected;

  /// Whether the Notifications page is open (its bell is highlighted).
  final bool notificationsSelected;

  @override
  ConsumerState<AppSidebarRail> createState() => _AppSidebarRailState();
}

class _AppSidebarRailState extends ConsumerState<AppSidebarRail> {
  // Held in state so a rebuild keeps the icons the pop-outs anchor to mounted.
  final _dmsTargetKey = GlobalKey();
  final _peopleTargetKey = GlobalKey();

  HomeSidebarType? get activeType => widget.activeType;
  ValueChanged<HomeSidebarType>? get onTypeSelected => widget.onTypeSelected;
  bool get settingsSelected => widget.settingsSelected;

  @override
  Widget build(BuildContext context) {
    final dmsTargetKey = _dmsTargetKey;
    final peopleTargetKey = _peopleTargetKey;

    void select(HomeSidebarType type) {
      if (onTypeSelected != null) {
        onTypeSelected!(type);
        return;
      }
      ref.read(homeSidebarProvider.notifier).setType(type);
    }

    return SidebarPopoutHost(
      dmsTargetKey: dmsTargetKey,
      peopleTargetKey: peopleTargetKey,
      onTypeSelected: select,
      child: _buildRail(context, ref, dmsTargetKey, peopleTargetKey, select),
    );
  }

  Widget _buildRail(
    BuildContext context,
    WidgetRef ref,
    GlobalKey dmsTargetKey,
    GlobalKey peopleTargetKey,
    ValueChanged<HomeSidebarType> select,
  ) {
    final colors = context.colors;
    final conversations = ref.watch(
      dmListProvider.select((state) => state.value ?? const <DmConversation>[]),
    );
    final deletedConversationIds = ref.watch(
      dmConversationActionsProvider.select((state) => state.deletedIds),
    );
    final unreadDms = conversations.where(
      (conversation) =>
          conversation.unreadCount > 0 &&
          !deletedConversationIds.contains(conversation.channelId),
    );
    final hasUnreadDms = unreadDms.isNotEmpty;
    // Slack counts the conversations with something unread.
    final unreadDmCount = unreadDms.length;
    final unreadNotifications = ref.watch(unreadNotificationCountProvider);
    return Container(
      width: AppSidebarRail.width,
      decoration: BoxDecoration(
        color: colors.sidebar,
        border: Border(
          right: BorderSide(color: colors.onPrimary.withValues(alpha: 0.1)),
        ),
      ),
      child: Column(
        children: [
          // The nav items scroll when the window is too short for the
          // whole rail, so the bottom icons stay pinned and nothing
          // overflows.
          Expanded(
            child: SingleChildScrollView(
              child: Column(
                children: [
                  // Slack's measurements: the first tile 13 px below the
                  // rail's top (6 + the item's 7 px padding).
                  const SizedBox(height: 6),
                  _RailNavItem(
                    icon: Icons.home_filled,
                    label: 'Home',
                    isActive: activeType == HomeSidebarType.home,
                    onTap: () => select(HomeSidebarType.home),
                  ),
                  _RailNavItem(
                    icon: Icons.chat_bubble_outline,
                    label: 'DMs',
                    badge: unreadDmCount,
                    popoutType: HomeSidebarType.dms,
                    positionKey: dmsTargetKey,
                    isActive: activeType == HomeSidebarType.dms,
                    onTap: () => select(HomeSidebarType.dms),
                  ),
                  _RailNavItem(
                    icon: Icons.people_outline,
                    label: 'People',
                    popoutType: HomeSidebarType.people,
                    positionKey: peopleTargetKey,
                    isActive: activeType == HomeSidebarType.people,
                    onTap: () => select(HomeSidebarType.people),
                  ),
                  _RailNavItem(
                    icon: Icons.forum_outlined,
                    label: 'Threads',
                    isActive: activeType == HomeSidebarType.threads,
                    onTap: () => select(HomeSidebarType.threads),
                  ),
                  _RailNavItem(
                    icon: Icons.bookmark_border,
                    label: 'Later',
                    isActive: activeType == HomeSidebarType.later,
                    onTap: () => select(HomeSidebarType.later),
                  ),
                  _RailNavItem(
                    icon: Icons.folder_open_outlined,
                    label: 'Files',
                    isActive: activeType == HomeSidebarType.files,
                    onTap: () => select(HomeSidebarType.files),
                  ),
                  _BuzzRailItem(
                    isActive: activeType == HomeSidebarType.buzz,
                    onTap: () => select(HomeSidebarType.buzz),
                  ),
                  _RailNavItem(
                    icon: Icons.apartment_outlined,
                    label: 'Office',
                    isActive: activeType == HomeSidebarType.office,
                    onTap: () {
                      if (OfficeView.isSupported) {
                        select(HomeSidebarType.office);
                        return;
                      }
                      // No embedded WebView here; the browser signs in to Office
                      // the web way.
                      launchUrl(
                        Uri.parse(kOfficeUrl),
                        mode: LaunchMode.externalApplication,
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
          // Keeps the last nav label clear of the bottom group.
          const SizedBox(height: AppSpacing.s8),
          // Mark's hover preview stays; a click (and the preview's View all)
          // opens the full Notifications page, as on zedu-fe (Ziki #33700).
          NotificationBellButton(
            hasUnread: hasUnreadDms || unreadNotifications > 0,
            selected: widget.notificationsSelected,
            onViewAll: () => context.go(AppRouter.notifications),
          ),
          _RailBottomIcon(
            icon: Icons.settings_outlined,
            selected: settingsSelected,
            tooltip: 'Settings',
            onTap: () {
              context.go(AppRouter.profile);
            },
          ),
          const Padding(
            // Slack's measurements: the avatar 20 px above the bottom.
            padding: EdgeInsets.only(
              bottom: AppSpacing.s20,
              top: AppSpacing.s8,
            ),
            child: UserMenuButton(),
          ),
        ],
      ),
    );
  }
}

class _BuzzRailItem extends ConsumerWidget {
  const _BuzzRailItem({required this.isActive, required this.onTap});

  final bool isActive;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final call = ref.watch(activeCallProvider).state;
    final tooltip = call.lastCallAt == null
        ? 'Buzz'
        : 'Last Buzz: ${_formatDateTime(call.lastCallAt!)}';

    return Tooltip(
      message: tooltip,
      waitDuration: const Duration(milliseconds: 350),
      child: _RailNavItem(
        icon: Icons.phone_outlined,
        label: 'Buzz',
        isActive: isActive,
        onTap: onTap,
      ),
    );
  }

  String _formatDateTime(DateTime value) {
    final local = value.toLocal();
    final hour = local.hour > 12
        ? local.hour - 12
        : (local.hour == 0 ? 12 : local.hour);
    final minute = local.minute.toString().padLeft(2, '0');
    final period = local.hour >= 12 ? 'PM' : 'AM';
    return '${local.day}/${local.month}/${local.year} $hour:$minute $period';
  }
}

class _RailNavItem extends StatefulWidget {
  const _RailNavItem({
    required this.icon,
    required this.label,
    this.popoutType,
    this.isActive = false,
    this.positionKey,
    this.onTap,
    this.badge = 0,
  });

  final IconData icon;
  final String label;

  /// An unread count on the tile's top-right corner, as on Slack's rail.
  final int badge;
  final HomeSidebarType? popoutType;
  final bool isActive;
  final GlobalKey? positionKey;
  final VoidCallback? onTap;

  @override
  State<_RailNavItem> createState() => _RailNavItemState();
}

class _RailNavItemState extends State<_RailNavItem> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final popouts = widget.popoutType == null
        ? null
        : SidebarPopoutHost.of(context);

    return SizedBox(
      width: double.infinity,
      child: InkWell(
        onTap: widget.onTap,
        onHover: popouts == null
            ? null
            : (hovered) => popouts.onRailHover(widget.popoutType!, hovered),
        child: Padding(
          // 7 + 36 tile + 4 + 14 label + 7 = the guide's 68 px pitch.
          padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 2),
          child: Column(
            children: [
              MouseRegion(
                onEnter: (_) => setState(() => _hovered = true),
                onExit: (_) => setState(() => _hovered = false),
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Container(
                      key: widget.positionKey,
                      width: AppSizes.hit36,
                      height: AppSizes.hit36,
                      decoration: BoxDecoration(
                        color: widget.isActive
                            ? colors.onPrimary.withValues(alpha: 0.2)
                            : _hovered
                            ? colors.onPrimary.withValues(alpha: 0.1)
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(AppRadii.r6),
                      ),
                      child: Icon(
                        widget.icon,
                        color: colors.onPrimary,
                        size: AppSizes.icon20,
                      ),
                    ),
                    if (widget.badge > 0)
                      // Slack's measurements: the badge overhangs the
                      // tile's top-right corner by 6 px.
                      Positioned(
                        top: -6,
                        right: -6,
                        child: Container(
                          key: Key('rail_badge_${widget.label}'),
                          height: AppSizes.badge,
                          constraints: const BoxConstraints(
                            minWidth: AppSizes.badge,
                          ),
                          padding: const EdgeInsets.symmetric(horizontal: 5),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: colors.accent,
                            borderRadius: BorderRadius.circular(
                              AppSizes.badge / 2,
                            ),
                            border: Border.all(color: colors.sidebar, width: 2),
                          ),
                          child: Text(
                            widget.badge.unreadBadgeText,
                            style: AppTextStyles.badge.copyWith(
                              color: colors.textPrimary,
                              fontSize: 10,
                              height: 1,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.s4),
              Text(
                widget.label,
                style: AppTextStyles.rail.copyWith(
                  color: colors.onPrimary.withValues(
                    alpha: widget.isActive ? 1 : 0.8,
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

class _RailBottomIcon extends StatelessWidget {
  const _RailBottomIcon({
    required this.icon,
    this.selected = false,
    this.tooltip,
    this.onTap,
  });

  final IconData icon;
  final bool selected;
  final String? tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    final button = InkWell(
      onTap: onTap,
      customBorder: const CircleBorder(),
      child: Padding(
        // Slack's rail: 36 px circles on a 52 px pitch.
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.s8),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Container(
              width: AppSizes.hit36,
              height: AppSizes.hit36,
              decoration: BoxDecoration(
                color: colors.onPrimary.withValues(alpha: selected ? 0.2 : 0.1),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: colors.onPrimary, size: AppSizes.icon20),
            ),
          ],
        ),
      ),
    );

    if (tooltip == null) return button;
    return Tooltip(
      message: tooltip!,
      waitDuration: const Duration(milliseconds: 350),
      child: button,
    );
  }
}
