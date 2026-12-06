import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';

/// The Notifications page the rail bell opens, laid out like zedu-fe's: the
/// list on the left and the selected notification on the right.
class NotificationCenterView extends ConsumerWidget {
  const NotificationCenterView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    body: SafeArea(
      child: Row(
        children: [
          AppSidebarRail(
            activeType: null,
            notificationsSelected: true,
            onTypeSelected: (type) {
              ref.read(homeSidebarProvider.notifier).setType(type);
              context.go(AppRouter.home);
            },
          ),
          const Expanded(child: NotificationCenterBody()),
        ],
      ),
    ),
  );
}

/// The list and detail panes. On narrow windows only one shows at a time:
/// the list, or the selected notification with a back button.
class NotificationCenterBody extends ConsumerStatefulWidget {
  const NotificationCenterBody({super.key});

  /// The sidebar's default width (style guide 6.3).
  static const double listWidth = 320;
  static const double twoPaneMinWidth = 720;

  @override
  ConsumerState<NotificationCenterBody> createState() =>
      _NotificationCenterBodyState();
}

class _NotificationCenterBodyState
    extends ConsumerState<NotificationCenterBody> {
  @override
  void initState() {
    super.initState();
    // Opening the page always shows the latest notifications.
    Future.microtask(() {
      if (mounted) ref.read(notificationCenterProvider.notifier).refresh();
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(notificationCenterProvider);
    final selected = state.selected;
    return LayoutBuilder(
      builder: (context, constraints) {
        final list = _NotificationList(state: state);
        final detail = selected == null
            ? const _NothingSelected()
            : _NotificationDetail(notification: selected);
        if (constraints.maxWidth < NotificationCenterBody.twoPaneMinWidth) {
          if (selected == null) return list;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.s8,
                  AppSpacing.s8,
                  AppSpacing.s8,
                  0,
                ),
                child: TextButton.icon(
                  key: const ValueKey('notifications_back'),
                  onPressed: () => ref
                      .read(notificationCenterProvider.notifier)
                      .clearSelection(),
                  icon: const Icon(Icons.arrow_back, size: AppSizes.icon16),
                  label: const Text('All notifications'),
                ),
              ),
              Expanded(child: detail),
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(width: NotificationCenterBody.listWidth, child: list),
            Expanded(child: detail),
          ],
        );
      },
    );
  }
}

class _NotificationList extends ConsumerStatefulWidget {
  const _NotificationList({required this.state});

  final NotificationCenterState state;

  @override
  ConsumerState<_NotificationList> createState() => _NotificationListState();
}

class _NotificationListState extends ConsumerState<_NotificationList> {
  final _controller = ScrollController();

  @override
  void initState() {
    super.initState();
    _controller.addListener(() {
      // After a failed page, wait for Retry instead of retrying on scroll.
      if (_controller.position.extentAfter < 200 &&
          ref.read(notificationCenterProvider).loadMoreError == null) {
        ref.read(notificationCenterProvider.notifier).loadMore();
      }
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final state = widget.state;
    final notifier = ref.read(notificationCenterProvider.notifier);

    Widget body;
    if (state.isLoading && state.items.isEmpty) {
      body = Center(child: CircularProgressIndicator(color: colors.onPrimary));
    } else if (state.error != null && state.items.isEmpty) {
      body = Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.s24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                state.error!,
                textAlign: TextAlign.center,
                style: AppTextStyles.body.copyWith(color: colors.onPrimary),
              ),
              const SizedBox(height: AppSpacing.s12),
              OutlinedButton(
                onPressed: notifier.refresh,
                style: OutlinedButton.styleFrom(
                  foregroundColor: colors.onPrimary,
                  side: BorderSide(
                    color: colors.onPrimary.withValues(alpha: 0.5),
                  ),
                ),
                child: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
    } else if (state.items.isEmpty) {
      body = Center(
        child: Text(
          'No recent notifications',
          style: AppTextStyles.body.copyWith(color: colors.onPrimary),
        ),
      );
    } else {
      body = ListView.separated(
        key: const ValueKey('notifications_list'),
        controller: _controller,
        // One extra row at the end: the spinner while the next page loads,
        // or the error and Retry when it failed.
        itemCount:
            state.items.length +
            (state.isLoadingMore || state.loadMoreError != null ? 1 : 0),
        separatorBuilder: (_, _) => Divider(
          height: 1,
          thickness: 1,
          color: colors.onPrimary.withValues(alpha: 0.15),
        ),
        itemBuilder: (context, index) {
          if (index >= state.items.length && state.loadMoreError != null) {
            return _LoadMoreError(
              message: state.loadMoreError!,
              onRetry: notifier.loadMore,
            );
          }
          if (index >= state.items.length) {
            return Padding(
              padding: const EdgeInsets.all(AppSpacing.s16),
              child: Center(
                child: SizedBox(
                  width: AppSizes.icon20,
                  height: AppSizes.icon20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: colors.onPrimary,
                  ),
                ),
              ),
            );
          }
          final item = state.items[index];
          return _NotificationRow(
            notification: item,
            unread: state.isUnread(item),
            selected: item.id == state.selectedId,
            onTap: () => notifier.select(item),
          );
        },
      );
    }

    return ColoredBox(
      color: colors.sidebar,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Laid out like the sidebar header (style guide 6.3).
          Container(
            height: AppSizes.conversationHeader,
            padding: const EdgeInsets.only(
              left: AppSpacing.s16,
              right: AppSpacing.s12,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Notifications',
                    style: AppTextStyles.titleView.copyWith(
                      color: colors.onPrimary,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Refresh notifications',
                  onPressed: notifier.refresh,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(
                    width: AppSizes.hit28,
                    height: AppSizes.hit28,
                  ),
                  icon: Icon(
                    Icons.refresh,
                    size: AppSizes.icon20,
                    color: colors.onPrimary,
                  ),
                ),
              ],
            ),
          ),
          Divider(
            height: 1,
            thickness: 1,
            color: colors.onPrimary.withValues(alpha: 0.15),
          ),
          Expanded(child: body),
        ],
      ),
    );
  }
}

class _NotificationRow extends StatelessWidget {
  const _NotificationRow({
    required this.notification,
    required this.unread,
    required this.selected,
    required this.onTap,
  });

  final AppNotification notification;
  final bool unread;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final time = notification.sentAt;
    return Material(
      color: selected
          ? colors.onPrimary.withValues(alpha: 0.12)
          : Colors.transparent,
      child: InkWell(
        key: ValueKey('notification_${notification.id}'),
        onTap: onTap,
        hoverColor: colors.onPrimary.withValues(alpha: 0.08),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.s16,
            vertical: AppSpacing.s12,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: AppSizes.avatar36,
                height: AppSizes.avatar36,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    _NotificationAvatar(
                      url: notification.avatarUrl,
                      size: AppSizes.avatar36,
                      onAccent: true,
                    ),
                    if (unread)
                      Positioned(
                        top: -3,
                        right: -3,
                        child: Container(
                          key: ValueKey('unread_${notification.id}'),
                          // 8 px dot inside a 2 px ring, as the presence dot.
                          width: 12,
                          height: 12,
                          decoration: BoxDecoration(
                            color: colors.error,
                            shape: BoxShape.circle,
                            border: Border.all(color: colors.sidebar, width: 2),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.s8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            notification.title.isEmpty
                                ? 'Notification'
                                : notification.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyles.bodyStrong.copyWith(
                              color: colors.onPrimary,
                            ),
                          ),
                        ),
                        if (time != null) ...[
                          const SizedBox(width: AppSpacing.s8),
                          Text(
                            formatNotificationTime(context, time),
                            style: AppTextStyles.secondary.copyWith(
                              color: colors.onPrimary.withValues(alpha: 0.7),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: AppSpacing.s2),
                    Text(
                      notification.message,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.body.copyWith(
                        color: colors.onPrimary.withValues(alpha: 0.7),
                      ),
                    ),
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

/// The last row when loading the next page failed: why, and a Retry.
class _LoadMoreError extends StatelessWidget {
  const _LoadMoreError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Padding(
      key: const ValueKey('notifications_load_more_error'),
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.s16,
        AppSpacing.s12,
        AppSpacing.s8,
        AppSpacing.s12,
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              message,
              style: AppTextStyles.secondary.copyWith(color: colors.onPrimary),
            ),
          ),
          TextButton(
            onPressed: onRetry,
            style: TextButton.styleFrom(foregroundColor: colors.onPrimary),
            child: const Text('Retry'),
          ),
        ],
      ),
    );
  }
}

class _NotificationAvatar extends StatelessWidget {
  const _NotificationAvatar({
    required this.url,
    required this.size,
    this.onAccent = false,
  });

  final String url;
  final double size;
  final bool onAccent;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final fallback = Container(
      color: onAccent ? colors.primary : colors.primaryBg,
      alignment: Alignment.center,
      child: Icon(
        Icons.notifications_none_outlined,
        size: size / 2,
        color: onAccent ? colors.onPrimary : colors.primary,
      ),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppRadii.avatar(size)),
      child: SizedBox(
        width: size,
        height: size,
        child: url.trim().isEmpty
            ? fallback
            : Image.network(
                url,
                fit: BoxFit.cover,
                alignment: Alignment.topCenter,
                errorBuilder: (_, _, _) => fallback,
              ),
      ),
    );
  }
}

class _NothingSelected extends StatelessWidget {
  const _NothingSelected();

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return ColoredBox(
      color: colors.background,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Empty-state illustrations are at most 80 px (style guide 6.11).
            Container(
              width: 80,
              height: 80,
              decoration: BoxDecoration(
                color: colors.primaryBg,
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.chat_bubble_outline,
                size: 40,
                color: colors.primary,
              ),
            ),
            const SizedBox(height: AppSpacing.s16),
            Text(
              'Select a notification',
              style: AppTextStyles.titleDialog.copyWith(
                color: colors.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NotificationDetail extends ConsumerWidget {
  const _NotificationDetail({required this.notification});

  final AppNotification notification;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final sentAt = notification.sentAt;
    final channelName = notification.channelName;
    return ColoredBox(
      color: colors.background,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.s20,
              vertical: AppSpacing.s12,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Notification',
                  style: AppTextStyles.titleView.copyWith(
                    color: colors.textPrimary,
                  ),
                ),
                if (sentAt != null)
                  Text(
                    formatNotificationDate(context, sentAt),
                    style: AppTextStyles.secondary.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
              ],
            ),
          ),
          Divider(height: 1, thickness: 1, color: colors.divider),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(AppSpacing.s20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        notification.isDirect ? Icons.lock_outline : Icons.tag,
                        size: AppSizes.icon16,
                        color: colors.textSecondary,
                      ),
                      const SizedBox(width: AppSpacing.s4),
                      Text(
                        notification.typeLabel,
                        style: AppTextStyles.secondaryStrong.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                      if (channelName.isNotEmpty) ...[
                        Text(
                          '  ·  ',
                          style: AppTextStyles.secondary.copyWith(
                            color: colors.textHint,
                          ),
                        ),
                        Flexible(
                          child: Text(
                            channelName,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyles.secondary.copyWith(
                              color: colors.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: AppSpacing.s16),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _NotificationAvatar(
                        url: notification.avatarUrl,
                        size: AppSizes.avatar36,
                      ),
                      const SizedBox(width: AppSpacing.s8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    notification.displaySender,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTextStyles.bodyStrong.copyWith(
                                      color: colors.textPrimary,
                                    ),
                                  ),
                                ),
                                if (sentAt != null) ...[
                                  const SizedBox(width: AppSpacing.s8),
                                  Text(
                                    formatNotificationTime(context, sentAt),
                                    style: AppTextStyles.meta.copyWith(
                                      color: colors.textSecondary.withValues(
                                        alpha: 0.7,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: AppSpacing.s2),
                            SelectableText(
                              notification.message,
                              style: AppTextStyles.body.copyWith(
                                color: colors.textPrimary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          Divider(height: 1, thickness: 1, color: colors.divider),
          Padding(
            padding: const EdgeInsets.all(AppSpacing.s20),
            child: Row(
              children: [
                Container(
                  width: AppSizes.avatar36,
                  height: AppSizes.avatar36,
                  decoration: BoxDecoration(
                    color: colors.primaryBg,
                    borderRadius: BorderRadius.circular(AppRadii.r8),
                  ),
                  child: Icon(
                    Icons.chat_bubble_outline,
                    size: AppSizes.icon20,
                    color: colors.primary,
                  ),
                ),
                const SizedBox(width: AppSpacing.s12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        channelName.isNotEmpty
                            ? channelName
                            : notification.displaySender,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.bodyStrong.copyWith(
                          color: colors.textPrimary,
                        ),
                      ),
                      Text(
                        notification.isDirect
                            ? 'Reply in your direct message conversation.'
                            : 'View this message in its channel.',
                        style: AppTextStyles.secondary.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacing.s12),
                if (notification.canOpen)
                  FilledButton.icon(
                    key: const ValueKey('notification_open_conversation'),
                    onPressed: () => openNotificationConversation(
                      context,
                      ref,
                      notification,
                    ),
                    style: FilledButton.styleFrom(
                      backgroundColor: colors.primary,
                      foregroundColor: colors.onPrimary,
                      fixedSize: const Size.fromHeight(AppSizes.hit36),
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.s16,
                      ),
                      textStyle: AppTextStyles.bodyStrong,
                    ),
                    iconAlignment: IconAlignment.end,
                    icon: const Icon(
                      Icons.arrow_forward,
                      size: AppSizes.icon16,
                    ),
                    label: const Text('Open conversation'),
                  )
                else
                  Text(
                    notification.status.isEmpty
                        ? 'No action available'
                        : notification.status,
                    style: AppTextStyles.secondary.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Opens the DM, group DM or channel [notification] came from on the Home
/// page, the way Later's "Open conversation" does.
void openNotificationConversation(
  BuildContext context,
  WidgetRef ref,
  AppNotification notification,
) {
  final activeChat = ref.read(activeChatProvider.notifier);
  final sidebar = ref.read(homeSidebarProvider.notifier);
  if (notification.isDirect) {
    final conversations =
        ref.read(dmListProvider).value ?? const <DmConversation>[];
    final matching = conversations.where(
      (c) => c.channelId == notification.channelId,
    );
    final known = matching.isNotEmpty ? matching.first : null;
    final isGroup =
        notification.kind == AppNotificationKind.groupDirectMessage ||
        (known?.isGroupConversation ?? false);
    final participantId = known?.participantId ?? notification.participantId;
    if (!isGroup && participantId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Conversation unavailable. Refresh your DM list.'),
        ),
      );
      return;
    }
    // Home shows a DM from selectedDmProvider, so the conversation itself
    // must be selected. A DM not loaded in the list yet is opened from what
    // the notification carries, as a desktop notification click does.
    final conversation =
        known ??
        DmConversation(
          channelId: notification.channelId,
          username: isGroup && notification.channelName.isNotEmpty
              ? notification.channelName
              : notification.displaySender,
          participantId: participantId,
          avatarUrl: notification.avatarUrl.isEmpty
              ? null
              : notification.avatarUrl,
          channelType: isGroup ? 'group_dm' : 'dm',
          previewMessage: notification.message,
          unreadCount: 0,
        );
    sidebar.setType(HomeSidebarType.dms);
    if (isGroup) {
      activeChat.selectGroupDm(notification.channelId);
    } else {
      activeChat.selectDirectMessage(participantId);
    }
    ref.read(selectedDmProvider.notifier).select(conversation);
  } else {
    sidebar.setType(HomeSidebarType.home);
    activeChat.selectChannel(
      notification.channelName,
      channelId: notification.channelId,
    );
  }
  context.go(AppRouter.home);
}

/// "5:31 PM", in the app's locale.
String formatNotificationTime(BuildContext context, DateTime time) =>
    MaterialLocalizations.of(
      context,
    ).formatTimeOfDay(TimeOfDay.fromDateTime(time.toLocal()));

const _weekdays = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];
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

/// "Thursday, Nov 26 · 5:31 PM", as zedu-fe's detail header.
String formatNotificationDate(BuildContext context, DateTime time) {
  final local = time.toLocal();
  return '${_weekdays[local.weekday - 1]}, ${_months[local.month - 1]} '
      '${local.day} · ${formatNotificationTime(context, local)}';
}
