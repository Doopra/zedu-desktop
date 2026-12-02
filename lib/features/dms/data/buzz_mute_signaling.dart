import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:zedu/core/core.dart';

typedef BuzzMuteSignals = Stream<String> Function(String channel);

final buzzMuteSignalsProvider = Provider<BuzzMuteSignals>(
  (ref) => (channel) {
    if (!locator.isRegistered<ApiBaseService>()) return const Stream.empty();
    return _watchMuteEvents(
      locator<ApiBaseService>(),
      locator<AppConfig>().connectUrl,
      channel,
    );
  },
);

Stream<String> _watchMuteEvents(
  ApiBaseService api,
  String url,
  String channel,
) {
  WebSocket? socket;
  Timer? retry;
  var cancelled = false;
  late final StreamController<String> events;

  Future<void> connect() async {
    try {
      final connection = await api.get<Map<String, dynamic>>(
        path: '/token/connection',
      );
      if (cancelled) return;
      final subscription = await api.post<Map<String, dynamic>>(
        path: '/token/subscription',
        data: {'channel': channel},
      );
      if (cancelled) return;
      final connectionToken = connection.data['data'];
      final subscriptionToken = subscription.data['data'];
      if (connectionToken is! Map || subscriptionToken is! Map) {
        throw const FormatException('Missing Buzz signal tokens');
      }
      var connectTimedOut = false;
      final connecting = WebSocket.connect(url).then((ws) {
        if (connectTimedOut || cancelled) unawaited(ws.close());
        return ws;
      });
      final ws = await connecting.timeout(
        const Duration(seconds: 10),
        onTimeout: () {
          connectTimedOut = true;
          throw TimeoutException('Buzz signal connection');
        },
      );
      if (cancelled) {
        await ws.close();
        return;
      }
      socket = ws;
      ws.add(
        jsonEncode({
          'id': 1,
          'connect': {'token': connectionToken['token']},
        }),
      );
      await for (final frame in ws.timeout(const Duration(seconds: 45))) {
        if (frame is! String) continue;
        for (final line in const LineSplitter().convert(frame)) {
          final reply = jsonDecode(line);
          if (reply is! Map) continue;
          if (reply.isEmpty) {
            ws.add('{}');
          } else if (reply['error'] != null) {
            throw const FormatException('Buzz signal subscription rejected');
          } else if (reply['id'] == 1 && reply['connect'] is Map) {
            ws.add(
              jsonEncode({
                'id': 2,
                'subscribe': {
                  'channel': channel,
                  'token': subscriptionToken['token'],
                },
              }),
            );
          } else {
            final push = reply['push'];
            if (push is! Map || push['channel'] != channel) continue;
            final publication = push['pub'];
            final payload = publication is Map ? publication['data'] : null;
            if (payload is! Map) continue;
            final details = payload['data'] ?? payload['content'];
            final event = payload['notification_type'] ?? payload['event'];
            if (event != 'mute_participants') continue;
            final buzzId = details is Map
                ? details['buzz_id']
                : payload['buzz_id'];
            if (buzzId is String && !cancelled) events.add(buzzId);
          }
        }
      }
    } catch (_) {
      if (!cancelled) AppLogger.w('Buzz mute signals disconnected');
    } finally {
      unawaited(socket?.close());
      socket = null;
      if (!cancelled) {
        retry = Timer(const Duration(seconds: 5), () => unawaited(connect()));
      }
    }
  }

  events = StreamController<String>(
    onListen: () => unawaited(connect()),
    onCancel: () {
      cancelled = true;
      retry?.cancel();
      unawaited(socket?.close());
    },
  );
  return events.stream;
}
