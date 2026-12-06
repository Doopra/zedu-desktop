import 'package:zedu/features/features.dart';

import '../../../../../../helpers/helpers.dart';

void main() {
  group('UserManagementSection filters (Ziki #11603)', () {
    const testMembers = [
      TeamMember(
        id: '1',
        name: 'Alice Johnson',
        email: 'alice@zedu.chat',
        role: 'Administrator',
        dateJoined: 'Oct 1, 2026',
        status: TeamMemberStatus.active,
      ),
      TeamMember(
        id: '2',
        name: 'Bob Smith',
        email: 'bob@zedu.chat',
        role: 'admin',
        dateJoined: 'Oct 5, 2026',
        status: TeamMemberStatus.inactive,
      ),
      TeamMember(
        id: '3',
        name: 'Charlie Brown',
        email: 'charlie@zedu.chat',
        role: 'User',
        dateJoined: 'Oct 10, 2026',
        status: TeamMemberStatus.active,
      ),
      TeamMember(
        id: '4',
        name: 'Diana Prince',
        email: 'diana@invite.com',
        role: 'User',
        dateJoined: 'Pending',
        status: TeamMemberStatus.pending,
      ),
    ];

    Future<void> pumpSection(WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(1440, 1024));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        buildTestMaterialApp(
          Scaffold(
            body: SingleChildScrollView(
              child: UserManagementSection(
                members: testMembers,
                isSaving: false,
                onInvite: ({required email, required role}) async {},
                onUpdate: (_) {},
                onRemove: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> pickStatus(WidgetTester tester, String status) async {
      await tester.tap(find.text('All Statuses'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(status).last);
      await tester.pumpAndSettle();
    }

    testWidgets('shows no chips or Clear all without a filter', (tester) async {
      await pumpSection(tester);

      expect(find.byType(Chip), findsNothing);
      expect(find.text('Clear all'), findsNothing);
    });

    testWidgets('search shows a chip that clears it', (tester) async {
      await pumpSection(tester);

      await tester.enterText(find.byType(TextField).first, 'Alice');
      await tester.pumpAndSettle();

      expect(find.text('alice@zedu.chat'), findsOneWidget);
      expect(find.text('bob@zedu.chat'), findsNothing);
      expect(find.text('Search: "alice"'), findsOneWidget);

      await tester.tap(
        find.descendant(
          of: find.widgetWithText(Chip, 'Search: "alice"'),
          matching: find.byIcon(Icons.cancel),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('bob@zedu.chat'), findsOneWidget);
      expect(find.byType(Chip), findsNothing);
    });

    testWidgets('filters by status', (tester) async {
      await pumpSection(tester);

      await pickStatus(tester, 'Inactive');

      expect(find.text('bob@zedu.chat'), findsOneWidget);
      expect(find.text('alice@zedu.chat'), findsNothing);
      expect(find.text('Status: Inactive'), findsOneWidget);
    });

    testWidgets('the Administrator role also matches "admin"', (tester) async {
      await pumpSection(tester);

      await tester.tap(find.text('All Roles'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Administrator').last);
      await tester.pumpAndSettle();

      expect(find.text('alice@zedu.chat'), findsOneWidget);
      expect(find.text('bob@zedu.chat'), findsOneWidget);
      expect(find.text('charlie@zedu.chat'), findsNothing);
    });

    testWidgets('Clear all resets every filter and keeps the tab', (
      tester,
    ) async {
      await pumpSection(tester);

      await tester.enterText(find.byType(TextField).first, 'zzz');
      await tester.pumpAndSettle();
      expect(find.text('No members match your search.'), findsOneWidget);

      await tester.tap(find.text('Clear all filters'));
      await tester.pumpAndSettle();

      expect(find.text('alice@zedu.chat'), findsOneWidget);
      expect(find.text('charlie@zedu.chat'), findsOneWidget);
      expect(find.byType(Chip), findsNothing);

      await pickStatus(tester, 'Active');
      await tester.tap(find.text('Clear all'));
      await tester.pumpAndSettle();
      expect(find.text('bob@zedu.chat'), findsOneWidget);
    });

    testWidgets('the Invites tab is not counted as a filter', (tester) async {
      await pumpSection(tester);

      await tester.tap(find.text('Invites'));
      await tester.pumpAndSettle();

      expect(find.text('diana@invite.com'), findsOneWidget);
      expect(find.text('alice@zedu.chat'), findsNothing);
      expect(find.byType(Chip), findsNothing);
      expect(find.text('Clear all'), findsNothing);
    });
  });
}
