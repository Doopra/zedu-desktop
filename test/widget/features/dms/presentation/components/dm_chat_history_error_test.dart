import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';

import '../../../../../helpers/helpers.dart';

class MockApi extends Mock implements ApiBaseService {}

class MockDmRepository extends Mock implements DmRepository {}

class MockDraftStore extends Mock implements DmDraftStore {}

// Avoids the GetIt/locator setup the real AuthNotifier needs.
class FakeAuthNotifier extends AuthNotifier {
  @override
  AuthState build() => const AuthState(status: AuthStatus.unauthenticated);
}

void main() {
  // The widgets reach the auth and workspace providers, which read AppConfig.
  setUp(() {
    if (locator.isRegistered<AppConfig>()) locator.unregister<AppConfig>();
    locator.registerSingleton<AppConfig>(
      const AppConfig(apiBaseUrl: 'http://test', usesMockData: false),
    );
  });

  tearDown(() {
    if (locator.isRegistered<AppConfig>()) locator.unregister<AppConfig>();
  });

  Future<void> pumpChat(
    WidgetTester tester,
    MockDmRepository repository, {
    String channelType = 'dm',
  }) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final drafts = MockDraftStore();
    when(() => drafts.load(any())).thenAnswer((_) async => null);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authNotifierProvider.overrideWith(FakeAuthNotifier.new),
          dmRepositoryProvider.overrideWithValue(repository),
          dmDraftStoreProvider.overrideWith((ref) => drafts),
          // Each bubble's Later button reads the server's saved list.
          savedMessagesProvider.overrideWith((ref) async => []),
        ],
        child: buildTestMaterialApp(
          Scaffold(
            body: DmChatArea(
              conversation: DmConversation(
                channelId: 'chat-1',
                username: 'History Tester',
                channelType: channelType,
                participantId: 'user-1',
                previewMessage: '',
                unreadCount: 0,
              ),
            ),
          ),
        ),
      ),
    );
  }

  for (final empty in [false, true]) {
    testWidgets(
      'Retry recovers with ${empty ? 'empty' : 'populated'} DM history',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final api = MockApi();
        final repository = DmRepository(api);
        var attempts = 0;
        when(
          () => api.get<Map<String, dynamic>>(
            path: '/dms/channels/chat-1/threads',
            queryParameters: any(named: 'queryParameters'),
          ),
        ).thenAnswer((_) async {
          attempts++;
          return ApiResponseModel(
            statusCode: 200,
            data: {
              'data': attempts == 1
                  ? 'malformed response'
                  : empty
                  ? null
                  : [
                      {
                        'thread_id': 'm1',
                        'message': 'Hello there',
                        'user_id': 'user-1',
                      },
                    ],
            },
          );
        });
        final drafts = MockDraftStore();
        when(() => drafts.load(any())).thenAnswer((_) async => null);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authNotifierProvider.overrideWith(FakeAuthNotifier.new),
              dmRepositoryProvider.overrideWithValue(repository),
              dmDraftStoreProvider.overrideWith((ref) => drafts),
              // Each bubble's Later button reads the server's saved list.
              savedMessagesProvider.overrideWith((ref) async => []),
            ],
            child: buildTestMaterialApp(
              Scaffold(
                body: DmChatArea(
                  conversation: DmConversation(
                    channelId: 'chat-1',
                    username: 'History Tester',
                    participantId: 'user-1',
                    previewMessage: '',
                    unreadCount: 0,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump();

        expect(find.text("Couldn't load messages."), findsOneWidget);
        expect(find.widgetWithText(TextButton, 'Retry'), findsOneWidget);

        await tester.tap(find.widgetWithText(TextButton, 'Retry'));
        await tester.pump();
        await tester.pump();

        expect(find.text("Couldn't load messages."), findsNothing);
        expect(find.widgetWithText(TextButton, 'Retry'), findsNothing);
        expect(
          find.text('Hello there', findRichText: true),
          empty ? findsNothing : findsOneWidget,
        );
        expect(attempts, 2);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
    );
  }

  for (final channelType in ['dm', 'group_dm']) {
    testWidgets('workspace search jumps to the exact $channelType message', (
      tester,
    ) async {
      final repository = MockDmRepository();
      final old = channelType == 'group_dm';
      final recent = [
        for (var index = 0; index < DmRepository.pageSize; index++)
          {'id': 'm$index', 'content': 'Recent $index', 'user_id': 'user-1'},
      ];
      when(
        () => repository.getMessages('chat-1', page: 1),
      ).thenAnswer((_) async => recent);
      when(() => repository.getMessages('chat-1', page: 2)).thenAnswer(
        (_) async => [
          {
            'id': 'old-hit',
            'content': 'Exact older match',
            'user_id': 'user-1',
          },
        ],
      );
      await pumpChat(tester, repository, channelType: channelType);
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(DmChatArea)),
      );
      container
          .read(messageSearchTargetProvider.notifier)
          .open('chat-1', old ? 'old-hit' : 'm0');
      await tester.pumpAndSettle();
      final exact = find.text(
        old ? 'Exact older match' : 'Recent 0',
        findRichText: true,
      );
      expect(exact.hitTestable(), findsOneWidget);
      expect(
        find.ancestor(
          of: exact,
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Container &&
                widget.key is GlobalKey &&
                widget.color != null,
          ),
        ),
        findsOneWidget,
      );
      if (old) {
        verify(() => repository.getMessages('chat-1', page: 2)).called(1);
      }
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });
  }
}
