import 'dart:async';

import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';

/// The realtime connection, or null when the app runs on mock data.
final realtimeTransportProvider = Provider<RealtimeTransport?>((ref) {
  if (!locator.isRegistered<AppConfig>() ||
      !locator.isRegistered<ApiBaseService>()) {
    return null;
  }
  final config = locator<AppConfig>();
  if (config.usesMockData) return null;
  final transport = CentrifugeRealtimeTransport(
    url: config.connectUrl,
    api: locator<ApiBaseService>(),
  );
  ref.onDispose(() => unawaited(transport.dispose()));
  return transport;
});

/// Whether realtime events are arriving. While true, the pollers only run as
/// a slow fallback.
final realtimeConnectedProvider =
    NotifierProvider<RealtimeConnectedNotifier, bool>(
      RealtimeConnectedNotifier.new,
    );

class RealtimeConnectedNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  void set(bool connected) {
    if (state != connected) state = connected;
  }
}

/// One publication and the realtime channel it arrived on.
typedef RealtimePublication = ({String channel, Map<String, dynamic> data});

/// Keeps one subscription per realtime channel. [sync] only subscribes to the
/// channels that are new and drops the ones no longer wanted, so a channel
/// that stays wanted keeps its live subscription across rebuilds.
class RealtimeSubscriptions {
  RealtimeSubscriptions(this._transport);

  static const _tag = 'Realtime';

  final RealtimeTransport _transport;
  final _live = <String, (RealtimeChannel, StreamSubscription<Object?>)>{};
  final _leaving = <String, Future<void>>{};
  final _publications = StreamController<RealtimePublication>.broadcast();

  /// Every publication on every subscribed channel.
  Stream<RealtimePublication> get publications => _publications.stream;

  /// The channels currently subscribed.
  Set<String> get channels => _live.keys.toSet();

  /// Subscribes to every channel in [wanted] and unsubscribes from the rest.
  /// A channel that fails to subscribe is logged and left out.
  Future<void> sync(Set<String> wanted) async {
    for (final name in _live.keys.toList()) {
      if (wanted.contains(name)) continue;
      final (channel, listener) = _live.remove(name)!;
      unawaited(listener.cancel());
      _leaving[name] = _unsubscribe(name, channel);
    }
    await Future.wait([
      for (final name in wanted)
        if (!_live.containsKey(name)) _subscribe(name),
    ]);
  }

  Future<void> _unsubscribe(String name, RealtimeChannel channel) async {
    try {
      await channel.unsubscribe();
    } catch (_) {}
    _leaving.remove(name);
  }

  Future<void> _subscribe(String name) async {
    // A channel dropped a moment ago must finish leaving before it is
    // joined again, or the old subscription would be reused and removed.
    final leaving = _leaving[name];
    if (leaving != null) await leaving;
    if (_live.containsKey(name)) return;
    final channel = _transport.channel(name);
    _live[name] = (
      channel,
      channel.messages.listen(
        (data) => _publications.add((channel: name, data: data)),
      ),
    );
    try {
      await channel.subscribe();
    } catch (error) {
      AppLogger.w('Could not subscribe to $name - $error', tag: _tag);
    }
  }

  Future<void> dispose() async {
    await sync(const {});
    await _publications.close();
  }
}

final realtimeSubscriptionsProvider = Provider<RealtimeSubscriptions?>((ref) {
  final transport = ref.watch(realtimeTransportProvider);
  if (transport == null) return null;
  final subscriptions = RealtimeSubscriptions(transport);
  ref.onDispose(() => unawaited(subscriptions.dispose()));
  return subscriptions;
});

/// Listens to the signed-in user's realtime channel in every workspace,
/// `{orgId}/{userId}`, which the backend publishes new messages and unread
/// changes to.
///
/// Events from the selected workspace are applied in full as they arrive: the
/// desktop notification, the conversation's preview and order, the unread
/// counts and the open chat. From the other workspaces only new channel
/// messages are used, for their desktop notification, as the web gets a push
/// for every workspace.
///
/// Rebuilds when the user, the selected workspace or the list of workspaces
/// changes.
class RealtimeNotificationsNotifier extends Notifier<void> {
  static const _tag = 'Realtime';

  @override
  void build() {
    final userId = ref.watch(
      authNotifierProvider.select((s) => s.user?.id ?? ''),
    );
    final orgId = ref.watch(currentOrgIdProvider);
    final workspaceIds = ref.watch(
      workspaceProvider.select(
        (s) => s.workspaces
            .map((w) => w.id)
            .where((id) => id.isNotEmpty)
            .join(','),
      ),
    );
    final transport = ref.watch(realtimeTransportProvider);
    final subscriptions = ref.watch(realtimeSubscriptionsProvider);
    if (transport == null || subscriptions == null) {
      AppLogger.d('Off: mock data', tag: _tag);
      return;
    }

    if (userId.isEmpty || orgId.isEmpty) {
      AppLogger.d('Waiting for sign-in and a workspace', tag: _tag);
      unawaited(_disconnect(transport, subscriptions));
      return;
    }

    final own = '$orgId/$userId';
    final wanted = {
      own,
      for (final id in workspaceIds.split(','))
        if (id.isNotEmpty) '$id/$userId',
    };
    AppLogger.d('Subscribing to ${wanted.join(', ')}', tag: _tag);
    final listeners = <StreamSubscription<Object?>>[
      transport.connectionChanges.listen(_setConnected),
      subscriptions.publications.listen((publication) {
        if (publication.channel == own) {
          handleEvent(publication.data);
        } else if (wanted.contains(publication.channel)) {
          handleOtherWorkspaceEvent(
            publication.channel.split('/').first,
            publication.data,
          );
        }
      }),
    ];
    ref.onDispose(() {
      for (final listener in listeners) {
        unawaited(listener.cancel());
      }
    });

    _setConnected(transport.isConnected);
    unawaited(_start(transport, subscriptions, wanted));
  }

  Future<void> _start(
    RealtimeTransport transport,
    RealtimeSubscriptions subscriptions,
    Set<String> wanted,
  ) async {
    try {
      await subscriptions.sync(wanted);
      if (!transport.isConnected) await transport.connect();
    } catch (error) {
      // The pollers keep running at full speed until the connection is up.
      AppLogger.w('Could not start realtime - $error', tag: _tag);
    }
  }

  Future<void> _disconnect(
    RealtimeTransport transport,
    RealtimeSubscriptions subscriptions,
  ) async {
    _setConnected(false);
    try {
      await subscriptions.sync(const {});
      await transport.disconnect();
    } catch (_) {}
  }

  void _setConnected(bool connected) {
    ref.read(realtimeConnectedProvider.notifier).set(connected);
  }

  /// Applies one realtime publication from a workspace other than the
  /// selected one: a new message or a thread reply there raises its desktop
  /// notification. Everything else waits until that workspace is opened.
  void handleOtherWorkspaceEvent(String orgId, Map<String, dynamic> event) {
    final type = event['notification_type']?.toString() ?? '';
    final rawData = event['data'];
    if (rawData is! Map<String, dynamic>) return;
    switch (type) {
      case 'new_message':
        if (isDirectMessageEvent(rawData)) {
          _notifyDirectMessage(rawData, orgId: orgId);
        } else {
          _notifyChannelMessage(rawData, orgId: orgId);
        }
      case 'thread_reply' || 'thread_notification':
        _notifyThreadReply(type, rawData, orgId: orgId);
    }
  }

  /// Applies one realtime publication. Public so tests can feed events in.
  ///
  /// A `new_message` carries the message itself; its section names the kind
  /// of message (`thread_message`, `reply_message`), not where it was sent, so
  /// its `channel_type` tells a DM from a channel. An `unread_thread_change`
  /// carries the counts, sectioned by DMs or channels.
  void handleEvent(Map<String, dynamic> event) {
    final type = event['notification_type']?.toString() ?? '';
    final section = event['section']?.toString() ?? '';
    final rawData = event['data'];
    final data = rawData is Map<String, dynamic>
        ? rawData
        : const <String, dynamic>{};

    switch (type) {
      case 'new_message':
        if (isDirectMessageEvent(data)) {
          _onDirectMessage(data);
        } else {
          // Every member also gets an `unread_thread_change` for the same
          // message, which updates the badge.
          _onChannelMessage(data);
        }
      case 'thread_reply' || 'thread_notification':
        _notifyThreadReply(type, data);
      case 'unread_thread_change':
        switch (section) {
          case 'dm_channels_section':
            if (ref.exists(dmListProvider)) {
              ref.read(dmListProvider.notifier).applyRealtimeUpdate(data);
            }
          case 'channels_section':
            _onChannelUnread(data);
        }
    }
  }

  /// Whether a `new_message` event is a direct or group message: the server
  /// sets `channel_type` to `DM` for those and to the channel's privacy for
  /// channels.
  static bool isDirectMessageEvent(Map<String, dynamic> data) {
    final channelType = data['channel_type']?.toString().toLowerCase() ?? '';
    return channelType == 'dm' ||
        channelType == 'group_dm' ||
        channelType == 'dm_channel' ||
        channelType == 'group_dm_channel';
  }

  void _onDirectMessage(Map<String, dynamic> data) {
    final channelId = data['channel_id']?.toString() ?? '';
    if (channelId.isEmpty) return;
    final message = _asMessage(data);
    final fromSomeoneElse = _fromSomeoneElse(message);

    ref
        .read(dmNotificationPollerProvider.notifier)
        .markDelivered(channelId, _messageIds(data));
    if (ref.exists(dmListProvider)) {
      ref
          .read(dmListProvider.notifier)
          .recordIncomingMessage(
            channelId,
            message,
            countUnread: fromSomeoneElse,
          );
    }
    _refreshOpenChat(channelId);
    if (!fromSomeoneElse) return;
    _notifyDirectMessage(data);
  }

  /// Raises the desktop notification for a direct message, unless it is the
  /// user's own. [orgId] is the workspace it was sent in, when that is not
  /// the selected one.
  void _notifyDirectMessage(Map<String, dynamic> data, {String? orgId}) {
    final channelId = data['channel_id']?.toString() ?? '';
    if (channelId.isEmpty) return;
    final message = _asMessage(data);
    if (!_fromSomeoneElse(message)) return;
    unawaited(
      ref
          .read(notificationServiceProvider)
          .handleIncomingMessage(
            message,
            channelId,
            _senderName(data),
            orgId: orgId,
          ),
    );
  }

  /// Raises the desktop notification for a reply in one of the user's
  /// threads. [orgId] is the workspace, when not the selected one.
  void _notifyThreadReply(
    String type,
    Map<String, dynamic> data, {
    String? orgId,
  }) {
    final reply = threadReplyFromEvent(type, data);
    if (reply == null || !_fromSomeoneElse(reply.message)) return;
    unawaited(
      ref
          .read(notificationServiceProvider)
          .handleIncomingThreadReply(
            reply.message,
            channelId: reply.channelId,
            channelName: reply.channelName,
            threadId: reply.threadId,
            senderName: reply.senderName,
            isDirect: reply.isDirect,
            orgId: orgId,
          ),
    );
  }

  /// The reply a thread event is about, or null when it has none.
  ///
  /// - `thread_reply` goes to the person who started the thread and carries
  ///   the reply itself.
  /// - `thread_notification` goes to the other participants and carries
  ///   their whole thread list; the reply is the newest message in it, if
  ///   that is under [recent] old (an older one is a list refresh, not a new
  ///   reply).
  static ThreadReplyEvent? threadReplyFromEvent(
    String type,
    Map<String, dynamic> data, {
    DateTime? now,
    Duration recent = const Duration(minutes: 2),
  }) {
    if (type == 'thread_reply') {
      final channelId = (data['channel_id'] ?? data['channels_id'] ?? '')
          .toString();
      final threadId = data['thread_id']?.toString() ?? '';
      if (channelId.isEmpty || threadId.isEmpty) return null;
      return ThreadReplyEvent(
        message: _asMessage(data),
        channelId: channelId,
        channelName: data['channel_name']?.toString() ?? '',
        threadId: threadId,
        senderName: _senderName(data),
        isDirect: isDirectMessageEvent(data),
      );
    }
    if (type != 'thread_notification') return null;
    final threads = data['threads'];
    if (threads is! List) return null;
    Map<String, dynamic>? newest;
    DateTime? newestAt;
    Map<String, dynamic>? newestThread;
    for (final thread in threads.whereType<Map<String, dynamic>>()) {
      final parents = thread['thread_messages'];
      if (parents is! List) continue;
      for (final parent in parents.whereType<Map<String, dynamic>>()) {
        final messages = parent['messages'];
        if (messages is! List) continue;
        for (final message in messages.whereType<Map<String, dynamic>>()) {
          final at = DateTime.tryParse(message['created_at']?.toString() ?? '');
          if (at == null) continue;
          if (newestAt == null || at.isAfter(newestAt)) {
            newest = message;
            newestAt = at;
            newestThread = {...parent, ...thread};
          }
        }
      }
    }
    if (newest == null || newestAt == null || newestThread == null) {
      return null;
    }
    if ((now ?? DateTime.now()).difference(newestAt) > recent) return null;
    final channelId = (newest['channels_id'] ?? newest['channel_id'] ?? '')
        .toString();
    final threadId = (newest['thread_id'] ?? newestThread['thread_id'] ?? '')
        .toString();
    if (channelId.isEmpty || threadId.isEmpty) return null;
    return ThreadReplyEvent(
      message: _asMessage(newest),
      channelId: channelId,
      channelName: newestThread['channel_name']?.toString() ?? '',
      threadId: threadId,
      senderName: _senderName(newest),
      isDirect: isDirectMessageEvent(newestThread),
    );
  }

  void _onChannelMessage(Map<String, dynamic> data) {
    final channelId = data['channel_id']?.toString() ?? '';
    if (channelId.isEmpty) return;
    _refreshOpenChat(channelId);
    _notifyChannelMessage(data);
  }

  /// Raises the desktop notification for a channel message, unless it is the
  /// user's own. [orgId] is the workspace it was posted in, when that is not
  /// the selected one.
  void _notifyChannelMessage(Map<String, dynamic> data, {String? orgId}) {
    final channelId = data['channel_id']?.toString() ?? '';
    if (channelId.isEmpty) return;
    final message = _asMessage(data);
    if (!_fromSomeoneElse(message)) return;

    unawaited(
      ref
          .read(notificationServiceProvider)
          .handleIncomingChannelMessage(
            message,
            channelId: channelId,
            channelName: data['channel_name']?.toString() ?? '',
            senderName: _senderName(data),
            orgId: orgId,
          ),
    );
  }

  /// Applies a channel's unread count from the event. An event without one
  /// falls back to fetching every count.
  void _onChannelUnread(Map<String, dynamic> data) {
    final channelId = data['channels_id']?.toString() ?? '';
    final count = data['thread_count'];
    if (channelId.isEmpty || count is! num) {
      _refreshChannelUnread();
      return;
    }
    if (ref.exists(channelProvider)) {
      ref
          .read(channelProvider.notifier)
          .applyUnreadCount(channelId, count.toInt());
    }
  }

  void _refreshChannelUnread() {
    if (ref.exists(channelProvider)) {
      unawaited(ref.read(channelProvider.notifier).refreshUnreadCounts());
    }
  }

  /// Shows the message in its chat now instead of at the next poll.
  void _refreshOpenChat(String channelId) {
    if (ref.exists(chatHistoryProvider(channelId))) {
      unawaited(ref.read(chatHistoryProvider(channelId)).pollNow());
    }
  }

  /// The event's message in the shape the message list uses: the text is
  /// `content`, not the feed's `message`.
  static Map<String, dynamic> _asMessage(Map<String, dynamic> data) => {
    ...data,
    'content': data['content'] ?? data['message'] ?? '',
  };

  bool _fromSomeoneElse(Map<String, dynamic> message) {
    final currentUserId = ref.read(authNotifierProvider).user?.id ?? '';
    final senderId = (message['user_id'] ?? message['userId'])?.toString();
    return senderId != null &&
        senderId.isNotEmpty &&
        senderId != currentUserId &&
        senderId != 'me';
  }

  static String _senderName(Map<String, dynamic> data) {
    for (final key in const ['full_name', 'username', 'sender_name']) {
      final value = data[key]?.toString().trim() ?? '';
      if (value.isNotEmpty) return value;
    }
    return 'Someone';
  }

  static Iterable<String> _messageIds(Map<String, dynamic> data) => [
    for (final key in const ['id', 'message_id', 'thread_id'])
      if (data[key]?.toString() case final String id when id.isNotEmpty) id,
  ];
}

final realtimeNotificationsProvider =
    NotifierProvider<RealtimeNotificationsNotifier, void>(
      RealtimeNotificationsNotifier.new,
    );

/// A reply in one of the user's threads, read from a realtime event by
/// [RealtimeNotificationsNotifier.threadReplyFromEvent].
class ThreadReplyEvent {
  const ThreadReplyEvent({
    required this.message,
    required this.channelId,
    required this.channelName,
    required this.threadId,
    required this.senderName,
    required this.isDirect,
  });

  final Map<String, dynamic> message;
  final String channelId;
  final String channelName;
  final String threadId;
  final String senderName;
  final bool isDirect;
}
