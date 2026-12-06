import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';

import '../../../../../helpers/helpers.dart';

void main() {
  group('ProfileStatusPill', () {
    testWidgets('renders active status with capitalization', (tester) async {
      await tester.pumpWidget(
        buildTestMaterialApp(const ProfileStatusPill(status: 'active')),
      );

      expect(find.text('Active'), findsOneWidget);
      final container = tester.widget<Container>(
        find.descendant(
          of: find.byType(ProfileStatusPill),
          matching: find.byType(Container).first,
        ),
      );
      final decoration = container.decoration as BoxDecoration;
      expect(decoration.color, AppPalette.light.successBg);
    });

    testWidgets('renders pending status with neutral amber styling', (
      tester,
    ) async {
      await tester.pumpWidget(
        buildTestMaterialApp(const ProfileStatusPill(status: 'pending')),
      );

      expect(find.text('Pending'), findsOneWidget);
      final container = tester.widget<Container>(
        find.descendant(
          of: find.byType(ProfileStatusPill),
          matching: find.byType(Container).first,
        ),
      );
      final decoration = container.decoration as BoxDecoration;
      expect(decoration.color, AppPalette.light.warningBg);
    });

    testWidgets('renders non-active status with capitalization', (
      tester,
    ) async {
      await tester.pumpWidget(
        buildTestMaterialApp(const ProfileStatusPill(status: 'inactive')),
      );

      expect(find.text('Inactive'), findsOneWidget);
      final container = tester.widget<Container>(
        find.descendant(
          of: find.byType(ProfileStatusPill),
          matching: find.byType(Container).first,
        ),
      );
      final decoration = container.decoration as BoxDecoration;
      expect(decoration.color, AppPalette.light.errorBg);
    });

    testWidgets('handles empty status string without throwing RangeError', (
      tester,
    ) async {
      await tester.pumpWidget(
        buildTestMaterialApp(const ProfileStatusPill(status: '')),
      );

      expect(find.text('Unknown'), findsOneWidget);
    });

    testWidgets('handles whitespace-only status string gracefully', (
      tester,
    ) async {
      await tester.pumpWidget(
        buildTestMaterialApp(const ProfileStatusPill(status: '   ')),
      );

      expect(find.text('Unknown'), findsOneWidget);
    });
  });
}
