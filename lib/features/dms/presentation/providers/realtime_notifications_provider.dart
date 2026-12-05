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

/// Listens to the signed-in user's realtime channel, `{orgId}/{userId}`, which
/// the backend publishes new messages and unread changes to, and applies each
/// event as it arrives: the desktop notification, the conversation's preview
/// and order, the unread counts and the open chat.
///
/// Rebuilds when the user or the workspace changes, so the subscription
/// always follows the selected workspace.
class RealtimeNotificationsNotifier extends Notifier<void> {
  static const _tag = 'Realtime';

  @override
  void build() {
    final userId = ref.watch(
      authNotifierProvider.select((s) => s.user?.id ?? ''),
    );
    final orgId = ref.watch(currentOrgIdProvider);
    final transport = ref.watch(realtimeTransportProvider);
    if (transport == null) {
      AppLogger.d('Off: mock data', tag: _tag);
      return;
    }

    if (userId.isEmpty || orgId.isEmpty) {
      AppLogger.d('Waiting for sign-in and a workspace', tag: _tag);
      unawaited(_disconnect(transport));
      return;
    }

    AppLogger.d('Subscribing to $orgId/$userId', tag: _tag);
    final channel = transport.channel('$orgId/$userId');
    final subscriptions = <StreamSubscription<Object?>>[
      transport.connectionChanges.listen(_setConnected),
      channel.messages.listen(handleEvent),
    ];
    ref.onDispose(() {
      for (final subscription in subscriptions) {
        unawaited(subscription.cancel());
      }
      unawaited(channel.unsubscribe());
    });

    _setConnected(transport.isConnected);
    unawaited(_start(transport, channel));
  }

  Future<void> _start(
    RealtimeTransport transport,
    RealtimeChannel channel,
  ) async {
    try {
      await channel.subscribe();
      if (!transport.isConnected) await transport.connect();
    } catch (error) {
      // The pollers keep running at full speed until the connection is up.
      AppLogger.w('Could not start realtime - $error', tag: _tag);
    }
  }

  Future<void> _disconnect(RealtimeTransport transport) async {
    _setConnected(false);
    try {
      await transport.disconnect();
    } catch (_) {}
  }

  void _setConnected(bool connected) {
    ref.read(realtimeConnectedProvider.notifier).set(connected);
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

    unawaited(
      ref
          .read(notificationServiceProvider)
          .handleIncomingMessage(message, channelId, _senderName(data)),
    );
  }

  void _onChannelMessage(Map<String, dynamic> data) {
    final channelId = data['channel_id']?.toString() ?? '';
    if (channelId.isEmpty) return;
    final message = _asMessage(data);
    _refreshOpenChat(channelId);
    if (!_fromSomeoneElse(message)) return;

    unawaited(
      ref
          .read(notificationServiceProvider)
          .handleIncomingChannelMessage(
            message,
            channelId: channelId,
            channelName: data['channel_name']?.toString() ?? '',
            senderName: _senderName(data),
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
