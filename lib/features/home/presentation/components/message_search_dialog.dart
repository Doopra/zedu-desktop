import 'dart:async';

import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';

/// A channel the In filter can pick.
class MessageSearchChannelOption {
  const MessageSearchChannelOption({required this.id, required this.name});

  final String id;
  final String name;
}

/// Search every message in the workspace (#2825), narrowed by who sent it
/// (From), where (In) and when (Date). Opened from the top bar's
/// "Search messages..." box. Picking a result opens its channel.
class MessageSearchDialog extends ConsumerStatefulWidget {
  const MessageSearchDialog({
    super.key,
    required this.people,
    required this.channels,
    this.onOpenResult,
    this.conversations = const [],
    this.debounce = const Duration(milliseconds: 300),
  });

  /// The names the From filter offers.
  final List<String> people;

  /// The channels the In filter offers.
  final List<MessageSearchChannelOption> channels;

  /// Called with the picked result, after the dialog closes.
  final ValueChanged<SearchResultModel>? onOpenResult;
  final List<DmConversation> conversations;

  /// How long typing pauses before a search runs.
  final Duration debounce;

  @override
  ConsumerState<MessageSearchDialog> createState() =>
      _MessageSearchDialogState();
}

class _MessageSearchDialogState extends ConsumerState<MessageSearchDialog> {
  final _controller = TextEditingController();
  Timer? _debounceTimer;

  @override
  void dispose() {
    _debounceTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  MessageSearchNotifier get _notifier =>
      ref.read(messageSearchProvider.notifier);

  void _onChanged(String value) {
    _debounceTimer?.cancel();
    _debounceTimer = Timer(widget.debounce, () => _notifier.setText(value));
  }

  void _open(SearchResultModel result) {
    Navigator.of(context).pop(result);
    widget.onOpenResult?.call(result);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final state = ref.watch(messageSearchProvider);
    final filters = state.filters;

    return Dialog(
      alignment: Alignment.topCenter,
      insetPadding: const EdgeInsets.only(top: 64, left: 24, right: 24),
      backgroundColor: colors.background,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640, maxHeight: 560),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: TextField(
                key: const Key('message-search-field'),
                controller: _controller,
                autofocus: true,
                onChanged: _onChanged,
                onSubmitted: _notifier.setText,
                style: TextStyle(color: colors.textPrimary, fontSize: 15),
                decoration: InputDecoration(
                  hintText: 'Search messages',
                  hintStyle: TextStyle(color: colors.textHint),
                  prefixIcon: Icon(Icons.search, color: colors.textSecondary),
                  isDense: true,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: BorderSide(color: colors.borderOutline),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  _FilterMenu<String?>(
                    key: const Key('message-search-from'),
                    label: filters.hasFrom ? 'From: ${filters.from}' : 'From',
                    icon: Icons.person_outline,
                    active: filters.hasFrom,
                    emptyText: 'No people to pick from',
                    options: [
                      const _Option(null, 'Anyone'),
                      for (final name in widget.people) _Option(name, name),
                    ],
                    onSelected: (value) =>
                        _notifier.setFilters(filters.withFrom(value)),
                  ),
                  _FilterMenu<String?>(
                    key: const Key('message-search-in'),
                    label: filters.hasChannel
                        ? 'In: #${filters.channel}'
                        : 'In',
                    icon: Icons.tag,
                    active: filters.hasChannel,
                    emptyText: 'No channels to pick from',
                    options: [
                      const _Option(null, 'Any channel'),
                      for (final channel in widget.channels)
                        _Option(channel.name, '#${channel.name}'),
                    ],
                    onSelected: (value) =>
                        _notifier.setFilters(filters.withChannel(value)),
                  ),
                  _FilterMenu<MessageSearchDate>(
                    key: const Key('message-search-date'),
                    label: filters.hasDate ? filters.date.label : 'Date',
                    icon: Icons.calendar_today_outlined,
                    active: filters.hasDate,
                    emptyText: '',
                    options: [
                      for (final date in MessageSearchDate.values)
                        _Option(date, date.label),
                    ],
                    onSelected: (value) =>
                        _notifier.setFilters(filters.withDate(value)),
                  ),
                  if (filters.activeCount > 0)
                    TextButton(
                      key: const Key('message-search-clear'),
                      onPressed: _notifier.clearFilters,
                      child: Text(
                        filters.activeCount == 1
                            ? 'Clear filter'
                            : 'Clear ${filters.activeCount} filters',
                      ),
                    ),
                ],
              ),
            ),
            Divider(height: 1, color: colors.divider),
            Flexible(
              child: _Results(
                state: state,
                onOpen: _open,
                channels: widget.channels,
                conversations: widget.conversations,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Option<T> {
  const _Option(this.value, this.label);

  final T value;
  final String label;
}

/// One filter chip that opens a menu of choices.
class _FilterMenu<T> extends StatelessWidget {
  const _FilterMenu({
    super.key,
    required this.label,
    required this.icon,
    required this.active,
    required this.options,
    required this.onSelected,
    required this.emptyText,
  });

  final String label;
  final IconData icon;
  final bool active;
  final List<_Option<T>> options;
  final ValueChanged<T> onSelected;
  final String emptyText;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final foreground = active ? colors.primary : colors.textSecondary;
    return PopupMenuButton<int>(
      tooltip: label,
      onSelected: (index) => onSelected(options[index].value),
      itemBuilder: (context) => [
        for (var i = 0; i < options.length; i++)
          PopupMenuItem<int>(value: i, child: Text(options[i].label)),
        if (options.length <= 1 && emptyText.isNotEmpty)
          PopupMenuItem<int>(enabled: false, child: Text(emptyText)),
      ],
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: active ? colors.primaryBg : null,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: active ? colors.primary : colors.borderOutline,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: foreground),
            const SizedBox(width: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 180),
              child: Text(
                label,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  color: foreground,
                  fontWeight: active ? FontWeight.w600 : FontWeight.normal,
                ),
              ),
            ),
            Icon(Icons.arrow_drop_down, size: 18, color: foreground),
          ],
        ),
      ),
    );
  }
}

class _Results extends ConsumerWidget {
  const _Results({
    required this.state,
    required this.onOpen,
    required this.channels,
    required this.conversations,
  });

  final List<MessageSearchChannelOption> channels;
  final List<DmConversation> conversations;

  final MessageSearchState state;
  final ValueChanged<SearchResultModel> onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;

    Widget message(String text, {Widget? action}) => Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(color: colors.textSecondary),
          ),
          if (action != null) ...[const SizedBox(height: 8), action],
        ],
      ),
    );

    if (!state.canSearch) {
      return message('Type to search, or pick From, In or Date to narrow it.');
    }
    return state.results.when(
      loading: () => const Padding(
        padding: EdgeInsets.all(32),
        child: Center(child: CircularProgressIndicator()),
      ),
      error: (_, _) => message(
        "Couldn't search messages.",
        action: TextButton(
          onPressed: () => ref.read(messageSearchProvider.notifier).search(),
          child: const Text('Try again'),
        ),
      ),
      data: (results) {
        if (results.isEmpty) {
          return message(
            state.filters.activeCount > 0
                ? 'No messages match. Try removing a filter.'
                : 'No messages match.',
          );
        }
        final notifier = ref.read(messageSearchProvider.notifier);
        final showMore = state.hasMore || state.loadMoreFailed;
        return NotificationListener<ScrollNotification>(
          // Fetch the next page as the list nears its end.
          onNotification: (notification) {
            if (notification.metrics.extentAfter < 200 &&
                !state.loadMoreFailed) {
              notifier.loadMore();
            }
            return false;
          },
          child: ListView.separated(
            key: const Key('message-search-results'),
            shrinkWrap: true,
            padding: const EdgeInsets.symmetric(vertical: 4),
            itemCount: results.length + (showMore ? 1 : 0),
            separatorBuilder: (_, _) =>
                Divider(height: 1, color: colors.divider),
            itemBuilder: (context, index) {
              if (index < results.length) {
                final result = results[index];
                final channel = channels
                    .where((item) => item.id == result.channelId)
                    .firstOrNull;
                final dm = conversations
                    .where((item) => item.channelId == result.channelId)
                    .firstOrNull;
                final type = result.channelType?.toLowerCase() ?? '';
                final isGroup = (dm?.channelType.toLowerCase() ?? type)
                    .contains('group');
                final isChannel =
                    channel != null ||
                    (dm == null &&
                        !isGroup &&
                        !type.contains('dm') &&
                        !type.contains('direct') &&
                        (type.isNotEmpty || result.channelName.isNotEmpty));
                final name =
                    channel?.name ?? dm?.username ?? result.channelName;
                final (icon, source) = isChannel
                    ? (Icons.tag, name.isEmpty ? 'Channel' : 'in #$name')
                    : isGroup
                    ? (
                        Icons.group_outlined,
                        name.isEmpty ? 'Group DM' : 'Group DM · $name',
                      )
                    : (
                        Icons.chat_bubble_outline,
                        name.isEmpty ? 'Direct message' : 'DM · $name',
                      );
                return _ResultTile(
                  result: result,
                  onTap: onOpen,
                  source: source,
                  sourceIcon: icon,
                );
              }
              return Padding(
                padding: const EdgeInsets.all(8),
                child: Center(
                  child: state.isLoadingMore
                      ? const SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : TextButton(
                          key: const Key('message-search-load-more'),
                          onPressed: notifier.loadMore,
                          child: Text(
                            state.loadMoreFailed
                                ? "Couldn't load more. Try again"
                                : 'Load more',
                          ),
                        ),
                ),
              );
            },
          ),
        );
      },
    );
  }
}

class _ResultTile extends StatelessWidget {
  const _ResultTile({
    required this.result,
    required this.onTap,
    required this.source,
    required this.sourceIcon,
  });

  final String source;
  final IconData sourceIcon;

  final SearchResultModel result;
  final ValueChanged<SearchResultModel> onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final when = result.createdAt == null
        ? ''
        : _formatWhen(result.createdAt!.toLocal());
    final meta = when.isEmpty ? source : '$source · $when';

    return InkWell(
      onTap: () => onTap(result),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Flexible(
                  child: Text(
                    result.senderName.isEmpty ? 'Someone' : result.senderName,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: colors.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Icon(sourceIcon, size: 14, color: colors.textSecondary),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    meta,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: colors.textSecondary),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              result.content,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: colors.textPrimary),
            ),
          ],
        ),
      ),
    );
  }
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

String _formatWhen(DateTime time) {
  final hour = time.hour.toString().padLeft(2, '0');
  final minute = time.minute.toString().padLeft(2, '0');
  return '${time.day} ${_months[time.month - 1]} ${time.year}, $hour:$minute';
}

/// Opens [MessageSearchDialog] with the workspace's people and channels for
/// its From and In filters (#2825). A picked channel result opens that
/// channel or conversation and jumps to the matched message.
Future<void> showMessageSearch(BuildContext context) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final org = container.read(currentOrgIdProvider);
  final result = await showDialog<SearchResultModel>(
    context: context,
    builder: (_) => const _MessageSearchLoader(),
  );
  if (result == null ||
      !context.mounted ||
      container.read(currentOrgIdProvider) != org) {
    return;
  }

  final channel = container
      .read(channelProvider)
      .value
      ?.where((channel) => channel.id == result.channelId)
      .firstOrNull;
  if (channel != null) {
    container
        .read(activeChatProvider.notifier)
        .selectChannel(channel.name, channelId: channel.id);
    container.read(homeSidebarProvider.notifier).setType(HomeSidebarType.home);
    container
        .read(messageSearchTargetProvider.notifier)
        .open(result.channelId, result.id);
    return;
  }

  DmConversation? conversation;
  try {
    final list = container.read(dmListProvider.notifier);
    var conversations = await container.read(dmListProvider.future);
    for (var page = 0; page < 50; page++) {
      if (!context.mounted || container.read(currentOrgIdProvider) != org) {
        return;
      }
      conversation = conversations
          .where((dm) => dm.channelId == result.channelId)
          .firstOrNull;
      if (conversation != null || !list.hasMore) break;
      await list.loadMore();
      if (!context.mounted || container.read(currentOrgIdProvider) != org) {
        return;
      }
      final next = container.read(dmListProvider).value;
      if (next == null ||
          list.loadMoreFailed ||
          identical(next, conversations)) {
        break;
      }
      conversations = next;
    }
  } catch (_) {
    // The conversation list can fail to load or the user may lose access.
  }
  if (!context.mounted || container.read(currentOrgIdProvider) != org) return;
  if (conversation == null) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text("Couldn't open that conversation.")),
    );
    return;
  }
  container.read(selectedDmProvider.notifier).select(conversation);
  container.read(homeSidebarProvider.notifier).setType(HomeSidebarType.dms);
  container
      .read(messageSearchTargetProvider.notifier)
      .open(result.channelId, result.id);
}

class _MessageSearchLoader extends ConsumerWidget {
  const _MessageSearchLoader();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final channels = ref.watch(channelProvider).value ?? const <Channel>[];
    final members =
        ref.watch(peopleListProvider('')).value?.members ?? const <OrgMember>[];
    final people = <String>{
      for (final member in members)
        if (!member.deactivated && member.name.trim().isNotEmpty)
          member.name.trim(),
    }.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));

    return MessageSearchDialog(
      people: people,
      channels: [
        for (final channel in channels)
          if (!channel.archived)
            MessageSearchChannelOption(id: channel.id, name: channel.name),
      ],
      conversations: ref.watch(dmListProvider).value ?? const [],
    );
  }
}
