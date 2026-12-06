import 'dart:async';

import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';

/// The loaded part of a channel's history.
class ChannelHistoryState {
  const ChannelHistoryState({
    required this.messages,
    this.nextPage = 2,
    this.hasMore = false,
    this.isLoadingMore = false,
    this.loadMoreError,
  });

  /// Every loaded message, newest first.
  final List<ChannelMessage> messages;

  /// The page [ChannelHistoryNotifier.loadMore] asks for next.
  final int nextPage;

  /// False only once the last page has been loaded.
  final bool hasMore;

  final bool isLoadingMore;

  /// Set when the last request for an older page failed. Cleared by the next
  /// [ChannelHistoryNotifier.loadMore], which doubles as the retry.
  final Object? loadMoreError;

  ChannelHistoryState copyWith({
    List<ChannelMessage>? messages,
    int? nextPage,
    bool? hasMore,
    bool? isLoadingMore,
    Object? loadMoreError,
    bool clearLoadMoreError = false,
  }) => ChannelHistoryState(
    messages: messages ?? this.messages,
    nextPage: nextPage ?? this.nextPage,
    hasMore: hasMore ?? this.hasMore,
    isLoadingMore: isLoadingMore ?? this.isLoadingMore,
    loadMoreError: clearLoadMoreError
        ? null
        : (loadMoreError ?? this.loadMoreError),
  );
}

/// A channel's history: the newest page first, older pages on [loadMore].
class ChannelHistoryNotifier extends AsyncNotifier<ChannelHistoryState> {
  ChannelHistoryNotifier(this.channelId);

  final String channelId;

  /// The local message store, or null when there is none.
  MessageCache? get _cache {
    try {
      return ref.read(messageCacheProvider);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<ChannelHistoryState> build() async {
    // A rebuild (e.g. after sending) starts from the loaded state; opening
    // the channel starts from nothing. (Riverpod makes a new notifier for
    // each build, so this can't be a field.)
    final opening = !state.hasValue;
    final repository = ref.watch(channelRepositoryProvider);
    final cache = _cache;

    // Opening the channel: show the stored copy of the newest page at once
    // and fetch the current one behind it. A rebuild while open (e.g. after
    // sending) keeps showing what is loaded until the server answers.
    final stored = opening
        ? cache?.channelMessages(
                channelId,
                limit: ChannelRemoteDataSource.messagePageSize,
              ) ??
              const <ChannelMessage>[]
        : const <ChannelMessage>[];
    if (stored.isNotEmpty) {
      AppLogger.d(
        'Showing ${stored.length} stored messages for $channelId',
        tag: 'ChannelHistory',
      );
      unawaited(_refreshStored(repository, cache!));
      // No older pages until the server's newest page is in.
      return ChannelHistoryState(messages: stored);
    }

    final page = await _fetchPage(repository, 1);
    cache?.saveChannelNewest(channelId, page);
    return ChannelHistoryState(
      messages: _merge(const [], page.messages),
      hasMore: page.hasMore,
    );
  }

  /// Replaces the stored copy shown by [build] with the server's newest page.
  /// When the server can't be reached, the stored copy stays.
  Future<void> _refreshStored(
    ChannelRepository repository,
    MessageCache cache,
  ) async {
    try {
      final page = await _fetchPage(repository, 1);
      // A rebuild since then made a new notifier and unmounted this one.
      if (!ref.mounted) return;
      cache.saveChannelNewest(channelId, page);
      state = AsyncData(
        ChannelHistoryState(
          messages: _merge(const [], page.messages),
          hasMore: page.hasMore,
        ),
      );
    } catch (error, stackTrace) {
      AppLogger.w(
        'Could not refresh channel $channelId; showing the stored copy',
        tag: 'ChannelHistory',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  /// Loads the next older page and appends it. Does nothing while a page is
  /// loading or after the last one. After a failure, call it again to retry.
  Future<void> loadMore() async {
    final current = state.value;
    if (current == null || !current.hasMore || current.isLoadingMore) return;

    final loading = current.copyWith(
      isLoadingMore: true,
      clearLoadMoreError: true,
    );
    state = AsyncData(loading);

    // The history can be reloaded (a sent message invalidates it) while this
    // request is out; a late answer must not overwrite the fresh state.
    bool isStale() => !ref.mounted || !identical(state.value, loading);

    try {
      final page = await _fetchPage(
        ref.read(channelRepositoryProvider),
        current.nextPage,
      );
      if (isStale()) return;
      _cache?.saveChannelOlder(channelId, page, pageNumber: current.nextPage);
      final merged = _merge(current.messages, page.messages);
      final added = merged.length - current.messages.length;
      state = AsyncData(
        current.copyWith(
          messages: merged,
          nextPage: current.nextPage + 1,
          // A page with nothing new ends the list, so a backend that ignores
          // `page` cannot keep this loading the same messages.
          hasMore: page.hasMore && added > 0,
          isLoadingMore: false,
          // `current` still holds the error of a failed attempt this retry
          // is answering.
          clearLoadMoreError: true,
        ),
      );
    } catch (error) {
      if (isStale()) return;
      state = AsyncData(
        current.copyWith(isLoadingMore: false, loadMoreError: error),
      );
    }
  }

  Future<ChannelMessagePage> _fetchPage(
    ChannelRepository repository,
    int page,
  ) async {
    final result = await repository.fetchChannelMessages(channelId, page: page);
    return switch (result) {
      Success<ChannelMessagePage>(:final value) => value,
      Failure<ChannelMessagePage>(:final error) => throw error,
    };
  }

  /// [existing] followed by the messages of [incoming] it does not hold yet,
  /// in order. A new message shifts the pages, so a page can repeat the tail
  /// of the one before it.
  List<ChannelMessage> _merge(
    List<ChannelMessage> existing,
    List<ChannelMessage> incoming,
  ) {
    final seen = existing.map((m) => m.dedupeKey).toSet();
    return [
      ...existing,
      for (final message in incoming)
        if (seen.add(message.dedupeKey)) message,
    ];
  }
}

/// A channel's history, newest first.
final channelHistoryProvider = AsyncNotifierProvider.autoDispose
    .family<ChannelHistoryNotifier, ChannelHistoryState, String>(
      ChannelHistoryNotifier.new,
    );

/// The people in a channel, for @mention suggestions in its composer.
final channelMembersProvider = FutureProvider.autoDispose
    .family<List<DmParticipant>, String>((ref, channelId) async {
      final result = await ref
          .watch(channelRepositoryProvider)
          .fetchChannelMembers(channelId);
      return switch (result) {
        Success<List<DmParticipant>>(:final value) => value,
        Failure<List<DmParticipant>>(:final error) => throw error,
      };
    });

/// The usernames of everyone who reacted with a given reaction on a message.
final reactionUsersProvider = FutureProvider.autoDispose
    .family<List<String>, ({String reactionId, String threadId})>((
      ref,
      key,
    ) async {
      final result = await ref
          .watch(channelRepositoryProvider)
          .fetchReactionUsers(
            reactionId: key.reactionId,
            threadId: key.threadId,
          );
      return switch (result) {
        Success<List<String>>(:final value) => value,
        Failure<List<String>>(:final error) => throw error,
      };
    });
