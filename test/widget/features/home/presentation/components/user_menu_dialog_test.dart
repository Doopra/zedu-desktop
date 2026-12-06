import 'dart:async';

import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';

import '../../../../../helpers/helpers.dart';

// Fake notifier that avoids GetIt/locator setup while remaining
// type-compatible with authNotifierProvider.
class _FakeWorkspaceNotifier extends WorkspaceNotifier {
  @override
  WorkspaceState build() => const WorkspaceState(
    selectedWorkspace: Workspace(id: 'org-1', name: 'Demo Academy', avatar: ''),
  );
}

class FakeAuthNotifier extends AuthNotifier {
  FakeAuthNotifier({
    required AuthState initial,
    this.toggleSucceeds = true,
    this.alwaysSkips = false,
    Completer<void>? gate,
  }) : _initial = initial,
       _gate = gate;

  final AuthState _initial;
  final bool toggleSucceeds;
  final bool alwaysSkips;
  final Completer<void>? _gate;
  int toggleCalls = 0;

  @override
  AuthState build() => _initial;

  @override
  Future<PresenceToggleResult> toggleOnlineStatus() async {
    toggleCalls++;
    if (alwaysSkips) {
      return const PresenceSkipped();
    }
    if (_gate != null) {
      await _gate.future;
    }
    if (!toggleSucceeds) {
      state = state.copyWith(error: 'Failed to update user profile');
      return const PresenceFailed('Failed to update user profile');
    }
    final user = state.user;
    if (user != null) {
      state = state.copyWith(user: _withOnline(user, !user.status.online));
    }
    return const PresenceConfirmed();
  }
}

User _withOnline(User user, bool online) => User(
  id: user.id,
  firstName: user.firstName,
  lastName: user.lastName,
  email: user.email,
  phone: user.phone,
  username: user.username,
  isVerified: user.isVerified,
  isOnboarded: user.isOnboarded,
  createdAt: user.createdAt,
  currentOrg: user.currentOrg,
  currentOrganisationSlug: user.currentOrganisationSlug,
  avatarUrl: user.avatarUrl,
  defaultAvatarUrl: user.defaultAvatarUrl,
  creditBalance: user.creditBalance,
  subscriptionPlanId: user.subscriptionPlanId,
  aiCreditsPurchasable: user.aiCreditsPurchasable,
  status: user.status.copyWith(online: online),
);

User _buildUser({bool online = true}) => User(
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
  avatarUrl: '',
  defaultAvatarUrl: '',
  status: UserStatus(online: online),
);

/// Hosts the dialog the same way the sidebar rail opens it (showDialog), so
/// popping the menu leaves the app tree mounted for the error toast.
Widget buildHost(FakeAuthNotifier notifier) {
  return ProviderScope(
    overrides: [
      authNotifierProvider.overrideWith(() => notifier),
      orgCreditBalanceProvider.overrideWithValue(0),
      workspaceProvider.overrideWith(_FakeWorkspaceNotifier.new),
    ],
    child: buildTestMaterialApp(
      Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: FilledButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => const UserMenuDialog(),
              ),
              child: const Text('open menu'),
            ),
          ),
        ),
      ),
    ),
  );
}

Future<void> pumpOpenMenu(
  WidgetTester tester,
  FakeAuthNotifier notifier,
) async {
  await tester.pumpWidget(buildHost(notifier));
  await tester.pump();
  await tester.tap(find.text('open menu'));
  await tester.pumpAndSettle();
}

ProviderContainer readContainer(WidgetTester tester) {
  final context = tester.element(find.byType(Scaffold));
  return ProviderScope.containerOf(context);
}

AuthState readAuthState(WidgetTester tester) {
  return readContainer(tester).read(authNotifierProvider);
}

NotificationSettings readNotificationSettings(WidgetTester tester) {
  return readContainer(tester).read(notificationSettingsProvider);
}

void main() {
  testWidgets(
    'sign-out names Zedu, not the organisation, since it ends the session',
    (tester) async {
      await pumpOpenMenu(
        tester,
        FakeAuthNotifier(
          initial: AuthState(
            status: AuthStatus.authenticated,
            user: _buildUser(),
          ),
        ),
      );

      expect(find.text('Sign out of Zedu'), findsOneWidget);
      expect(find.text('Sign out of test-org'), findsNothing);
    },
  );

  testWidgets(
    'Update your status shows a yellow smiley while hovered or focused',
    (tester) async {
      await tester.pumpWidget(
        buildHost(
          FakeAuthNotifier(
            initial: AuthState(
              status: AuthStatus.authenticated,
              user: _buildUser(),
            ),
          ),
        ),
      );
      await tester.pump();
      // Start with focus on the trigger behind the menu, as in the app.
      Focus.of(tester.element(find.text('open menu'))).requestFocus();
      await tester.pump();
      await tester.tap(find.text('open menu'));
      await tester.pumpAndSettle();

      Future<void> hover(Finder finder) async {
        await tester.sendEventToBinding(
          PointerHoverEvent(
            position: tester.getCenter(finder),
            kind: PointerDeviceKind.mouse,
          ),
        );
        await tester.pumpAndSettle();
      }

      final greyIcon = find.byIcon(Icons.sentiment_satisfied_alt_outlined);
      final emoji = find.byKey(const ValueKey('status_hover_emoji'));
      final row = find
          .ancestor(
            of: find.text('Update your status'),
            matching: find.byType(InkWell),
          )
          .first;

      expect(greyIcon, findsOneWidget);
      expect(emoji, findsNothing);
      expect(
        Focus.of(tester.element(find.text('Update your status'))).hasFocus,
        isFalse,
      );

      await hover(row);
      expect(greyIcon, findsNothing);
      expect(emoji, findsOneWidget);
      expect(tester.widget<Text>(emoji).data, '😊');

      await hover(find.text('Set yourself as away'));
      expect(greyIcon, findsOneWidget);
      expect(emoji, findsNothing);

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      expect(
        Focus.of(tester.element(find.text('Update your status'))).hasFocus,
        isTrue,
      );
      expect(greyIcon, findsNothing);
      expect(emoji, findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      expect(greyIcon, findsOneWidget);
      expect(emoji, findsNothing);
    },
  );

  group('UserMenuDialog presence toggle', () {
    testWidgets('shows Active presence with an away action while online', (
      tester,
    ) async {
      await pumpOpenMenu(
        tester,
        FakeAuthNotifier(
          initial: AuthState(
            status: AuthStatus.authenticated,
            user: _buildUser(online: true),
          ),
        ),
      );

      expect(find.text('Active'), findsOneWidget);
      expect(find.text('Set yourself as away'), findsOneWidget);
      expect(find.byType(PresenceDot), findsOneWidget);
    });

    testWidgets('shows Away presence with an active action while away', (
      tester,
    ) async {
      await pumpOpenMenu(
        tester,
        FakeAuthNotifier(
          initial: AuthState(
            status: AuthStatus.authenticated,
            user: _buildUser(online: false),
          ),
        ),
      );

      expect(find.text('Away'), findsOneWidget);
      expect(find.text('Set yourself as active'), findsOneWidget);
    });

    testWidgets('confirms the toggle and flips the presence on success', (
      tester,
    ) async {
      final notifier = FakeAuthNotifier(
        initial: AuthState(
          status: AuthStatus.authenticated,
          user: _buildUser(online: true),
        ),
      );
      await pumpOpenMenu(tester, notifier);

      await tester.tap(find.text('Set yourself as away'));
      await tester.pumpAndSettle();

      expect(notifier.toggleCalls, 1);
      // The menu closes and the confirmed state is away.
      expect(find.text('Set yourself as away'), findsNothing);
      expect(readAuthState(tester).user?.status.online, isFalse);
    });

    testWidgets(
      'shows an error toast when the toggle fails and keeps presence',
      (tester) async {
        final notifier = FakeAuthNotifier(
          initial: AuthState(
            status: AuthStatus.authenticated,
            user: _buildUser(online: true),
          ),
          toggleSucceeds: false,
        );
        await pumpOpenMenu(tester, notifier);

        await tester.tap(find.text('Set yourself as away'));
        await tester.pumpAndSettle();

        expect(notifier.toggleCalls, 1);
        // Failure feedback is visible even though the menu already closed.
        expect(find.text('Error'), findsOneWidget);
        expect(find.text('Failed to update user profile'), findsOneWidget);
        expect(readAuthState(tester).user?.status.online, isTrue);

        // Let the toast dismiss so no timers are left pending.
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'shows an error toast when the toggle fails after the menu is disposed',
      (tester) async {
        final gate = Completer<void>();
        final notifier = FakeAuthNotifier(
          initial: AuthState(
            status: AuthStatus.authenticated,
            user: _buildUser(online: true),
          ),
          toggleSucceeds: false,
          gate: gate,
        );
        await pumpOpenMenu(tester, notifier);

        await tester.tap(find.text('Set yourself as away'));
        // Let the pop animation finish so the dialog route is fully disposed
        // while the request is still pending.
        await tester.pumpAndSettle();

        expect(find.text('Set yourself as away'), findsNothing);
        expect(notifier.toggleCalls, 1);

        gate.complete();
        // One pump resumes the awaiting handler (inserting the overlay
        // entry); the next pump builds it.
        await tester.pump();
        await tester.pump();

        // Delayed failure feedback must survive the disposed dialog without
        // throwing from its WidgetRef.
        expect(tester.takeException(), isNull);
        expect(find.text('Error'), findsOneWidget);
        expect(find.text('Failed to update user profile'), findsOneWidget);
        expect(readAuthState(tester).user?.status.online, isTrue);

        // Let the toast dismiss so no timers are left pending.
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'does not show an error toast when a duplicate toggle is skipped',
      (tester) async {
        final notifier = FakeAuthNotifier(
          initial: AuthState(
            status: AuthStatus.authenticated,
            user: _buildUser(online: true),
          ),
          alwaysSkips: true,
        );
        await pumpOpenMenu(tester, notifier);

        await tester.tap(find.text('Set yourself as away'));
        await tester.pumpAndSettle();

        expect(notifier.toggleCalls, 1);
        // A skipped duplicate is not a failure: no error toast may appear.
        expect(tester.takeException(), isNull);
        expect(find.text('Error'), findsNothing);
        expect(readAuthState(tester).user?.status.online, isTrue);

        // Let any toast timers settle so none are left pending.
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
      },
    );
  });

  group('UserMenuDialog notification pause', () {
    testWidgets('offers pause durations and resumes early', (tester) async {
      await pumpOpenMenu(
        tester,
        FakeAuthNotifier(
          initial: AuthState(
            status: AuthStatus.authenticated,
            user: _buildUser(),
          ),
        ),
      );

      expect(find.text('Pause notifications'), findsOneWidget);
      await tester.tap(find.text('Pause notifications'));
      await tester.pumpAndSettle();

      for (final label in [
        '30 minutes',
        '1 hour',
        '2 hours',
        'Until tomorrow morning',
      ]) {
        expect(find.text(label), findsOneWidget);
      }

      await tester.tap(find.text('30 minutes'));
      await tester.pumpAndSettle();

      final container = readContainer(tester);
      final paused = container.read(notificationSettingsProvider);
      expect(paused.isDndActive, isTrue);
      expect(
        paused.dndUntil!.difference(DateTime.now()).inSeconds,
        closeTo(1800, 15),
      );
      expect(find.byType(UserMenuDialog), findsNothing);

      await tester.tap(find.text('open menu'));
      await tester.pumpAndSettle();
      expect(find.text('Resume notifications'), findsOneWidget);
      expect(find.textContaining('Paused until '), findsOneWidget);

      await tester.tap(find.text('Resume notifications'));
      await tester.pumpAndSettle();
      expect(find.byType(UserMenuDialog), findsNothing);
      expect(container.read(notificationSettingsProvider).isDndActive, isFalse);
    });

    testWidgets('returns to Pause when the pause expires', (tester) async {
      await pumpOpenMenu(
        tester,
        FakeAuthNotifier(
          initial: AuthState(
            status: AuthStatus.authenticated,
            user: _buildUser(),
          ),
        ),
      );

      await tester.tap(find.text('Pause notifications'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('1 hour'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('open menu'));
      await tester.pumpAndSettle();
      expect(find.text('Resume notifications'), findsOneWidget);

      await tester.pump(const Duration(hours: 1, seconds: 1));
      await tester.pumpAndSettle();

      expect(find.text('Pause notifications'), findsOneWidget);
      expect(find.text('Resume notifications'), findsNothing);
      expect(readNotificationSettings(tester).isDndActive, isFalse);
    });

    testWidgets('can pause until tomorrow morning', (tester) async {
      await pumpOpenMenu(
        tester,
        FakeAuthNotifier(
          initial: AuthState(
            status: AuthStatus.authenticated,
            user: _buildUser(),
          ),
        ),
      );

      await tester.tap(find.text('Pause notifications'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Until tomorrow morning'));
      await tester.pumpAndSettle();

      final container = readContainer(tester);
      final until = container.read(notificationSettingsProvider).dndUntil!;
      expect(until.hour, 8);
      expect(until.minute, 0);
      expect(until.isAfter(DateTime.now()), isTrue);

      container.read(notificationSettingsProvider.notifier).clearDndMode();
      await tester.pump();
    });
  });

  group('UserMenuDialog web parity options', () {
    testWidgets('shows the options the web profile menu has', (tester) async {
      await pumpOpenMenu(
        tester,
        FakeAuthNotifier(
          initial: AuthState(
            status: AuthStatus.authenticated,
            user: _buildUser(),
          ),
        ),
      );

      for (final label in [
        'Account settings',
        'Invite people to Demo Academy',
        'Keyboard shortcuts',
        // Staging already had it: listed once, not twice.
        'Report a problem',
      ]) {
        expect(find.text(label), findsOneWidget);
      }
    });

    testWidgets('Keyboard shortcuts opens the shortcuts dialog', (
      tester,
    ) async {
      await pumpOpenMenu(
        tester,
        FakeAuthNotifier(
          initial: AuthState(
            status: AuthStatus.authenticated,
            user: _buildUser(),
          ),
        ),
      );

      await tester.tap(find.text('Keyboard shortcuts'));
      await tester.pumpAndSettle();

      expect(find.byType(KeyboardShortcutsDialog), findsOneWidget);
      expect(find.byType(UserMenuDialog), findsNothing);
    });
  });

  group('UserMenuDialog layout', () {
    Future<void> pumpAt(WidgetTester tester, Size size) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await pumpOpenMenu(
        tester,
        FakeAuthNotifier(
          initial: AuthState(
            status: AuthStatus.authenticated,
            user: _buildUser(),
          ),
        ),
      );
    }

    testWidgets('keeps a bounded card width beside the rail', (tester) async {
      await pumpAt(tester, const Size(1280, 720));

      final card = tester.getRect(find.byKey(const ValueKey('user_menu_card')));
      expect(card.width, 288);
      expect(card.left, AppSidebarRail.width + 8);
      expect(card.right, lessThan(1280));
      expect(card.bottom, lessThanOrEqualTo(720 - 24));
    });

    testWidgets('shrinks the card instead of overhanging a narrow window', (
      tester,
    ) async {
      await pumpAt(tester, const Size(320, 720));

      final card = tester.getRect(find.byKey(const ValueKey('user_menu_card')));
      expect(card.width, 320 - AppSidebarRail.width - 8 - 16);
      expect(card.right, lessThanOrEqualTo(320 - 16));
    });
  });

  testWidgets(
    'uses the purple theme colour for hover and focus on profile menu options',
    (tester) async {
      await pumpOpenMenu(
        tester,
        FakeAuthNotifier(
          initial: AuthState(
            status: AuthStatus.authenticated,
            user: _buildUser(),
          ),
        ),
      );

      final colors = tester.element(find.byType(UserMenuDialog)).colors;
      final expected = colors.menuHighlight;

      Finder row(Finder label) => find
          .ancestor(of: label, matching: find.byType(AnimatedContainer))
          .first;

      Color rowColor(Finder label) =>
          (tester.widget<AnimatedContainer>(row(label)).decoration!
                  as BoxDecoration)
              .color!;

      Future<void> hoverRow(Finder label) async {
        // The menu scrolls: bring the row on screen before hovering it.
        await tester.ensureVisible(row(label));
        await tester.pumpAndSettle();
        await tester.sendEventToBinding(
          PointerHoverEvent(
            position: tester.getCenter(row(label)),
            kind: PointerDeviceKind.mouse,
          ),
        );
        await tester.pumpAndSettle();
      }

      final labels = [
        find.text('Update your status'),
        find.text('Set yourself as away'),
        find.text('Pause notifications'),
        find.textContaining('Profile'),
        find.textContaining('Preferences'),
        find.text('Buy AI credits'),
        find.text('Sign out of Zedu'),
      ];

      for (final label in labels) {
        expect(rowColor(label), Colors.transparent);
        await hoverRow(label);
        expect(rowColor(label), expected);
      }

      final buyCredits = find.text('Buy AI credits');
      await hoverRow(buyCredits);
      expect(tester.widget<Text>(buyCredits).style!.color, colors.onPrimary);

      await tester.tap(find.text('Pause notifications'));
      await tester.pumpAndSettle();
      final duration = find.text('1 hour');
      expect(rowColor(duration), Colors.transparent);
      await hoverRow(duration);
      expect(rowColor(duration), expected);
    },
  );
}
