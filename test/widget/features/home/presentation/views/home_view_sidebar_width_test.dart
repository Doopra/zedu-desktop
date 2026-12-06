import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';

import '../../../../../helpers/helpers.dart';

class _FakeAuthNotifier extends AuthNotifier {
  @override
  AuthState build() => const AuthState(status: AuthStatus.authenticated);
}

class _FakeCreditsNotifier extends CreditsNotifier {
  @override
  CreditsState build() => const CreditsState();

  @override
  Future<void> load({String? orgId}) async {}
}

class _FakeChannelNotifier extends ChannelNotifier {
  @override
  Future<List<Channel>> build() async => [
    Channel(
      id: 'c1',
      name: 'general',
      description: 'General talk',
      organisationId: 'org-1',
      ownerId: 'u1',
      membersCount: 1,
    ),
    Channel(
      id: 'c2',
      name: 'random',
      description: 'Random talk',
      organisationId: 'org-1',
      ownerId: 'u1',
      membersCount: 2,
    ),
    // No organisation id, so the sidebar lists it whatever is selected.
    Channel(
      id: 'c3',
      name: 'design',
      description: 'Design talk',
      organisationId: '',
      ownerId: 'u1',
      membersCount: 2,
    ),
  ];
}

class _FakeUserProfileNotifier extends UserProfileNotifier {
  @override
  UserProfileState build() => const UserProfileState();
}

class _EmptyChannelRepository extends Mock implements ChannelRepository {
  @override
  Future<Result<ChannelMessagePage>> fetchChannelMessages(
    String id, {
    int page = 1,
  }) async => const Success(ChannelMessagePage(messages: [], hasMore: false));
}

class _FakeSecureStorageService extends Fake implements SecureStorageService {
  @override
  Future<String?> readData(String key) async => null;

  @override
  Future<void> writeData(String key, String value) async {}

  @override
  Future<void> deleteValue(String key) async {}

  @override
  Future<String?> getAccessToken() async => null;
}

void main() {
  setUp(() {
    locator.registerSingleton<SecureStorageService>(
      _FakeSecureStorageService(),
    );
    locator.registerSingleton<AppConfig>(
      const AppConfig(apiBaseUrl: 'http://test/', usesMockData: false),
    );
    addTearDown(locator.reset);
  });

  Future<ProviderContainer> pumpHome(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          savedMessagesProvider.overrideWith((ref) async => []),
          authNotifierProvider.overrideWith(_FakeAuthNotifier.new),
          creditsNotifierProvider.overrideWith(_FakeCreditsNotifier.new),
          channelProvider.overrideWith(_FakeChannelNotifier.new),
          userProfileNotifierProvider.overrideWith(
            _FakeUserProfileNotifier.new,
          ),
          channelRepositoryProvider.overrideWithValue(
            _EmptyChannelRepository(),
          ),
        ],
        child: buildTestMaterialApp(const HomeView()),
      ),
    );
    await tester.pumpAndSettle();
    return ProviderScope.containerOf(tester.element(find.byType(HomeView)));
  }

  testWidgets('the dragged sidebar width survives the sidebar being rebuilt', (
    tester,
  ) async {
    final container = await pumpHome(tester);
    final sidebar = find.byKey(const ValueKey('resizable-sidebar'));
    expect(tester.getSize(sidebar).width, 320);

    await tester.drag(
      find.byKey(const ValueKey('resizable-sidebar-handle')),
      const Offset(-80, 0),
    );
    await tester.pumpAndSettle();
    final dragged = tester.getSize(sidebar).width;
    expect(dragged, lessThan(320));
    expect(container.read(sidebarWidthProvider), dragged);

    // Hiding the sidebar disposes it, as leaving Home does.
    container.read(sidebarVisibilityProvider.notifier).hide();
    await tester.pumpAndSettle();
    expect(sidebar, findsNothing);
    container.read(sidebarVisibilityProvider.notifier).show();
    await tester.pumpAndSettle();

    expect(tester.getSize(sidebar).width, dragged);
  });
  testWidgets('Threads and Later switch tabs within the desktop shell', (
    tester,
  ) async {
    final container = await pumpHome(tester);
    final shell = tester.element(find.byType(HomeView));
    final search = find.byKey(const Key('home-search-messages'));
    final sidebar = find.byKey(const ValueKey('resizable-sidebar'));

    await tester.tap(
      find.descendant(
        of: find.byType(AppSidebarRail),
        matching: find.text('Threads'),
      ),
    );
    await tester.pumpAndSettle();
    expect(container.read(homeSidebarProvider), HomeSidebarType.threads);
    expect(find.byType(ThreadsInboxBody), findsOneWidget);
    expect(sidebar, findsOneWidget);
    expect(search, findsOneWidget);
    expect(tester.element(find.byType(HomeView)), same(shell));

    await tester.tap(find.text('Later'));
    await tester.pumpAndSettle();
    expect(container.read(homeSidebarProvider), HomeSidebarType.later);
    expect(find.byType(LaterBody), findsOneWidget);
    expect(sidebar, findsNothing);
    expect(search, findsOneWidget);
    expect(tester.element(find.byType(HomeView)), same(shell));

    await tester.tap(find.text('Home'));
    await tester.pumpAndSettle();
    expect(container.read(homeSidebarProvider), HomeSidebarType.home);
    expect(sidebar, findsOneWidget);
    expect(tester.element(find.byType(HomeView)), same(shell));
  });

  testWidgets('a channel picked from the Threads sidebar opens on Home', (
    tester,
  ) async {
    final container = await pumpHome(tester);

    await tester.tap(
      find.descendant(
        of: find.byType(AppSidebarRail),
        matching: find.text('Threads'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('design'));
    await tester.pumpAndSettle();

    expect(container.read(homeSidebarProvider), HomeSidebarType.home);
    expect(container.read(activeChatProvider).channelId, 'c3');
    expect(find.byType(ThreadsInboxBody), findsNothing);
  });

  testWidgets('New message opened from Threads stays open', (tester) async {
    final container = await pumpHome(tester);

    await tester.tap(
      find.descendant(
        of: find.byType(AppSidebarRail),
        matching: find.text('Threads'),
      ),
    );
    await tester.pumpAndSettle();
    container.read(activeChatProvider.notifier).selectNewGroupChat();
    await tester.pumpAndSettle();

    expect(container.read(homeSidebarProvider), HomeSidebarType.threads);
    expect(
      container.read(activeChatProvider).type,
      ActiveChatType.newGroupChat,
    );
    expect(find.byType(NewGroupChatView), findsOneWidget);
  });
}
