import 'dart:async';

import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';

final currentOrgIdProvider = Provider<String>((ref) {
  final workspace = ref.watch(workspaceProvider).selectedWorkspace;
  return workspace?.id ?? '';
});

final dmListProvider =
    AsyncNotifierProvider<DmListNotifier, List<DmConversation>>(() {
      return DmListNotifier();
    });

class SelectedDmNotifier extends Notifier<DmConversation?> {
  @override
  DmConversation? build() {
    // A conversation belongs to the active workspace. Rebuild and clear the
    // selection when that workspace changes so it cannot remain the composer
    // target for a different workspace.
    ref.watch(currentOrgIdProvider);
    return null;
  }

  void select(DmConversation? conversation) {
    state = conversation;
  }
}

final selectedDmProvider =
    NotifierProvider<SelectedDmNotifier, DmConversation?>(
      SelectedDmNotifier.new,
    );

class DmConversationActions {
  final Set<String> pinnedIds;
  final Set<String> deletedIds;

  const DmConversationActions({
    this.pinnedIds = const {},
    this.deletedIds = const {},
  });

  DmConversationActions copyWith({
    Set<String>? pinnedIds,
    Set<String>? deletedIds,
  }) => DmConversationActions(
    pinnedIds: pinnedIds ?? this.pinnedIds,
    deletedIds: deletedIds ?? this.deletedIds,
  );
}

class DmConversationActionsNotifier extends Notifier<DmConversationActions> {
  /// Where this user's pins are remembered (null while signed out).
  String? _pinnedKey;

  /// Unpinned while the saved pins were still loading, so the restore must
  /// not bring them back.
  final Set<String> _unpinnedWhileRestoring = {};

  @override
  DmConversationActions build() {
    // Rebuilt for each signed-in user, so one account never sees another's pins.
    final userId = dmPreferencesUserId(ref);
    _pinnedKey = userId == null || userId.isEmpty
        ? null
        : DmPreferencesStore.pinnedKey(userId);
    final key = _pinnedKey;
    _unpinnedWhileRestoring.clear();
    if (key != null) _restorePinned(key);
    return const DmConversationActions();
  }

  Future<void> _restorePinned(String key) async {
    final saved = await ref.read(dmPreferencesStoreProvider).read(key);
    if (!ref.mounted || _pinnedKey != key) return;
    final unpinned = Set<String>.of(_unpinnedWhileRestoring);
    _unpinnedWhileRestoring.clear();
    if (saved.isEmpty) return;
    // Keep anything pinned while the saved list was loading, and leave out
    // anything unpinned meanwhile: the latest action wins.
    state = state.copyWith(
      pinnedIds: {...saved.difference(unpinned), ...state.pinnedIds},
    );
  }

  void togglePinned(String channelId) {
    final ids = Set<String>.from(state.pinnedIds);
    if (ids.remove(channelId)) {
      _unpinnedWhileRestoring.add(channelId);
    } else {
      ids.add(channelId);
      _unpinnedWhileRestoring.remove(channelId);
    }
    state = state.copyWith(pinnedIds: ids);
    final key = _pinnedKey;
    if (key != null) {
      unawaited(ref.read(dmPreferencesStoreProvider).write(key, ids));
    }
  }

  /// Deletes the conversation on the server, then hides it from the list
  /// until the next refresh drops it and discards its draft. Closes it only
  /// if it's still the open DM. Returns false if the request failed.
  Future<bool> delete(String channelId) async {
    final orgId = ref.read(currentOrgIdProvider);
    if (orgId.isEmpty) return false;
    try {
      await ref
          .read(dmRepositoryProvider)
          .deleteConversation(orgId: orgId, channelId: channelId);
    } catch (_) {
      return false;
    }
    state = state.copyWith(deletedIds: {...state.deletedIds, channelId});
    ref.read(dmDraftStoreProvider).clear(channelId);
    if (ref.read(selectedDmProvider)?.channelId == channelId) {
      ref.read(selectedDmProvider.notifier).select(null);
    }
    return true;
  }
}

final dmConversationActionsProvider =
    NotifierProvider<DmConversationActionsNotifier, DmConversationActions>(
      DmConversationActionsNotifier.new,
    );

class DmListNotifier extends AsyncNotifier<List<DmConversation>> {
  final Map<String, DateTime> _readActivity = {};
  int _currentPage = 1;
  bool _hasMore = true;

  /// Changes on every reload, so a page still in flight from before can be
  /// dropped.
  int _listVersion = 0;

  /// The list version of the "load more" call in flight, so a second scroll
  /// does not fetch and append the same page again.
  int? _loadingMoreVersion;

  bool get hasMore => _hasMore;

  /// The last "load more" failed (offline, expired session). The DMs already
  /// loaded stay, and the sidebar offers a retry, which asks for the same
  /// page again.
  bool get loadMoreFailed => _loadMoreFailed;
  bool _loadMoreFailed = false;

  @override
  Future<List<DmConversation>> build() async {
    final orgId = ref.watch(currentOrgIdProvider);
    _readActivity.clear();
    // Opening a conversation reads it (the history request marks it read on
    // the server), so its badge clears at once. The selected snapshot keeps
    // its count for the chat's jump-to-unread marker.
    ref.listen(selectedDmProvider, (previous, next) {
      if (next != null && previous?.channelId != next.channelId) {
        _clearUnread(next.channelId);
      }
    });
    ref.listen(homeSidebarProvider, (_, next) {
      if (next != HomeSidebarType.dms) return;
      final selected = ref.read(selectedDmProvider);
      if (selected != null) _clearUnread(selected.channelId);
    });
    _listVersion++;
    _loadMoreFailed = false;
    _loadingMoreVersion = null;
    if (orgId.isEmpty) return const [];

    _currentPage = 1;
    _hasMore = true;
    return _fetchPage(orgId, 1);
  }

  Future<List<DmConversation>> _fetchPage(String orgId, int page) async {
    final repository = ref.read(dmRepositoryProvider);
    final version = _listVersion;
    final results = await repository.getConversations(orgId: orgId, page: page);
    if (version == _listVersion) {
      _hasMore = results.hasMore;
    }
    final usesMockData =
        locator.isRegistered<AppConfig>() && locator<AppConfig>().usesMockData;
    if (usesMockData && results.conversations.isEmpty && page == 1) {
      return [
        DmConversation(
          channelId: 'mock-channel-id-123',
          username: 'Test User',
          participantId: 'mock-user-id',
          previewMessage:
              'This is a test conversation. Tap to test the composer.',
          unreadCount: 0,
        ),
      ];
    }

    return [
      for (final conversation in results.conversations)
        if (_readActivity[conversation.channelId]
            case final DateTime readActivity
            when !conversation.lastActivityAt.isAfter(readActivity))
          conversation.withUnreadCount(0)
        else
          conversation,
    ];
  }

  Future<void> loadMore() async {
    if (!_hasMore) return;
    // A scroll can end several times before the first page arrives. Both calls
    // would fetch the same page and append it, showing every row twice.
    if (_loadingMoreVersion == _listVersion) return;
    final orgId = ref.read(currentOrgIdProvider);
    if (orgId.isEmpty) return;

    final current = state.value ?? [];
    final version = _listVersion;
    _loadingMoreVersion = version;
    // Only count the page once it has loaded, so a failed load is asked for
    // again on the next scroll instead of being skipped.
    final page = _currentPage + 1;
    try {
      final List<DmConversation> next;
      try {
        next = await _fetchPage(orgId, page);
      } catch (error) {
        if (version != _listVersion) return;
        AppLogger.w('Could not load DM page $page - $error', tag: 'DmList');
        _loadMoreFailed = true;
        // A new list, so the sidebar rebuilds and shows the retry.
        state = AsyncValue.data([...current]);
        return;
      }
      if (version != _listVersion) return;
      _currentPage = page;
      _loadMoreFailed = false;
      // A conversation can arrive between two page requests, shifting the
      // offset and returning one already listed. Keep the list unique too.
      final knownKeys = current.map((c) => c.conversationKey).toSet();
      state = AsyncValue.data([
        ...current,
        ...next.where((c) => knownKeys.add(c.conversationKey)),
      ]);
    } finally {
      if (_loadingMoreVersion == version) _loadingMoreVersion = null;
    }
  }

  void _clearUnread(String channelId) {
    final current = state.value;
    if (current == null) return;
    final conversation = current
        .where((item) => item.channelId == channelId)
        .firstOrNull;
    if (conversation == null) return;
    _readActivity[channelId] = conversation.lastActivityAt;
    if (!conversation.isUnread) return;
    state = AsyncData([
      for (final item in current)
        item.channelId == channelId ? item.withUnreadCount(0) : item,
    ]);
  }

  /// Applies a realtime unread update, which carries the conversation in the
  /// same shape as the list endpoint. A conversation already listed takes the
  /// server's unread count (zero while it is open) and its newest message; a
  /// conversation not listed yet, such as a first message from someone, is
  /// added to the top.
  void applyRealtimeUpdate(Map<String, dynamic> json) {
    final current = state.value;
    if (current == null) return;
    final DmConversation update;
    try {
      update = DmConversation.fromJson(json);
    } catch (_) {
      return;
    }
    if (update.channelId.isEmpty) return;

    final index = current.indexWhere((c) => c.channelId == update.channelId);
    if (index < 0) {
      // A DM just started with someone listed without a channel takes the
      // place of that row instead of sitting beside it.
      state = AsyncValue.data([
        update,
        ...current.where((c) => !_isPlaceholderFor(c, update)),
      ]);
      return;
    }

    final latest = update.previewThreads.firstOrNull;
    if (latest != null) {
      recordIncomingMessage(update.channelId, {
        'thread_id': latest.threadId,
        'content': latest.message,
        'user_id': latest.userId,
        'username': latest.username,
        'created_at': latest.createdAt.toUtc().toIso8601String(),
      });
    }
    final isOpen =
        ref.read(homeSidebarProvider) == HomeSidebarType.dms &&
        ref.read(selectedDmProvider)?.channelId == update.channelId;
    final list = state.value ?? current;
    state = AsyncValue.data([
      for (final item in list)
        item.channelId == update.channelId
            ? item.withUnreadCount(isOpen ? 0 : update.unreadCount)
            : item,
    ]);
  }

  /// Swaps the row for someone listed without a channel for [started], the
  /// DM the server has just created with them, keeping its place.
  void replaceStarted(DmConversation started) {
    final current = state.value;
    if (current == null || started.channelId.isEmpty) return;
    final placeholder = current.indexWhere(
      (c) => _isPlaceholderFor(c, started),
    );
    if (placeholder < 0) return;
    state = AsyncValue.data([
      for (final (i, item) in current.indexed)
        if (i == placeholder)
          started
        else if (item.channelId != started.channelId)
          item,
    ]);
  }

  static bool _isPlaceholderFor(DmConversation row, DmConversation started) =>
      row.channelId.isEmpty &&
      row.participantId.isNotEmpty &&
      row.participantId == started.participantId;

  /// Records a message that just arrived in [channelId], so the conversation
  /// shows it as its preview and moves up the recent-activity order. A message
  /// older than what the list already shows, or for a channel not in the list,
  /// changes nothing.
  void recordIncomingMessage(
    String channelId,
    Map<String, dynamic> message, {
    bool countUnread = false,
  }) {
    final current = state.value;
    if (current == null) return;
    final index = current.indexWhere((c) => c.channelId == channelId);
    if (index < 0) return;
    final createdAt = DateTime.tryParse(
      message['created_at']?.toString() ?? '',
    )?.toLocal();
    if (createdAt == null) return;
    final conversation = current[index];
    final threadId = (message['thread_id'] ?? message['id'] ?? '').toString();
    if (conversation.hasActivity &&
        !createdAt.isAfter(conversation.lastActivityAt) &&
        !(conversation.isGroupConversation &&
            countUnread &&
            createdAt.isAtSameMomentAs(conversation.lastActivityAt) &&
            threadId.isNotEmpty &&
            conversation.lastThreadId != threadId &&
            !conversation.previewThreads.any(
              (thread) => thread.threadId == threadId,
            ))) {
      return;
    }
    final thread = DmPreviewThread(
      threadId: threadId,
      message: notificationPreview(
        (message['content'] ?? message['message'] ?? '').toString(),
      ),
      userId: (message['user_id'] ?? message['userId'] ?? '').toString(),
      username: (message['username'] ?? message['sender_name'] ?? '')
          .toString(),
      createdAt: createdAt,
    );
    var unreadCount = conversation.unreadCount;
    if (conversation.isGroupConversation && countUnread) {
      final isOpen =
          ref.read(homeSidebarProvider) == HomeSidebarType.dms &&
          ref.read(selectedDmProvider)?.channelId == channelId;
      if (isOpen) {
        _readActivity[channelId] = createdAt;
        unreadCount = 0;
      } else {
        unreadCount++;
      }
    }
    state = AsyncValue.data([
      for (var i = 0; i < current.length; i++)
        i == index
            ? conversation.withLatestMessage(thread, unreadCount: unreadCount)
            : current[i],
    ]);
  }

  Future<void> refresh() async {
    final orgId = ref.read(currentOrgIdProvider);
    if (orgId.isEmpty) return;

    _listVersion++;
    _loadMoreFailed = false;
    _loadingMoreVersion = null;
    _currentPage = 1;
    _hasMore = true;
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(() => _fetchPage(orgId, 1));
  }
}

class DmSearchResultsNotifier extends AsyncNotifier<List<DmConversation>> {
  DmSearchResultsNotifier(this.search);

  final String search;
  int _currentPage = 1;
  bool _hasMore = true;
  int _searchVersion = 0;

  bool get hasMore => _hasMore;

  @override
  Future<List<DmConversation>> build() async {
    final query = search.trim();
    if (query.isEmpty) return const [];
    final orgId = ref.watch(currentOrgIdProvider);
    if (orgId.isEmpty) return const [];

    _searchVersion++;
    _currentPage = 1;
    _hasMore = true;
    return _fetchPage(orgId, 1, query);
  }

  Future<List<DmConversation>> _fetchPage(
    String orgId,
    int page,
    String query,
  ) async {
    final repository = ref.read(dmRepositoryProvider);
    final version = _searchVersion;
    final results = await repository.getConversations(
      orgId: orgId,
      page: page,
      search: query,
    );
    if (version == _searchVersion) {
      _hasMore = results.hasMore;
    }
    return results.conversations;
  }

  Future<void> loadMore() async {
    if (!_hasMore) return;
    final query = search.trim();
    if (query.isEmpty) return;
    final orgId = ref.read(currentOrgIdProvider);
    if (orgId.isEmpty) return;

    final current = state.value ?? [];
    final version = _searchVersion;
    final page = _currentPage + 1;
    final next = await _fetchPage(orgId, page, query);
    if (version != _searchVersion) return;
    _currentPage = page;
    state = AsyncValue.data([...current, ...next]);
  }

  Future<void> refresh() async {
    final query = search.trim();
    if (query.isEmpty) return;
    final orgId = ref.read(currentOrgIdProvider);
    if (orgId.isEmpty) return;

    _searchVersion++;
    _currentPage = 1;
    _hasMore = true;
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(() => _fetchPage(orgId, 1, query));
  }
}

final dmSearchResultsProvider = AsyncNotifierProvider.autoDispose
    .family<DmSearchResultsNotifier, List<DmConversation>, String>(
      DmSearchResultsNotifier.new,
    );
