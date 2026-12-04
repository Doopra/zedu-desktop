import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';

import '../../../helpers/helpers.dart';

/// Serves fixed notifications, with [selectedId] already open in the detail
/// pane, so the test can press "Open conversation".
class _Notifications extends NotificationCenterNotifier {
  _Notifications(this.item);

  final AppNotification item;

  @override
  NotificationCenterState build() =>
      NotificationCenterState(items: [item], selectedId: item.id);

  @override
  Future<void> refresh() async {}

  @override
  Future<void> loadMore() async {}

  @override
  Future<void> select(AppNotification item) async {}
}

class _Dms extends DmListNotifier {
  _Dms(this.conversations);

  final List<DmConversation> conversations;

  @override
  Future<List<DmConversation>> build() async => conversations;
}

/// Starts on #general without loading workspaces from the server.
class _ActiveChat extends ActiveChatNotifier {
  @override
  ActiveChatState build() => ActiveChatState.generalChannel;
}

final _ada = DmConversation(
  channelId: 'c-ada',
  username: 'Ada',
  participantId: 'u-ada',
  previewMessage: 'Hi',
  unreadCount: 0,
);

final _bo = DmConversation(
  channelId: 'c-bo',
  username: 'Bo',
  participantId: 'u-bo',
  previewMessage: 'Hey',
  unreadCount: 0,
);

final _team = DmConversation(
  channelId: 'g-team',
  username: 'Ada, Bo',
  participantId: '',
  channelType: 'group_dm',
  previewMessage: 'Standup',
  unreadCount: 0,
);

/// Shows [item] on the Notifications page with [dms] in the DM list and
/// [alreadyOpen] as the DM open before, then presses "Open conversation".
Future<ProviderContainer> _open(
  WidgetTester tester,
  AppNotification item, {
  List<DmConversation> dms = const [],
  DmConversation? alreadyOpen,
}) async {
  tester.view.physicalSize = const Size(1280, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final router = GoRouter(
    initialLocation: AppRouter.notifications,
    routes: [
      GoRoute(
        path: AppRouter.notifications,
        builder: (_, _) => const Scaffold(body: NotificationCenterBody()),
      ),
      GoRoute(
        path: AppRouter.home,
        builder: (_, _) => const Scaffold(body: Text('home screen')),
      ),
    ],
  );
  addTearDown(router.dispose);
  final container = ProviderContainer(
    overrides: [
      currentOrgIdProvider.overrideWithValue('org-test'),
      dmListProvider.overrideWith(() => _Dms(dms)),
      activeChatProvider.overrideWith(_ActiveChat.new),
      notificationCenterProvider.overrideWith(() => _Notifications(item)),
    ],
  );
  addTearDown(container.dispose);
  await container.read(dmListProvider.future);
  if (alreadyOpen != null) {
    container.read(selectedDmProvider.notifier).select(alreadyOpen);
  }

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(routerConfig: router),
    ),
  );
  await tester.pump();
  await tester.tap(
    find.byKey(const ValueKey('notification_open_conversation')),
  );
  await tester.pumpAndSettle();
  return container;
}

void main() {
  group('Open conversation (Ziki #33700)', () {
    testWidgets('opens the exact direct message, not the one open before', (
      tester,
    ) async {
      final container = await _open(
        tester,
        AppNotification(
          id: 'n1',
          title: 'Ada',
          message: 'Hi',
          notificationType: 'dm',
          channelId: 'c-ada',
          participantId: 'u-ada',
        ),
        dms: [_ada, _bo],
        alreadyOpen: _bo,
      );

      expect(container.read(selectedDmProvider)?.channelId, 'c-ada');
      expect(container.read(homeSidebarProvider), HomeSidebarType.dms);
      expect(find.text('home screen'), findsOneWidget);
    });

    testWidgets('opens the exact group DM', (tester) async {
      final container = await _open(
        tester,
        AppNotification(
          id: 'n2',
          title: 'Ada, Bo',
          message: 'Standup',
          notificationType: 'group_dm',
          channelType: 'group_dm',
          channelId: 'g-team',
        ),
        dms: [_ada, _team],
        alreadyOpen: _ada,
      );

      final selected = container.read(selectedDmProvider);
      expect(selected?.channelId, 'g-team');
      expect(selected?.isGroupConversation, isTrue);
      expect(container.read(homeSidebarProvider), HomeSidebarType.dms);
    });

    testWidgets('opens a DM that is not loaded in the DM list yet', (
      tester,
    ) async {
      final container = await _open(
        tester,
        AppNotification(
          id: 'n3',
          title: 'Cy',
          message: 'Are you there?',
          notificationType: 'dm',
          channelId: 'c-cy',
          participantId: 'u-cy',
          senderName: 'Cy',
        ),
        dms: [_ada],
      );

      final selected = container.read(selectedDmProvider);
      expect(selected?.channelId, 'c-cy');
      expect(selected?.participantId, 'u-cy');
      expect(selected?.username, 'Cy');
    });

    testWidgets('a channel mention opens the channel', (tester) async {
      final container = await _open(
        tester,
        AppNotification(
          id: 'n4',
          title: '#general',
          message: '@you look at this',
          notificationType: 'mention',
          channelId: 'ch-general',
          channelName: 'general',
        ),
      );

      final active = container.read(activeChatProvider);
      expect(active.type, ActiveChatType.channel);
      expect(active.channelId, 'ch-general');
      expect(container.read(homeSidebarProvider), HomeSidebarType.home);
      expect(find.text('home screen'), findsOneWidget);
    });
  });
}
