import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zedu/core/core.dart';

StoredMessage _msg(String id, int minute, [String text = '']) => StoredMessage(
  id: id,
  createdAt: DateTime.utc(2026, 12, 5, 10, minute),
  json: {'id': id, 'content': text.isEmpty ? 'text $id' : text},
);

List<String> _ids(List<Map<String, dynamic>> messages) => [
  for (final m in messages) m['id'] as String,
];

void main() {
  late MessageStore store;

  setUp(() => store = MessageStore.inMemory());
  tearDown(() => store.close());

  test('a saved page reads back newest first, JSON unchanged', () {
    store.saveNewestPage('c1', 'dm', [
      _msg('b', 2),
      _msg('a', 1),
      _msg('c', 3),
    ], hasOlder: false);

    expect(_ids(store.messages('c1')), ['c', 'b', 'a']);
    expect(store.messages('c1').first, {'id': 'c', 'content': 'text c'});
    expect(_ids(store.messages('c1', limit: 2)), ['c', 'b']);
    expect(store.messages('other'), isEmpty);
  });

  test('saving the newest page again updates, never duplicates', () {
    store.saveNewestPage('c1', 'dm', [
      _msg('b', 2),
      _msg('a', 1),
    ], hasOlder: false);
    store.saveNewestPage('c1', 'dm', [
      _msg('c', 3),
      _msg('b', 2, 'edited'),
      _msg('a', 1),
    ], hasOlder: false);

    final messages = store.messages('c1');
    expect(_ids(messages), ['c', 'b', 'a']);
    expect(messages[1]['content'], 'edited');
  });

  test(
    'a message missing from the newest page within its span was deleted',
    () {
      store.saveNewestPage('c1', 'dm', [
        _msg('d', 4),
        _msg('c', 3),
        _msg('b', 2),
      ], hasOlder: true);
      store.saveOlderPage(
        'c1',
        'dm',
        [_msg('a', 1)],
        pageNumber: 2,
        hasOlder: false,
      );

      // 'c' was deleted on the server; 'a' is older than the page and stays.
      store.saveNewestPage('c1', 'dm', [
        _msg('d', 4),
        _msg('b', 2),
      ], hasOlder: true);

      expect(_ids(store.messages('c1')), ['d', 'b', 'a']);
    },
  );

  test('a newest page with nothing older is the whole history', () {
    store.saveNewestPage('c1', 'dm', [
      _msg('c', 3),
      _msg('b', 2),
      _msg('a', 1),
    ], hasOlder: false);
    // 'a' was deleted; nothing is older than this page, so it goes too.
    store.saveNewestPage('c1', 'dm', [
      _msg('c', 3),
      _msg('b', 2),
    ], hasOlder: false);
    expect(_ids(store.messages('c1')), ['c', 'b']);
  });

  test('an empty newest page removes nothing', () {
    store.saveNewestPage('c1', 'dm', [_msg('a', 1)], hasOlder: false);
    store.saveNewestPage('c1', 'dm', const [], hasOlder: false);
    expect(_ids(store.messages('c1')), ['a']);
  });

  test('the conversation records its sync and how far back it is stored', () {
    expect(store.conversation('c1'), isNull);
    store.saveNewestPage('c1', 'channel', [_msg('b', 2)], hasOlder: true);
    var info = store.conversation('c1')!;
    expect(info.kind, 'channel');
    expect(info.pagesStored, 1);
    expect(info.hasOlder, isTrue);
    expect(info.syncedAt, isNotNull);

    store.saveOlderPage(
      'c1',
      'channel',
      [_msg('a', 1)],
      pageNumber: 2,
      hasOlder: false,
    );
    info = store.conversation('c1')!;
    expect(info.pagesStored, 2);
    expect(info.hasOlder, isFalse);
    expect(info.messageCount, 2);

    // A later newest page keeps what the older pages said.
    store.saveNewestPage('c1', 'channel', [_msg('b', 2)], hasOlder: true);
    expect(store.conversation('c1')!.hasOlder, isFalse);
    expect(store.conversations().single.conversationId, 'c1');
    expect(store.messageCount, 2);
  });

  test('single messages can be saved, deleted, and a history cleared', () {
    store.saveNewestPage('c1', 'dm', [_msg('a', 1)], hasOlder: false);
    store.saveMessage('c1', _msg('b', 2));
    expect(_ids(store.messages('c1')), ['b', 'a']);

    store.deleteMessage('c1', 'b');
    expect(_ids(store.messages('c1')), ['a']);

    store.clearConversation('c1');
    expect(store.messages('c1'), isEmpty);
    expect(store.conversation('c1'), isNull);
  });

  test('changes names the conversation written to', () async {
    final changed = <String>[];
    final subscription = store.changes.listen(changed.add);
    store.saveNewestPage('c1', 'dm', [_msg('a', 1)], hasOlder: false);
    store.deleteMessage('c2', 'x');
    await Future<void>.delayed(Duration.zero);
    expect(changed, ['c1', 'c2']);
    await subscription.cancel();
  });

  test('older messages past the limit are dropped', () {
    final page = [
      for (var i = 0; i < MessageStore.maxMessagesPerConversation + 5; i++)
        StoredMessage(
          id: 'm$i',
          createdAt: DateTime.utc(2026).add(Duration(seconds: i)),
          json: {'id': 'm$i'},
        ),
    ];
    store.saveOlderPage('c1', 'dm', page, pageNumber: 2, hasOlder: true);
    final kept = store.messages('c1');
    expect(kept.length, MessageStore.maxMessagesPerConversation);
    // The newest are kept.
    expect(kept.first['id'], 'm${page.length - 1}');
  });

  group('on disk', () {
    late Directory dir;
    setUp(() async => dir = await Directory.systemTemp.createTemp('store'));
    tearDown(() async => dir.delete(recursive: true));

    test('survives a restart and is shared by two connections', () {
      final path = '${dir.path}${Platform.pathSeparator}u.sqlite';
      final first = MessageStore.open(path);
      first.saveNewestPage('c1', 'dm', [_msg('a', 1)], hasOlder: false);

      // Another process (e.g. a --cli run) sees the write.
      final second = MessageStore.open(path);
      expect(_ids(second.messages('c1')), ['a']);
      second.saveMessage('c1', _msg('b', 2));
      expect(_ids(first.messages('c1')), ['b', 'a']);
      first.close();
      second.close();

      final reopened = MessageStore.open(path);
      expect(_ids(reopened.messages('c1')), ['b', 'a']);
      reopened.close();

      MessageStore.deleteFiles(path);
      expect(File(path).existsSync(), isFalse);
    });
  });
}
