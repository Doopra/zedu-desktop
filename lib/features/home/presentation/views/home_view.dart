import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';

class HomeView extends ConsumerStatefulWidget {
  const HomeView({super.key, this.initialTab});

  final HomeSidebarType? initialTab;

  @override
  ConsumerState<HomeView> createState() => _HomeViewState();
}

class _HomeViewState extends ConsumerState<HomeView> {
  /// Office stays loaded once opened, so going back to it is instant and
  /// keeps the person where they were in the building.
  bool _officeOpened = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final initialTab = widget.initialTab;
      if (initialTab != null) {
        ref.read(homeSidebarProvider.notifier).setType(initialTab);
      }
      _loadCredits(ref.read(creditsOrgIdProvider));
    });
  }

  void _loadCredits(String orgId) {
    if (orgId.isEmpty) return;
    ref.read(creditsNotifierProvider.notifier).load(orgId: orgId);
  }

  @override
  Widget build(BuildContext context) {
    // Switching workspace reloads its credits, so the balance in the user
    // menu belongs to the workspace on screen.
    ref.listen<String>(creditsOrgIdProvider, (previous, next) {
      if (previous != next) _loadCredits(next);
    });
    final colors = context.colors;
    final showProfile = ref.watch(personalProfilePanelProvider);
    final sidebarVisible = ref.watch(sidebarVisibilityProvider);
    final sidebarType = ref.watch(homeSidebarProvider);
    final showOffice = sidebarType == HomeSidebarType.office;
    if (showOffice) _officeOpened = true;

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.backslash, meta: true): () =>
            ref.read(sidebarVisibilityProvider.notifier).toggle(),
        const SingleActivator(
          LogicalKeyboardKey.backslash,
          control: true,
        ): () =>
            ref.read(sidebarVisibilityProvider.notifier).toggle(),
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: colors.background,
          body: Column(
            children: [
              const _HomeAppBar(),
              const OfflineStatusIndicator(),
              Expanded(
                child: Row(
                  children: [
                    AppSidebarRail(activeType: sidebarType),
                    Expanded(
                      child: Stack(
                        children: [
                          // Office covers the rest of the window; the usual
                          // layout stays mounted under it and keeps its state.
                          Offstage(
                            offstage: showOffice,
                            child: Row(
                              children: [
                                // Buzz and Later use the full content area.
                                // The sidebar stays mounted so it keeps the
                                // width the user dragged it to.
                                Visibility(
                                  visible:
                                      sidebarType != HomeSidebarType.buzz &&
                                      sidebarType != HomeSidebarType.later,
                                  maintainState: true,
                                  child: sidebarVisible
                                      ? ResizableSidebar(
                                          // Read, not watched: the sidebar
                                          // owns its width while mounted and
                                          // reports each drag back, so a
                                          // remount (after Settings, say)
                                          // restores it.
                                          initialWidth:
                                              ref.read(sidebarWidthProvider) ??
                                              ResizableSidebar
                                                  .defaultInitialWidth,
                                          onWidthChanged: ref
                                              .read(
                                                sidebarWidthProvider.notifier,
                                              )
                                              .setWidth,
                                          child: const _MainSidebarSwitcher(),
                                        )
                                      : const SizedBox(width: 0),
                                ),
                                Expanded(
                                  child: Stack(
                                    children: [
                                      const Positioned.fill(
                                        child: _ChatAreaSwitcher(),
                                      ),
                                      if (showProfile)
                                        const Positioned(
                                          right: 0,
                                          top: 0,
                                          bottom: 0,
                                          child: PersonalProfilePanel(),
                                        ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (_officeOpened)
                            Offstage(
                              offstage: !showOffice,
                              child: OfficeView(
                                // A new workspace signs Office in afresh.
                                key: ValueKey(ref.watch(creditsOrgIdProvider)),
                                onExit: () => ref
                                    .read(homeSidebarProvider.notifier)
                                    .setType(HomeSidebarType.home),
                              ),
                            ),
                        ],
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

typedef _RecentConversation = ({String id, String name, DmConversation? dm});

final _recentConversationsProvider =
    NotifierProvider<_RecentConversations, List<_RecentConversation>>(
      _RecentConversations.new,
    );

class _RecentConversations extends Notifier<List<_RecentConversation>> {
  @override
  List<_RecentConversation> build() {
    ref.watch(currentOrgIdProvider);
    ref.watch(authNotifierProvider.select((state) => state.user?.id));
    ref.listen(activeChatProvider, (_, _) => _rememberOpenConversation());
    ref.listen(selectedDmProvider, (_, _) => _rememberOpenConversation());
    ref.listen(homeSidebarProvider, (_, _) => _rememberOpenConversation());
    ref.listen(channelProvider, (_, _) => _rememberOpenConversation());
    final current = _openConversation();
    return [?current];
  }

  _RecentConversation? _openConversation() {
    final orgId = ref.read(currentOrgIdProvider);
    if (orgId.isEmpty) return null;
    final sidebar = ref.read(homeSidebarProvider);
    final active = ref.read(activeChatProvider);
    final homeDm =
        sidebar == HomeSidebarType.home &&
        (active.type == ActiveChatType.directMessage ||
            active.type == ActiveChatType.groupDm);
    if (sidebar == HomeSidebarType.dms || homeDm) {
      final dm = ref.read(selectedDmProvider);
      if (dm == null || dm.channelId.isEmpty) return null;
      return (id: dm.channelId, name: dm.displayName, dm: dm);
    }
    if (sidebar != HomeSidebarType.home) return null;
    if (active.type != ActiveChatType.channel) return null;
    final channel = ref.read(channelProvider).value?.where((channel) {
      if (channel.organisationId.isNotEmpty &&
          channel.organisationId != orgId) {
        return false;
      }
      return channel.hasAccess &&
          !channel.archived &&
          (active.channelId == null
              ? channel.name == active.id
              : channel.id == active.channelId);
    }).firstOrNull;
    if (channel == null) return null;
    return (id: channel.id, name: channel.name, dm: null);
  }

  void _rememberOpenConversation() {
    final current = _openConversation();
    if (current == null || (state.isNotEmpty && state.first == current)) {
      return;
    }
    state = [current, ...state.where((item) => item.id != current.id).take(29)];
  }
}

class _RecentConversationMenu extends ConsumerWidget {
  const _RecentConversationMenu();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final recent = ref.watch(_recentConversationsProvider);
    return PopupMenuButton<_RecentConversation>(
      tooltip: 'Recent conversations',
      position: PopupMenuPosition.under,
      icon: Icon(Icons.history, color: context.colors.onPrimary, size: 20),
      constraints: const BoxConstraints(
        minWidth: 200,
        maxWidth: 320,
        maxHeight: 340,
      ),
      itemBuilder: (_) => [
        const PopupMenuItem(
          enabled: false,
          child: Text('Recent', style: TextStyle(fontWeight: FontWeight.bold)),
        ),
        if (recent.isEmpty)
          const PopupMenuItem(
            enabled: false,
            child: Text('No recent conversations'),
          ),
        for (final item in recent)
          PopupMenuItem(
            value: item,
            child: Row(
              children: [
                Icon(
                  item.dm == null
                      ? Icons.tag
                      : item.dm!.isGroupConversation
                      ? Icons.group_outlined
                      : Icons.chat_bubble_outline,
                  size: 18,
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(item.name, overflow: TextOverflow.ellipsis),
                ),
              ],
            ),
          ),
      ],
      onSelected: (item) {
        if (item.dm case final DmConversation previous) {
          final current = ref
              .read(dmListProvider)
              .value
              ?.where((dm) => dm.channelId == item.id)
              .firstOrNull;
          final dm = current ?? previous;
          ref.read(selectedDmProvider.notifier).select(dm);
          final active = ref.read(activeChatProvider.notifier);
          if (dm.isGroupConversation) {
            active.selectGroupDm(dm.channelId);
          } else {
            active.selectDirectMessage(dm.channelId);
          }
          ref.read(homeSidebarProvider.notifier).setType(HomeSidebarType.home);
        } else {
          final channel = ref
              .read(channelProvider)
              .value
              ?.where(
                (channel) =>
                    channel.id == item.id &&
                    channel.hasAccess &&
                    !channel.archived,
              )
              .firstOrNull;
          if (channel == null) {
            ScaffoldMessenger.maybeOf(context)?.showSnackBar(
              const SnackBar(
                content: Text('This channel is no longer available.'),
              ),
            );
            return;
          }
          ref
              .read(activeChatProvider.notifier)
              .selectChannel(channel.name, channelId: channel.id);
          ref.read(homeSidebarProvider.notifier).setType(HomeSidebarType.home);
        }
      },
    );
  }
}

class _HomeAppBar extends ConsumerWidget {
  const _HomeAppBar();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;

    return Container(
      height: 44,
      color: colors.sidebar,
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Row(
        children: [
          const SidebarToggleButton(),
          const SizedBox(width: 4),
          Text(
            'Zedu',
            style: TextStyle(
              color: colors.onPrimary,
              fontSize: 18,
              fontWeight: FontWeight.bold,
              fontFamily: 'Poetsen One',
            ),
          ),
          const SizedBox(width: 12),
          const TopWorkspaceSwitcher(),
          const Spacer(),
          Flexible(
            child: Semantics(
              button: true,
              label: 'Search messages',
              child: InkWell(
                key: const Key('home-search-messages'),
                borderRadius: BorderRadius.circular(6),
                // #2825: opens workspace message search with From, In and
                // Date filters.
                onTap: () => showMessageSearch(context),
                child: Container(
                  constraints: const BoxConstraints(maxWidth: 400),
                  height: 28,
                  decoration: BoxDecoration(
                    color: colors.onPrimary.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Row(
                    children: [
                      const SizedBox(width: 8),
                      Icon(
                        Icons.search,
                        color: colors.onPrimary.withValues(alpha: 0.7),
                        size: 18,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'Search messages...',
                        style: TextStyle(
                          color: colors.onPrimary.withValues(alpha: 0.7),
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const _RecentConversationMenu(),
          const Spacer(),
        ],
      ),
    );
  }
}

class _MainSidebarSwitcher extends ConsumerWidget {
  const _MainSidebarSwitcher();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(homeSidebarProvider);
    if (state == HomeSidebarType.dms) {
      return DmSidebarList(
        channels: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 8, 8),
              child: Text(
                'Channels',
                style: TextStyle(
                  color: context.colors.onPrimary,
                  fontWeight: FontWeight.bold,
                  fontSize: 15,
                ),
              ),
            ),
            SidebarChannelList(
              embedded: true,
              onNavigate: () => ref
                  .read(homeSidebarProvider.notifier)
                  .setType(HomeSidebarType.home),
            ),
            const SizedBox(height: 8),
          ],
        ),
      );
    }
    if (state == HomeSidebarType.people) {
      return const PeopleSidebar();
    }
    if (state == HomeSidebarType.files) {
      return const FilesSidebar();
    }
    return WorkspaceNavigationSidebar(
      onNavigate: state == HomeSidebarType.threads
          ? () => ref
                .read(homeSidebarProvider.notifier)
                .setType(HomeSidebarType.home)
          : null,
    );
  }
}

class _ChatAreaSwitcher extends ConsumerWidget {
  const _ChatAreaSwitcher();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(homeSidebarProvider);
    final selectedDm = ref.watch(selectedDmProvider);
    final activeChat = ref.watch(activeChatProvider);

    void leaveFullPage() {
      final type = ref.read(activeChatProvider).type;
      if (type == ActiveChatType.newGroupChat ||
          type == ActiveChatType.channelDirectory) {
        ref.read(activeChatProvider.notifier).selectChannel(generalChannelName);
      }
    }

    // Close the New Group Chat and Channel Directory pages when the user
    // switches sidebar tab or opens a conversation.
    ref.listen(homeSidebarProvider, (previous, next) {
      if (previous != next) leaveFullPage();
    });
    ref.listen(selectedDmProvider, (previous, next) {
      if (next != null) leaveFullPage();
    });

    if (activeChat.type == ActiveChatType.newGroupChat) {
      return const NewGroupChatView();
    }
    if (activeChat.type == ActiveChatType.channelDirectory) {
      return const ChannelDirectoryView();
    }
    // A group DM (for example one just made in New Group Chat) opens in the
    // DM chat area; without this branch it fell through to #general.
    if (activeChat.type == ActiveChatType.groupDm) {
      final groupId = activeChat.id ?? '';
      final conversation = groupDmConversation(
        groupId,
        conversations: ref.watch(dmListProvider).value,
        groups: ref.watch(groupDmProvider),
      );
      if (conversation != null) {
        return DmChatArea(
          key: ValueKey('group_dm_$groupId'),
          conversation: conversation,
        );
      }
    }

    if (state == HomeSidebarType.dms) {
      if (selectedDm != null) {
        return DmChatArea(conversation: selectedDm);
      } else {
        return const DmEmptyState();
      }
    }
    if (state == HomeSidebarType.people) {
      return const PeopleView();
    }
    if (state == HomeSidebarType.files) {
      return const FilesView();
    }
    if (state == HomeSidebarType.threads) {
      return const ThreadsInboxBody();
    }
    // A DM picked in the Home sidebar opens here, beside the same sidebar,
    // as in Slack.
    if (state == HomeSidebarType.home &&
        activeChat.type == ActiveChatType.directMessage &&
        selectedDm != null) {
      return DmChatArea(
        key: ValueKey('home-dm-${selectedDm.conversationKey}'),
        conversation: selectedDm,
      );
    }
    if (state == HomeSidebarType.later) {
      return LaterBody(
        key: ValueKey((
          ref.watch(workspaceProvider).selectedWorkspace?.id,
          ref.watch(authNotifierProvider).user?.id,
        )),
      );
    }
    if (state == HomeSidebarType.buzz) {
      return const BuzzView();
    }
    return const HomeChatArea();
  }
}

class WorkspaceNavigationSidebar extends ConsumerStatefulWidget {
  const WorkspaceNavigationSidebar({super.key, this.onNavigate});

  final VoidCallback? onNavigate;

  @override
  ConsumerState<WorkspaceNavigationSidebar> createState() =>
      _WorkspaceNavigationSidebarState();
}

class _WorkspaceNavigationSidebarState
    extends ConsumerState<WorkspaceNavigationSidebar> {
  bool _channelsExpanded = true;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final sidebarType = ref.watch(homeSidebarProvider);

    // A Material in the sidebar's colour, so the rows' selected and hover
    // ink paints on it instead of behind it.
    return Material(
      color: colors.sidebar,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const WorkspaceSwitcherHeader(),
          // Scrolls when the window is too short for every section.
          Expanded(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Slack's Threads row: the threads view opens on the right
                  // and the sidebar stays as it is.
                  SidebarLinkRow(
                    key: const Key('sidebar_threads_row'),
                    label: 'Threads',
                    icon: Icons.forum_outlined,
                    topGap: AppSpacing.s8,
                    selected: sidebarType == HomeSidebarType.threads,
                    unread: ref.watch(
                      threadsInboxProvider.select((s) => s.unseenCount),
                    ),
                    onTap: () => ref
                        .read(homeSidebarProvider.notifier)
                        .setType(HomeSidebarType.threads),
                  ),
                  // Tapping the heading collapses or expands the section.
                  SidebarSectionHeader(
                    label: 'Channels',
                    icon: const SidebarChannelsSectionIcon(),
                    expanded: _channelsExpanded,
                    onToggle: () =>
                        setState(() => _channelsExpanded = !_channelsExpanded),
                    trailing: const _ChannelsMenu(),
                  ),
                  if (_channelsExpanded) ...[
                    SidebarChannelList(onNavigate: widget.onNavigate),
                    // As on Zedu's web app, the section ends with the full
                    // list; creating a channel is in the "…" menu.
                    SidebarViewAllButton(
                      key: const Key('sidebar_view_all_channels'),
                      label: 'View all channels',
                      onTap: () {
                        widget.onNavigate?.call();
                        ref
                            .read(activeChatProvider.notifier)
                            .selectChannelDirectory();
                      },
                    ),
                  ],
                  const SidebarDmSection(),
                  const SizedBox(height: AppSpacing.s16),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

enum _ChannelsMenuAction { create, browse }

class _ChannelsMenu extends ConsumerWidget {
  const _ChannelsMenu();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;

    return PopupMenuButton<_ChannelsMenuAction>(
      tooltip: 'Channel actions',
      iconSize: 18,
      padding: EdgeInsets.zero,
      // A 28 px button, so the section header row stays 28 px tall.
      style: IconButton.styleFrom(
        minimumSize: const Size.square(AppSizes.hit28),
        maximumSize: const Size.square(AppSizes.hit28),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      constraints: const BoxConstraints(minWidth: 180),
      icon: Icon(
        Icons.more_horiz,
        color: colors.onPrimary.withValues(alpha: 0.7),
      ),
      onSelected: (action) {
        switch (action) {
          case _ChannelsMenuAction.create:
            showDialog<void>(
              context: context,
              builder: (_) => const CreateChannelModal(),
            );
          case _ChannelsMenuAction.browse:
            ref.read(activeChatProvider.notifier).selectChannelDirectory();
        }
      },
      itemBuilder: (_) => const [
        PopupMenuItem(
          value: _ChannelsMenuAction.create,
          child: Text('Create a channel'),
        ),
        PopupMenuItem(
          value: _ChannelsMenuAction.browse,
          child: Text('Browse channels'),
        ),
      ],
    );
  }
}

/// The Home pane for the channel picked in the sidebar.
class HomeChatArea extends ConsumerWidget {
  const HomeChatArea({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Shows the channel picked in the sidebar: its messages, or the welcome
    // text while it has none.
    final chat = ref.watch(activeChatProvider);
    final workspaceId = ref.watch(currentOrgIdProvider);
    final channels = (ref.watch(channelProvider).value ?? const <Channel>[])
        .where(
          // Drops a list left over from the workspace being switched away
          // from; with no workspace picked yet there is nothing to compare.
          (channel) =>
              workspaceId.isEmpty ||
              channel.organisationId.isEmpty ||
              channel.organisationId == workspaceId,
        );
    final pickedName = chat.id?.trim() ?? '';
    // A channel pick without a name points at no channel: say so, rather than
    // quietly opening #general, which may not exist (Ziki #3779).
    if (chat.type == ActiveChatType.channel && pickedName.isEmpty) {
      return const _NoChannelSelected();
    }
    final channelName = chat.type == ActiveChatType.channel
        ? chat.id!
        : generalChannelName;
    Channel? selected;
    // Two channels can differ only in letter case, so the picked id wins over
    // the name. The name still finds #general at the start, before any pick.
    final pickedId = chat.type == ActiveChatType.channel
        ? chat.channelId
        : null;
    if (pickedId != null) {
      for (final item in channels) {
        if (item.id == pickedId) {
          selected = item;
          break;
        }
      }
    }
    if (selected == null && pickedId == null) {
      for (final item in channels) {
        if (item.name.toLowerCase() == channelName.toLowerCase()) {
          selected = item;
          break;
        }
      }
    }

    final isPrivatePreview =
        selected != null && selected.isPrivate && !selected.hasAccess;
    final channelId = isPrivatePreview ? '' : selected?.id ?? '';
    final welcome = _buildWelcomeScreen(context, channelName);
    // Until these load, or if loading fails, the composer simply suggests nobody.
    final members = channelId.isEmpty
        ? const <DmParticipant>[]
        : ref.watch(channelMembersProvider(channelId)).value ??
              const <DmParticipant>[];

    if (channelId.isNotEmpty) {
      // The composer sends through the chat history; reload the list once a
      // send has gone through, so the new message shows.
      ref.listen<int>(
        chatHistoryProvider(channelId).select(
          (history) =>
              history.messages.where((m) => m['status'] == null).length,
        ),
        (previous, next) {
          if (next > (previous ?? 0)) {
            ref.invalidate(channelHistoryProvider(channelId));
          }
        },
      );
    }

    // The channel's full-history search, beside the messages (Ziki #2849).
    final searchOpen =
        channelId.isNotEmpty && ref.watch(channelSearchProvider) == channelId;

    final chatColumn = Column(
      children: [
        _buildChatHeader(context, channelName, selected),
        Expanded(
          child: isPrivatePreview
              ? Center(
                  child: Text(
                    'This channel is private.',
                    style: AppTextStyles.body.copyWith(
                      color: context.colors.textSecondary,
                    ),
                  ),
                )
              : channelId.isEmpty
              ? welcome
              : ChannelMessageList(
                  key: ValueKey(channelId),
                  channelId: channelId,
                  empty: welcome,
                  unreadCount: selected?.unreadCount ?? 0,
                ),
        ),
        if (selected?.archived == true)
          _ArchivedChannelBanner(channelName: channelName)
        else if (isPrivatePreview || (pickedId != null && selected == null))
          const SizedBox.shrink()
        else if (selected != null && !selected.hasAccess)
          _ChannelPreviewBanner(channel: selected, channelName: channelName)
        else
          DmMessageComposer(
            key: ValueKey(selected?.id ?? channelName),
            recipientName: '#$channelName',
            channelId: selected?.id ?? '',
            participants: members,
            isChannel: true,
          ),
      ],
    );
    // The thread opened from this channel's messages, beside them as in
    // Slack. A thread from another channel stays closed here.
    final openThread = ref.watch(openThreadProvider);
    final thread = channelId.isNotEmpty && openThread?.channelId == channelId
        ? openThread
        : null;
    void closeThread() => ref.read(openThreadProvider.notifier).close();

    if (thread != null) {
      return LayoutBuilder(
        builder: (context, constraints) {
          final panel = ThreadPanel(
            key: ValueKey('thread-${thread.threadId}'),
            thread: thread,
            participants: members,
            onClose: closeThread,
            fill: constraints.maxWidth < AppSizes.threadSideBySide,
          );
          if (constraints.maxWidth < AppSizes.threadSideBySide) return panel;
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: chatColumn),
              panel,
            ],
          );
        },
      );
    }
    if (!searchOpen) return chatColumn;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: chatColumn),
        SearchPanel(
          key: ValueKey('channel-search-$channelId'),
          channelId: channelId,
          onClose: () => ref.read(channelSearchProvider.notifier).close(),
        ),
      ],
    );
  }

  Widget _buildChatHeader(
    BuildContext context,
    String channelName,
    Channel? channel,
  ) {
    final colors = context.colors;
    final topic = channel?.topic?.trim() ?? '';

    return Container(
      height: AppSizes.conversationHeader,
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s20),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: colors.divider)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '# $channelName',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.titleView.copyWith(
                    color: colors.textPrimary,
                  ),
                ),
                // The topic set in Edit channel, shown under the name so it
                // is visible once saved (#2852); hidden when empty.
                if (topic.isNotEmpty)
                  Text(
                    topic,
                    key: const ValueKey('channel_header_topic'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.meta.copyWith(
                      color: colors.textSecondary.withValues(alpha: 0.7),
                    ),
                  ),
              ],
            ),
          ),
          if (channel?.hasAccess != false) ...[
            const _StartBuzzButton(),
            const SizedBox(width: AppSpacing.s12),
          ],
          // The same count the channel directory shows, so the two agree.
          if (channel != null)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.person_outline,
                  size: AppSizes.icon16,
                  color: colors.textSecondary,
                ),
                const SizedBox(width: AppSpacing.s4),
                Text(
                  channel.membersCount.countLabel('member'),
                  key: const ValueKey('channel_header_member_count'),
                  style: AppTextStyles.secondaryStrong.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
              ],
            )
          else
            Icon(Icons.person_outline, size: 20, color: colors.textHint),
          const SizedBox(width: 8),
          if (channel == null || !channel.hasAccess)
            Icon(Icons.more_vert, color: colors.textHint)
          else
            _ChannelHeaderMenu(channel: channel),
        ],
      ),
    );
  }

  Widget _buildWelcomeScreen(BuildContext context, String channelName) {
    final colors = context.colors;

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 80),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.celebration, size: 60, color: colors.primary),
          const SizedBox(height: 24),
          Text(
            'Welcome to #$channelName',
            style: TextStyle(
              fontSize: 32,
              fontWeight: FontWeight.bold,
              color: colors.textPrimary,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Share all information relating to $channelName here. All team members await you! 😉',
            style: TextStyle(fontSize: 16, color: colors.textPrimary),
          ),
          const SizedBox(height: 32),
          const _InviteCard(),
        ],
      ),
    );
  }
}

/// Replaces the composer of an archived channel: read-only, as on the web.
class _ArchivedChannelBanner extends StatelessWidget {
  const _ArchivedChannelBanner({required this.channelName});

  final String channelName;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: colors.divider)),
        color: colors.primaryBg,
      ),
      child: Row(
        children: [
          Icon(Icons.lock_outline, size: 18, color: colors.textSecondary),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '#$channelName is archived and read-only.',
              style: TextStyle(fontSize: 14, color: colors.textSecondary),
            ),
          ),
        ],
      ),
    );
  }
}

/// Shown when a channel pick carries no name, so there is no channel to open.
class _NoChannelSelected extends StatelessWidget {
  const _NoChannelSelected();

  static const message = 'Pick a channel from the sidebar.';

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return ColoredBox(
      color: colors.background,
      child: Center(
        child: Text(
          message,
          style: AppTextStyles.body.copyWith(color: colors.textSecondary),
        ),
      ),
    );
  }
}

/// Replaces the composer while an unjoined channel is open. Viewing it never
/// changes membership; only pressing Join does.
class _ChannelPreviewBanner extends ConsumerWidget {
  const _ChannelPreviewBanner({
    required this.channel,
    required this.channelName,
  });

  final Channel channel;
  final String channelName;

  Future<void> _join(BuildContext context, WidgetRef ref) async {
    final result = await ref
        .read(channelProvider.notifier)
        .joinChannel(channel.id);
    if (!context.mounted || result is Success<void>) return;

    AppToastService.showWith(
      Overlay.of(context, rootOverlay: true),
      type: AppToastType.error,
      message: 'Could not join #$channelName. Please try again.',
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;

    return Container(
      padding: const EdgeInsets.all(AppSpacing.s16),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: colors.divider)),
        color: colors.primaryBg,
      ),
      child: Row(
        children: [
          Icon(
            Icons.visibility_outlined,
            size: AppSizes.icon16,
            color: colors.textSecondary,
          ),
          const SizedBox(width: AppSpacing.s8),
          Expanded(
            child: Text(
              '#$channelName is a preview. Join to post messages.',
              style: AppTextStyles.body.copyWith(color: colors.textSecondary),
            ),
          ),
          const SizedBox(width: AppSpacing.s12),
          FilledButton(
            key: const ValueKey('join-channel-preview-button'),
            onPressed: () => _join(context, ref),
            child: const Text('Join'),
          ),
        ],
      ),
    );
  }
}

/// The channel header's "more" menu.
class _ChannelHeaderMenu extends ConsumerWidget {
  final Channel channel;

  const _ChannelHeaderMenu({required this.channel});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;

    return PopupMenuButton<String>(
      key: const ValueKey('channel-header-menu'),
      tooltip: 'Channel options',
      position: PopupMenuPosition.under,
      icon: Icon(Icons.more_vert, color: colors.textHint),

      onSelected: (value) {
        if (value == 'star') _toggleStar(context, ref);
        if (value == 'search') {
          ref.read(channelSearchProvider.notifier).open(channel.id);
        }
        if (value == 'notifications') {
          ChannelNotificationDialog.show(context, channel);
        }
        if (value == 'links') _showLinks(context, ref);
        if (value == 'export') {
          showDialog<void>(
            context: context,
            builder: (_) => ChannelExportDialog(channel: channel),
          );
        }
        if (value == 'leave') confirmLeaveChannel(context, ref, channel);
        if (value == 'archive') confirmArchiveChannel(context, ref, channel);
        if (value == 'unarchive') {
          setChannelArchived(context, ref, channel, archived: false);
        }
      },
      itemBuilder: (_) => [
        PopupMenuItem(
          value: 'star',
          child: Row(
            children: [
              Icon(
                channel.isStarred ? Icons.star : Icons.star_border,
                size: 18,
                color: colors.textPrimary,
              ),
              const SizedBox(width: 12),
              Flexible(
                child: Text(
                  channel.isStarred ? 'Unstar channel' : 'Star channel',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: colors.textPrimary),
                ),
              ),
            ],
          ),
        ),
        PopupMenuItem(
          value: 'search',
          child: Row(
            children: [
              Icon(Icons.search, size: 18, color: colors.textPrimary),
              const SizedBox(width: 12),
              Flexible(
                child: Text(
                  'Search in channel',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: colors.textPrimary),
                ),
              ),
            ],
          ),
        ),
        PopupMenuItem(
          value: 'notifications',
          child: Row(
            children: [
              Icon(
                Icons.notifications_outlined,
                size: 18,
                color: colors.textPrimary,
              ),
              const SizedBox(width: 12),
              Flexible(
                child: Text(
                  'Notification settings',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: colors.textPrimary),
                ),
              ),
            ],
          ),
        ),
        PopupMenuItem(
          value: 'links',
          child: Row(
            children: [
              Icon(Icons.link, size: 18, color: colors.textPrimary),
              const SizedBox(width: 12),
              Text('View links', style: TextStyle(color: colors.textPrimary)),
            ],
          ),
        ),
        PopupMenuItem(
          value: 'export',
          child: Row(
            children: [
              Icon(
                Icons.download_outlined,
                size: 18,
                color: colors.textPrimary,
              ),
              const SizedBox(width: 12),
              // The menu is at most 280 px wide; let the label shrink
              // rather than overflow (e.g. with the app's text zoom).
              Flexible(
                child: Text(
                  'Export history',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: colors.textPrimary),
                ),
              ),
            ],
          ),
        ),
        PopupMenuItem(
          value: channel.archived ? 'unarchive' : 'archive',
          child: Row(
            children: [
              Icon(
                channel.archived
                    ? Icons.unarchive_outlined
                    : Icons.archive_outlined,
                size: 18,
                color: colors.textPrimary,
              ),
              const SizedBox(width: 12),
              Text(
                channel.archived ? 'Unarchive channel' : 'Archive channel',
                style: TextStyle(color: colors.textPrimary),
              ),
            ],
          ),
        ),
        PopupMenuItem(
          value: 'leave',
          child: Row(
            children: [
              Icon(Icons.logout, size: 18, color: colors.error),
              const SizedBox(width: 12),
              Text('Leave channel', style: TextStyle(color: colors.error)),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _toggleStar(BuildContext context, WidgetRef ref) async {
    final overlay = Overlay.of(context, rootOverlay: true);
    final result = await ref
        .read(channelProvider.notifier)
        .toggleStar(channel.id);
    if (result case Failure<bool>(:final error)) {
      AppToastService.showWith(
        overlay,
        type: AppToastType.error,
        message: error.message.isEmpty
            ? 'Could not update the star on #${channel.name}'
            : error.message,
      );
    }
  }

  Future<void> _showLinks(BuildContext context, WidgetRef ref) async {
    List<ConversationLinkSource> pendingSources() => [
      for (final message in ref.read(chatHistoryProvider(channel.id)).messages)
        if (message['channel_id'] == channel.id ||
            message['is_channel'] == true)
          ConversationLinkSource(
            content: message['content']?.toString() ?? '',
            author: (message['sender_name'] ?? '').toString(),
            sharedAt: DateTime.tryParse(
              message['created_at']?.toString() ?? '',
            ),
          ),
    ];

    await showDialog<void>(
      context: context,
      builder: (context) => ConversationLinksDialog(
        title: '#${channel.name} links',
        messages: pendingSources(),
        loadMessages: () async {
          final messages = await ref.read(
            channelHistoryProvider(channel.id).future,
          );
          return [
            ...pendingSources(),
            for (final message in messages.messages)
              ConversationLinkSource(
                content: message.rawContent,
                author: message.senderName,
                sharedAt: message.createdAt,
              ),
          ];
        },
      ),
    );
  }
}

/// Starts a Buzz meeting from the channel header and opens it in the browser,
/// as Start now on the Buzz page does (Ziki #3054).
class _StartBuzzButton extends ConsumerWidget {
  const _StartBuzzButton();

  static const openErrorMessage = "Couldn't open the meeting in your browser.";

  Future<void> _start(BuildContext context, WidgetRef ref) async {
    final result = await ref
        .read(buzzMeetingsProvider.notifier)
        .create(startNow: true);
    if (!context.mounted) return;
    switch (result) {
      case Success<Uri>(:final value):
        final opened = await canLaunchUrl(value) && await launchUrl(value);
        if (!opened && context.mounted) {
          AppToastService.show(
            context,
            type: AppToastType.error,
            message: openErrorMessage,
          );
        }
      case Failure<Uri>(:final error):
        AppToastService.show(
          context,
          type: AppToastType.error,
          message: error.message,
        );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isStarting =
        ref.watch(buzzMeetingsProvider) != BuzzMeetingAction.none;

    return _HeaderAction(
      key: const ValueKey('channel_header_start_buzz'),
      icon: Icons.headphones_outlined,
      label: isStarting ? 'Starting…' : 'Start Buzz',
      onTap: isStarting ? null : () => _start(context, ref),
    );
  }
}

class _HeaderAction extends StatelessWidget {
  final IconData icon;
  final String label;

  /// Null while the action can't run: the control is shown disabled.
  final VoidCallback? onTap;

  const _HeaderAction({
    super.key,
    required this.icon,
    required this.label,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final enabled = onTap != null;

    // Icon only, as Slack's header actions are; the label is the tooltip.
    return Tooltip(
      message: label,
      child: Semantics(
        label: label,
        button: true,
        enabled: enabled,
        excludeSemantics: true,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(AppRadii.r6),
            mouseCursor: enabled
                ? SystemMouseCursors.click
                : SystemMouseCursors.basic,
            child: SizedBox.square(
              dimension: AppSizes.hit28,
              child: Center(
                child: Icon(
                  icon,
                  size: AppSizes.icon20,
                  color: enabled ? colors.textPrimary : colors.textHint,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _InviteCard extends StatelessWidget {
  const _InviteCard();

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return LayoutBuilder(
      builder: (context, constraints) {
        final inviteButton = AppButton(
          label: 'Invite teammates',
          trailing: const Icon(Icons.arrow_forward, size: 16),
          expand: constraints.maxWidth < 640,
          height: 48,
          style: ButtonStyle(
            padding: const WidgetStatePropertyAll(
              EdgeInsets.symmetric(horizontal: 16),
            ),
            minimumSize: const WidgetStatePropertyAll(Size(0, 48)),
            side: WidgetStateProperty.resolveWith((states) {
              if (states.contains(WidgetState.focused)) {
                return BorderSide(color: colors.borderOutline, width: 2);
              }
              return null;
            }),
          ),
          onPressed: () {
            showDialog<void>(
              context: context,
              // The card sits on a channel's welcome screen.
              builder: (context) =>
                  const InviteTeammatesModal(addToChannel: true),
            );
          },
        );

        final invitationDetails = Row(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: colors.primaryBg,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(Icons.person_add_outlined, color: colors.primary),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Bring your team into Zedu',
                    style: context.textTheme.titleSmall?.copyWith(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Invite teammates to join #general and start collaborating.',
                    style: context.textTheme.bodySmall?.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        );

        return Card(
          color: colors.onPrimary,
          elevation: 0,
          shape: RoundedRectangleBorder(
            side: BorderSide(color: colors.divider),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: constraints.maxWidth < 640
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      invitationDetails,
                      const SizedBox(height: 16),
                      inviteButton,
                    ],
                  )
                : Row(
                    children: [
                      Expanded(child: invitationDetails),
                      const SizedBox(width: 16),
                      inviteButton,
                    ],
                  ),
          ),
        );
      },
    );
  }
}

/// The conversation to show for the group DM [groupId]: the DMs list's entry
/// when the server has listed it, else the group this session just created
/// (until the DMs list refreshes). Null when neither knows it.
@visibleForTesting
DmConversation? groupDmConversation(
  String groupId, {
  required List<DmConversation>? conversations,
  required List<GroupDM> groups,
}) {
  if (groupId.isEmpty) return null;
  for (final c in conversations ?? const <DmConversation>[]) {
    if (c.channelId == groupId) return c;
  }
  for (final g in groups) {
    if (g.id == groupId) {
      return DmConversation(
        channelId: g.id,
        username: g.name,
        participantId: '',
        channelType: 'group_dm',
        previewMessage: '',
        unreadCount: 0,
      );
    }
  }
  return null;
}
