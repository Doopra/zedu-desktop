import 'dart:async';

import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';

/// Polls ALL DM conversations for new messages, not just open ones,
/// so desktop notifications fire even for conversations you haven't opened.
///
/// The per-chat poller in [ChatHistoryNotifier] only runs while a DM is open.
/// This notifier polls every conversation on the list, so a new message in an
/// unopened DM still triggers a desktop notification via
/// [notificationServiceProvider.handleIncomingMessage].
class DmNotificationPollerNotifier extends Notifier<void> {
  /// Seen message IDs per channel, so we don't re-fire a notification on every
  /// poll cycle. A channel has no entry until its first poll, which records the
  /// existing messages without notifying so old history never pops up.
  final Map<String, Set<String>> _seenIds = {};

  /// Active per-conversation poll timers.
  final Map<String, StreamSubscription<void>> _pollingTimers = {};

  /// How often each conversation is polled. While realtime events arrive,
  /// polling is only a fallback and does not notify, because the realtime
  /// event already did.
  static const pollInterval = Duration(seconds: 10);
  static const fallbackPollInterval = Duration(seconds: 60);

  bool get _realtimeConnected => ref.read(realtimeConnectedProvider);

  @override
  void build() {
    ref.onDispose(() {
      for (final channelId in _pollingTimers.keys.toList()) {
        _stopPoller(channelId);
      }
    });

    // Restart every poller at the cadence that matches the connection.
    ref.listen(realtimeConnectedProvider, (previous, next) {
      if (previous == next) return;
      for (final channelId in _pollingTimers.keys.toList()) {
        _pollingTimers.remove(channelId)?.cancel();
        _startPoller(channelId, primeImmediately: false);
      }
    });

    // Start/stop per-conversation pollers whenever the DM list changes.
    ref.listen(dmListProvider, (previous, next) {
      next.whenData((conversations) {
        _syncConversationPollers(conversations);
      });
    });

    // Kick off polling for conversations already in the list.
    final list = ref.read(dmListProvider);
    list.whenData((conversations) {
      _syncConversationPollers(conversations);
    });
  }

  void _syncConversationPollers(List<DmConversation> conversations) {
    final activeIds = <String>{};
    for (final c in conversations) {
      activeIds.add(c.channelId);
      if (!_pollingTimers.containsKey(c.channelId)) {
        _startPoller(c.channelId, primeImmediately: c.isGroupConversation);
      }
    }
    for (final channelId in _pollingTimers.keys.toList()) {
      if (!activeIds.contains(channelId)) {
        _stopPoller(channelId);
      }
    }
  }

  void _startPoller(String channelId, {required bool primeImmediately}) {
    _pollingTimers[channelId] =
        Stream<int>.periodic(
          _realtimeConnected ? fallbackPollInterval : pollInterval,
          (i) => i,
        ).listen((_) {
          unawaited(_checkForNewMessages(channelId));
        });
    if (primeImmediately) {
      // A group can receive a message before the first periodic tick.
      unawaited(_checkForNewMessages(channelId));
    }
  }

  void _stopPoller(String channelId) {
    _pollingTimers[channelId]?.cancel();
    _pollingTimers.remove(channelId);
    _seenIds.remove(channelId);
  }

  /// Records messages a realtime event already announced, so the next poll
  /// does not notify about them again. A conversation not polled yet takes
  /// them in with the rest of its history on its first poll.
  void markDelivered(String channelId, Iterable<String> messageIds) {
    _seenIds[channelId]?.addAll(messageIds);
  }

  Future<void> _checkForNewMessages(String channelId) async {
    try {
      final repository = ref.read(dmRepositoryProvider);
      final fresh = await repository.getMessages(channelId, page: 1);

      // The poller may have been stopped while the request was in flight.
      if (!_pollingTimers.containsKey(channelId)) return;

      final seen = _seenIds[channelId];
      if (seen == null) {
        // First poll: everything returned is history the user already has.
        _seenIds[channelId] = fresh
            .map((msg) => msg['id']?.toString())
            .whereType<String>()
            .toSet();
        return;
      }

      for (final msg in fresh.reversed) {
        final id = msg['id']?.toString();
        if (id == null || seen.contains(id)) continue;

        seen.add(id);

        final currentUserId = ref.read(authNotifierProvider).user?.id ?? '';
        final senderId = (msg['user_id'] ?? msg['userId'])?.toString() ?? '';
        final fromSomeoneElse =
            senderId.isNotEmpty &&
            senderId != currentUserId &&
            senderId != 'me';

        // Process oldest first so every new message can advance the preview
        // and the unread badge during the same poll.
        ref
            .read(dmListProvider.notifier)
            .recordIncomingMessage(
              channelId,
              msg,
              countUnread: fromSomeoneElse,
            );
        if (!fromSomeoneElse || _realtimeConnected) continue;

        final senderName = (msg['sender_name'] ?? msg['username'] ?? 'Someone')
            .toString();
        ref
            .read(notificationServiceProvider)
            .handleIncomingMessage(msg, channelId, senderName);
      }
    } catch (_) {
      // Silent — polling failures should not surface to the UI.
    }
  }
}

final dmNotificationPollerProvider =
    NotifierProvider<DmNotificationPollerNotifier, void>(
      DmNotificationPollerNotifier.new,
    );
