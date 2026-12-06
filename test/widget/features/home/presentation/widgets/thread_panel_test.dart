import '../../../../../helpers/helpers.dart';

import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';

class _MockChannelRepository extends Mock implements ChannelRepository {}

class _FakeSecureStorage extends Fake implements SecureStorageService {
  final _values = <String, String>{};

  @override
  Future<String?> readData(String key) async => _values[key];

  @override
  Future<void> writeData(String key, String value) async =>
      _values[key] = value;

  @override
  Future<void> deleteValue(String key) async => _values.remove(key);
}

class _FakeChatHistory extends ChangeNotifier implements ChatHistoryNotifier {
  _FakeChatHistory(this.channelId);

  @override
  final String channelId;

  @override
  List<Map<String, dynamic>> messages = [];

  @override
  String get currentUserId => 'me-1';

  @override
  String get currentUserName => 'Test User';

  @override
  String? get currentUserAvatarUrl => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _MockChannelRepository repository;
  final parent = ChannelMessage(
    id: 't-1',
    threadId: 't-1',
    senderName: 'mark',
    text: 'Please migrate',
    createdAt: DateTime(2026, 9, 28, 17, 59),
    replyCount: 3,
  );

  ChannelMessage reply(String id, String from, String text, int minute) =>
      ChannelMessage(
        id: id,
        threadId: 't-1',
        parentId: 't-1',
        senderName: from,
        userId: from == 'Test User' ? 'me-1' : 'u-$from',
        text: text,
        createdAt: DateTime(2026, 9, 28, 18, minute),
      );

  setUp(() {
    repository = _MockChannelRepository();
    when(
      () => repository.fetchChannelMessages('ch-1', page: any(named: 'page')),
    ).thenAnswer(
      (_) async =>
          Success(ChannelMessagePage(messages: [parent], hasMore: false)),
    );
  });

  void stubReplies(Result<List<ChannelMessage>> result) {
    when(
      () => repository.fetchThreadReplies(channelId: 'ch-1', threadId: 't-1'),
    ).thenAnswer((_) async => result);
  }

  Future<void> pumpPanel(WidgetTester tester, {VoidCallback? onClose}) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          channelRepositoryProvider.overrideWithValue(repository),
          chatHistoryProvider.overrideWith(
            (ref, channelId) => _FakeChatHistory(channelId),
          ),
          dmDraftStoreProvider.overrideWith(
            (ref) => DmDraftStore(
              _FakeSecureStorage(),
              userId: 'user-1',
              orgId: 'org-1',
            ),
          ),
        ],
        retry: (_, _) => null,
        child: buildTestMaterialApp(
          Scaffold(
            body: Row(
              children: [
                const Spacer(),
                ThreadPanel(
                  thread: OpenThread(channelId: 'ch-1', parent: parent),
                  onClose: onClose ?? () {},
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('shows the parent, a replies rule, then the replies in order', (
    tester,
  ) async {
    stubReplies(
      Success([
        reply('r-1', 'Kenny', 'We are already on Zedu', 22),
        reply('r-2', 'mark', 'You need to migrate', 30),
        reply('r-3', 'Kenny', 'Till the end of the week', 39),
      ]),
    );
    await pumpPanel(tester);

    expect(find.text('Thread'), findsOneWidget);
    expect(find.text('3 replies'), findsOneWidget);
    final parentY = tester.getTopLeft(find.text('Please migrate')).dy;
    final ruleY = tester.getTopLeft(find.text('3 replies')).dy;
    final first = tester.getTopLeft(find.text('We are already on Zedu')).dy;
    final last = tester.getTopLeft(find.text('Till the end of the week')).dy;
    expect(parentY, lessThan(ruleY));
    expect(ruleY, lessThan(first));
    expect(first, lessThan(last));
    // In a thread each time carries its day, as in Slack.
    expect(find.textContaining('Sep 28 at'), findsNWidgets(4));
    expect(
      tester.getSize(find.byKey(const Key('thread_panel'))).width,
      AppSizes.threadPanel,
    );
  });

  testWidgets('groups a follow-up reply from the same person', (tester) async {
    stubReplies(
      Success([
        reply('r-1', 'Kenny', 'First line', 22),
        reply('r-2', 'Kenny', 'Second line', 23),
      ]),
    );
    await pumpPanel(tester);

    // The parent and the first reply show names; the follow-up does not.
    expect(find.textContaining('Kenny'), findsOneWidget);
    expect(find.text('Second line'), findsOneWidget);
  });

  testWidgets('sends a reply into the thread and reloads it', (tester) async {
    stubReplies(const Success([]));
    when(
      () => repository.sendThreadReply(
        channelId: any(named: 'channelId'),
        threadId: any(named: 'threadId'),
        content: any(named: 'content'),
        media: any(named: 'media'),
        mentions: any(named: 'mentions'),
      ),
    ).thenAnswer((_) async => const Success(null));
    await pumpPanel(tester);

    expect(find.text('Reply…'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'On it');
    await tester.pump();
    await tester.tap(find.byTooltip('Send message'));
    await tester.pumpAndSettle();

    verify(
      () => repository.sendThreadReply(
        channelId: 'ch-1',
        threadId: 't-1',
        content: any(named: 'content', that: contains('On it')),
        media: any(named: 'media'),
        mentions: any(named: 'mentions'),
      ),
    ).called(1);
    // Reloaded after the send: the first load and one more.
    verify(
      () => repository.fetchThreadReplies(channelId: 'ch-1', threadId: 't-1'),
    ).called(2);
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.controller?.text, isEmpty);
  });

  testWidgets('offers a retry when the replies fail to load', (tester) async {
    stubReplies(Failure(ApiFailure(message: 'boom')));
    await pumpPanel(tester);

    expect(find.text("Couldn't load the replies."), findsOneWidget);
    stubReplies(Success([reply('r-1', 'Kenny', 'Back again', 22)]));
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('Back again'), findsOneWidget);
  });

  testWidgets('the close button closes the thread', (tester) async {
    stubReplies(const Success([]));
    var closed = false;
    await pumpPanel(tester, onClose: () => closed = true);

    await tester.tap(find.byTooltip('Close thread'));
    expect(closed, isTrue);
  });
}
