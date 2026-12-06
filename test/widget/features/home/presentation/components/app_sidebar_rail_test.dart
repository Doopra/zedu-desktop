import 'package:flutter/rendering.dart';
import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';
import '../../../../../helpers/helpers.dart';

class _DmListWithUnread extends DmListNotifier {
  @override
  Future<List<DmConversation>> build() async => [
    DmConversation(
      channelId: 'unread-dm',
      username: 'Ada',
      participantId: 'ada',
      previewMessage: 'Hello',
      unreadCount: 1,
    ),
  ];
}

class _EmptyDmList extends DmListNotifier {
  @override
  Future<List<DmConversation>> build() async => const [];
}

class _FakeAuthNotifier extends AuthNotifier {
  @override
  AuthState build() => const AuthState(status: AuthStatus.authenticated);
}

void main() {
  testWidgets('navigation labels use the rail style and fit the rail', (
    tester,
  ) async {
    // Use the app font instead of Flutter test's fallback font for layout.
    await (FontLoader(
      FontFamily.lato,
    )..addFont(rootBundle.load('assets/fonts/Lato/Lato-Regular.ttf'))).load();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authNotifierProvider.overrideWith(_FakeAuthNotifier.new),
          dmListProvider.overrideWith(_EmptyDmList.new),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const Scaffold(
            body: SizedBox(
              width: AppSidebarRail.width,
              height: 600,
              child: AppSidebarRail(activeType: HomeSidebarType.home),
            ),
          ),
        ),
      ),
    );

    final rail = tester.getSize(find.byType(AppSidebarRail));
    expect(rail.width, AppSidebarRail.width);

    final labelStyle = AppTextStyles.rail;
    for (final label in ['Home', 'DMs', 'People', 'Files', 'Buzz']) {
      final text = tester.widget<Text>(find.text(label));
      expect(text.style?.fontSize, labelStyle.fontSize);
      expect(text.style?.fontWeight, labelStyle.fontWeight);

      final paragraph = tester.renderObject<RenderParagraph>(find.text(label));
      expect(paragraph.didExceedMaxLines, isFalse, reason: '$label is clipped');
      final labelSize = tester.getSize(find.text(label));
      final singleLineHeight = labelStyle.fontSize! * labelStyle.height!;
      expect(
        labelSize.height,
        lessThanOrEqualTo(singleLineHeight + 1),
        reason: '$label wrapped',
      );
      expect(labelSize.width, lessThanOrEqualTo(38));
    }

    final navIcons = tester.widgetList<Icon>(find.byType(Icon)).take(5);
    expect(navIcons, hasLength(5));
    for (final icon in navIcons) {
      expect(icon.size, 20);
    }

    final notificationIcon = tester.widget<Icon>(
      find.byIcon(Icons.notifications_none_outlined),
    );
    final settingsIcon = tester.widget<Icon>(
      find.byIcon(Icons.settings_outlined),
    );

    expect(notificationIcon.size, 20);
    expect(settingsIcon.size, 20);

    expect(tester.takeException(), isNull);
  });

  testWidgets('settings rail button has a tooltip with message "Settings"', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authNotifierProvider.overrideWith(_FakeAuthNotifier.new),
          dmListProvider.overrideWith(_EmptyDmList.new),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const Scaffold(
            body: SizedBox(
              width: AppSidebarRail.width,
              height: 600,
              child: AppSidebarRail(activeType: HomeSidebarType.home),
            ),
          ),
        ),
      ),
    );

    expect(
      find.ancestor(
        of: find.byIcon(Icons.settings_outlined),
        matching: find.byWidgetPredicate(
          (w) => w is Tooltip && w.message == 'Settings',
        ),
      ),
      findsOneWidget,
    );
    // The rail has no Inbox button.
    expect(find.byIcon(Icons.inbox_outlined), findsNothing);
    expect(find.byTooltip('Inbox'), findsNothing);
  });

  testWidgets('notification bell shows an indicator for unread DMs', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authNotifierProvider.overrideWith(_FakeAuthNotifier.new),
          dmListProvider.overrideWith(_DmListWithUnread.new),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const Scaffold(
            body: SizedBox(
              width: AppSidebarRail.width,
              height: 600,
              child: AppSidebarRail(activeType: HomeSidebarType.home),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(
      find.byKey(const Key('notification-unread-indicator')),
      findsOneWidget,
    );
  });

  Future<void> pumpRail(WidgetTester tester, DmListNotifier Function() dms) =>
      tester.pumpWidget(
        ProviderScope(
          overrides: [
            authNotifierProvider.overrideWith(_FakeAuthNotifier.new),
            dmListProvider.overrideWith(dms),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            home: const Scaffold(
              body: SizedBox(
                width: AppSidebarRail.width,
                height: 900,
                child: AppSidebarRail(activeType: HomeSidebarType.home),
              ),
            ),
          ),
        ),
      );

  testWidgets('DMs shows a Slack count badge for unread conversations', (
    tester,
  ) async {
    await pumpRail(tester, _DmListWithUnread.new);
    await tester.pump();

    final badge = find.byKey(const Key('rail_badge_DMs'));
    expect(badge, findsOneWidget);
    expect(
      find.descendant(of: badge, matching: find.text('1')),
      findsOneWidget,
    );
    expect(tester.getSize(badge).height, AppSizes.badge);
  });

  testWidgets('no DMs badge when everything is read', (tester) async {
    await pumpRail(tester, _EmptyDmList.new);
    await tester.pump();

    expect(find.byKey(const Key('rail_badge_DMs')), findsNothing);
  });

  testWidgets("the foot of the rail matches Slack's 36 px circles and avatar", (
    tester,
  ) async {
    await pumpRail(tester, _EmptyDmList.new);
    await tester.pump();

    final avatar = find.byKey(const ValueKey('user_menu_avatar_initials'));
    final avatarBox = find
        .ancestor(of: avatar, matching: find.byType(Container))
        .first;
    expect(tester.getSize(avatarBox), const Size.square(AppSizes.hit36));
    final settings = find
        .ancestor(
          of: find.byIcon(Icons.settings_outlined),
          matching: find.byType(Container),
        )
        .first;
    final bell = find
        .ancestor(
          of: find.byIcon(Icons.notifications_none_outlined),
          matching: find.byType(Container),
        )
        .first;
    expect(tester.getSize(settings), const Size.square(AppSizes.hit36));
    // 36 px circles on a 52 px pitch.
    expect(tester.getTopLeft(settings).dy - tester.getTopLeft(bell).dy, 52);
  });
}
