import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';

import '../../../../../helpers/helpers.dart';

class MockDmRepository extends Mock implements DmRepository {}

class MockDraftStore extends Mock implements DmDraftStore {}

// Avoids the GetIt/locator setup the real AuthNotifier needs.
class FakeAuthNotifier extends AuthNotifier {
  @override
  AuthState build() => const AuthState(status: AuthStatus.unauthenticated);
}

class _EmptyDmList extends DmListNotifier {
  @override
  Future<List<DmConversation>> build() async => const [];
}

void main() {
  setUp(() {
    if (locator.isRegistered<AppConfig>()) locator.unregister<AppConfig>();
    locator.registerSingleton<AppConfig>(
      const AppConfig(apiBaseUrl: 'http://test', usesMockData: false),
    );
  });

  tearDown(() {
    if (locator.isRegistered<AppConfig>()) locator.unregister<AppConfig>();
  });

  // Someone in the DM list you haven't messaged yet: no channel.
  final notStarted = DmConversation(
    channelId: '',
    username: 'New Person',
    participantId: 'user-9',
    previewMessage: '',
    unreadCount: 0,
  );

  // Closing the chat disposes its history, which stops the poll timer.
  Future<void> unmount(WidgetTester tester, ProviderContainer container) async {
    await tester.pumpWidget(const SizedBox());
    container.dispose();
    await tester.pump(const Duration(seconds: 1));
  }

  Future<ProviderContainer> pumpChat(
    WidgetTester tester,
    MockDmRepository repository,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final drafts = MockDraftStore();
    when(() => drafts.load(any())).thenAnswer((_) async => null);
    final container = ProviderContainer(
      overrides: [
        authNotifierProvider.overrideWith(FakeAuthNotifier.new),
        dmRepositoryProvider.overrideWithValue(repository),
        dmDraftStoreProvider.overrideWith((ref) => drafts),
        savedMessagesProvider.overrideWith((ref) async => []),
        currentOrgIdProvider.overrideWithValue('org-1'),
        dmListProvider.overrideWith(_EmptyDmList.new),
      ],
    );
    container.read(selectedDmProvider.notifier).select(notStarted);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: buildTestMaterialApp(
          Scaffold(
            body: Consumer(
              builder: (context, ref, _) => DmChatArea(
                conversation: ref.watch(selectedDmProvider) ?? notStarted,
              ),
            ),
          ),
        ),
      ),
    );
    return container;
  }

  testWidgets('a DM with no channel is started, then its history loads', (
    tester,
  ) async {
    final repository = MockDmRepository();
    when(
      () =>
          repository.openConversation(orgId: 'org-1', participantId: 'user-9'),
    ).thenAnswer((_) async => (channelId: 'dm-9', participantId: 'user-9'));
    when(
      () => repository.getMessages('dm-9', page: any(named: 'page')),
    ).thenAnswer((_) async => const []);

    final container = await pumpChat(tester, repository);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(container.read(selectedDmProvider)?.channelId, 'dm-9');
    verify(
      () => repository.getMessages('dm-9', page: any(named: 'page')),
    ).called(greaterThanOrEqualTo(1));
    // The empty channel id is never asked for.
    verifyNever(() => repository.getMessages('', page: any(named: 'page')));
    expect(find.text("Couldn't load messages."), findsNothing);
    await unmount(tester, container);
  });

  testWidgets('a DM that fails to start offers a retry', (tester) async {
    final repository = MockDmRepository();
    var attempts = 0;
    when(
      () =>
          repository.openConversation(orgId: 'org-1', participantId: 'user-9'),
    ).thenAnswer((_) async {
      attempts++;
      if (attempts == 1) throw Exception('offline');
      return (channelId: 'dm-9', participantId: 'user-9');
    });
    when(
      () => repository.getMessages('dm-9', page: any(named: 'page')),
    ).thenAnswer((_) async => const []);

    final container = await pumpChat(tester, repository);
    await tester.pump();
    await tester.pump();

    expect(find.text("Couldn't start this conversation."), findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(container.read(selectedDmProvider)?.channelId, 'dm-9');
    await unmount(tester, container);
  });
}
