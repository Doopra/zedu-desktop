import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';

import '../../../../../helpers/helpers.dart';

class _FakeAuthNotifier extends AuthNotifier {
  @override
  AuthState build() => const AuthState(status: AuthStatus.authenticated);
}

class _FakeWorkspaceNotifier extends WorkspaceNotifier {
  @override
  WorkspaceState build() => const WorkspaceState(
    selectedWorkspace: Workspace(id: 'org-1', name: 'Workspace', avatar: ''),
  );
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

class _SidebarDms extends DmListNotifier {
  @override
  Future<List<DmConversation>> build() async => [
    for (var index = 0; index < 24; index++)
      DmConversation(
        channelId: 'dm-$index',
        username: 'Conversation ${index.toString().padLeft(2, '0')}',
        participantId: 'person-$index',
        channelType: index == 20 ? 'group_dm' : 'dm',
        previewMessage: '',
        unreadCount: 0,
      ),
  ];

  @override
  bool get hasMore => false;
}

class _EmptyDmRepository extends Mock implements DmRepository {
  @override
  Future<List<Map<String, dynamic>>> getMessages(
    String channelId, {
    int page = 1,
    bool isGroup = false,
  }) async => [];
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
          workspaceProvider.overrideWith(_FakeWorkspaceNotifier.new),
          dmListProvider.overrideWith(_SidebarDms.new),
          dmRepositoryProvider.overrideWithValue(_EmptyDmRepository()),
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

  testWidgets('the Channels heading collapses and expands the section', (
    tester,
  ) async {
    await pumpHome(tester);
    final sidebar = find.byType(SidebarChannelList);
    expect(sidebar, findsOneWidget);
    expect(find.text('View all channels'), findsOneWidget);
    // An open section shows its own icon, as in Slack.
    expect(find.byKey(const Key('sidebar_section_icon')), findsWidgets);

    await tester.tap(find.text('Channels'));
    await tester.pumpAndSettle();
    expect(sidebar, findsNothing);
    expect(find.text('View all channels'), findsNothing);
    expect(
      find.descendant(
        of: find.ancestor(
          of: find.text('Channels'),
          matching: find.byType(InkWell),
        ),
        matching: find.byIcon(Icons.arrow_right),
      ),
      findsOneWidget,
    );
    // The Direct messages section stays put.
    expect(find.text('Direct messages'), findsOneWidget);

    await tester.tap(find.text('Channels'));
    await tester.pumpAndSettle();
    expect(sidebar, findsOneWidget);
    expect(find.text('View all channels'), findsOneWidget);
    expect(
      find.descendant(
        of: find.ancestor(
          of: find.text('Channels'),
          matching: find.byType(InkWell),
        ),
        matching: find.byKey(const Key('sidebar_section_icon')),
      ),
      findsOneWidget,
    );
  });
  for (final (name, id, isGroup) in [
    ('Conversation 19', 'dm-19', false),
    ('Conversation 20', 'dm-20', true),
  ]) {
    testWidgets('can scroll back to channels while $name is open', (
      tester,
    ) async {
      final container = await pumpHome(tester);
      container.read(homeSidebarProvider.notifier).setType(HomeSidebarType.dms);
      await tester.pumpAndSettle();

      final viewport = find.byKey(const ValueKey('dm-sidebar-scroll'));
      final scrollable = find.descendant(
        of: viewport,
        matching: find.byType(Scrollable),
      );
      await tester.scrollUntilVisible(
        find.text(name),
        320,
        scrollable: scrollable,
      );
      await tester.tap(find.text(name));
      await tester.pumpAndSettle();
      expect(container.read(selectedDmProvider)?.channelId, id);
      expect(container.read(selectedDmProvider)?.isGroupConversation, isGroup);
      expect(find.byType(DmChatArea), findsOneWidget);
      final channel = find.descendant(
        of: viewport,
        matching: find.text('random'),
      );
      expect(channel.hitTestable(), findsNothing);

      await tester.scrollUntilVisible(channel, -320, scrollable: scrollable);
      expect(channel.hitTestable(), findsOneWidget);
      expect(find.byType(DmChatArea), findsOneWidget);
      await tester.tap(channel);
      await tester.pumpAndSettle();
      expect(container.read(activeChatProvider).channelId, 'c2');
      expect(find.byType(DmChatArea), findsNothing);
      expect(find.byType(HomeChatArea), findsOneWidget);
      expect(find.text('View all channels'), findsOneWidget);
    });
  }

  testWidgets(
    'the sidebar runs Threads, Channels, Direct messages, no People',
    (tester) async {
      await pumpHome(tester);
      final sidebar = find.byType(WorkspaceNavigationSidebar);
      double top(String text) => tester
          .getTopLeft(find.descendant(of: sidebar, matching: find.text(text)))
          .dy;

      expect(top('Threads'), lessThan(top('Channels')));
      expect(top('Channels'), lessThan(top('View all channels')));
      expect(top('View all channels'), lessThan(top('Direct messages')));
      expect(
        find.descendant(of: sidebar, matching: find.text('People')),
        findsNothing,
      );
      expect(
        find.descendant(of: sidebar, matching: find.text('View all DMs')),
        findsOneWidget,
      );
    },
  );

  testWidgets('a DM picked in the sidebar opens on the right, sidebar kept', (
    tester,
  ) async {
    final container = await pumpHome(tester);
    final sidebar = find.byType(WorkspaceNavigationSidebar);
    final dm = find.descendant(
      of: sidebar,
      matching: find.text('Conversation 00'),
    );

    await tester.tap(dm);
    await tester.pumpAndSettle();

    expect(container.read(homeSidebarProvider), HomeSidebarType.home);
    expect(sidebar, findsOneWidget);
    expect(find.byType(DmChatArea), findsOneWidget);

    // Picking a channel goes back to it, in the same sidebar.
    await tester.tap(
      find.descendant(of: sidebar, matching: find.text('random')),
    );
    await tester.pumpAndSettle();
    expect(find.byType(DmChatArea), findsNothing);
    expect(find.byType(HomeChatArea), findsOneWidget);
  });

  testWidgets('the Threads row opens Threads beside the same sidebar', (
    tester,
  ) async {
    final container = await pumpHome(tester);

    await tester.tap(find.byKey(const Key('sidebar_threads_row')));
    await tester.pumpAndSettle();

    expect(container.read(homeSidebarProvider), HomeSidebarType.threads);
    expect(find.byType(WorkspaceNavigationSidebar), findsOneWidget);
    expect(find.byType(ThreadsInboxBody), findsOneWidget);
  });
  testWidgets('Recent orders visits and opens a group DM from the top bar', (
    tester,
  ) async {
    final container = await pumpHome(tester);
    final active = container.read(activeChatProvider.notifier);
    final selected = container.read(selectedDmProvider.notifier);
    final conversations = container.read(dmListProvider).requireValue;

    selected.select(conversations.first);
    active.selectDirectMessage(conversations.first.channelId);
    await tester.pumpAndSettle();
    final group = conversations.firstWhere((item) => item.isGroupConversation);
    selected.select(group);
    active.selectGroupDm(group.channelId);
    await tester.pumpAndSettle();
    active.selectChannel('random', channelId: 'c2');
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Recent conversations'));
    await tester.pumpAndSettle();
    Finder menuItem(String text) => find.ancestor(
      of: find.text(text),
      matching: find.byWidgetPredicate((widget) => widget is PopupMenuItem),
    );
    final row = menuItem(group.displayName);
    final channel = menuItem('random');
    final direct = menuItem(conversations.first.displayName);
    expect(tester.getTopLeft(channel).dy, lessThan(tester.getTopLeft(row).dy));
    expect(tester.getTopLeft(row).dy, lessThan(tester.getTopLeft(direct).dy));
    expect(
      find.descendant(of: row, matching: find.byIcon(Icons.group_outlined)),
      findsOneWidget,
    );
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(find.text('Recent'), findsNothing);
    expect(
      tester.widget<DmChatArea>(find.byType(DmChatArea)).conversation.channelId,
      group.channelId,
    );
    expect(find.byKey(const Key('home-search-messages')), findsOneWidget);
  });
  testWidgets('Escape dismisses Recent without changing the conversation', (
    tester,
  ) async {
    final container = await pumpHome(tester);
    final active = container.read(activeChatProvider);
    await tester.tap(find.byTooltip('Recent conversations'));
    await tester.pumpAndSettle();
    expect(find.text('Recent'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Recent'), findsNothing);
    expect(container.read(activeChatProvider), active);
  });
}
