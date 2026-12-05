import 'package:flutter_test/flutter_test.dart';
import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';

class _FakeWorkspaceNotifier extends WorkspaceNotifier {
  @override
  WorkspaceState build() => const WorkspaceState(
    selectedWorkspace: Workspace(id: 'org-1', name: 'Test org', avatar: ''),
  );
}

void main() {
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
}
