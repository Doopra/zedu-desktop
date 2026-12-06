import 'dart:async';

import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';

import '../../../helpers/helpers.dart';

class _ChannelRepository extends Mock implements ChannelRepository {}

class _DmRepository extends Mock implements DmRepository {}

class _Auth extends AuthNotifier {
  @override
  AuthState build() => const AuthState();
}

class _ClearStore extends Fake implements DmHistoryClearStore {
  @override
  Future<DateTime?> clearedAt(String channelId) async => null;
}

Map<String, dynamic> _json(String id, int minute) => {
  'thread_id': id,
  'message': 'message $id',
  'username': 'ada',
  'created_at': DateTime.utc(2026, 12, 5, 10, minute).toIso8601String(),
};

ChannelMessagePage _page(List<Map<String, dynamic>> raw, {bool more = false}) =>
    ChannelMessagePage(
      messages: raw.map(ChannelMessage.fromJson).toList(),
      raw: raw,
      hasMore: more,
    );

Map<String, dynamic> _dm(String id, int minute) => {
  'id': id,
  'thread_id': id,
  'content': 'dm $id',
  'user_id': 'other',
  'created_at': DateTime.utc(2026, 12, 5, 10, minute).toIso8601String(),
};

void main() {
  late MessageCache cache;

  setUp(() => cache = MessageCache(MessageStore.inMemory()));
  tearDown(() => cache.store.close());

  test('a DM and a channel with the same id are stored apart', () {
    cache.saveDmNewest('same', [_dm('d1', 1)]);
    cache.saveChannelNewest('same', _page([_json('c1', 2), _json('c2', 1)]));

    expect([for (final m in cache.dmMessages('same')) m['id']], ['d1']);
    expect([for (final m in cache.channelMessages('same')) m.id], ['c1', 'c2']);
    expect(cache.dmConversation('same')!.messageCount, 1);
    expect(cache.channelConversation('same')!.messageCount, 2);
  });

  group('channel history', () {
    late _ChannelRepository repository;

    setUp(() => repository = _ChannelRepository());

    ProviderContainer open() {
      final container = ProviderContainer(
        overrides: [
          channelRepositoryProvider.overrideWithValue(repository),
          messageCacheProvider.overrideWithValue(cache),
        ],
        retry: (_, _) => null,
      );
      addTearDown(container.dispose);
      container.listen(channelHistoryProvider('ch-1'), (_, _) {});
      return container;
    }

    List<String?> ids(ProviderContainer c) => [
      for (final m
          in c.read(channelHistoryProvider('ch-1')).requireValue.messages)
        m.id,
    ];

    test('the first open loads from the server and stores the page', () async {
      when(
        () => repository.fetchChannelMessages('ch-1', page: 1),
      ).thenAnswer((_) async => Success(_page([_json('b', 2), _json('a', 1)])));

      final container = open();
      await container.read(channelHistoryProvider('ch-1').future);

      expect(ids(container), ['b', 'a']);
      expect([for (final m in cache.channelMessages('ch-1')) m.id], ['b', 'a']);
    });

    test(
      'reopening shows the stored copy at once, then the server page',
      () async {
        cache.saveChannelNewest('ch-1', _page([_json('b', 2), _json('a', 1)]));
        final server = Completer<Result<ChannelMessagePage>>();
        when(
          () => repository.fetchChannelMessages('ch-1', page: 1),
        ).thenAnswer((_) => server.future);

        final container = open();
        await container.read(channelHistoryProvider('ch-1').future);

        // Shown before the server answered; no older pages meanwhile.
        expect(ids(container), ['b', 'a']);
        expect(
          container.read(channelHistoryProvider('ch-1')).requireValue.hasMore,
          isFalse,
        );

        // A new message arrived; 'a' is now on page 2.
        server.complete(
          Success(_page([_json('c', 3), _json('b', 2)], more: true)),
        );
        await pumpEventQueue();

        expect(ids(container), ['c', 'b']);
        expect(
          container.read(channelHistoryProvider('ch-1')).requireValue.hasMore,
          isTrue,
        );
        // The store keeps 'a': it is older than this page, and older
        // pages exist.
        expect(
          [for (final m in cache.channelMessages('ch-1')) m.id],
          ['c', 'b', 'a'],
        );
      },
    );

    test('when the server fails, the stored copy stays', () async {
      cache.saveChannelNewest('ch-1', _page([_json('a', 1)]));
      when(() => repository.fetchChannelMessages('ch-1', page: 1)).thenAnswer(
        (_) async => Failure(
          const ApiFailure(message: 'offline', kind: ApiFailureKind.network),
        ),
      );

      final container = open();
      await container.read(channelHistoryProvider('ch-1').future);
      await pumpEventQueue();

      final state = container.read(channelHistoryProvider('ch-1'));
      expect(state.hasError, isFalse);
      expect(ids(container), ['a']);
    });

    test('older pages are stored as they load', () async {
      when(
        () => repository.fetchChannelMessages('ch-1', page: 1),
      ).thenAnswer((_) async => Success(_page([_json('b', 2)], more: true)));
      when(
        () => repository.fetchChannelMessages('ch-1', page: 2),
      ).thenAnswer((_) async => Success(_page([_json('a', 1)])));

      final container = open();
      await container.read(channelHistoryProvider('ch-1').future);
      await container.read(channelHistoryProvider('ch-1').notifier).loadMore();

      expect([for (final m in cache.channelMessages('ch-1')) m.id], ['b', 'a']);
      expect(cache.channelConversation('ch-1')!.pagesStored, 2);
    });
  });

  group('DM history', () {
    late _DmRepository repository;

    setUp(() => repository = _DmRepository());

    ChatHistoryNotifier open() {
      final container = ProviderContainer(
        overrides: [
          dmRepositoryProvider.overrideWithValue(repository),
          authNotifierProvider.overrideWith(_Auth.new),
          dmHistoryClearStoreProvider.overrideWithValue(_ClearStore()),
          messageCacheProvider.overrideWithValue(cache),
        ],
      );
      addTearDown(container.dispose);
      return container.listen(chatHistoryProvider('dm-1'), (_, _) {}).read();
    }

    test('the stored copy shows before the server answers', () async {
      cache.saveDmNewest('dm-1', [_dm('b', 2), _dm('a', 1)]);
      final server = Completer<List<Map<String, dynamic>>>();
      when(
        () => repository.getMessages('dm-1', page: 1),
      ).thenAnswer((_) => server.future);

      final history = open();
      await pumpEventQueue();

      expect(history.isLoading, isFalse);
      expect([for (final m in history.messages) m['id']], ['b', 'a']);
      // No older page is asked for until page 1 comes from the server.
      await history.loadMore();
      verifyNever(() => repository.getMessages('dm-1', page: 2));

      server.complete([_dm('c', 3), _dm('b', 2)]);
      await pumpEventQueue();

      expect([for (final m in history.messages) m['id']], ['c', 'b']);
      expect([for (final m in cache.dmMessages('dm-1')) m['id']], ['c', 'b']);
    });

    test('a failed load keeps the stored copy on screen', () async {
      cache.saveDmNewest('dm-1', [_dm('a', 1)]);
      when(
        () => repository.getMessages('dm-1', page: 1),
      ).thenThrow(Exception('offline'));

      final history = open();
      await pumpEventQueue();

      expect(history.loadFailed, isTrue);
      expect([for (final m in history.messages) m['id']], ['a']);
    });

    test('a message deleted here leaves the store', () async {
      when(
        () => repository.getMessages('dm-1', page: 1),
      ).thenAnswer((_) async => [_dm('b', 2), _dm('a', 1)]);
      when(
        () => repository.deleteMessage(threadId: 'b', channelId: 'dm-1'),
      ).thenAnswer((_) async {});

      final history = open();
      await pumpEventQueue();
      await history.deleteMessage('b');

      expect([for (final m in cache.dmMessages('dm-1')) m['id']], ['a']);
    });
  });
}
