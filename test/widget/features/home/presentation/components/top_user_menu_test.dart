import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';

import '../../../../../helpers/helpers.dart';

void main() {
  testWidgets('TopUserMenu options highlight purple on hover', (tester) async {
    Future<void> hover(Finder finder) async {
      await tester.sendEventToBinding(
        PointerHoverEvent(
          position: tester.getCenter(finder),
          kind: PointerDeviceKind.mouse,
        ),
      );
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(
      ProviderScope(
        overrides: [orgCreditBalanceProvider.overrideWithValue(12)],
        child: buildTestMaterialApp(
          Scaffold(
            body: const Center(child: TopUserMenu(userName: 'testuser')),
          ),
        ),
      ),
    );
    await tester.tap(find.text('testuser'));
    await tester.pumpAndSettle();

    final colors = tester.element(find.byType(TopUserMenu)).colors;
    final expected = colors.menuHighlight;
    final labels = {
      'ai_credits': 'AI Credits: 12',
      'buy_credits': 'Buy AI credits',
      'profile': 'Profile',
      'preferences': 'Preferences',
      'report': 'Report a problem',
      'terms': 'Terms of Service',
      'privacy': 'Privacy Policy',
      'logout': 'Logout',
    };

    for (final entry in labels.entries) {
      final row = find.byKey(ValueKey('profile_menu_row_${entry.key}'));
      Color rowColor() =>
          (tester.widget<AnimatedContainer>(row).decoration! as BoxDecoration)
              .color!;

      expect(rowColor(), Colors.transparent);
      await hover(row);
      expect(rowColor(), expected);
      expect(
        tester.widget<Text>(find.text(entry.value)).style!.color,
        colors.onPrimary,
      );
    }

    final row = find.byKey(const ValueKey('profile_menu_row_buy_credits'));
    await hover(find.text('testuser'));
    expect(
      (tester.widget<AnimatedContainer>(row).decoration! as BoxDecoration)
          .color!,
      Colors.transparent,
    );
  });
}
