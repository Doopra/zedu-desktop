import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';

/// The outcome of [MessageSyncService.syncDm] or
/// [MessageSyncService.syncChannel].
class MessageSyncResult {
  const MessageSyncResult({
    required this.pages,
    required this.fetched,
    required this.stored,
    required this.hasOlder,
  });

  /// Pages fetched from the server.
  final int pages;

  /// Messages the server returned.
  final int fetched;

  /// Messages stored for the conversation afterwards.
  final int stored;

  /// Whether the server has older messages than those fetched.
  final bool hasOlder;
}

/// Fetches pages of a history from the server into the [MessageCache], the
/// same way the chat screens save what they load. Used by `--cli`.
class MessageSyncService {
  MessageSyncService({
    required this.dmRepository,
    required this.channelRepository,
    required this.cache,
  });

  final DmRepository dmRepository;
  final ChannelRepository channelRepository;
  final MessageCache cache;

  /// Fetches up to [pages] pages of the DM, newest first, and stores them.
  Future<MessageSyncResult> syncDm(String channelId, {int pages = 1}) async {
    var fetched = 0;
    var fetchedPages = 0;
    var hasOlder = true;
    for (var page = 1; page <= pages && hasOlder; page++) {
      final messages = await dmRepository.getMessages(channelId, page: page);
      fetchedPages++;
      fetched += messages.length;
      hasOlder = messages.length >= DmRepository.pageSize;
      if (page == 1) {
        cache.saveDmNewest(channelId, messages);
      } else {
        cache.saveDmOlder(channelId, messages, pageNumber: page);
      }
    }
    return MessageSyncResult(
      pages: fetchedPages,
      fetched: fetched,
      stored: cache.dmConversation(channelId)?.messageCount ?? 0,
      hasOlder: hasOlder,
    );
  }

  /// Fetches up to [pages] pages of the channel, newest first, and stores
  /// them.
  Future<MessageSyncResult> syncChannel(
    String channelId, {
    int pages = 1,
  }) async {
    var fetched = 0;
    var fetchedPages = 0;
    var hasOlder = true;
    for (var page = 1; page <= pages && hasOlder; page++) {
      final result = await channelRepository.fetchChannelMessages(
        channelId,
        page: page,
      );
      final value = switch (result) {
        Success<ChannelMessagePage>(:final value) => value,
        Failure<ChannelMessagePage>(:final error) => throw error,
      };
      fetchedPages++;
      fetched += value.messages.length;
      hasOlder = value.hasMore;
      if (page == 1) {
        cache.saveChannelNewest(channelId, value);
      } else {
        cache.saveChannelOlder(channelId, value, pageNumber: page);
      }
    }
    return MessageSyncResult(
      pages: fetchedPages,
      fetched: fetched,
      stored: cache.channelConversation(channelId)?.messageCount ?? 0,
      hasOlder: hasOlder,
    );
  }
}
