import 'package:flutter_test/flutter_test.dart';
import 'package:zedu/app/app.dart';
import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';

class FakeSmokeAuthNotifier extends AuthNotifier {
  @override
  AuthState build() => const AuthState(status: AuthStatus.unauthenticated);
}

class FakeSmokeCreditsNotifier extends CreditsNotifier {
  @override
  CreditsState build() => const CreditsState();
}

/// The App starts these background pollers on boot; they talk to the server,
/// so the smoke test swaps them for ones that do nothing.
class FakeSmokeDmPoller extends DmNotificationPollerNotifier {
  @override
  void build() {}
}

class FakeSmokeRealtimeNotifications extends RealtimeNotificationsNotifier {
  @override
  void build() {}
}

void main() {
  group('App Startup Smoke Test', () {
    testWidgets('mounts root App and renders initial login route', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      // Providers read the app config from the locator; mock data keeps the
      // boot off the network.
      locator.registerSingleton<AppConfig>(
        const AppConfig(apiBaseUrl: 'http://localhost', usesMockData: true),
      );
      addTearDown(locator.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authNotifierProvider.overrideWith(() => FakeSmokeAuthNotifier()),
            creditsNotifierProvider.overrideWith(
              () => FakeSmokeCreditsNotifier(),
            ),
            dmNotificationPollerProvider.overrideWith(
              () => FakeSmokeDmPoller(),
            ),
            channelUnreadPollerProvider.overrideWith((ref) {}),
            realtimeNotificationsProvider.overrideWith(
              () => FakeSmokeRealtimeNotifications(),
            ),
          ],
          child: const App(),
        ),
      );

      // Pump initial frame and settle router / async transitions
      await tester.pumpAndSettle();

      // Verify that the root App is mounted and running
      expect(find.byType(App), findsOneWidget);

      // Verify that the initial route (LoginView) is rendered
      expect(find.byType(LoginView), findsOneWidget);

      // Verify essential interactive form controls are present on the initial route
      expect(find.byType(TextFormField), findsWidgets);
    });
  });
}
