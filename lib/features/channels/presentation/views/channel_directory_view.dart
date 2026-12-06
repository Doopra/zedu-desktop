import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';

class ChannelDirectoryView extends ConsumerStatefulWidget {
  const ChannelDirectoryView({super.key});

  @override
  ConsumerState<ChannelDirectoryView> createState() =>
      _ChannelDirectoryViewState();
}

/// The channels whose name or description contains [query], ignoring case
/// and any spaces around the query, so a pasted " general " still finds
/// #general. An empty or blank query keeps every channel.
@visibleForTesting
List<Channel> filterChannels(List<Channel> channels, String query) {
  final needle = query.trim().toLowerCase();
  if (needle.isEmpty) return channels;
  return channels
      .where(
        (c) =>
            c.name.toLowerCase().contains(needle) ||
            c.description.toLowerCase().contains(needle),
      )
      .toList();
}

class _ChannelDirectoryViewState extends ConsumerState<ChannelDirectoryView> {
  final _searchController = TextEditingController();
  String _searchQuery = '';
  bool _showArchived = false;

  /// An unjoined channel opened for inspection. Selecting it never joins.
  Channel? _previewChannel;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  /// Opens the same create-channel dialog the sidebar's "Add channel" action
  /// uses (home_view.dart `_AddChannelButton`), so the directory offers a way
  /// to create the channel a search could not find. On success
  /// `ChannelNotifier.createChannel` inserts the new channel into the state
  /// this view watches, so the list updates without an extra reload.
  void _openCreateChannel() {
    showDialog<void>(
      context: context,
      builder: (_) => const CreateChannelModal(),
    );
  }

  /// Opens [channel] in the chat pane without changing membership.
  void _viewChannel(Channel channel) {
    setState(() => _previewChannel = null);
    ref
        .read(activeChatProvider.notifier)
        .selectChannel(channel.name, channelId: channel.id);
  }

  /// Joins only when the user presses Join, then opens the conversation.
  Future<void> _joinChannel(Channel channel) async {
    final workspaceId = ref.read(currentOrgIdProvider);
    final result = await ref
        .read(channelProvider.notifier)
        .joinChannel(channel.id);
    if (result is Success<void> &&
        mounted &&
        ref.read(currentOrgIdProvider) == workspaceId) {
      _viewChannel(channel);
    }
  }

  @override
  Widget build(BuildContext context) {
    final workspaceId = ref.watch(currentOrgIdProvider);
    ref.listen(currentOrgIdProvider, (_, _) {
      setState(() => _previewChannel = null);
    });
    final channelState = ref.watch(channelProvider);
    final colors = context.colors;
    final textTheme = context.textTheme;

    final channels = (channelState.value ?? const <Channel>[])
        .where(
          // Drops a list left over from the workspace being switched away
          // from; with no workspace picked yet there is nothing to compare.
          (channel) =>
              workspaceId.isEmpty ||
              channel.organisationId.isEmpty ||
              channel.organisationId == workspaceId,
        )
        .toList();
    final preview = channels
        .where(
          (channel) =>
              channel.id == _previewChannel?.id &&
              !channel.hasAccess &&
              !channel.archived,
        )
        .firstOrNull;
    final filteredChannels = filterChannels(channels, _searchQuery);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.all(24.0),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Channel Directory',
                  style: textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: colors.textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 16),
              OutlinedButton.icon(
                onPressed: _openCreateChannel,
                icon: const Icon(Icons.add, size: 18),
                label: const Text('New channel'),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24.0),
          child: TextField(
            controller: _searchController,
            onChanged: (val) => setState(() {
              _searchQuery = val.trim();
              _previewChannel = null;
            }),
            decoration: InputDecoration(
              hintText: 'Search channels',
              prefixIcon: Icon(Icons.search, color: colors.textHint),
              suffixIcon: _searchQuery.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Clear search',
                      icon: const Icon(Icons.close, size: 18),
                      onPressed: () {
                        _searchController.clear();
                        setState(() => _searchQuery = '');
                      },
                    ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: BorderSide(color: colors.divider),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: BorderSide(color: colors.divider),
              ),
            ),
            style: textTheme.bodyMedium?.copyWith(color: colors.textPrimary),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
          child: Wrap(
            spacing: 8,
            children: [
              ChoiceChip(
                label: const Text('Channels'),
                selected: !_showArchived,
                onSelected: (_) => setState(() {
                  _showArchived = false;
                  _previewChannel = null;
                }),
              ),
              ChoiceChip(
                label: const Text('Archived'),
                selected: _showArchived,
                onSelected: (_) => setState(() {
                  _showArchived = true;
                  _previewChannel = null;
                }),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Expanded(
          child: preview != null
              ? _buildChannelPreview(preview, colors, textTheme)
              : _showArchived
              ? ArchivedChannelList(searchQuery: _searchQuery)
              : channelState.isLoading
              ? const Center(child: CircularProgressIndicator())
              : channelState.hasError && !channelState.hasValue
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        "Couldn't load channels",
                        style: textTheme.bodyMedium?.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextButton(
                        onPressed: () => ref.invalidate(channelProvider),
                        child: const Text('Retry'),
                      ),
                    ],
                  ),
                )
              : filteredChannels.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'No channels found.',
                        style: textTheme.bodyMedium?.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        onPressed: _openCreateChannel,
                        icon: const Icon(Icons.add, size: 18),
                        label: const Text('Create a channel'),
                      ),
                    ],
                  ),
                )
              : ListView.builder(
                  itemCount: filteredChannels.length,
                  itemBuilder: (context, index) {
                    final channel = filteredChannels[index];
                    return ListTile(
                      // Lets a GUI script find a channel it can open or
                      // preview.
                      key: channel.archived
                          ? null
                          : channel.hasAccess
                          ? const ValueKey('channel-directory-joined-row')
                          : const ValueKey('channel-directory-unjoined-row'),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 24.0,
                        vertical: 8.0,
                      ),
                      leading: Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: colors.background,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Center(
                          child: channel.isPrivate
                              ? Icon(
                                  Icons.lock,
                                  size: 20,
                                  color: colors.textSecondary,
                                )
                              : Text(
                                  '#',
                                  style: textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.bold,
                                    color: colors.textSecondary,
                                  ),
                                ),
                        ),
                      ),
                      title: Text(
                        channel.name,
                        style: textTheme.bodyLarge?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: colors.textPrimary,
                        ),
                      ),
                      subtitle: channel.description.isNotEmpty
                          ? Text(
                              channel.description,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: textTheme.bodyMedium?.copyWith(
                                color: colors.textSecondary,
                              ),
                            )
                          : null,
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (channel.unreadCount > 0) ...[
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: Theme.of(context).colorScheme.error,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                '${channel.unreadCount}',
                                style: textTheme.bodySmall?.copyWith(
                                  color: Theme.of(context).colorScheme.onError,
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                          ],
                          Text(
                            channel.membersCount.countLabel('member'),
                            style: textTheme.bodySmall?.copyWith(
                              color: colors.textSecondary,
                            ),
                          ),
                          if (!channel.hasAccess &&
                              !channel.archived &&
                              !channel.isPrivate) ...[
                            const SizedBox(width: 12),
                            OutlinedButton(
                              onPressed: () => _joinChannel(channel),
                              child: const Text('Join'),
                            ),
                          ],
                        ],
                      ),
                      onTap: () {
                        if (!channel.hasAccess && !channel.archived) {
                          // Selecting an unjoined channel only previews it.
                          // Membership changes when the user presses Join.
                          setState(() => _previewChannel = channel);
                          return;
                        }
                        _viewChannel(channel);
                      },
                    );
                  },
                ),
        ),
      ],
    );
  }

  /// A read-only look at an unjoined channel. The two actions are deliberate:
  /// View channel opens the conversation, Join changes membership.
  Widget _buildChannelPreview(
    Channel channel,
    AppPalette colors,
    TextTheme textTheme,
  ) {
    final topic = channel.topic?.trim() ?? '';

    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpacing.s24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Container(
            padding: const EdgeInsets.all(AppSpacing.s24),
            decoration: BoxDecoration(
              color: colors.background,
              borderRadius: BorderRadius.circular(AppRadii.r12),
              border: Border.all(color: colors.divider),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    IconButton(
                      tooltip: 'Back to channels',
                      onPressed: () => setState(() => _previewChannel = null),
                      icon: const Icon(Icons.arrow_back),
                    ),
                    const SizedBox(width: AppSpacing.s4),
                    Expanded(
                      child: Text(
                        'Channel preview',
                        style: AppTextStyles.titleSection.copyWith(
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.s16),
                Row(
                  children: [
                    Container(
                      width: AppSizes.avatar36,
                      height: AppSizes.avatar36,
                      decoration: BoxDecoration(
                        color: colors.primaryBg,
                        borderRadius: BorderRadius.circular(AppRadii.r8),
                      ),
                      child: Icon(
                        channel.isPrivate ? Icons.lock_outline : Icons.tag,
                        size: AppSizes.icon20,
                        color: colors.primary,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.s12),
                    Expanded(
                      child: Text(
                        '#${channel.name}',
                        style: AppTextStyles.titleView.copyWith(
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
                if (channel.description.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.s16),
                  Text(
                    channel.description,
                    style: AppTextStyles.body.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                ],
                if (topic.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.s12),
                  Text(
                    topic,
                    style: AppTextStyles.body.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                ],
                const SizedBox(height: AppSpacing.s20),
                Row(
                  children: [
                    Icon(
                      Icons.groups_outlined,
                      size: AppSizes.icon16,
                      color: colors.textSecondary,
                    ),
                    const SizedBox(width: AppSpacing.s8),
                    Text(
                      channel.membersCount.countLabel('member'),
                      style: AppTextStyles.body.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.s24),
                Wrap(
                  spacing: AppSpacing.s12,
                  runSpacing: AppSpacing.s12,
                  children: [
                    OutlinedButton.icon(
                      key: const ValueKey('view-channel-button'),
                      onPressed: () => _viewChannel(channel),
                      icon: const Icon(
                        Icons.visibility_outlined,
                        size: AppSizes.icon16,
                      ),
                      label: const Text('View channel'),
                    ),
                    if (!channel.isPrivate)
                      FilledButton.icon(
                        key: const ValueKey('join-channel-preview-button'),
                        onPressed: () => _joinChannel(channel),
                        icon: const Icon(
                          Icons.group_add_outlined,
                          size: AppSizes.icon16,
                        ),
                        label: const Text('Join'),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
