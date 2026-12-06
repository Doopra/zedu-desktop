import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';

import '../../../../../helpers/helpers.dart';

void main() {
  group('ProfileWidgets', () {
    testWidgets('ProfileFieldLabel uses the textSecondary token', (
      tester,
    ) async {
      await tester.pumpWidget(
        buildTestMaterialApp(
          const Scaffold(body: ProfileFieldLabel('Email address')),
        ),
      );

      final text = tester.widget<Text>(find.text('Email address'));
      expect(text.style?.color, AppPalette.light.textSecondary);
    });

    testWidgets('SquareIconButton uses the divider and textPrimary tokens', (
      tester,
    ) async {
      var tapped = false;
      await tester.pumpWidget(
        buildTestMaterialApp(
          Scaffold(
            body: SquareIconButton(
              icon: Icons.edit,
              tooltip: 'Edit',
              onTap: () => tapped = true,
            ),
          ),
        ),
      );

      final icon = tester.widget<Icon>(find.byIcon(Icons.edit));
      expect(icon.color, AppPalette.light.textPrimary);

      final box = tester.widget<Container>(
        find.ancestor(
          of: find.byIcon(Icons.edit),
          matching: find.byType(Container),
        ),
      );
      final border = (box.decoration! as BoxDecoration).border! as Border;
      expect(border.top.color, AppPalette.light.divider);

      await tester.tap(find.byIcon(Icons.edit));
      expect(tapped, isTrue);
    });

    testWidgets('ProfileStatusPill uses the warning tokens for pending', (
      tester,
    ) async {
      await tester.pumpWidget(
        buildTestMaterialApp(const ProfileStatusPill(status: 'pending')),
      );

      final text = tester.widget<Text>(find.text('Pending'));
      expect(text.style?.color, AppPalette.light.warning);
    });
  });
}
