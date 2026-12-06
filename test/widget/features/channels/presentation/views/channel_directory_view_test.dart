import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';

import '../../../../../helpers/helpers.dart';

final _general = Channel(
  id: 'c-1',
  name: 'general',
  description: '',
  organisationId: 'org-1',
  isPrivate: false,
  ownerId: 'u-1',
  archived: false,
  unreadCount: 0,
  membersCount: 1,
);

Channel _unjoinedChannel() => Channel(
  id: 'c-2',
  name: 'random',
  description: 'A channel to preview.',
  organisationId: 'org-1',
  isPrivate: false,
  ownerId: 'u-1',
  archived: false,
  unreadCount: 0,
  membersCount: 4,
  hasAccess: false,
);

/// Answers each load with the next result, repeating the last one.
class _FakeChannelNotifier extends ChannelNotifier {
  _FakeChannelNotifier(this.results);

  final List<List<Channel>?> results;
  var _loads = 0;

  @override
  Future<List<Channel>> build() async {
    final index = _loads < results.length ? _loads : results.length - 1;
    _loads++;
    final result = results[index];
    if (result == null) throw const ApiFailure(message: 'offline');
    return result;
  }
}

Future<void> _pump(
  WidgetTester tester,
  List<List<Channel>?> results, {
  ChannelRepository? repository,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        channelProvider.overrideWith(() => _FakeChannelNotifier(results)),
        workspaceProvider.overrideWith(_FakeWorkspaceNotifier.new),
        if (repository != null)
          channelRepositoryProvider.overrideWithValue(repository),
      ],
      child: buildTestMaterialApp(const Scaffold(body: ChannelDirectoryView())),
    ),
  );
  await tester.pumpAndSettle();
}

class _MockChannelRepository extends Mock implements ChannelRepository {}

class _FakeWorkspaceNotifier extends WorkspaceNotifier {
  void switchToAnotherWorkspace() {
    state = const WorkspaceState(
      selectedWorkspace: Workspace(id: 'org-2', name: 'Other org', avatar: ''),
    );
  }

  @override
  WorkspaceState build() => const WorkspaceState(
    selectedWorkspace: Workspace(id: 'org-1', name: 'Test org', avatar: ''),
  );
}

class _JoiningChannelRepository extends Mock implements ChannelRepository {
  final joined = <String>[];

  @override
  Future<Result<void>> joinChannel(String channelId) async {
    joined.add(channelId);
    return const Success<void>(null);
  }
}

void main() {
  testWidgets('a left public channel stays listed with Join (Ziki #2922)', (
    tester,
  ) async {
    final repository = _MockChannelRepository();
    when(
      () => repository.leaveChannel(any()),
    ).thenAnswer((_) async => const Success<void>(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          channelProvider.overrideWith(
            () => _FakeChannelNotifier([
              [_general],
            ]),
          ),
          channelRepositoryProvider.overrideWithValue(repository),
          workspaceProvider.overrideWith(_FakeWorkspaceNotifier.new),
        ],
        child: buildTestMaterialApp(
          const Scaffold(body: ChannelDirectoryView()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Join'), findsNothing);

    final container = ProviderScope.containerOf(
      tester.element(find.byType(ChannelDirectoryView)),
    );
    await container.read(channelProvider.notifier).leaveChannel('c-1');
    await tester.pumpAndSettle();

    expect(find.text('general'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, 'Join'), findsOneWidget);
  });

  testWidgets('shows an error and Retry when the channels fail to load', (
    tester,
  ) async {
    await _pump(tester, [null]);

    expect(find.text("Couldn't load channels"), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    expect(find.text('No channels found.'), findsNothing);
  });

  testWidgets('shows the error while a search is typed', (tester) async {
    await _pump(tester, [null]);

    await tester.enterText(find.byType(TextField), 'gen');
    await tester.pump();

    expect(find.text("Couldn't load channels"), findsOneWidget);
    expect(find.text('No channels found.'), findsNothing);
  });

  testWidgets('Retry reloads the channels', (tester) async {
    await _pump(tester, [
      null,
      [_general],
    ]);

    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(find.text('general'), findsOneWidget);
    expect(find.text("Couldn't load channels"), findsNothing);
  });

  testWidgets('Retry shows the error again when the reload fails', (
    tester,
  ) async {
    await _pump(tester, [null, null]);

    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(find.text("Couldn't load channels"), findsOneWidget);
  });

  testWidgets('says No channels found for a real empty list', (tester) async {
    await _pump(tester, [const []]);

    expect(find.text('No channels found.'), findsOneWidget);
    expect(find.text('Retry'), findsNothing);
  });

  testWidgets('says No channels found for an empty search', (tester) async {
    await _pump(tester, [
      [_general],
    ]);

    await tester.enterText(find.byType(TextField), 'zzz');
    await tester.pump();

    expect(find.text('No channels found.'), findsOneWidget);
    expect(find.text('Retry'), findsNothing);
  });

  testWidgets('shows Join button for channels without access', (tester) async {
    await _pump(tester, [
      [_general, _unjoinedChannel()],
    ]);

    expect(find.text('general'), findsOneWidget);
    expect(find.text('random'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, 'Join'), findsOneWidget);
  });

  testWidgets('selecting an unjoined channel previews it without joining', (
    tester,
  ) async {
    final repository = _JoiningChannelRepository();
    await _pump(tester, [
      [_general, _unjoinedChannel()],
    ], repository: repository);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ChannelDirectoryView)),
    );

    await tester.tap(find.text('random'));
    await tester.pumpAndSettle();

    expect(repository.joined, isEmpty);
    expect(container.read(activeChatProvider).id, 'general');
    expect(find.text('Channel preview'), findsOneWidget);
    expect(find.text('4 members'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, 'View channel'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Join'), findsOneWidget);
  });

  testWidgets('workspace changes clear preview and reject a stale join', (
    tester,
  ) async {
    final repository = _JoiningChannelRepository();
    await _pump(tester, [
      [_general, _unjoinedChannel()],
    ], repository: repository);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ChannelDirectoryView)),
    );
    await tester.tap(find.text('random'));
    await tester.pumpAndSettle();
    final join = tester
        .widget<FilledButton>(find.widgetWithText(FilledButton, 'Join'))
        .onPressed!;
    (container.read(workspaceProvider.notifier) as _FakeWorkspaceNotifier)
        .switchToAnotherWorkspace();
    join();
    await tester.pumpAndSettle();

    expect(find.text('Channel preview'), findsNothing);
    expect(repository.joined, isEmpty);
  });

  testWidgets('private directory previews have no Join action', (tester) async {
    final repository = _JoiningChannelRepository();
    await _pump(tester, [
      [_unjoinedChannel().copyWith(isPrivate: true)],
    ], repository: repository);
    await tester.tap(find.text('random'));
    await tester.pumpAndSettle();

    expect(find.text('Channel preview'), findsOneWidget);
    expect(find.text('Join'), findsNothing);
    expect(repository.joined, isEmpty);
  });

  testWidgets('View channel opens the preview without joining', (tester) async {
    final repository = _JoiningChannelRepository();
    await _pump(tester, [
      [_general, _unjoinedChannel()],
    ], repository: repository);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ChannelDirectoryView)),
    );

    await tester.tap(find.text('random'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(OutlinedButton, 'View channel'));
    await tester.pumpAndSettle();

    expect(repository.joined, isEmpty);
    expect(container.read(activeChatProvider).type, ActiveChatType.channel);
    expect(container.read(activeChatProvider).id, 'random');
    expect(container.read(activeChatProvider).channelId, 'c-2');
  });

  testWidgets('Join in the preview is the only action that joins', (
    tester,
  ) async {
    final repository = _JoiningChannelRepository();
    await _pump(tester, [
      [_general, _unjoinedChannel()],
    ], repository: repository);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ChannelDirectoryView)),
    );

    await tester.tap(find.text('random'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Join'));
    await tester.pumpAndSettle();

    expect(repository.joined, ['c-2']);
    expect(container.read(activeChatProvider).type, ActiveChatType.channel);
    expect(container.read(activeChatProvider).channelId, 'c-2');
  });

  group('create-channel actions (Ziki #2863)', () {
    // The modal lays out a form; give it the same room the modal's own
    // tests use so nothing overflows the default 800x600 surface.
    void roomForDialog(WidgetTester tester) {
      tester.view.physicalSize = const Size(1200, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
    }

    testWidgets('the header offers New channel', (tester) async {
      await _pump(tester, [
        [_general],
      ]);

      expect(
        find.widgetWithText(OutlinedButton, 'New channel'),
        findsOneWidget,
      );
      expect(find.byType(CreateChannelModal), findsNothing);
    });

    testWidgets('the header action opens the create-channel dialog', (
      tester,
    ) async {
      roomForDialog(tester);
      await _pump(tester, [
        [_general],
      ]);

      await tester.tap(find.widgetWithText(OutlinedButton, 'New channel'));
      await tester.pumpAndSettle();

      expect(find.byType(CreateChannelModal), findsOneWidget);
    });

    testWidgets('an empty directory offers Create a channel', (tester) async {
      await _pump(tester, [const []]);

      expect(find.text('No channels found.'), findsOneWidget);
      expect(
        find.widgetWithText(OutlinedButton, 'Create a channel'),
        findsOneWidget,
      );
      expect(find.byType(CreateChannelModal), findsNothing);
    });

    testWidgets('the empty-state action opens the create-channel dialog', (
      tester,
    ) async {
      roomForDialog(tester);
      await _pump(tester, [const []]);

      await tester.tap(find.widgetWithText(OutlinedButton, 'Create a channel'));
      await tester.pumpAndSettle();

      expect(find.byType(CreateChannelModal), findsOneWidget);
    });

    testWidgets('a search with no hits also offers Create a channel', (
      tester,
    ) async {
      await _pump(tester, [
        [_general],
      ]);

      await tester.enterText(find.byType(TextField), 'zzz');
      await tester.pump();

      expect(find.text('No channels found.'), findsOneWidget);
      expect(
        find.widgetWithText(OutlinedButton, 'Create a channel'),
        findsOneWidget,
      );
    });
  });
}
