import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';

import '../../../../../helpers/helpers.dart';

void main() {
  Finder row(String description) =>
      find.ancestor(of: find.text(description), matching: find.byType(Row));

  /// The key labels shown on the row for [description].
  List<String> keysFor(WidgetTester tester, String description) => tester
      .widgetList<Text>(
        find.descendant(
          of: row(description).first,
          matching: find.byType(Text),
        ),
      )
      .map((text) => text.data!)
      .where((label) => label != description)
      .toList();

  testWidgets('lists zoom, conversation switching and the emoji picker '
      '(#6343)', (tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;

    await tester.pumpWidget(
      buildTestMaterialApp(const KeyboardShortcutsDialog()),
    );

    expect(keysFor(tester, 'Zoom in'), ['Ctrl', '+']);
    expect(keysFor(tester, 'Zoom out'), ['Ctrl', '-']);
    expect(keysFor(tester, 'Reset zoom'), ['Ctrl', '0']);
    expect(keysFor(tester, 'Previous conversation'), ['Alt', 'Up']);
    expect(keysFor(tester, 'Next conversation'), ['Alt', 'Down']);
    expect(keysFor(tester, 'Previous unread conversation'), [
      'Alt',
      'Shift',
      'Up',
    ]);
    expect(keysFor(tester, 'Next unread conversation'), [
      'Alt',
      'Shift',
      'Down',
    ]);
    expect(keysFor(tester, 'New message'), ['Ctrl', 'N']);
    // Once: channels and group chats share the DM message box (#3439).
    expect(find.text('Emoji picker'), findsOneWidget);
    expect(keysFor(tester, 'Emoji picker'), ['Ctrl', 'Shift', 'E']);

    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('lists Ctrl+, for Settings (#3436)', (tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;

    await tester.pumpWidget(
      buildTestMaterialApp(const KeyboardShortcutsDialog()),
    );

    expect(keysFor(tester, 'Open Settings'), ['Ctrl', ',']);

    debugDefaultTargetPlatformOverride = null;
  });

  // The list must match the real bindings (Ziki #3439): channels and group
  // chats use the DM composer, so plain Enter sends there too.
  Future<void> pumpDialog(WidgetTester tester) async {
    tester.view.physicalSize = const Size(900, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      buildTestMaterialApp(const Scaffold(body: KeyboardShortcutsDialog())),
    );
  }

  testWidgets('has one Messages section and no Cmd/Ctrl+Enter send row', (
    tester,
  ) async {
    await pumpDialog(tester);

    expect(find.text('Messages'), findsOneWidget);
    expect(find.text('Channels and group chats'), findsNothing);
    expect(find.text('Direct messages'), findsNothing);
    // Only plain Enter sends.
    expect(find.text('Send'), findsOneWidget);
    expect(keysFor(tester, 'Send'), ['Enter']);
  });

  testWidgets('lists the sidebar shortcut under Anywhere', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    await pumpDialog(tester);

    expect(keysFor(tester, 'Show or hide the sidebar'), ['Ctrl', r'\']);

    debugDefaultTargetPlatformOverride = null;
  });
}
