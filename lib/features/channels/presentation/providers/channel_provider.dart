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

class ChannelNotifier extends AsyncNotifier<List<Channel>> {
  /// Re-runs the channel load after a failed request.
  void retryLoad() => ref.invalidateSelf();

  @override
  Future<List<Channel>> build() async {
    // Watching the workspace id rebuilds this provider when the workspace
    // changes, and Riverpod drops the result of the older request.
    final orgId = ref.watch(
      workspaceProvider.select((s) => s.selectedWorkspace?.id),
    );
    if (orgId == null) return const [];

    // Opening a channel loads its history, which the server counts as read,
    // so its unread badge goes as soon as it is opened.
    ref.listen(activeChatProvider, (_, next) {
      if (next.type == ActiveChatType.channel) _clearUnread(next);
    });

    final result = await ref
        .read(channelRepositoryProvider)
        .fetchChannels(orgId);

    return switch (result) {
      // The channel on screen has been read already.
      Success<List<Channel>>(:final value) => [
        for (final channel in value)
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
    final result = await ref
        .read(channelRepositoryProvider)
        .joinChannel(channelId);
    if (result is Success<void>) {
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
}

final channelProvider = AsyncNotifierProvider<ChannelNotifier, List<Channel>>(
  ChannelNotifier.new,
  // A failed load is shown once instead of being retried in the background.
  retry: (_, _) => null,
);
