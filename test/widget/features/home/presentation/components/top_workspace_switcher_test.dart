import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';

import '../../../../../helpers/helpers.dart';

const _acme = Workspace(id: '1', name: 'Acme', avatar: '', membersCount: 3);
const _globex = Workspace(id: '2', name: 'Globex Corporation', avatar: '');

class _FakeWorkspaceNotifier extends WorkspaceNotifier {
  final switched = <String>[];

  @override
  WorkspaceState build() => const WorkspaceState(
    workspaces: [_acme, _globex],
    selectedWorkspace: _acme,
  );

  @override
  Future<String?> switchWorkspace(Workspace workspace) async {
    switched.add(workspace.id);
    state = state.copyWith(selectedWorkspace: workspace);
    return null;
  }
}

void main() {
  late _FakeWorkspaceNotifier notifier;

  Future<void> pumpSwitcher(WidgetTester tester) async {
    notifier = _FakeWorkspaceNotifier();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [workspaceProvider.overrideWith(() => notifier)],
        child: buildTestMaterialApp(
          const Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: TopWorkspaceSwitcher(),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('shows the current workspace name with a dropdown chevron', (
    tester,
  ) async {
    await pumpSwitcher(tester);

    final pill = find.byKey(const Key('top_workspace_switcher'));
    expect(
      find.descendant(of: pill, matching: find.text('Acme')),
      findsOneWidget,
    );
    final name = tester.getRect(
      find.descendant(of: pill, matching: find.text('Acme')),
    );
    final chevron = tester.getRect(
      find.byKey(const Key('top_workspace_chevron')),
    );
    // The chevron sits to the right of the name.
    expect(chevron.left, greaterThan(name.right));
    expect(tester.getSize(pill).height, AppSizes.hit28);
  });

  testWidgets('lists every workspace and switches to the one picked', (
    tester,
  ) async {
    await pumpSwitcher(tester);

    await tester.tap(find.byKey(const Key('top_workspace_switcher')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('top_workspace_item_1')), findsOneWidget);
    expect(find.byKey(const Key('top_workspace_item_2')), findsOneWidget);
    expect(find.text('3 members'), findsOneWidget);
    // Only the current workspace carries the check.
    expect(
      find.descendant(
        of: find.byKey(const Key('top_workspace_item_1')),
        matching: find.byIcon(Icons.check),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('top_workspace_item_2')),
        matching: find.byIcon(Icons.check),
      ),
      findsNothing,
    );

    await tester.tap(find.byKey(const Key('top_workspace_item_2')));
    await tester.pumpAndSettle();

    expect(notifier.switched, ['2']);
    expect(find.byKey(const Key('top_workspace_item_2')), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(const Key('top_workspace_switcher')),
        matching: find.text('Globex Corporation'),
      ),
      findsOneWidget,
    );
  });
}
