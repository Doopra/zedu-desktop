import 'dart:async';

import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';

final channelRepositoryProvider = Provider<ChannelRepository>((ref) {
  final apiBaseService = locator<ApiBaseService>();
  final remoteDataSource = ChannelRemoteDataSourceImpl(
    apiBaseService: apiBaseService,
    config: locator<AppConfig>(),
  );
  return ChannelRepositoryImpl(remoteDataSource: remoteDataSource);
});

/// Refreshes the sidebar's counts while the app is running.
final channelUnreadPollerProvider = Provider<void>((ref) {
  // Realtime events refresh the counts as messages arrive; while they do,
  // polling only runs every sixth tick (once a minute) to catch what they
  // missed. Read on each tick rather than watched: nothing listens to this
  // provider, so a rebuild would stop the timer instead of restarting it.
  var tick = 0;
  final timer = Timer.periodic(const Duration(seconds: 10), (_) {
    tick++;
    if (ref.read(realtimeConnectedProvider) && tick % 6 != 0) return;
    if (ref.exists(channelProvider)) {
      unawaited(ref.read(channelProvider.notifier).refreshUnreadCounts());
    }
  });
  ref.onDispose(timer.cancel);
});

class ChannelNotifier extends AsyncNotifier<List<Channel>> {
  int _unreadVersion = 0;
  bool _pollingUnread = false;

  /// Re-runs the channel load after a failed request.
  void retryLoad() => ref.invalidateSelf();

  @override
  Future<List<Channel>> build() async {
    // Watching the workspace id rebuilds this provider when the workspace
    // changes, and Riverpod drops the result of the older request.
    final orgId = ref.watch(
      workspaceProvider.select((s) => s.selectedWorkspace?.id),
    );
    _unreadVersion++;
    if (orgId == null) return const [];

    // Drop a poll response if the user opens a channel during the request.
    void onChannelOpened(ActiveChatState active) {
      if (ref.read(homeSidebarProvider) != HomeSidebarType.home ||
          active.type != ActiveChatType.channel) {
        return;
      }
      _unreadVersion++;
      _clearUnread(active);
    }

    ref.listen(activeChatProvider, (_, next) => onChannelOpened(next));
    ref.listen(homeSidebarProvider, (_, next) {
      if (next == HomeSidebarType.home) {
        onChannelOpened(ref.read(activeChatProvider));
      }
    });

    final result = await ref
        .read(channelRepositoryProvider)
        .fetchChannels(orgId);

    return switch (result) {
      // The channel on screen has been read already.
      Success<List<Channel>>(:final value) => [
        for (final channel in value)
          ref.read(homeSidebarProvider) == HomeSidebarType.home &&
                  _isOpen(channel, ref.read(activeChatProvider))
              ? channel.copyWith(unreadCount: 0)
              : channel,
      ],
      Failure<List<Channel>>(:final error) => throw error,
    };
  }

  static bool _isOpen(Channel channel, ActiveChatState active) =>
      active.type == ActiveChatType.channel &&
      (active.channelId != null
          ? active.channelId == channel.id
          : active.id == channel.name);

  void _clearUnread(ActiveChatState active) {
    final channels = state.value;
    if (channels == null ||
        !channels.any((c) => c.unreadCount > 0 && _isOpen(c, active))) {
      return;
    }
    state = AsyncData([
      for (final c in channels)
        _isOpen(c, active) ? c.copyWith(unreadCount: 0) : c,
    ]);
  }

  Future<void> refreshUnreadCounts() async {
    if (_pollingUnread || state.isLoading || state.value == null) return;
    final orgId = ref.read(workspaceProvider).selectedWorkspace?.id;
    if (orgId == null) return;
    _pollingUnread = true;
    final version = _unreadVersion;
    try {
      final counts = await ref
          .read(channelRepositoryProvider)
          .fetchChannelUnreadCounts(orgId);
      if (!ref.mounted || version != _unreadVersion) return;
      _updateUnreadCounts(counts);
    } catch (_) {
      // Keep the last known indicators when a refresh fails.
    } finally {
      _pollingUnread = false;
    }
  }

  /// Sets one channel's unread count from a realtime event, without asking
  /// the server for every count. The open channel stays at zero, as in
  /// [refreshUnreadCounts]. A poll already in flight is dropped, so its older
  /// counts cannot overwrite this one.
  void applyUnreadCount(String channelId, int count) {
    final channels = state.value;
    if (channels == null) return;
    _unreadVersion++;
    final active = ref.read(activeChatProvider);
    final showingChannel =
        ref.read(homeSidebarProvider) == HomeSidebarType.home;
    final index = channels.indexWhere((c) => c.id == channelId);
    if (index < 0) return;
    final channel = channels[index];
    final next = showingChannel && _isOpen(channel, active) ? 0 : count;
    if (next == channel.unreadCount) return;
    state = AsyncData([
      for (var i = 0; i < channels.length; i++)
        i == index ? channel.copyWith(unreadCount: next) : channels[i],
    ]);
  }

  void _updateUnreadCounts(Map<String, int> counts) {
    final channels = state.value;
    if (channels == null) return;
    final active = ref.read(activeChatProvider);
    final showingChannel =
        ref.read(homeSidebarProvider) == HomeSidebarType.home;
    Channel update(Channel channel) {
      final count = showingChannel && _isOpen(channel, active)
          ? 0
          : counts[channel.id] ?? 0;
      return count == channel.unreadCount
          ? channel
          : channel.copyWith(unreadCount: count);
    }

    final updated = channels.map(update).toList();
    if (Iterable<int>.generate(
      channels.length,
    ).any((index) => !identical(channels[index], updated[index]))) {
      state = AsyncData(updated);
    }
  }

  bool _isCreating = false;

  /// Creates a channel and returns the outcome to the caller. The list state
  /// is only touched on success, so a create error never shows up as a load
  /// error and the dialog keeps its own error.
  Future<Result<Channel>> createChannel({
    required String name,
    required String description,
    required bool isPrivate,
    String? topic,
  }) async {
    // A second tap before the screen rebuilds must not start a second create.
    if (_isCreating) {
      return const Failure<Channel>(
        ApiFailure(
          message: 'A channel is already being created.',
          kind: ApiFailureKind.client,
        ),
      );
    }

    final String? orgId = ref.read(workspaceProvider).selectedWorkspace?.id;
    final authState = ref.read(authNotifierProvider);
    final String? username =
        authState.user?.username ?? authState.user?.email.split('@').first;

    if (orgId == null || username == null) {
      return const Failure<Channel>(
        ApiFailure(
          message: 'Could not create the channel. Please try again.',
          kind: ApiFailureKind.client,
        ),
      );
    }

    _isCreating = true;
    final Result<Channel> result;
    try {
      result = await ref
          .read(channelRepositoryProvider)
          .createChannel(
            name: name,
            description: description,
            orgId: orgId,
            username: username,
            isPrivate: isPrivate,
            topic: topic,
          );
    } finally {
      _isCreating = false;
    }

    // The workspace changed while creating, and build() has already reloaded
    // the list for the new one, so leave the state alone.
    if (ref.read(workspaceProvider).selectedWorkspace?.id != orgId) {
      return result;
    }

    if (result case Success<Channel>(:final value)) {
      final channels = state.value ?? const <Channel>[];
      state = AsyncData([
        ...channels.where((c) => c.id.isEmpty || c.id != value.id),
        value,
      ]);
    }
    return result;
  }

  Future<bool> updateChannelTopicOrDescription({
    required String channelId,
    String? topic,
    String? description,
  }) async {
    final repository = ref.read(channelRepositoryProvider);
    final result = await repository.updateChannelTopicOrDescription(
      channelId: channelId,
      topic: topic,
      description: description,
    );

    if (result is Success<void>) {
      // Update local state
      final updatedChannels = (state.value ?? const <Channel>[]).map((c) {
        if (c.id == channelId) {
          return Channel(
            id: c.id,
            name: c.name,
            description: description ?? c.description,
            organisationId: c.organisationId,
            isPrivate: c.isPrivate,
            ownerId: c.ownerId,
            archived: c.archived,
            topic: topic ?? c.topic,
            unreadCount: c.unreadCount,
            membersCount: c.membersCount,
            hasAccess: c.hasAccess,
            isStarred: c.isStarred,
          );
        }
        return c;
      }).toList();
      state = AsyncData(updatedChannels);
      return true;
    }
    return false;
  }

  /// Leaves the channel. On success a public channel stays in the list as
  /// not joined, so the directory can offer to join it again, and a private
  /// one is removed. A failure leaves the list as it was and is returned for
  /// the caller to show.
  Future<Result<void>> leaveChannel(String channelId) async {
    final result = await ref
        .read(channelRepositoryProvider)
        .leaveChannel(channelId);
    if (result is Success<void>) {
      state = AsyncData([
        for (final c in state.value ?? const <Channel>[])
          if (c.id != channelId)
            c
          else if (!c.isPrivate)
            c.copyWith(hasAccess: false, unreadCount: 0),
      ]);
    }
    return result;
  }

  /// Joins the channel and, on success, marks it as joined in the list.
  Future<Result<void>> joinChannel(String channelId) async {
    final workspaceId = ref.read(currentOrgIdProvider);
    final eligible =
        !state.isLoading &&
        !state.hasError &&
        (state.value ?? const <Channel>[]).any(
          (channel) =>
              channel.id == channelId &&
              (channel.organisationId.isEmpty ||
                  channel.organisationId == workspaceId) &&
              !channel.hasAccess &&
              !channel.isPrivate &&
              !channel.archived,
        );
    if (workspaceId.isEmpty || !eligible) {
      return const Failure<void>(
        ApiFailure(message: 'Channel is unavailable.'),
      );
    }
    final result = await ref
        .read(channelRepositoryProvider)
        .joinChannel(channelId);
    if (result is Success<void> &&
        ref.read(currentOrgIdProvider) == workspaceId) {
      state = AsyncData([
        for (final c in state.value ?? const <Channel>[])
          if (c.id == channelId) c.copyWith(hasAccess: true) else c,
      ]);
    }
    return result;
  }

  /// Archives or unarchives the channel. On success an archived channel
  /// leaves the list and an unarchived one comes back. A failure leaves the
  /// list as it was and is returned for the caller to show.
  Future<Result<void>> archiveChannel(
    Channel channel, {
    required bool archived,
  }) async {
    final orgId = ref.read(workspaceProvider).selectedWorkspace?.id;
    final result = await ref
        .read(channelRepositoryProvider)
        .archiveChannel(channel.id, archived);
    if (result is! Success<void>) return result;

    ref.invalidate(archivedChannelsProvider);
    // build() has already reloaded the list for a newer workspace.
    if (ref.read(workspaceProvider).selectedWorkspace?.id != orgId) {
      return result;
    }
    final others = [
      for (final c in state.value ?? const <Channel>[])
        if (c.id != channel.id) c,
    ];
    state = AsyncData(
      archived ? others : [...others, channel.copyWith(archived: false)],
    );
    return result;
  }

  final Set<String> _starring = {};

  /// Stars or unstars the channel and stores the state the server answers
  /// with. The endpoint flips the star, so a second call while one is still
  /// running is refused instead of flipping it back.
  Future<Result<bool>> toggleStar(String channelId) async {
    final orgId = ref.read(workspaceProvider).selectedWorkspace?.id;
    if (orgId == null || !_starring.add(channelId)) {
      return const Failure<bool>(
        ApiFailure(
          message: 'Could not update the star. Please try again.',
          kind: ApiFailureKind.client,
        ),
      );
    }

    final Result<bool> result;
    try {
      result = await ref
          .read(channelRepositoryProvider)
          .toggleStarChannel(orgId: orgId, channelId: channelId);
    } finally {
      _starring.remove(channelId);
    }

    // The workspace changed meanwhile, and its list was reloaded.
    if (ref.read(workspaceProvider).selectedWorkspace?.id != orgId) {
      return result;
    }
    if (result case Success<bool>(:final value)) {
      state = AsyncData([
        for (final c in state.value ?? const <Channel>[])
          c.id == channelId ? c.copyWith(isStarred: value) : c,
      ]);
    }
    return result;
  }
}

final channelProvider = AsyncNotifierProvider<ChannelNotifier, List<Channel>>(
  ChannelNotifier.new,
  // A failed load is shown once instead of being retried in the background.
  retry: (_, _) => null,
);
