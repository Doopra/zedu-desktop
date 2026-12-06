import 'dart:async';

import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';

import '../../../../../helpers/helpers.dart';

class _Auth extends AuthNotifier {
  _Auth(this.status);

  final AuthStatus status;

  @override
  AuthState build() => AuthState(status: status);
}

class _Channels extends ChannelNotifier {
  @override
  Future<List<Channel>> build() async => [
    _channel('c-general', 'general'),
    _channel('c-old', 'old-launch', archived: true),
  ];
}

class _Dms extends DmListNotifier {
  @override
  Future<List<DmConversation>> build() async => [
    DmConversation(
      channelId: 'c-gideon',
      username: 'Gideon',
      participantId: 'p-gideon',
      previewMessage: '',
      unreadCount: 0,
    ),
  ];
}

/// The real notifier loads the workspaces from the API when first read.
class _Workspace extends WorkspaceNotifier {
  @override
  WorkspaceState build() => const WorkspaceState();

  @override
  Future<void> fetchWorkspaces() async {}
}

class _FailingChannels extends ChannelNotifier {
  @override
  Future<List<Channel>> build() async => throw Exception('offline');
}

class _PendingChannels extends ChannelNotifier {
  _PendingChannels(this.result);

  final Completer<List<Channel>> result;

  @override
  Future<List<Channel>> build() => result.future;
}

/// The real notifier follows the selected workspace, which loads from the API.
class _ActiveChat extends ActiveChatNotifier {
  @override
  ActiveChatState build() => ActiveChatState.channelDirectory;
}

Channel _channel(String id, String name, {bool archived = false}) => Channel(
  id: id,
  name: name,
  description: '',
  organisationId: 'org-1',
  ownerId: 'owner',
  archived: archived,
);

GoRouter _router({required bool withTextField, String initial = '/settings'}) =>
    GoRouter(
      initialLocation: initial,
      routes: [
        GoRoute(
          path: AppRouter.home,
          builder: (_, _) => const Scaffold(body: Text('home screen')),
        ),
        GoRoute(
          path: AppRouter.profile,
          builder: (_, _) => const Scaffold(body: Text('profile screen')),
        ),
        GoRoute(
          path: '/settings',
          builder: (_, _) => Scaffold(
            body: withTextField
                ? const TextField(autofocus: true)
                : const Text('settings screen'),
          ),
        ),
        GoRoute(
          path: '/search-bar',
          builder: (_, _) => const Scaffold(
            body: Align(alignment: Alignment.topLeft, child: TopBarSearchBox()),
          ),
        ),
      ],
    );

Future<ProviderContainer> _pump(
  WidgetTester tester, {
  AuthStatus status = AuthStatus.authenticated,
  bool withTextField = true,
  bool channelsFail = false,
  Completer<List<Channel>>? pendingChannels,
  String initial = '/settings',
}) async {
  final router = _router(withTextField: withTextField, initial: initial);
  final container = ProviderContainer(
    overrides: [
      currentOrgIdProvider.overrideWithValue('org-test'),
      authNotifierProvider.overrideWith(() => _Auth(status)),
      workspaceProvider.overrideWith(_Workspace.new),
      channelProvider.overrideWith(
        pendingChannels != null
            ? () => _PendingChannels(pendingChannels)
            : channelsFail
            ? _FailingChannels.new
            : _Channels.new,
      ),
      dmListProvider.overrideWith(_Dms.new),
      activeChatProvider.overrideWith(_ActiveChat.new),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        routerConfig: router,
        builder: (context, child) => QuickSwitcherShortcut(
          router: router,
          child: child ?? const SizedBox.shrink(),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

Future<void> _pressCtrlK(WidgetTester tester) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pumpAndSettle();
}

Future<void> _pressComma(
  WidgetTester tester, {
  LogicalKeyboardKey modifier = LogicalKeyboardKey.controlLeft,
  LogicalKeyboardKey key = LogicalKeyboardKey.comma,
}) async {
  await tester.sendKeyDownEvent(modifier);
  await tester.sendKeyEvent(key);
  await tester.sendKeyUpEvent(modifier);
  await tester.pumpAndSettle();
}

Future<void> _pressCtrlSlash(WidgetTester tester) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyEvent(LogicalKeyboardKey.slash);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pumpAndSettle();
}

Future<void> _pressRailDigit(
  WidgetTester tester,
  LogicalKeyboardKey digit, {
  LogicalKeyboardKey modifier = LogicalKeyboardKey.controlLeft,
}) async {
  await tester.sendKeyDownEvent(modifier);
  await tester.sendKeyEvent(digit);
  await tester.sendKeyUpEvent(modifier);
  await tester.pumpAndSettle();
}

void main() {
  group('Top bar search box', () {
    Future<ProviderContainer> pumpOnSearchBar(
      WidgetTester tester, {
      AuthStatus status = AuthStatus.authenticated,
    }) async {
      final container = await _pump(tester, status: status);
      final router = GoRouter.of(tester.element(find.byType(Scaffold).first));
      router.go('/search-bar');
      await tester.pumpAndSettle();
      return container;
    }

    testWidgets('clicking it opens the quick switcher', (tester) async {
      await pumpOnSearchBar(tester);

      await tester.tap(find.byType(TopBarSearchBox));
      await tester.pumpAndSettle();

      expect(find.byType(QuickSwitcherDialog), findsOneWidget);
      expect(find.text('general'), findsOneWidget);
    });

    testWidgets('a second click does not stack another switcher', (
      tester,
    ) async {
      await pumpOnSearchBar(tester);

      final box = tester.element(find.byType(TopBarSearchBox));
      QuickSwitcherShortcut.open(box);
      QuickSwitcherShortcut.open(box);
      await tester.pumpAndSettle();

      expect(find.byType(QuickSwitcherDialog), findsOneWidget);
    });

    testWidgets('does nothing when signed out', (tester) async {
      await pumpOnSearchBar(tester, status: AuthStatus.unauthenticated);

      await tester.tap(find.byType(TopBarSearchBox));
      await tester.pumpAndSettle();

      expect(find.byType(QuickSwitcherDialog), findsNothing);
    });
  });

  group('Keyboard shortcuts list', () {
    testWidgets('Ctrl+/ opens it, even with a text field focused', (
      tester,
    ) async {
      await _pump(tester);

      await _pressCtrlSlash(tester);

      expect(find.byType(KeyboardShortcutsDialog), findsOneWidget);
      expect(find.text('Keyboard shortcuts'), findsOneWidget);
      expect(find.text('Jump to a channel or conversation'), findsOneWidget);
      expect(find.text('Bold'), findsOneWidget);
    });

    testWidgets('Cmd+/ opens it', (tester) async {
      await _pump(tester);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.slash);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await tester.pumpAndSettle();

      expect(find.byType(KeyboardShortcutsDialog), findsOneWidget);
    });

    // German, Nordic and Swiss layouts type / as Shift+7.
    Future<void> pressShiftedSlash(
      WidgetTester tester,
      LogicalKeyboardKey modifier, {
      String character = '/',
    }) async {
      await tester.sendKeyDownEvent(modifier);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(
        LogicalKeyboardKey.digit7,
        character: character,
      );
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyUpEvent(modifier);
      await tester.pumpAndSettle();
    }

    testWidgets('Ctrl+/ typed with Shift opens it', (tester) async {
      await _pump(tester);

      await pressShiftedSlash(tester, LogicalKeyboardKey.controlLeft);

      expect(find.byType(KeyboardShortcutsDialog), findsOneWidget);
    });

    testWidgets('Cmd+/ typed with Shift opens it', (tester) async {
      await _pump(tester);

      await pressShiftedSlash(tester, LogicalKeyboardKey.metaLeft);

      expect(find.byType(KeyboardShortcutsDialog), findsOneWidget);
    });

    testWidgets('Ctrl+Shift+7 that types another character does nothing', (
      tester,
    ) async {
      await _pump(tester);

      await pressShiftedSlash(
        tester,
        LogicalKeyboardKey.controlLeft,
        character: '&',
      );

      expect(find.byType(KeyboardShortcutsDialog), findsNothing);
    });

    testWidgets('Escape closes it', (tester) async {
      await _pump(tester);
      await _pressCtrlSlash(tester);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      expect(find.byType(KeyboardShortcutsDialog), findsNothing);
    });

    testWidgets('the close button closes it', (tester) async {
      await _pump(tester);
      await _pressCtrlSlash(tester);

      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();

      expect(find.byType(KeyboardShortcutsDialog), findsNothing);
    });

    testWidgets('pressing it again does not open a second list', (
      tester,
    ) async {
      await _pump(tester);

      await _pressCtrlSlash(tester);
      await _pressCtrlSlash(tester);

      expect(find.byType(KeyboardShortcutsDialog), findsOneWidget);
    });

    testWidgets('does not open over the quick switcher', (tester) async {
      await _pump(tester);

      await _pressCtrlK(tester);
      await _pressCtrlSlash(tester);

      expect(find.byType(QuickSwitcherDialog), findsOneWidget);
      expect(find.byType(KeyboardShortcutsDialog), findsNothing);
    });

    testWidgets('does nothing when signed out', (tester) async {
      await _pump(tester, status: AuthStatus.unauthenticated);

      await _pressCtrlSlash(tester);

      expect(find.byType(KeyboardShortcutsDialog), findsNothing);
    });

    for (final (platform, modifier, other) in [
      (TargetPlatform.windows, 'Ctrl', 'Cmd'),
      (TargetPlatform.linux, 'Ctrl', 'Cmd'),
      (TargetPlatform.macOS, 'Cmd', 'Ctrl'),
    ]) {
      testWidgets('shows $modifier on ${platform.name}', (tester) async {
        debugDefaultTargetPlatformOverride = platform;
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light,
            home: const KeyboardShortcutsDialog(),
          ),
        );

        expect(find.text(modifier), findsWidgets);
        expect(find.text(other), findsNothing);
        debugDefaultTargetPlatformOverride = null;
      });
    }

    testWidgets('fits and scrolls in a short window', (tester) async {
      tester.view.physicalSize = const Size(640, 300);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: const KeyboardShortcutsDialog(),
        ),
      );

      expect(tester.takeException(), isNull);
      expect(find.byType(SingleChildScrollView), findsOneWidget);
    });
  });

  group('Settings shortcut', () {
    testWidgets('Ctrl+, opens Settings, even with a text field focused', (
      tester,
    ) async {
      await _pump(tester);
      expect(find.byType(TextField), findsOneWidget);

      await _pressComma(tester);

      expect(find.text('profile screen'), findsOneWidget);
    });

    testWidgets('Cmd+, opens Settings', (tester) async {
      await _pump(tester);

      await _pressComma(tester, modifier: LogicalKeyboardKey.metaLeft);

      expect(find.text('profile screen'), findsOneWidget);
    });

    testWidgets('pressing it on Settings stays there', (tester) async {
      await _pump(tester, initial: AppRouter.profile);

      await _pressComma(tester);

      expect(find.text('profile screen'), findsOneWidget);
    });

    testWidgets('a bare comma and Ctrl+period do nothing', (tester) async {
      await _pump(tester, withTextField: false);

      await tester.sendKeyEvent(LogicalKeyboardKey.comma);
      await _pressComma(tester, key: LogicalKeyboardKey.period);

      expect(find.text('profile screen'), findsNothing);
      expect(find.text('settings screen'), findsOneWidget);
    });

    testWidgets('does nothing when signed out', (tester) async {
      await _pump(tester, status: AuthStatus.unauthenticated);

      await _pressComma(tester);

      expect(find.text('profile screen'), findsNothing);
    });

    testWidgets('does nothing while the quick switcher is open', (
      tester,
    ) async {
      await _pump(tester);
      await _pressCtrlK(tester);

      await _pressComma(tester);

      expect(find.byType(QuickSwitcherDialog), findsOneWidget);
      expect(find.text('profile screen'), findsNothing);
    });

    testWidgets('Ctrl+K still opens the switcher and does not open Settings', (
      tester,
    ) async {
      await _pump(tester);

      await _pressCtrlK(tester);

      expect(find.byType(QuickSwitcherDialog), findsOneWidget);
      expect(find.text('profile screen'), findsNothing);
    });
  });

  group('Quick switcher actions', () {
    testWidgets('Open Settings goes to the settings page', (tester) async {
      await _pump(tester, withTextField: false);

      await _pressCtrlK(tester);
      await tester.enterText(find.byType(TextField), 'open settings');
      await tester.pump();
      await tester.tap(find.text('Open Settings'));
      await tester.pumpAndSettle();

      expect(find.text('profile screen'), findsOneWidget);
    });

    testWidgets('Show keyboard shortcuts opens the shortcuts list', (
      tester,
    ) async {
      await _pump(tester, withTextField: false);

      await _pressCtrlK(tester);
      await tester.enterText(find.byType(TextField), 'shortcuts');
      await tester.pump();
      await tester.tap(find.text('Show keyboard shortcuts'));
      await tester.pumpAndSettle();

      expect(find.text('Keyboard shortcuts'), findsOneWidget);
      expect(find.text('Bold'), findsOneWidget);
    });
  });

  group('QuickSwitcherShortcut', () {
    testWidgets(
      'Ctrl+K opens the switcher with channels and DMs, not archived channels',
      (tester) async {
        await _pump(tester);

        await _pressCtrlK(tester);

        expect(find.byType(QuickSwitcherDialog), findsOneWidget);
        expect(find.text('general'), findsOneWidget);
        expect(find.text('Gideon'), findsOneWidget);
        expect(find.text('old-launch'), findsNothing);
      },
    );

    testWidgets('picking a channel opens it and goes home', (tester) async {
      final container = await _pump(tester);

      await _pressCtrlK(tester);
      await tester.tap(find.text('general'));
      await tester.pumpAndSettle();

      expect(find.byType(QuickSwitcherDialog), findsNothing);
      expect(container.read(homeSidebarProvider), HomeSidebarType.home);
      expect(container.read(activeChatProvider).id, 'general');
      expect(find.text('home screen'), findsOneWidget);
    });

    testWidgets('picking a DM opens it in the DMs tab', (tester) async {
      final container = await _pump(tester);

      await _pressCtrlK(tester);
      await tester.tap(find.text('Gideon'));
      await tester.pumpAndSettle();

      expect(container.read(homeSidebarProvider), HomeSidebarType.dms);
      expect(container.read(selectedDmProvider)?.username, 'Gideon');
      expect(find.text('home screen'), findsOneWidget);
    });

    testWidgets('does nothing when signed out', (tester) async {
      await _pump(tester, status: AuthStatus.unauthenticated);

      await _pressCtrlK(tester);

      expect(find.byType(QuickSwitcherDialog), findsNothing);
    });

    testWidgets('a second Ctrl+K while it is open does not stack another', (
      tester,
    ) async {
      await _pump(tester);

      await _pressCtrlK(tester);
      await _pressCtrlK(tester);

      expect(find.byType(QuickSwitcherDialog), findsOneWidget);
    });

    testWidgets('tells the user when the channels could not be loaded', (
      tester,
    ) async {
      await _pump(tester, channelsFail: true);

      await _pressCtrlK(tester);

      expect(find.byType(QuickSwitcherDialog), findsOneWidget);
      expect(find.text('Gideon'), findsOneWidget);
      expect(
        find.text("Couldn't load all your channels and DMs."),
        findsOneWidget,
      );

      // Let the toast close itself before the test ends.
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    });

    testWidgets('opens at once and fills in when the channels arrive', (
      tester,
    ) async {
      final channels = Completer<List<Channel>>();
      await _pump(tester, pendingChannels: channels);

      await _pressCtrlK(tester);

      expect(find.byType(QuickSwitcherDialog), findsOneWidget);
      expect(find.text('Loading…'), findsOneWidget);
      expect(find.text('Gideon'), findsOneWidget);
      expect(find.text('general'), findsNothing);

      channels.complete([_channel('c-general', 'general')]);
      await tester.pumpAndSettle();

      expect(find.text('Loading…'), findsNothing);
      expect(find.text('general'), findsOneWidget);
      expect(find.text('Gideon'), findsOneWidget);
    });

    testWidgets('a query typed while loading applies to what arrives', (
      tester,
    ) async {
      final channels = Completer<List<Channel>>();
      await _pump(tester, pendingChannels: channels);
      await _pressCtrlK(tester);

      await tester.enterText(
        find.descendant(
          of: find.byType(QuickSwitcherDialog),
          matching: find.byType(TextField),
        ),
        'gen',
      );
      await tester.pump();
      expect(find.text('Loading…'), findsOneWidget);
      expect(find.text('No matches'), findsNothing);

      channels.complete([_channel('c-general', 'general')]);
      await tester.pumpAndSettle();

      expect(find.text('general'), findsOneWidget);
      expect(find.text('Gideon'), findsNothing);
    });

    testWidgets('entries arriving keep the highlight on the same row', (
      tester,
    ) async {
      final channels = Completer<List<Channel>>();
      final container = await _pump(tester, pendingChannels: channels);
      await _pressCtrlK(tester);

      // Gideon is highlighted; the channels arrive above it.
      channels.complete([_channel('c-general', 'general')]);
      await tester.pumpAndSettle();

      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect(container.read(selectedDmProvider)?.channelId, 'c-gideon');
    });

    testWidgets('fires when nothing on the screen has focus', (tester) async {
      await _pump(tester, withTextField: false);
      // No text field or other control holds focus, only the page itself.
      expect(FocusManager.instance.primaryFocus, isA<FocusScopeNode>());

      await _pressCtrlK(tester);

      expect(find.byType(QuickSwitcherDialog), findsOneWidget);
    });
  });

  group('Ctrl+1 to Ctrl+4 (rail destinations)', () {
    const digits = [
      LogicalKeyboardKey.digit1,
      LogicalKeyboardKey.digit2,
      LogicalKeyboardKey.digit3,
      LogicalKeyboardKey.digit4,
    ];
    const destinations = [
      HomeSidebarType.home,
      HomeSidebarType.dms,
      HomeSidebarType.people,
      HomeSidebarType.files,
    ];

    testWidgets('Ctrl+1 to Ctrl+4 open Home, DMs, People and Files, even '
        'with a text field focused', (tester) async {
      final container = await _pump(tester);

      for (var i = 0; i < digits.length; i++) {
        await _pressRailDigit(tester, digits[i]);
        expect(container.read(homeSidebarProvider), destinations[i]);
      }
    });

    testWidgets('Cmd+1 to Cmd+4 open them too', (tester) async {
      final container = await _pump(tester);

      for (var i = 0; i < digits.length; i++) {
        await _pressRailDigit(
          tester,
          digits[i],
          modifier: LogicalKeyboardKey.metaLeft,
        );
        expect(container.read(homeSidebarProvider), destinations[i]);
      }
    });

    testWidgets('from another screen they go to Home first', (tester) async {
      final container = await _pump(tester);
      expect(find.text('home screen'), findsNothing);

      await _pressRailDigit(tester, LogicalKeyboardKey.digit2);

      expect(container.read(homeSidebarProvider), HomeSidebarType.dms);
      expect(find.text('home screen'), findsOneWidget);
    });

    testWidgets('Ctrl+5 and a bare digit do nothing', (tester) async {
      final container = await _pump(tester);

      await _pressRailDigit(tester, LogicalKeyboardKey.digit5);
      await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
      await tester.pumpAndSettle();

      expect(container.read(homeSidebarProvider), HomeSidebarType.home);
      expect(find.text('home screen'), findsNothing);
    });

    testWidgets('do nothing when signed out', (tester) async {
      final container = await _pump(tester, status: AuthStatus.unauthenticated);

      await _pressRailDigit(tester, LogicalKeyboardKey.digit2);

      expect(container.read(homeSidebarProvider), HomeSidebarType.home);
      expect(find.text('home screen'), findsNothing);
    });

    testWidgets('Ctrl+K still opens the switcher', (tester) async {
      await _pump(tester);

      await _pressCtrlK(tester);

      expect(find.byType(QuickSwitcherDialog), findsOneWidget);
    });
  });

  group('Ctrl+N (new message)', () {
    Future<void> pressN(
      WidgetTester tester, {
      LogicalKeyboardKey modifier = LogicalKeyboardKey.controlLeft,
    }) => _pressRailDigit(tester, LogicalKeyboardKey.keyN, modifier: modifier);

    testWidgets('Ctrl+N opens the new-message page and goes home, even with a '
        'text field focused', (tester) async {
      final container = await _pump(tester);
      expect(find.text('home screen'), findsNothing);

      await pressN(tester);

      expect(
        container.read(activeChatProvider).type,
        ActiveChatType.newGroupChat,
      );
      expect(find.text('home screen'), findsOneWidget);
    });

    testWidgets('Cmd+N works too', (tester) async {
      final container = await _pump(tester);

      await pressN(tester, modifier: LogicalKeyboardKey.metaLeft);

      expect(
        container.read(activeChatProvider).type,
        ActiveChatType.newGroupChat,
      );
    });

    testWidgets('it closes the open DM first, as the compose button does', (
      tester,
    ) async {
      final container = await _pump(tester);
      final dm = (await container.read(dmListProvider.future)).first;
      container.read(selectedDmProvider.notifier).select(dm);
      expect(container.read(selectedDmProvider), isNotNull);

      await pressN(tester);

      expect(container.read(selectedDmProvider), isNull);
      expect(
        container.read(activeChatProvider).type,
        ActiveChatType.newGroupChat,
      );
    });

    testWidgets('does nothing when signed out', (tester) async {
      final container = await _pump(tester, status: AuthStatus.unauthenticated);

      await pressN(tester);

      expect(
        container.read(activeChatProvider).type,
        ActiveChatType.channelDirectory,
      );
      expect(find.text('home screen'), findsNothing);
    });

    testWidgets('a bare N does nothing', (tester) async {
      final container = await _pump(tester);

      await tester.sendKeyEvent(LogicalKeyboardKey.keyN);
      await tester.pumpAndSettle();

      expect(
        container.read(activeChatProvider).type,
        ActiveChatType.channelDirectory,
      );
    });

    testWidgets('does not start while the quick switcher is open', (
      tester,
    ) async {
      final container = await _pump(tester);
      await _pressCtrlK(tester);
      expect(find.byType(QuickSwitcherDialog), findsOneWidget);

      await pressN(tester);

      expect(
        container.read(activeChatProvider).type,
        ActiveChatType.channelDirectory,
      );
    });

    testWidgets('Ctrl+K still opens the switcher', (tester) async {
      await _pump(tester);

      await _pressCtrlK(tester);

      expect(find.byType(QuickSwitcherDialog), findsOneWidget);
    });

    testWidgets('Alt+Down still opens the next conversation', (tester) async {
      final container = await _pump(tester);
      await container.read(channelProvider.future);
      await container.read(dmListProvider.future);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.pumpAndSettle();

      expect(container.read(homeSidebarProvider), HomeSidebarType.dms);
      expect(container.read(selectedDmProvider)?.channelId, 'c-gideon');
    });

    testWidgets('Ctrl+2 still opens the DMs tab', (tester) async {
      final container = await _pump(tester);

      await _pressRailDigit(tester, LogicalKeyboardKey.digit2);

      expect(container.read(homeSidebarProvider), HomeSidebarType.dms);
    });
  });
}
