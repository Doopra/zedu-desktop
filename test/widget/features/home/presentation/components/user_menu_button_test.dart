import 'package:flutter_test/flutter_test.dart';
import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';

class _FakeAuthNotifier extends AuthNotifier {
  _FakeAuthNotifier({required AuthState initial}) : _initial = initial;

  final AuthState _initial;

  @override
  AuthState build() => _initial;
}

User _buildUser({String avatarUrl = '', String defaultAvatarUrl = ''}) => User(
  id: 'user-1',
  firstName: 'Test',
  lastName: 'User',
  email: 'test@example.com',
  phone: '+1234567890',
  username: 'testuser',
  isVerified: true,
  isOnboarded: true,
  createdAt: DateTime(2026, 1, 1),
  currentOrg: 'org-1',
  currentOrganisationSlug: 'test-org',
  avatarUrl: avatarUrl,
  defaultAvatarUrl: defaultAvatarUrl,
  status: UserStatus(online: true),
);

Widget _host({User? user}) {
  return ProviderScope(
    overrides: [
      if (user != null)
        authNotifierProvider.overrideWith(
          () => _FakeAuthNotifier(
            initial: AuthState(status: AuthStatus.authenticated, user: user),
          ),
        ),
    ],
    child: const MaterialApp(
      home: Scaffold(body: Center(child: UserMenuButton())),
    ),
  );
}

void main() {
  testWidgets('shows the signed-in user photo on the profile button', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(user: _buildUser(avatarUrl: 'https://example.com/avatar.png')),
    );
    await tester.pump();

    final image = tester.widget<Image>(find.byType(Image));
    expect((image.image as NetworkImage).url, 'https://example.com/avatar.png');
    expect(
      find.byKey(const ValueKey('user_menu_avatar_initials')),
      findsOneWidget,
    );
  });

  testWidgets('falls back to the default avatar before the initials', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        user: _buildUser(
          defaultAvatarUrl: 'https://example.com/default-avatar.png',
        ),
      ),
    );
    await tester.pump();

    final image = tester.widget<Image>(find.byType(Image));
    expect(
      (image.image as NetworkImage).url,
      'https://example.com/default-avatar.png',
    );
  });

  testWidgets('shows initials when the user has no photo', (tester) async {
    await tester.pumpWidget(_host(user: _buildUser()));
    await tester.pump();

    expect(find.byType(Image), findsNothing);
    expect(find.text('TU'), findsOneWidget);
  });

  testWidgets('shows a paused badge and clears it when resumed', (
    tester,
  ) async {
    await tester.pumpWidget(_host(user: _buildUser()));
    final container = ProviderScope.containerOf(
      tester.element(find.byType(UserMenuButton)),
    );

    expect(find.byKey(const ValueKey('user_menu_paused_badge')), findsNothing);

    container
        .read(notificationSettingsProvider.notifier)
        .setDndMode(const Duration(hours: 1));
    await tester.pump();

    expect(
      find.byKey(const ValueKey('user_menu_paused_badge')),
      findsOneWidget,
    );
    expect(find.byTooltip('Notifications paused'), findsOneWidget);

    container.read(notificationSettingsProvider.notifier).clearDndMode();
    await tester.pump();

    expect(find.byKey(const ValueKey('user_menu_paused_badge')), findsNothing);
  });

  testWidgets('clears the paused badge when the pause expires', (tester) async {
    await tester.pumpWidget(_host(user: _buildUser()));
    final container = ProviderScope.containerOf(
      tester.element(find.byType(UserMenuButton)),
    );

    container
        .read(notificationSettingsProvider.notifier)
        .setDndMode(const Duration(minutes: 30));
    await tester.pump();
    expect(
      find.byKey(const ValueKey('user_menu_paused_badge')),
      findsOneWidget,
    );

    await tester.pump(const Duration(minutes: 30, seconds: 1));
    await tester.pump();

    expect(find.byKey(const ValueKey('user_menu_paused_badge')), findsNothing);
  });
}
