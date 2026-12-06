import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';

/// The local copy of DM and channel histories, in the shapes the chat
/// screens use: DM messages as the maps `DmRepository.getMessages` returns,
/// channel messages as [ChannelMessage]s built from the server's JSON.
///
/// A failure here is logged and otherwise ignored: the store only speeds
/// things up, so it must never break loading or sending.
class MessageCache {
  MessageCache(this.store);

  final MessageStore store;

  static const dmKind = 'dm';
  static const channelKind = 'channel';
  static const _tag = 'MessageCache';

  /// The store keys DMs and channels apart, so the two JSON shapes never
  /// mix even when one id is used both ways (a channel view also keeps a DM
  /// history for its sends).
  static String dmKey(String channelId) => '$dmKind:$channelId';
  static String channelKey(String channelId) => '$channelKind:$channelId';

  // ── DMs ─────────────────────────────────────────────────────────────────

  /// The stored messages of the DM, newest first.
  List<Map<String, dynamic>> dmMessages(String channelId, {int? limit}) =>
      _guard(() => store.messages(dmKey(channelId), limit: limit), const []);

  /// Saves page 1 of the DM as the server returned it.
  void saveDmNewest(String channelId, List<Map<String, dynamic>> page) =>
      _guard(
        () => store.saveNewestPage(
          dmKey(channelId),
          dmKind,
          _dmRows(page),
          hasOlder: page.length >= DmRepository.pageSize,
        ),
        null,
      );

  /// Saves an older page of the DM.
  void saveDmOlder(
    String channelId,
    List<Map<String, dynamic>> page, {
    required int pageNumber,
  }) => _guard(
    () => store.saveOlderPage(
      dmKey(channelId),
      dmKind,
      _dmRows(page),
      pageNumber: pageNumber,
      hasOlder: page.length >= DmRepository.pageSize,
    ),
    null,
  );

  /// Stores one DM message as it is now (e.g. after an edit here). A message
  /// still sending or failed is not stored.
  void saveDmMessage(String channelId, Map<String, dynamic> message) {
    final rows = _dmRows([message]);
    if (rows.isEmpty) return;
    _guard(() => store.saveMessage(dmKey(channelId), rows.single), null);
  }

  // ── Channels ────────────────────────────────────────────────────────────

  /// The stored messages of the channel, newest first.
  List<ChannelMessage> channelMessages(String channelId, {int? limit}) =>
      _guard(
        () => [
          for (final json in store.messages(
            channelKey(channelId),
            limit: limit,
          ))
            ChannelMessage.fromJson(json),
        ],
        const [],
      );

  /// Saves page 1 of the channel as the server returned it.
  void saveChannelNewest(String channelId, ChannelMessagePage page) => _guard(
    () => store.saveNewestPage(
      channelKey(channelId),
      channelKind,
      _channelRows(page.raw),
      hasOlder: page.hasMore,
    ),
    null,
  );

  /// Saves an older page of the channel.
  void saveChannelOlder(
    String channelId,
    ChannelMessagePage page, {
    required int pageNumber,
  }) => _guard(
    () => store.saveOlderPage(
      channelKey(channelId),
      channelKind,
      _channelRows(page.raw),
      pageNumber: pageNumber,
      hasOlder: page.hasMore,
    ),
    null,
  );

  // ── Both ────────────────────────────────────────────────────────────────

  /// Removes one DM message.
  void deleteDmMessage(String channelId, String messageId) =>
      _guard(() => store.deleteMessage(dmKey(channelId), messageId), null);

  /// Removes one channel message, by its thread id.
  void deleteChannelMessage(String channelId, String threadId) =>
      _guard(() => store.deleteMessage(channelKey(channelId), threadId), null);

  /// What is stored for the DM, or null.
  StoredConversation? dmConversation(String channelId) =>
      _guard(() => store.conversation(dmKey(channelId)), null);

  /// What is stored for the channel, or null.
  StoredConversation? channelConversation(String channelId) =>
      _guard(() => store.conversation(channelKey(channelId)), null);

  /// The stores this process has open, by file, so [deleteForUser] can
  /// close one before deleting its file.
  static final Map<String, MessageStore> _openStores = {};

  /// Opens the store file of [userId], or returns null when there is no
  /// store location (tests).
  static MessageCache? openForUser(String userId) {
    if (!locator.isRegistered<MessageStoreLocation>()) return null;
    final path = locator<MessageStoreLocation>().fileFor(userId);
    final store = MessageStore.open(path);
    _openStores[path] = store;
    return MessageCache(store);
  }

  /// Closes this cache's store.
  void close() {
    final path = store.path;
    if (path != null && identical(_openStores[path], store)) {
      _openStores.remove(path);
    }
    store.close();
  }

  /// Deletes the stored messages of [userId] from this computer, e.g. on
  /// sign-out, closing the store first if it is open.
  static void deleteForUser(String userId) {
    if (!locator.isRegistered<MessageStoreLocation>()) return;
    final path = locator<MessageStoreLocation>().fileFor(userId);
    _openStores.remove(path)?.close();
    try {
      MessageStore.deleteFiles(path);
    } catch (error) {
      AppLogger.w('Could not delete the message store - $error', tag: _tag);
    }
  }

  /// DM messages with an id and a send time; pending and failed sends
  /// (which carry a local `status`) are left out.
  static List<StoredMessage> _dmRows(List<Map<String, dynamic>> page) => [
    for (final message in page)
      if (message['status'] == null)
        ?_row(message['id'], message['created_at'], message),
  ];

  static List<StoredMessage> _channelRows(List<Map<String, dynamic>> raw) => [
    for (final json in raw)
      ?_row(json['thread_id'] ?? json['id'], json['created_at'], json),
  ];

  static StoredMessage? _row(
    Object? id,
    Object? createdAt,
    Map<String, dynamic> json,
  ) {
    final key = id?.toString().trim() ?? '';
    final time = DateTime.tryParse(createdAt?.toString() ?? '');
    if (key.isEmpty || time == null) return null;
    return StoredMessage(id: key, createdAt: time, json: json);
  }

  T _guard<T>(T Function() body, T fallback) {
    try {
      return body();
    } catch (error) {
      AppLogger.w('Message store call failed - $error', tag: _tag);
      return fallback;
    }
  }
}
