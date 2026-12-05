import 'dart:async';

import '../../../../../helpers/helpers.dart';
import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';

class _MockDmRepository extends Mock implements DmRepository {}

class _MockNotificationService extends Mock implements NotificationService {}

class _FakeAuthNotifier extends AuthNotifier {
  @override
  AuthState build() => AuthState(
    status: AuthStatus.authenticated,
    user: User(
      id: 'user-1',
      firstName: 'Test',
      lastName: 'User',
      email: 'test@example.com',
      phone: '',
      username: 'testuser',
      isVerified: true,
      isOnboarded: true,
      createdAt: DateTime(2026),
      currentOrg: 'org-1',
      currentOrganisationSlug: 'org-slug',
      avatarUrl: '',
      defaultAvatarUrl: '',
    ),
  );
}

/// Records what the realtime handler asks of the channel list.
class _FakeChannelNotifier extends ChannelNotifier {
  final applied = <(String, int)>[];
  var refreshes = 0;

  @override
  Future<List<Channel>> build() async => const [];

  @override
  void applyUnreadCount(String channelId, int count) =>
      applied.add((channelId, count));

  @override
  Future<void> refreshUnreadCounts() async => refreshes++;
}

class _FakeDmListNotifier extends DmListNotifier {
  @override
  Future<List<DmConversation>> build() async => [
    DmConversation(
      channelId: 'dm-1',
      username: 'Ada',
      participantId: 'user-2',
      previewMessage: 'old',
      unreadCount: 0,
    ),
  ];
}

/// The workspaces the user belongs to; tests change the list.
class _FakeWorkspaceNotifier extends WorkspaceNotifier {
  @override
  WorkspaceState build() => const WorkspaceState();

  void setIds(List<String> ids) => state = WorkspaceState(
    workspaces: [for (final id in ids) Workspace(id: id, name: id, avatar: '')],
  );
}

class _OrgNotifier extends Notifier<String> {
  @override
  String build() => 'org-1';

  void set(String orgId) => state = orgId;
}

final _orgProvider = NotifierProvider<_OrgNotifier, String>(_OrgNotifier.new);

class _FakeChannel implements RealtimeChannel {
  final controller = StreamController<Map<String, dynamic>>.broadcast();
  bool subscribed = false;
  bool unsubscribed = false;

  @override
  Stream<Map<String, dynamic>> get messages => controller.stream;

  @override
  Future<void> subscribe() async => subscribed = true;

  @override
  Future<void> unsubscribe() async => unsubscribed = true;
}

class _FakeTransport implements RealtimeTransport {
  final connection = StreamController<bool>.broadcast();
  final channels = <String, _FakeChannel>{};
  bool connected = false;
  int connects = 0;

  @override
  Stream<bool> get connectionChanges => connection.stream;

  @override
  bool get isConnected => connected;

  @override
  Future<void> connect() async {
    connects++;
    connected = true;
    connection.add(true);
  }

  @override
  Future<void> disconnect() async => connected = false;

  @override
  Future<void> dispose() async {}

  @override
  RealtimeChannel channel(String channel) => channels[channel] = _FakeChannel();
}

/// A `new_message` as the server sends it: DMs come as `thread_message` with
/// `channel_type` DM, top-level channel posts as `reply_message`.
Map<String, dynamic> _event(
  String section, {
  String channelType = 'DM',
  String type = 'new_message',
  String userId = 'user-2',
  String channelId = 'dm-1',
}) => {
  'notification_type': type,
  'section': section,
  'data': {
    'id': 'thread-9',
    'message_id': 'msg-9',
    'thread_id': 'thread-9',
    'channel_id': channelId,
    'channel_name': 'general',
    'channel_type': channelType,
    'user_id': userId,
    'full_name': 'Ada Lovelace',
    'username': 'ada',
    'message': 'hello there',
    'created_at': DateTime.now().toUtc().toIso8601String(),
  },
};

void main() {
  setUpAll(() => registerFallbackValue(<String, dynamic>{}));

  late _FakeTransport transport;
  late _MockNotificationService notifications;
  late ProviderContainer container;

  setUp(() {
    transport = _FakeTransport();
    notifications = _MockNotificationService();
    final repo = _MockDmRepository();
    when(
      () => repo.getMessages(any(), page: any(named: 'page')),
    ).thenAnswer((_) async => []);
    when(
      () => notifications.handleIncomingMessage(any(), any(), any()),
    ).thenAnswer((_) async {});
    when(
      () => notifications.handleIncomingChannelMessage(
        any(),
        channelId: any(named: 'channelId'),
        channelName: any(named: 'channelName'),
        senderName: any(named: 'senderName'),
        orgId: any(named: 'orgId'),
      ),
    ).thenAnswer((_) async {});

    container = ProviderContainer(
      overrides: [
        realtimeTransportProvider.overrideWithValue(transport),
        authNotifierProvider.overrideWith(_FakeAuthNotifier.new),
        currentOrgIdProvider.overrideWith((ref) => ref.watch(_orgProvider)),
        dmRepositoryProvider.overrideWithValue(repo),
        dmListProvider.overrideWith(_FakeDmListNotifier.new),
        notificationServiceProvider.overrideWithValue(notifications),
        channelProvider.overrideWith(_FakeChannelNotifier.new),
        workspaceProvider.overrideWith(_FakeWorkspaceNotifier.new),
      ],
    );
  });

  _FakeWorkspaceNotifier workspaces() =>
      container.read(workspaceProvider.notifier) as _FakeWorkspaceNotifier;

  tearDown(() => container.dispose());

  Future<void> start() async {
    container.listen(dmListProvider, (_, _) {});
    await container.read(dmListProvider.future);
    container.listen(realtimeNotificationsProvider, (_, _) {});
    await pumpEventQueue();
  }

  test('subscribes to the user channel and reports the connection', () async {
    await start();

    expect(transport.channels.keys, ['org-1/user-1']);
    expect(transport.channels['org-1/user-1']!.subscribed, isTrue);
    expect(transport.connects, 1);
    expect(container.read(realtimeConnectedProvider), isTrue);
  });

  test('a new DM updates the conversation and notifies once', () async {
    await start();

    transport.channels['org-1/user-1']!.controller.add(
      _event('thread_message'),
    );
    await pumpEventQueue();

    final conversation = container.read(dmListProvider).value!.single;
    expect(conversation.previewMessage, 'hello there');
    final captured = verify(
      () => notifications.handleIncomingMessage(
        captureAny(),
        'dm-1',
        'Ada Lovelace',
      ),
    ).captured;
    expect((captured.single as Map<String, dynamic>)['content'], 'hello there');
  });

  test('your own message from another device does not notify', () async {
    await start();

    transport.channels['org-1/user-1']!.controller.add(
      _event('thread_message', userId: 'user-1'),
    );
    await pumpEventQueue();

    verifyNever(() => notifications.handleIncomingMessage(any(), any(), any()));
  });

  test('a channel message shows a channel notification', () async {
    await start();

    transport.channels['org-1/user-1']!.controller.add(
      _event('reply_message', channelId: 'ch-1', channelType: 'public'),
    );
    await pumpEventQueue();

    verify(
      () => notifications.handleIncomingChannelMessage(
        any(),
        channelId: 'ch-1',
        channelName: 'general',
        senderName: 'Ada Lovelace',
        orgId: null,
      ),
    ).called(1);
    verifyNever(() => notifications.handleIncomingMessage(any(), any(), any()));
  });

  test('a webhook post in a channel notifies with the bot name', () async {
    await start();

    transport.channels['org-1/user-1']!.controller.add({
      'notification_type': 'new_message',
      'section': 'thread_message',
      'data': {
        'channel_id': 'ch-9',
        'channel_name': 'bookings-notifications',
        'org_id': 'org-1',
        'thread_id': 'thread-1',
        'user_id': '00000000-0000-0000-0000-000000000000',
        'username': 'Bookly Bot',
        'full_name': '',
        'message': 'Booking #HN505103B has not been confirmed',
        'type': 'message',
      },
    });
    await pumpEventQueue();

    final captured = verify(
      () => notifications.handleIncomingChannelMessage(
        captureAny(),
        channelId: 'ch-9',
        channelName: 'bookings-notifications',
        senderName: 'Bookly Bot',
        orgId: null,
      ),
    ).captured;
    expect(
      (captured.single as Map<String, dynamic>)['content'],
      'Booking #HN505103B has not been confirmed',
    );
  });

  group('other workspaces', () {
    test('subscribes to the user channel in every workspace', () async {
      workspaces().setIds(['org-1', 'org-2', 'org-3']);
      await start();

      expect(transport.channels.keys.toSet(), {
        'org-1/user-1',
        'org-2/user-1',
        'org-3/user-1',
      });
      expect(
        transport.channels.values.every((channel) => channel.subscribed),
        isTrue,
      );
    });

    test('a channel message there notifies with its workspace', () async {
      workspaces().setIds(['org-1', 'org-2']);
      await start();

      transport.channels['org-2/user-1']!.controller.add(
        _event('thread_message', channelId: 'ch-2', channelType: 'public'),
      );
      await pumpEventQueue();

      verify(
        () => notifications.handleIncomingChannelMessage(
          any(),
          channelId: 'ch-2',
          channelName: 'general',
          senderName: 'Ada Lovelace',
          orgId: 'org-2',
        ),
      ).called(1);
    });

    test('DMs and unread changes there wait for the switch', () async {
      workspaces().setIds(['org-1', 'org-2']);
      await start();

      final other = transport.channels['org-2/user-1']!.controller;
      other.add(_event('thread_message'));
      other.add({
        'notification_type': 'unread_thread_change',
        'section': 'dm_channels_section',
        'data': {'channel_id': 'dm-1', 'thread_count': 5},
      });
      await pumpEventQueue();

      verifyNever(
        () => notifications.handleIncomingMessage(any(), any(), any()),
      );
      expect(container.read(dmListProvider).value!.single.unreadCount, 0);
    });

    test('a new workspace keeps the live subscriptions', () async {
      workspaces().setIds(['org-1']);
      await start();
      final first = transport.channels['org-1/user-1']!;

      workspaces().setIds(['org-1', 'org-2']);
      container.read(realtimeNotificationsProvider);
      await pumpEventQueue();

      expect(transport.channels['org-1/user-1'], same(first));
      expect(first.unsubscribed, isFalse);
      expect(transport.channels['org-2/user-1']!.subscribed, isTrue);
    });

    test(
      'switching workspace swaps which channel is applied in full',
      () async {
        workspaces().setIds(['org-1', 'org-2']);
        await start();

        container.read(_orgProvider.notifier).set('org-2');
        container.read(realtimeNotificationsProvider);
        await pumpEventQueue();

        expect(transport.channels['org-1/user-1']!.unsubscribed, isFalse);
        transport.channels['org-2/user-1']!.controller.add(
          _event('thread_message'),
        );
        transport.channels['org-1/user-1']!.controller.add(
          _event('reply_message', channelId: 'ch-1', channelType: 'public'),
        );
        await pumpEventQueue();

        verify(
          () => notifications.handleIncomingMessage(any(), 'dm-1', any()),
        ).called(1);
        verify(
          () => notifications.handleIncomingChannelMessage(
            any(),
            channelId: 'ch-1',
            channelName: any(named: 'channelName'),
            senderName: any(named: 'senderName'),
            orgId: 'org-1',
          ),
        ).called(1);
      },
    );
  });

  test('switching workspace moves the subscription', () async {
    await start();

    container.read(_orgProvider.notifier).set('org-2');
    container.read(realtimeNotificationsProvider);
    await pumpEventQueue();

    expect(transport.channels['org-1/user-1']!.unsubscribed, isTrue);
    expect(transport.channels['org-2/user-1']!.subscribed, isTrue);
    expect(transport.connects, 1);
  });

  test('a DM unread update adds a new conversation to the top', () async {
    await start();

    transport.channels['org-1/user-1']!.controller.add({
      'notification_type': 'unread_thread_change',
      'section': 'dm_channels_section',
      'data': {
        'channel_id': 'dm-new',
        'username': 'Grace',
        'participant_id': 'user-3',
        'channel_type': 'dm',
        'thread_count': 1,
        'preview_message': 'first hello',
        'preview_thread': <Map<String, dynamic>>[],
      },
    });
    await pumpEventQueue();

    final list = container.read(dmListProvider).value!;
    expect(list.map((c) => c.channelId), ['dm-new', 'dm-1']);
    expect(list.first.unreadCount, 1);
  });

  test('a DM unread update sets the unread count of a listed DM', () async {
    await start();

    transport.channels['org-1/user-1']!.controller.add({
      'notification_type': 'unread_thread_change',
      'section': 'dm_channels_section',
      'data': {
        'channel_id': 'dm-1',
        'username': 'Ada',
        'participant_id': 'user-2',
        'thread_count': 3,
      },
    });
    await pumpEventQueue();

    final list = container.read(dmListProvider).value!;
    expect(list.single.unreadCount, 3);
  });

  group('channel unread', () {
    _FakeChannelNotifier channels() =>
        container.read(channelProvider.notifier) as _FakeChannelNotifier;

    Future<void> send(Map<String, dynamic> event) async {
      container.listen(channelProvider, (_, _) {});
      await container.read(channelProvider.future);
      await start();
      transport.channels['org-1/user-1']!.controller.add(event);
      await pumpEventQueue();
    }

    test('an unread event sets the count without fetching all', () async {
      await send({
        'notification_type': 'unread_thread_change',
        'section': 'channels_section',
        'data': {'channels_id': 'ch-1', 'thread_count': 4, 'mention_count': 1},
      });

      expect(channels().applied, [('ch-1', 4)]);
      expect(channels().refreshes, 0);
    });

    test('an unread event without a count falls back to fetching', () async {
      await send({
        'notification_type': 'unread_thread_change',
        'section': 'channels_section',
        'data': {'channels_id': 'ch-1'},
      });

      expect(channels().applied, isEmpty);
      expect(channels().refreshes, 1);
    });

    test('a channel message leaves the count to its unread event', () async {
      await send(
        _event('reply_message', channelId: 'ch-1', channelType: 'public'),
      );

      expect(channels().applied, isEmpty);
      expect(channels().refreshes, 0);
    });
  });
}
