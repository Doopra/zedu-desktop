import 'dart:async';
import 'dart:convert';

import 'package:centrifuge/centrifuge.dart' as centrifuge;
import 'package:zedu/core/core.dart';

/// A live connection to the realtime server (Centrifugo).
///
/// Kept behind this interface so the code that reacts to realtime events can
/// be tested without a server.
abstract interface class RealtimeTransport {
  /// Whether the connection is up; emits on every change.
  Stream<bool> get connectionChanges;

  bool get isConnected;

  Future<void> connect();

  Future<void> disconnect();

  /// Disconnects and releases the transport; it cannot be used afterwards.
  Future<void> dispose();

  /// Subscribes to [channel]. Each JSON publication on it arrives on
  /// [RealtimeChannel.messages].
  RealtimeChannel channel(String channel);
}

abstract interface class RealtimeChannel {
  Stream<Map<String, dynamic>> get messages;

  Future<void> subscribe();

  /// Stops the subscription and forgets the channel.
  Future<void> unsubscribe();
}

/// [RealtimeTransport] over Centrifugo. Tokens come from the API
/// (`GET /token/connection`, `POST /token/subscription`), which issues them
/// for one hour; the client asks for new ones when they expire.
class CentrifugeRealtimeTransport implements RealtimeTransport {
  CentrifugeRealtimeTransport({
    required String url,
    required ApiBaseService api,
  }) : _api = api {
    _client = centrifuge.createClient(
      url,
      centrifuge.ClientConfig(getToken: (_) => _connectionToken()),
    );
    _subscriptions.add(_client.connected.listen((_) => _setConnected(true)));
    _subscriptions.add(
      _client.disconnected.listen((_) => _setConnected(false)),
    );
    _subscriptions.add(_client.connecting.listen((_) => _setConnected(false)));
  }

  static const _tag = 'Realtime';

  final ApiBaseService _api;
  late final centrifuge.Client _client;
  final _connection = StreamController<bool>.broadcast();
  final List<StreamSubscription<Object?>> _subscriptions = [];
  bool _connected = false;

  @override
  Stream<bool> get connectionChanges => _connection.stream;

  @override
  bool get isConnected => _connected;

  void _setConnected(bool value) {
    if (_connected == value) return;
    _connected = value;
    AppLogger.d(value ? 'Connected' : 'Disconnected', tag: _tag);
    _connection.add(value);
  }

  Future<String> _connectionToken() async {
    final response = await _api.get<Map<String, dynamic>>(
      path: '/token/connection',
    );
    return ConnectionTokenModel.fromJson(_dataOf(response.data)).token;
  }

  Future<String> _subscriptionToken(String channel) async {
    final response = await _api.post<Map<String, dynamic>>(
      path: '/token/subscription',
      data: {'channel': channel},
    );
    return SubscriptionTokenModel.fromJson(_dataOf(response.data)).token;
  }

  static Map<String, dynamic> _dataOf(Map<String, dynamic>? body) {
    final data = body?['data'];
    return data is Map<String, dynamic> ? data : const {};
  }

  @override
  Future<void> connect() => _client.connect();

  @override
  Future<void> disconnect() async {
    await _client.disconnect();
    _setConnected(false);
  }

  @override
  Future<void> dispose() async {
    await disconnect();
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    _subscriptions.clear();
    await _connection.close();
  }

  @override
  RealtimeChannel channel(String channel) {
    final existing = _client.getSubscription(channel);
    final subscription =
        existing ??
        _client.newSubscription(
          channel,
          centrifuge.SubscriptionConfig(
            getToken: (_) => _subscriptionToken(channel),
          ),
        );
    return _CentrifugeChannel(_client, subscription);
  }
}

class _CentrifugeChannel implements RealtimeChannel {
  _CentrifugeChannel(this._client, this._subscription);

  final centrifuge.Client _client;
  final centrifuge.Subscription _subscription;

  @override
  Stream<Map<String, dynamic>> get messages => _subscription.publication
      .map((event) => decodeRealtimePayload(event.data))
      .where((payload) => payload != null)
      .cast<Map<String, dynamic>>();

  @override
  Future<void> subscribe() => _subscription.subscribe();

  @override
  Future<void> unsubscribe() async {
    await _subscription.unsubscribe();
    await _client.removeSubscription(_subscription);
  }
}

/// Decodes a publication's JSON bytes; anything that is not a JSON object
/// is dropped.
Map<String, dynamic>? decodeRealtimePayload(List<int> bytes) {
  try {
    final decoded = jsonDecode(utf8.decode(bytes));
    return decoded is Map<String, dynamic> ? decoded : null;
  } catch (_) {
    return null;
  }
}
