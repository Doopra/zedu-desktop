import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';
import '../../../../../helpers/helpers.dart';

const _palette = AppPalette.light;

class FakeSecureStorageService extends Fake implements SecureStorageService {
  final _values = <String, String>{};

  @override
  Future<String?> readData(String key) async => _values[key];

  @override
  Future<void> writeData(String key, String value) async =>
      _values[key] = value;

  @override
  Future<void> deleteValue(String key) async => _values.remove(key);
}

class FakeSelectedDmNotifier extends SelectedDmNotifier {
  FakeSelectedDmNotifier(this._initial);

  final DmConversation? _initial;

  @override
  DmConversation? build() => _initial;
}

class FakeWorkspaceNotifier extends WorkspaceNotifier {
  @override
  WorkspaceState build() => const WorkspaceState();
}

class FakeAuthNotifier extends AuthNotifier {
  @override
  AuthState build() => const AuthState(status: AuthStatus.unauthenticated);
}

class FakeDmListNotifier extends DmListNotifier {
  FakeDmListNotifier(this._conversations);

  final List<DmConversation> _conversations;

  @override
  Future<List<DmConversation>> build() async => _conversations;
}

DmConversation buildConversation({
  String channelId = 'channel-1',
  String username = 'Ada Okafor',
  String previewMessage = 'See you at standup',
  int unreadCount = 0,
  String? avatarUrl,
  bool participantOnline = false,
  bool participantDeactivated = false,
  String channelType = 'dm',
  List<DmParticipant> participants = const [],
}) {
  return DmConversation(
    channelId: channelId,
    username: username,
    participantId: 'user-$channelId',
    previewMessage: previewMessage,
    unreadCount: unreadCount,
    avatarUrl: avatarUrl,
    participantOnline: participantOnline,
    participantDeactivated: participantDeactivated,
    channelType: channelType,
    participants: participants,
  );
}

Widget buildTileUnderTest(
  DmConversation conversation, {
  DmConversation? selected,
  bool isOwnSpace = false,
}) {
  return ProviderScope(
    overrides: [
      selectedDmProvider.overrideWith(() => FakeSelectedDmNotifier(selected)),
      dmDraftStoreProvider.overrideWith(
        (ref) => DmDraftStore(
          FakeSecureStorageService(),
          userId: 'user-1',
          orgId: 'org-1',
        ),
      ),
    ],
    child: buildTestMaterialApp(
      Scaffold(
        backgroundColor: _palette.sidebar,
        body: Column(
          children: [
            DmListTile(conversation: conversation, isOwnSpace: isOwnSpace),
          ],
        ),
      ),
    ),
  );
}

TextStyle textStyleOf(WidgetTester tester, String text) {
  return tester.widget<Text>(find.text(text)).style!;
}

void main() {
  final selectedFill = _palette.onPrimary.withValues(alpha: 0.16);
  final hoverFill = _palette.onPrimary.withValues(alpha: 0.06);

  testWidgets('presence dot distinguishes active and inactive users', (
    tester,
  ) async {
    await tester.pumpWidget(
      buildTileUnderTest(
        DmConversation.fromJson({
          'channel_id': 'channel-1',
          'participant_id': 'ada',
          'participant_online': '1',
          'participants': [
            {'user_id': 'ada'},
          ],
        }),
      ),
    );
    var dot = tester.widget<PresenceDot>(find.byType(PresenceDot));
    expect(dot.online, isTrue);

    await tester.pumpWidget(
      buildTileUnderTest(
        DmConversation.fromJson({
          'channel_id': 'channel-1',
          'participant_id': 'ada',
          'participant_online': true,
          'participants': [
            {'user_id': 'ada', 'is_online': '0'},
          ],
        }),
      ),
    );
    dot = tester.widget<PresenceDot>(find.byType(PresenceDot));
    expect(dot.online, isFalse);
  });

  testWidgets('group rows do not show personal presence', (tester) async {
    await tester.pumpWidget(
      buildTileUnderTest(
        DmConversation.fromJson({
          'channel_id': 'group-1',
          'channel_type': 'group_dm',
          'username': 'Design team',
          'online': true,
        }),
      ),
    );
    expect(find.text('Design team'), findsOneWidget);
    expect(find.byType(PresenceDot), findsNothing);
  });

  testWidgets('deactivated users do not show presence', (tester) async {
    await tester.pumpWidget(
      buildTileUnderTest(buildConversation(participantDeactivated: true)),
    );
    expect(find.byType(PresenceDot), findsNothing);
  });

  testWidgets('group conversations show their current member count', (
    tester,
  ) async {
    final conversation = buildConversation(
      channelType: 'group_dm',
      participants: [
        DmParticipant(userId: '1', username: 'Ada', email: ''),
        DmParticipant(userId: '2', username: 'Grace', email: ''),
        DmParticipant(userId: '3', username: 'Alan', email: ''),
      ],
    );

    await tester.pumpWidget(buildTileUnderTest(conversation));

    expect(find.text('3'), findsOneWidget);
    expect(find.byTooltip('3 members'), findsOneWidget);
  });

  testWidgets('one-to-one conversations do not show a member count', (
    tester,
  ) async {
    final conversation = buildConversation(
      channelType: 'dm',
      participants: [
        DmParticipant(userId: '1', username: 'Ada', email: ''),
        DmParticipant(userId: '2', username: 'Grace', email: ''),
      ],
    );

    await tester.pumpWidget(buildTileUnderTest(conversation));

    expect(find.byTooltip(RegExp(r'\d+ members?')), findsNothing);
  });

  testWidgets('read and unread rows have distinct emphasis', (tester) async {
    await tester.pumpWidget(buildTileUnderTest(buildConversation()));
    expect(textStyleOf(tester, 'Ada Okafor').fontWeight, FontWeight.w500);
    expect(
      textStyleOf(tester, 'See you at standup').color,
      _palette.onPrimary.withValues(alpha: 0.72),
    );
    expect(find.text('0'), findsNothing);

    await tester.pumpWidget(
      buildTileUnderTest(buildConversation(unreadCount: 3)),
    );
    expect(textStyleOf(tester, 'Ada Okafor').fontWeight, FontWeight.w700);
    expect(
      textStyleOf(tester, 'See you at standup').fontWeight,
      FontWeight.w700,
    );
    expect(textStyleOf(tester, '3').color, _palette.textPrimary);
    final badge = tester.widget<Container>(
      find.ancestor(of: find.text('3'), matching: find.byType(Container)).first,
    );
    expect((badge.decoration! as BoxDecoration).color, _palette.accent);
  });

  testWidgets(
    "a photo that fails to load shows the person's initial (Ziki #2772)",
    (tester) async {
      // Test HTTP answers every image request with an error, like a 404 or an
      // expired avatar link.
      await tester.pumpWidget(
        buildTileUnderTest(
          buildConversation(avatarUrl: 'https://cdn.example.com/expired.png'),
        ),
      );
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();

      expect(find.text('A'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('tapping a row selects and highlights it', (tester) async {
    final conversation = buildConversation();
    await tester.pumpWidget(buildTileUnderTest(conversation));
    final container = ProviderScope.containerOf(
      tester.element(find.byType(DmListTile)),
    );

    await tester.tap(find.byType(DmListTile));
    await tester.pumpAndSettle();

    expect(container.read(selectedDmProvider), same(conversation));
    final ink = tester.widget<Ink>(find.byType(Ink));
    expect((ink.decoration! as BoxDecoration).color, selectedFill);
    final marker = find.byWidgetPredicate(
      (w) =>
          w is DecoratedBox &&
          (w.decoration as BoxDecoration).color == _palette.accent,
    );
    expect(marker, findsOneWidget);
    expect(
      tester.widget<InkWell>(find.byType(InkWell)).borderRadius,
      BorderRadius.circular(6),
    );
  });

  testWidgets('hover uses the subtle highlight and click cursor', (
    tester,
  ) async {
    await tester.pumpWidget(buildTileUnderTest(buildConversation()));
    final inkWell = tester.widget<InkWell>(find.byType(InkWell));
    expect(inkWell.hoverColor, hoverFill);
    expect(inkWell.mouseCursor, SystemMouseCursors.click);
  });

  testWidgets('own space tile shows (you) after the name (#2870)', (
    tester,
  ) async {
    await tester.pumpWidget(
      buildTileUnderTest(
        buildConversation(username: 'Zed Me'),
        isOwnSpace: true,
      ),
    );
    expect(find.text('Zed Me (you)'), findsOneWidget);

    await tester.pumpWidget(buildTileUnderTest(buildConversation()));
    expect(find.text('Ada Okafor'), findsOneWidget);
    expect(find.text('Ada Okafor (you)'), findsNothing);
  });

  testWidgets('sidebar keeps row ink on a transparent Material', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          workspaceProvider.overrideWith(FakeWorkspaceNotifier.new),
          dmDraftStoreProvider.overrideWith(
            (ref) => DmDraftStore(
              FakeSecureStorageService(),
              userId: 'user-1',
              orgId: 'org-1',
            ),
          ),
          dmListProvider.overrideWith(
            () => FakeDmListNotifier([buildConversation()]),
          ),
          authNotifierProvider.overrideWith(FakeAuthNotifier.new),
        ],
        child: buildTestMaterialApp(const Scaffold(body: DmSidebarList())),
      ),
    );
    await tester.pumpAndSettle();
    final material = find
        .ancestor(of: find.byType(DmListTile), matching: find.byType(Material))
        .first;
    expect(tester.widget<Material>(material).type, MaterialType.transparency);
    final sidebar = find.byWidgetPredicate(
      (w) => w is Container && w.color == _palette.sidebar,
    );
    expect(find.descendant(of: sidebar, matching: material), findsOneWidget);
  });

  group('preview', () {
    testWidgets('shows an HTML preview as plain text', (tester) async {
      await tester.pumpWidget(
        buildTileUnderTest(
          buildConversation(
            previewMessage: '<p>Tom &amp; <strong>Jerry</strong></p>',
          ),
        ),
      );

      expect(find.text('Tom & Jerry'), findsOneWidget);
      expect(find.textContaining('<p>'), findsNothing);
    });

    testWidgets('joins paragraphs onto one line', (tester) async {
      await tester.pumpWidget(
        buildTileUnderTest(
          buildConversation(previewMessage: '<p>first</p><p>second</p>'),
        ),
      );

      expect(find.text('first second'), findsOneWidget);
    });

    testWidgets('shows a plain-text preview unchanged', (tester) async {
      await tester.pumpWidget(
        buildTileUnderTest(buildConversation(previewMessage: 'see you <soon>')),
      );

      expect(find.text('see you <soon>'), findsOneWidget);
    });
  });

  group('DmListTile time', () {
    DmConversation conversation({
      List<DmPreviewThread> previewThreads = const [],
      DateTime? lastReadAt,
    }) {
      return DmConversation(
        channelId: 'channel-1',
        username: 'Ada',
        participantId: 'user-1',
        previewMessage: '',
        previewThreads: previewThreads,
        lastReadAt: lastReadAt,
        unreadCount: 0,
      );
    }

    Future<void> pumpTile(WidgetTester tester, DmConversation dm) async {
      await tester.pumpWidget(buildTileUnderTest(dm));
    }

    testWidgets('shows no time for a conversation with no activity', (
      tester,
    ) async {
      await pumpTile(tester, conversation());

      expect(find.text('1/1/1970'), findsNothing);
      expect(find.textContaining('1970'), findsNothing);
      expect(find.text('Ada'), findsOneWidget);
    });

    testWidgets('shows the date of the last message', (tester) async {
      await pumpTile(
        tester,
        conversation(
          previewThreads: [
            DmPreviewThread(
              threadId: 'thread-1',
              message: 'Hello',
              userId: 'user-1',
              username: 'Ada',
              createdAt: DateTime(2025, 3, 5, 9, 30),
            ),
          ],
        ),
      );

      expect(find.text('Mar 5, 2025'), findsOneWidget);
    });

    testWidgets('shows the last read date when there are no messages', (
      tester,
    ) async {
      await pumpTile(tester, conversation(lastReadAt: DateTime(2025, 4, 2)));

      expect(find.text('Apr 2, 2025'), findsOneWidget);
    });
  });

  group('avatar initial', () {
    testWidgets('skips leading whitespace in the name', (tester) async {
      await tester.pumpWidget(
        buildTileUnderTest(buildConversation(username: ' ada')),
      );

      expect(tester.takeException(), isNull);
      expect(find.text('A'), findsOneWidget);
    });

    testWidgets('shows ? for a whitespace-only name', (tester) async {
      await tester.pumpWidget(
        buildTileUnderTest(buildConversation(username: '   ')),
      );

      expect(tester.takeException(), isNull);
      expect(find.text('?'), findsOneWidget);
    });
  });

  group('rows for people with no conversation yet', () {
    DmConversation newDm(String participantId) => DmConversation(
      channelId: '',
      username: participantId,
      participantId: participantId,
      previewMessage: 'Chat with this user',
      unreadCount: 0,
    );

    Future<DmDraftStore> pumpRows(
      WidgetTester tester, {
      DmConversation? selected,
    }) async {
      final store = DmDraftStore(
        FakeSecureStorageService(),
        userId: 'user-1',
        orgId: 'org-1',
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            selectedDmProvider.overrideWith(
              () => FakeSelectedDmNotifier(selected),
            ),
            dmDraftStoreProvider.overrideWith((ref) => store),
          ],
          child: buildTestMaterialApp(
            Scaffold(
              backgroundColor: _palette.sidebar,
              body: Column(
                children: [
                  DmListTile(conversation: newDm('ada')),
                  DmListTile(conversation: newDm('grace')),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return store;
    }

    Color? fillOf(WidgetTester tester, String name) {
      final ink = tester.widget<Ink>(
        find.descendant(
          of: find.widgetWithText(DmListTile, name),
          matching: find.byType(Ink),
        ),
      );
      return (ink.decoration! as BoxDecoration).color;
    }

    testWidgets('only the open row is highlighted', (tester) async {
      await pumpRows(tester, selected: newDm('ada'));

      expect(fillOf(tester, 'ada'), selectedFill);
      expect(fillOf(tester, 'grace'), Colors.transparent);
    });

    testWidgets('a draft shows only on its own row', (tester) async {
      final store = await pumpRows(tester);

      await store.save(newDm('ada').conversationKey, 'hello ada');
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: find.widgetWithText(DmListTile, 'ada'),
          matching: find.textContaining('hello ada', findRichText: true),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.widgetWithText(DmListTile, 'grace'),
          matching: find.textContaining('hello ada', findRichText: true),
        ),
        findsNothing,
      );
    });

    test('rows with a channel keep the channel as their key', () {
      expect(buildConversation().conversationKey, 'channel-1');
    });
  });

  group('dmListTimeLabel', () {
    // Labels need a BuildContext for the time format.
    Future<String> label(
      WidgetTester tester,
      DateTime time, {
      required DateTime now,
      bool use24Hour = false,
    }) async {
      late String result;
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(alwaysUse24HourFormat: use24Hour),
            child: Builder(
              builder: (context) {
                result = dmListTimeLabel(context, time, now: now);
                return const SizedBox();
              },
            ),
          ),
        ),
      );
      return result;
    }

    final now = DateTime(2026, 11, 5, 18);

    testWidgets("today's time follows the 12- or 24-hour setting", (
      tester,
    ) async {
      final time = DateTime(2026, 11, 5, 15, 7);
      expect(await label(tester, time, now: now), '3:07 PM');
      expect(await label(tester, time, now: now, use24Hour: true), '15:07');
    });

    testWidgets('yesterday by calendar day, across a month end', (
      tester,
    ) async {
      expect(
        await label(tester, DateTime(2026, 11, 4, 0, 5), now: now),
        'Yesterday',
      );
      expect(
        await label(
          tester,
          DateTime(2026, 10, 31, 23, 55),
          now: DateTime(2026, 11, 1, 0, 30),
        ),
        'Yesterday',
      );
      expect(
        await label(tester, DateTime(2026, 11, 3, 23, 59), now: now),
        'Nov 3',
      );
    });

    testWidgets('yesterday is found on the day after a DST change', (
      tester,
    ) async {
      // Whatever the time zone, the day before is found by calendar date,
      // not by subtracting 24 hours from midnight.
      expect(
        await label(
          tester,
          DateTime(2026, 3, 29, 12),
          now: DateTime(2026, 3, 30, 9),
        ),
        'Yesterday',
      );
      expect(
        await label(
          tester,
          DateTime(2026, 3, 8, 12),
          now: DateTime(2026, 3, 9, 9),
        ),
        'Yesterday',
      );
    });

    testWidgets('older dates spell out the month, with the year if needed', (
      tester,
    ) async {
      expect(await label(tester, DateTime(2026, 10, 29), now: now), 'Oct 29');
      expect(
        await label(tester, DateTime(2025, 12, 31), now: now),
        'Dec 31, 2025',
      );
    });
  });
}
