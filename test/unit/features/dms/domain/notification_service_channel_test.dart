import 'package:flutter_test/flutter_test.dart';
import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';

class _FakeWorkspaceNotifier extends WorkspaceNotifier {
  static const testOrg = Workspace(id: 'org-1', name: 'Test org', avatar: '');
  static const otherOrg = Workspace(id: 'org-2', name: 'Other org', avatar: '');

  final switchedTo = <String>[];
  String? switchError;

  @override
  WorkspaceState build() => const WorkspaceState(
    workspaces: [testOrg, otherOrg],
    selectedWorkspace: testOrg,
  );

  @override
  Future<String?> switchWorkspace(Workspace workspace) async {
    switchedTo.add(workspace.id);
    if (switchError != null) return switchError;
    state = state.copyWith(selectedWorkspace: workspace);
    return null;
  }
}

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

Map<String, dynamic> _message({
  List<Map<String, String>> mentions = const [],
}) => {'user_id': 'user-2', 'content': 'hello', 'mentions': mentions};

void main() {
  group('channelNotificationText', () {
    test('names the workspace, channel and sender like the web', () {
      final text = channelNotificationText(
        workspaceName: 'Hotelsng/Timbu/Carsng',
        channelName: 'bookings-notifications',
        senderName: 'Bookly Bot',
        preview: 'Booking #HN505103B has not been confirmed',
      );
      expect(
        text.title,
        'Hotelsng/Timbu/Carsng - message from #bookings-notifications',
      );
      expect(
        text.body,
        'Bookly Bot: Booking #HN505103B has not been confirmed',
      );
    });

    test('leaves out what it does not know', () {
      expect(
        channelNotificationText(
          workspaceName: '',
          channelName: 'general',
          senderName: 'Ada',
          preview: 'hi',
        ).title,
        'Message from #general',
      );
      expect(
        channelNotificationText(
          workspaceName: '',
          channelName: '',
          senderName: 'Ada',
          preview: 'hi',
        ).title,
        'Ada',
      );
    });
  });

  group('channelNotificationAllowed', () {
    test('a muted channel never notifies', () {
      expect(
        channelNotificationAllowed(
          muted: true,
          mode: NotificationMode.allMessages,
          message: _message(),
          userId: 'user-1',
        ),
        isFalse,
      );
    });

    test('all messages, or unknown preferences, notify', () {
      for (final mode in [NotificationMode.allMessages, null]) {
        expect(
          channelNotificationAllowed(
            muted: false,
            mode: mode,
            message: _message(),
            userId: 'user-1',
          ),
          isTrue,
        );
      }
    });

    test('mentions only lets through mentions of you and @channel', () {
      bool allowed(List<Map<String, String>> mentions) =>
          channelNotificationAllowed(
            muted: false,
            mode: NotificationMode.mentionsOnly,
            message: _message(mentions: mentions),
            userId: 'user-1',
          );

      expect(allowed(const []), isFalse);
      expect(
        allowed(const [
          {'type': 'user', 'id': 'user-3'},
        ]),
        isFalse,
      );
      expect(
        allowed(const [
          {'type': 'user', 'id': 'user-1'},
        ]),
        isTrue,
      );
      expect(
        allowed(const [
          {'type': 'user', 'id': '00000000-0000-0000-0000-000000000000'},
        ]),
        isTrue,
      );
    });
  });

  group('handleIncomingChannelMessage', () {
    // The focus check runs only for a message that passed the earlier rules,
    // so counting it tells whether the message would show.
    late int focusChecks;
    late ProviderContainer container;

    setUp(() {
      focusChecks = 0;
      container = ProviderContainer(
        overrides: [
          workspaceProvider.overrideWith(_FakeWorkspaceNotifier.new),
          authNotifierProvider.overrideWith(_FakeAuthNotifier.new),
          mutedChannelIdsProvider(
            'org-1',
          ).overrideWith((ref) async => {'muted-ch'}),
          mutedChannelIdsProvider('org-2').overrideWith((ref) async => {}),
          desktopNotificationPreferencesProvider(
            'org-1',
          ).overrideWith((ref) async => null),
          desktopNotificationPreferencesProvider(
            'org-2',
          ).overrideWith((ref) async => null),
          notificationServiceProvider.overrideWith(
            (ref) => NotificationService(ref, null, () async {}, () async {
              focusChecks++;
              return true;
            }),
          ),
        ],
      );
    });

    tearDown(() => container.dispose());

    Future<void> receive(String channelId, {String? orgId}) => container
        .read(notificationServiceProvider)
        .handleIncomingChannelMessage(
          _message(),
          channelId: channelId,
          channelName: 'general',
          senderName: 'Ada',
          orgId: orgId,
        );

    test('a channel muted on this device stays quiet', () async {
      await receive('muted-ch');
      expect(focusChecks, 0);
    });

    test('another channel goes on to show', () async {
      await receive('ch-1');
      expect(focusChecks, 1);
    });

    test('a message from another workspace goes on to show', () async {
      await receive('ch-2', orgId: 'org-2');
      expect(focusChecks, 1);
    });

    testWidgets('a message the throttle holds back shows when it ends', (
      tester,
    ) async {
      final service = container.read(notificationServiceProvider);
      var time = DateTime(2026, 12, 6, 12);
      service.now = () => time;
      await receive('ch-1');
      await receive('ch-1');
      await receive('ch-1');
      // The first showed; the next two wait together.
      expect(focusChecks, 3);
      expect(service.heldFrom('user-2'), 2);

      time = time.add(notificationThrottle);
      await tester.pump(notificationThrottle);
      await tester.pump();
      // The latest is decided again, and shows with the other one counted.
      expect(focusChecks, 4);
      expect(service.heldFrom('user-2'), 0);
    });

    test('a presenter gets the banner instead of the OS', () async {
      final shown = <DesktopBanner>[];
      final held = <NotificationDecisionReport>[];
      container.read(notificationServiceProvider)
        ..presenter = shown.add
        ..onDecision = held.add;
      await receive('ch-1');
      await receive('muted-ch');
      expect(shown.single.kind, 'channel');
      expect(shown.single.channelId, 'ch-1');
      expect(shown.single.orgId, 'org-1');
      expect(shown.single.body, 'Ada: hello');
      expect(held.map((r) => r.decision.reason), [
        NotificationReason.show,
        NotificationReason.channelMuted,
      ]);
    });

    test('a reply in your thread shows once, even when sent twice', () async {
      final service = container.read(notificationServiceProvider);
      Future<void> reply() => service.handleIncomingThreadReply(
        {..._message(), 'id': 'reply-1'},
        channelId: 'ch-1',
        channelName: 'general',
        threadId: 'thread-1',
        senderName: 'Ada',
      );
      await reply();
      await reply();
      expect(focusChecks, 1);
    });

    test('a reply in a muted channel stays quiet', () async {
      await container
          .read(notificationServiceProvider)
          .handleIncomingThreadReply(
            {..._message(), 'id': 'reply-2'},
            channelId: 'muted-ch',
            channelName: 'general',
            threadId: 'thread-1',
            senderName: 'Ada',
          );
      expect(focusChecks, 0);
    });

    test('a channel message with no sender id stays quiet', () async {
      await container
          .read(notificationServiceProvider)
          .handleIncomingChannelMessage(
            {'content': 'joined the channel'},
            channelId: 'ch-1',
            channelName: 'general',
            senderName: 'Someone',
          );
      expect(focusChecks, 0);
    });

    test('two quick messages from one sender give one banner, even when '
        'both are decided at once', () async {
      final service = container.read(notificationServiceProvider);
      Future<NotificationDecision> decide() => service.decide(
        _message(),
        isDirect: false,
        channelId: 'ch-1',
        conversationOpen: false,
      );
      final decisions = await Future.wait([decide(), decide()]);
      expect(decisions.map((d) => d.reason), [
        NotificationReason.show,
        NotificationReason.throttled,
      ]);
    });

    test(
      'a DM with no sender id stays quiet; one with a sender goes on',
      () async {
        final service = container.read(notificationServiceProvider);
        await service.handleIncomingMessage(
          {'content': 'system event'},
          'dm-1',
          'Someone',
        );
        expect(focusChecks, 0);
        await service.handleIncomingMessage(_message(), 'dm-1', 'Ada');
        expect(focusChecks, 1);
      },
    );
  });

  testWidgets('clicking a channel notification opens the channel', (
    tester,
  ) async {
    final router = GoRouter(
      initialLocation: '/settings',
      routes: [
        GoRoute(
          path: '/settings',
          builder: (_, _) => const Scaffold(body: Text('Settings Screen')),
        ),
        GoRoute(
          path: AppRouter.home,
          builder: (_, _) => const Scaffold(body: Text('Home Screen')),
        ),
      ],
    );
    final container = ProviderContainer(
      overrides: [
        workspaceProvider.overrideWith(_FakeWorkspaceNotifier.new),
        notificationServiceProvider.overrideWith(
          (ref) =>
              NotificationService(ref, router, () async {}, () async => false),
        ),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(router.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    container.read(homeSidebarProvider.notifier).setType(HomeSidebarType.dms);

    await container
        .read(notificationServiceProvider)
        .handleChannelNotificationClick(
          channelId: 'ch-1',
          channelName: 'general',
        );
    await tester.pumpAndSettle();

    expect(container.read(homeSidebarProvider), HomeSidebarType.home);
    final active = container.read(activeChatProvider);
    expect(active.type, ActiveChatType.channel);
    expect(active.id, 'general');
    expect(active.channelId, 'ch-1');
    expect(router.routerDelegate.currentConfiguration.uri.path, AppRouter.home);
  });

  testWidgets('clicking one from another workspace switches to it first', (
    tester,
  ) async {
    final router = GoRouter(
      initialLocation: AppRouter.home,
      routes: [
        GoRoute(
          path: AppRouter.home,
          builder: (_, _) => const Scaffold(body: Text('Home Screen')),
        ),
      ],
    );
    final container = ProviderContainer(
      overrides: [
        workspaceProvider.overrideWith(_FakeWorkspaceNotifier.new),
        notificationServiceProvider.overrideWith(
          (ref) =>
              NotificationService(ref, router, () async {}, () async => false),
        ),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(router.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    final workspaces =
        container.read(workspaceProvider.notifier) as _FakeWorkspaceNotifier;

    await container
        .read(notificationServiceProvider)
        .handleChannelNotificationClick(
          channelId: 'ch-2',
          channelName: 'bookings',
          orgId: 'org-2',
        );
    await tester.pumpAndSettle();

    expect(workspaces.switchedTo, ['org-2']);
    expect(container.read(currentOrgIdProvider), 'org-2');
    final active = container.read(activeChatProvider);
    expect(active.type, ActiveChatType.channel);
    expect(active.channelId, 'ch-2');
  });

  testWidgets('a failed workspace switch leaves the open chat alone', (
    tester,
  ) async {
    final container = ProviderContainer(
      overrides: [
        workspaceProvider.overrideWith(_FakeWorkspaceNotifier.new),
        notificationServiceProvider.overrideWith(
          (ref) =>
              NotificationService(ref, null, () async {}, () async => false),
        ),
      ],
    );
    addTearDown(container.dispose);
    final workspaces =
        container.read(workspaceProvider.notifier) as _FakeWorkspaceNotifier;
    workspaces.switchError = 'nope';
    final before = container.read(activeChatProvider);

    await container
        .read(notificationServiceProvider)
        .handleChannelNotificationClick(
          channelId: 'ch-2',
          channelName: 'bookings',
          orgId: 'org-2',
        );

    expect(container.read(currentOrgIdProvider), 'org-1');
    expect(container.read(activeChatProvider).channelId, before.channelId);
  });
}
