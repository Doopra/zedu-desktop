import 'dart:async';

import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';

import '../../../../../helpers/helpers.dart';

class FakeAuthNotifier extends AuthNotifier {
  @override
  AuthState build() => const AuthState(status: AuthStatus.unauthenticated);
}

class MockDmRepository extends Mock implements DmRepository {}

class MockSecureStorageService extends Mock implements SecureStorageService {}

class FakeSignedInAuthNotifier extends AuthNotifier {
  @override
  AuthState build() => AuthState(
    status: AuthStatus.authenticated,
    user: User(
      id: 'user-1',
      firstName: 'Test',
      lastName: 'User',
      email: 'test@example.com',
      phone: '',
      username: 'testuser',
      isVerified: true,
      isOnboarded: true,
      createdAt: DateTime(2026),
      currentOrg: 'org-1',
      currentOrganisationSlug: 'test-org',
      avatarUrl: '',
      defaultAvatarUrl: '',
    ),
  );
}

class _RefreshingDmList extends DmListNotifier {
  @override
  Future<List<DmConversation>> build() async => [];

  void replace(List<DmConversation> conversations) {
    state = AsyncData(conversations);
  }
}

void main() {
  // The widgets reach the auth and workspace providers, which read AppConfig.
  setUp(() {
    if (locator.isRegistered<AppConfig>()) locator.unregister<AppConfig>();
    locator.registerSingleton<AppConfig>(
      const AppConfig(apiBaseUrl: 'http://test', usesMockData: false),
    );
  });

  tearDown(() {
    if (locator.isRegistered<AppConfig>()) locator.unregister<AppConfig>();
  });

  testWidgets('chat header distinguishes active and inactive participants', (
    tester,
  ) async {
    final repository = MockDmRepository();
    when(
      () => repository.getMessages(any(), page: any(named: 'page')),
    ).thenAnswer((_) async => []);
    final storage = MockSecureStorageService();
    when(() => storage.readData(any())).thenAnswer((_) async => null);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authNotifierProvider.overrideWith(FakeSignedInAuthNotifier.new),
          dmRepositoryProvider.overrideWithValue(repository),
          dmDraftStoreProvider.overrideWith(
            (ref) => DmDraftStore(storage, userId: 'user-1', orgId: 'org-1'),
          ),
        ],
        child: buildTestMaterialApp(
          Scaffold(
            body: DmChatArea(
              conversation: DmConversation.fromJson({
                'channel_id': 'channel-1',
                'username': 'Ada',
                'participant_id': 'user-2',
                'participant_online': 1,
                'participants': [
                  {'user_id': 'user-2', 'online': null},
                ],
              }),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Active'), findsOneWidget);
    expect(find.byType(PresenceDot), findsOneWidget);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authNotifierProvider.overrideWith(FakeSignedInAuthNotifier.new),
          dmRepositoryProvider.overrideWithValue(repository),
          dmDraftStoreProvider.overrideWith(
            (ref) => DmDraftStore(storage, userId: 'user-1', orgId: 'org-1'),
          ),
        ],
        child: buildTestMaterialApp(
          Scaffold(
            body: DmChatArea(
              conversation: DmConversation(
                channelId: 'channel-1',
                username: 'Ada',
                participantId: 'user-2',
                participantOnline: false,
                previewMessage: '',
                unreadCount: 0,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Inactive'), findsOneWidget);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authNotifierProvider.overrideWith(FakeSignedInAuthNotifier.new),
          dmRepositoryProvider.overrideWithValue(repository),
          dmDraftStoreProvider.overrideWith(
            (ref) => DmDraftStore(storage, userId: 'user-1', orgId: 'org-1'),
          ),
        ],
        child: buildTestMaterialApp(
          Scaffold(
            body: DmChatArea(
              conversation: DmConversation.fromJson({
                'channel_id': 'channel-1',
                'username': 'Design team',
                'channel_type': 'group_dm',
                'participants': [
                  {'user_id': 'a', 'username': 'Ada', 'is_online': '1'},
                  {'user_id': 'b', 'username': 'Bea', 'online': false},
                  {'user_id': 'c', 'username': 'Cam', 'deactivated': 1},
                ],
              }),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Inactive'), findsNothing);
    expect(find.byType(PresenceDot), findsNothing);
    await tester.tap(find.byTooltip('Group members'));
    await tester.pumpAndSettle();
    for (final (name, status) in [
      ('Ada', 'Active'),
      ('Bea', 'Inactive'),
      ('Cam', 'Deactivated'),
    ]) {
      expect(
        find.descendant(
          of: find.widgetWithText(ListTile, name),
          matching: find.text(status),
        ),
        findsOneWidget,
      );
    }
  });
  testWidgets(
    'open group header uses refreshed list membership without reselection',
    (tester) async {
      final repository = MockDmRepository();
      when(
        () => repository.getMessages(any(), page: any(named: 'page')),
      ).thenAnswer((_) => Completer<List<Map<String, dynamic>>>().future);
      final storage = MockSecureStorageService();
      when(() => storage.readData(any())).thenAnswer((_) async => null);
      final list = _RefreshingDmList();

      DmConversation group(List<String> ids, {String channelId = 'group-1'}) =>
          DmConversation.fromJson({
            'channel_id': channelId,
            'channel_type': 'group_dm',
            'username': 'Project team',
            'participants': [
              for (final id in ids) {'user_id': id},
            ],
          });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authNotifierProvider.overrideWith(FakeAuthNotifier.new),
            dmRepositoryProvider.overrideWithValue(repository),
            dmListProvider.overrideWith(() => list),
            dmDraftStoreProvider.overrideWith(
              (ref) => DmDraftStore(storage, userId: 'u', orgId: 'o'),
            ),
          ],
          child: buildTestMaterialApp(
            Scaffold(body: DmChatArea(conversation: group(['1', '2', '3']))),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('3 members'), findsOneWidget);

      list.replace([
        group(['other'], channelId: 'group-2'),
        group(['1', '2', '2', '']),
      ]);
      await tester.pump();
      expect(find.text('3 members'), findsNothing);
      expect(find.text('2 members'), findsOneWidget);

      list.replace([
        group(['1', '2', '3', '4']),
      ]);
      await tester.pump();
      expect(find.text('4 members'), findsOneWidget);
    },
  );

  testWidgets('DmChatArea header has no test notification button', (
    tester,
  ) async {
    // History stays loading so the polling that follows a load never starts.
    final repository = MockDmRepository();
    when(
      () => repository.getMessages(any(), page: any(named: 'page')),
    ).thenAnswer((_) => Completer<List<Map<String, dynamic>>>().future);
    final storage = MockSecureStorageService();
    when(() => storage.readData(any())).thenAnswer((_) async => null);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authNotifierProvider.overrideWith(FakeAuthNotifier.new),
          dmRepositoryProvider.overrideWithValue(repository),
          dmDraftStoreProvider.overrideWith(
            (ref) => DmDraftStore(storage, userId: 'u', orgId: 'o'),
          ),
        ],
        child: buildTestMaterialApp(
          Scaffold(
            body: DmChatArea(
              conversation: DmConversation(
                channelId: 'channel-1',
                username: 'Bola',
                participantId: 'user-2',
                previewMessage: '',
                unreadCount: 0,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.byTooltip('More options'), findsOneWidget);
    expect(find.byTooltip('Test Notification (Delayed 5s)'), findsNothing);
  });

  testWidgets(
    'deleting a DM discards its draft, even when the composer closes',
    (tester) async {
      final repository = MockDmRepository();
      when(
        () => repository.getMessages(any(), page: any(named: 'page')),
      ).thenAnswer((_) => Completer<List<Map<String, dynamic>>>().future);
      when(
        () => repository.deleteConversation(
          orgId: any(named: 'orgId'),
          channelId: any(named: 'channelId'),
        ),
      ).thenAnswer((_) async {});
      final storage = MockSecureStorageService();
      when(() => storage.readData(any())).thenAnswer((_) async => null);
      when(() => storage.writeData(any(), any())).thenAnswer((_) async {});
      when(() => storage.deleteValue(any())).thenAnswer((_) async {});
      // The history spinner never stops, so pumpAndSettle would time out.
      Future<void> settle() async {
        for (var i = 0; i < 10; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
      }

      await tester.binding.setSurfaceSize(const Size(1200, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authNotifierProvider.overrideWith(FakeAuthNotifier.new),
            currentOrgIdProvider.overrideWithValue('org-1'),
            dmRepositoryProvider.overrideWithValue(repository),
            dmDraftStoreProvider.overrideWith(
              (ref) => DmDraftStore(storage, userId: 'u', orgId: 'org-1'),
            ),
          ],
          child: buildTestMaterialApp(
            Scaffold(
              body: DmChatArea(
                conversation: DmConversation(
                  channelId: 'channel-1',
                  username: 'Bola',
                  participantId: 'user-2',
                  previewMessage: '',
                  unreadCount: 0,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      await tester.enterText(find.byType(TextField), 'unsent text');
      await tester.tap(find.byTooltip('More options'));
      await settle();
      await tester.tap(find.text('Delete conversation'));
      await settle();
      // From here on, nothing may write the draft back.
      clearInteractions(storage);
      await tester.tap(find.widgetWithText(TextButton, 'Delete conversation'));
      await settle();

      verify(
        () => repository.deleteConversation(
          orgId: 'org-1',
          channelId: 'channel-1',
        ),
      ).called(1);

      // Close the composer, then let any deferred save run.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();

      verify(() => storage.deleteValue('dm_draft_u_org-1_channel-1')).called(1);
      verifyNever(() => storage.writeData(any(), any()));
    },
  );

  testWidgets(
    'Clear history shows a cleared note, not the start-of-conversation card',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final repository = MockDmRepository();
      when(
        () => repository.getMessages(any(), page: any(named: 'page')),
      ).thenAnswer(
        (_) async => [
          {
            'id': 'm1',
            'content': 'old message',
            'user_id': 'u-2',
            'created_at': '2026-10-17T08:00:00Z',
          },
        ],
      );
      final storage = MockSecureStorageService();
      when(() => storage.readData(any())).thenAnswer((_) async => null);
      when(() => storage.writeData(any(), any())).thenAnswer((_) async {});

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            dmRepositoryProvider.overrideWithValue(repository),
            authNotifierProvider.overrideWith(FakeSignedInAuthNotifier.new),
            dmDraftStoreProvider.overrideWith(
              (ref) => DmDraftStore(storage, userId: 'user-1', orgId: 'org-1'),
            ),
            dmHistoryClearStoreProvider.overrideWithValue(
              DmHistoryClearStore(storage, userId: 'user-1'),
            ),
            // Each bubble's Later button reads the server's saved list.
            savedMessagesProvider.overrideWith((ref) async => []),
          ],
          child: buildTestMaterialApp(
            Scaffold(
              body: DmChatArea(
                conversation: DmConversation(
                  channelId: 'ch-1',
                  username: 'Ada Lovelace',
                  participantId: 'u-2',
                  previewMessage: '',
                  unreadCount: 0,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('View Profile'), findsOneWidget);

      await tester.tap(find.byTooltip('More options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Clear history'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Clear history'));
      await tester.pumpAndSettle();

      expect(find.text('old message', findRichText: true), findsNothing);
      expect(find.text('View Profile'), findsNothing);
      expect(find.text('History cleared on this device'), findsOneWidget);
      verify(
        () => storage.writeData(
          'dm_history_cleared_user-1_ch-1',
          '2026-10-17T08:00:00.000Z',
        ),
      ).called(1);
    },
  );

  group('DmChatArea message text', () {
    Future<MockDmRepository> pumpChat(
      WidgetTester tester,
      List<Map<String, dynamic>> messages,
    ) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final repository = MockDmRepository();
      when(
        () => repository.getMessages(any(), page: any(named: 'page')),
      ).thenAnswer((_) async => messages);
      final storage = MockSecureStorageService();
      when(() => storage.readData(any())).thenAnswer((_) async => null);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            dmRepositoryProvider.overrideWithValue(repository),
            authNotifierProvider.overrideWith(FakeSignedInAuthNotifier.new),
            dmDraftStoreProvider.overrideWith(
              (ref) => DmDraftStore(storage, userId: 'user-1', orgId: 'org-1'),
            ),
            savedMessagesStoreProvider.overrideWith((ref) {
              final store = SavedMessagesStore(storage, userId: 'user-1');
              unawaited(store.load());
              return store;
            }),
            // Each bubble's Later button reads the server's saved list.
            savedMessagesProvider.overrideWith((ref) async => []),
          ],
          child: buildTestMaterialApp(
            Scaffold(
              body: DmChatArea(
                conversation: DmConversation(
                  channelId: 'ch-1',
                  username: 'Ada Lovelace',
                  participantId: 'u-2',
                  previewMessage: '',
                  unreadCount: 0,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return repository;
    }

    testWidgets('each day starts with a divider naming it (#3057)', (
      tester,
    ) async {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day, 9, 5);
      final earlier = DateTime(now.year, now.month, now.day - 3, 9, 5);

      await pumpChat(tester, [
        {
          'id': 'm-today',
          'content': 'today',
          'user_id': 'u-2',
          'created_at': today.toIso8601String(),
        },
        {
          'id': 'm-earlier',
          'content': 'earlier',
          'user_id': 'u-2',
          'created_at': earlier.toIso8601String(),
        },
      ]);

      // The dividers name the days, as in Slack, so the times stay bare.
      expect(find.byType(ChannelDayDivider), findsNWidgets(2));
      expect(find.text('Today'), findsOneWidget);
      expect(find.text(channelDayLabel(earlier)), findsOneWidget);
      expect(find.text('9:05 AM'), findsNWidgets(2));
    });

    testWidgets('messages on one day share a single divider', (tester) async {
      final now = DateTime.now();
      final at = DateTime(now.year, now.month, now.day, 9, 5);

      await pumpChat(tester, [
        {
          'id': 'm-2',
          'content': 'second',
          'user_id': 'u-2',
          'created_at': at.add(const Duration(hours: 1)).toIso8601String(),
        },
        {
          'id': 'm-1',
          'content': 'first',
          'user_id': 'u-2',
          'created_at': at.toIso8601String(),
        },
      ]);

      expect(find.byType(ChannelDayDivider), findsOneWidget);
    });

    testWidgets('own space explains privacy and hides its system event', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final repository = MockDmRepository();
      when(
        () => repository.getMessages(any(), page: any(named: 'page')),
      ).thenAnswer(
        (_) async => [
          {
            'id': 'system-1',
            'type': 'system',
            'content': 'You started a conversation with yourself',
            'created_at': '2026-10-17T08:00:00Z',
          },
          {
            'id': 'note-1',
            'type': 'user',
            'content': 'A private note',
            'user_id': 'user-1',
            'created_at': '2026-10-17T08:01:00Z',
          },
        ],
      );
      final storage = MockSecureStorageService();
      when(() => storage.readData(any())).thenAnswer((_) async => null);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authNotifierProvider.overrideWith(FakeSignedInAuthNotifier.new),
            dmRepositoryProvider.overrideWithValue(repository),
            dmDraftStoreProvider.overrideWith(
              (ref) => DmDraftStore(storage, userId: 'user-1', orgId: 'org-1'),
            ),
            // Each bubble's Later button reads the server's saved list.
            savedMessagesProvider.overrideWith((ref) async => []),
          ],
          child: buildTestMaterialApp(
            Scaffold(
              body: DmChatArea(
                conversation: DmConversation(
                  channelId: 'own-space',
                  username: 'Test User',
                  participantId: 'user-1',
                  previewMessage: '',
                  unreadCount: 0,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(OwnSpaceIntro), findsOneWidget);
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is RichText &&
              widget.text.toPlainText().contains('Only you can see this.'),
        ),
        findsOneWidget,
      );
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is RichText &&
              widget.text.toPlainText().contains('Test User (you)'),
        ),
        findsNWidgets(2),
      );
      expect(find.text('A private note', findRichText: true), findsOneWidget);
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is RichText &&
              widget.text.toPlainText().contains(
                'You started a conversation with yourself',
              ),
        ),
        findsNothing,
      );
      expect(
        tester
            .widget<TextField>(find.byType(TextField).last)
            .decoration!
            .hintText,
        'Write a note to yourself',
      );
      expect(find.text('Edit profile'), findsOneWidget);
    });

    testWidgets('other DMs retain their regular intro and composer hint', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final repository = MockDmRepository();
      when(
        () => repository.getMessages(any(), page: any(named: 'page')),
      ).thenAnswer((_) async => []);
      final storage = MockSecureStorageService();
      when(() => storage.readData(any())).thenAnswer((_) async => null);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authNotifierProvider.overrideWith(FakeSignedInAuthNotifier.new),
            dmRepositoryProvider.overrideWithValue(repository),
            dmDraftStoreProvider.overrideWith(
              (ref) => DmDraftStore(storage, userId: 'user-1', orgId: 'org-1'),
            ),
          ],
          child: buildTestMaterialApp(
            Scaffold(
              body: DmChatArea(
                conversation: DmConversation(
                  channelId: 'other-dm',
                  username: 'Bola',
                  participantId: 'user-2',
                  previewMessage: '',
                  unreadCount: 0,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Bola'), findsWidgets);
      expect(find.text('Edit profile'), findsNothing);
      expect(
        tester
            .widget<TextField>(find.byType(TextField).last)
            .decoration!
            .hintText,
        'Message Bola',
      );
    });

    testWidgets('uses the participant username, not one built from the name', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final repository = MockDmRepository();
      when(
        () => repository.getMessages(any(), page: any(named: 'page')),
      ).thenAnswer((_) async => []);
      final storage = MockSecureStorageService();
      when(() => storage.readData(any())).thenAnswer((_) async => null);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authNotifierProvider.overrideWith(FakeSignedInAuthNotifier.new),
            dmRepositoryProvider.overrideWithValue(repository),
            dmDraftStoreProvider.overrideWith(
              (ref) => DmDraftStore(storage, userId: 'user-1', orgId: 'org-1'),
            ),
          ],
          child: buildTestMaterialApp(
            Scaffold(
              body: DmChatArea(
                conversation: DmConversation(
                  channelId: 'ada-dm',
                  username: 'Ada Lovelace',
                  participantId: 'user-2',
                  previewMessage: '',
                  unreadCount: 0,
                  participants: [
                    DmParticipant(
                      userId: 'user-1',
                      username: 'testuser',
                      email: 'test@example.com',
                    ),
                    DmParticipant(
                      userId: 'user-2',
                      username: 'ada',
                      email: 'ada@example.com',
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final hint = tester
          .widget<TextField>(find.byType(TextField).last)
          .decoration!
          .hintText;
      expect(hint, 'Message @ada');
      expect(hint, isNot(contains('Ada_Lovelace')));

      await tester.tap(find.byTooltip('More options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('View profile'));
      await tester.pumpAndSettle();

      final dialog = find.byType(Dialog);
      expect(
        find.descendant(of: dialog, matching: find.text('@ada')),
        findsOneWidget,
      );
      expect(find.text('@Ada_Lovelace'), findsNothing);
    });

    Map<String, dynamic> message(String id, String content) => {
      'id': id,
      'content': content,
      'user_id': 'u-2',
      'created_at': '2026-10-17T08:00:00Z',
    };

    Map<String, dynamic> ownMessage(String id, String content) => {
      'id': id,
      'content': content,
      'user_id': 'user-1',
      'created_at': '2026-10-17T08:00:00Z',
    };

    testWidgets('opens the message menu on long press', (tester) async {
      await pumpChat(tester, [ownMessage('m1', 'my message')]);

      await tester.longPress(find.text('my message', findRichText: true));
      await tester.pumpAndSettle();

      expect(find.text('Pin message'), findsOneWidget);
      expect(find.text('Edit message'), findsOneWidget);
      expect(find.text('Delete message'), findsOneWidget);
    });

    testWidgets('offers only Pin on someone else\'s message', (tester) async {
      await pumpChat(tester, [message('m1', 'their message')]);

      await tester.longPress(find.text('their message', findRichText: true));
      await tester.pumpAndSettle();

      expect(find.text('Pin message'), findsOneWidget);
      expect(find.text('Edit message'), findsNothing);
      expect(find.text('Delete message'), findsNothing);
    });

    testWidgets('Pin message pins the thread and says so', (tester) async {
      final repository = await pumpChat(tester, [
        {...message('m1', 'their message'), 'thread_id': 'thread-1'},
      ]);
      when(
        () => repository.pinMessage(threadId: 'thread-1', channelId: 'ch-1'),
      ).thenAnswer((_) async {});

      await tester.longPress(find.text('their message', findRichText: true));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pin message'));
      await tester.pump();

      verify(
        () => repository.pinMessage(threadId: 'thread-1', channelId: 'ch-1'),
      ).called(1);
      expect(find.text('Message pinned'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('Pin message says when pinning fails', (tester) async {
      final repository = await pumpChat(tester, [
        ownMessage('m1', 'my message'),
      ]);
      when(
        () => repository.pinMessage(
          threadId: any(named: 'threadId'),
          channelId: any(named: 'channelId'),
        ),
      ).thenThrow(Exception('offline'));

      await tester.longPress(find.text('my message', findRichText: true));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pin message'));
      await tester.pump();

      expect(find.text("Couldn't pin the message. Try again."), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('saves a message and offers to remove it again', (
      tester,
    ) async {
      await pumpChat(tester, [ownMessage('m1', 'remember this')]);

      await tester.longPress(find.text('remember this', findRichText: true));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save to Saved items'));
      await tester.pumpAndSettle();

      expect(find.text('Saved to Saved items.'), findsOneWidget);

      await tester.longPress(find.text('remember this', findRichText: true));
      await tester.pumpAndSettle();
      expect(find.text('Remove from Saved items'), findsOneWidget);
    });

    testWidgets('incoming messages can be saved, not edited or deleted', (
      tester,
    ) async {
      await pumpChat(tester, [message('m2', 'from Ada')]);

      await tester.longPress(find.text('from Ada', findRichText: true));
      await tester.pumpAndSettle();

      expect(find.text('Edit message'), findsNothing);
      expect(find.text('Delete message'), findsNothing);
      expect(find.text('Save to Saved items'), findsOneWidget);

      await tester.tap(find.text('Save to Saved items'));
      await tester.pumpAndSettle();
      expect(find.text('Saved to Saved items.'), findsOneWidget);
    });

    testWidgets('Saved items from the conversation menu lists what was saved', (
      tester,
    ) async {
      await pumpChat(tester, [message('m3', 'keep me')]);

      await tester.longPress(find.text('keep me', findRichText: true));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save to Saved items'));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('More options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Saved items'));
      await tester.pumpAndSettle();

      expect(find.byType(SavedItemsDialog), findsOneWidget);
      final dialog = find.byType(SavedItemsDialog);
      expect(
        find.descendant(of: dialog, matching: find.text('keep me')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: dialog, matching: find.text('Ada Lovelace')),
        findsOneWidget,
      );
    });

    testWidgets('Edit message from the menu puts the message in the composer', (
      tester,
    ) async {
      await pumpChat(tester, [ownMessage('m1', 'my message')]);

      await tester.longPress(find.text('my message', findRichText: true));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit message'));
      await tester.pumpAndSettle();

      expect(find.text('Editing message'), findsOneWidget);
      final composer = tester.widget<TextField>(find.byType(TextField).last);
      expect(composer.controller!.text, 'my message');
    });

    testWidgets('shows no text for a message with an empty paragraph', (
      tester,
    ) async {
      await pumpChat(tester, [message('m1', '<p></p>')]);

      expect(find.text('<p></p>', findRichText: true), findsNothing);
    });

    testWidgets('marks an edited message (edited) next to its time', (
      tester,
    ) async {
      await pumpChat(tester, [
        {...message('m1', 'changed'), 'edited': true},
        message('m2', 'original'),
      ]);

      expect(find.text('(edited)'), findsOneWidget);
    });

    // Message avatars only; the conversation header has its own.
    final messageAvatars = find.byWidgetPredicate(
      (w) => w is AppAvatar && w.size == AppSizes.avatar36,
    );

    testWidgets('a follow-up from the same sender shows no second header', (
      tester,
    ) async {
      await pumpChat(tester, [
        message('m2', 'second line'),
        message('m1', 'first line'),
      ]);

      expect(find.text('second line', findRichText: true), findsOneWidget);
      expect(messageAvatars, findsOneWidget);
    });

    testWidgets('each sender starts a new group', (tester) async {
      await pumpChat(tester, [
        ownMessage('m2', 'my reply'),
        message('m1', 'their message'),
      ]);

      expect(messageAvatars, findsNWidgets(2));
    });

    testWidgets('highlights an @mention as its own span', (tester) async {
      await pumpChat(tester, [message('m1', 'thanks @ada for this')]);

      TextSpan? mention;
      for (final rich in tester.widgetList<RichText>(find.byType(RichText))) {
        rich.text.visitChildren((span) {
          if (span is TextSpan && span.text == '@ada') mention = span;
          return mention == null;
        });
      }
      expect(mention?.style?.backgroundColor, AppPalette.light.mentionBg);
    });

    testWidgets('still shows the text of a normal message', (tester) async {
      await pumpChat(tester, [message('m1', 'hello there')]);

      expect(find.text('hello there', findRichText: true), findsOneWidget);
    });

    testWidgets('shows a message sent from web without its HTML tags', (
      tester,
    ) async {
      await pumpChat(tester, [
        message('m1', '<p>Tom &amp; <strong>Jerry</strong></p>'),
      ]);

      expect(find.text('Tom & Jerry', findRichText: true), findsOneWidget);
      expect(find.textContaining('<p>', findRichText: true), findsNothing);
      final bold = find.byWidgetPredicate((widget) {
        if (widget is! RichText) return false;
        var isBold = false;
        widget.text.visitChildren((span) {
          if (span is TextSpan &&
              span.text == 'Jerry' &&
              span.style?.fontWeight == FontWeight.bold) {
            isBold = true;
          }
          return true;
        });
        return isBold;
      });
      expect(bold, findsOneWidget);
    });

    testWidgets('editing a web message puts its text, not HTML, in the box', (
      tester,
    ) async {
      await pumpChat(tester, [ownMessage('m1', '<p>my message</p>')]);

      await tester.longPress(find.text('my message', findRichText: true));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit message'));
      await tester.pumpAndSettle();

      final composer = tester.widget<TextField>(find.byType(TextField).last);
      expect(composer.controller!.text, 'my message');
    });

    testWidgets('opens a URL in a message when it is tapped', (tester) async {
      final opened = <Uri>[];
      final original = messageLinkLauncher;
      messageLinkLauncher = (uri) async {
        opened.add(uri);
        return true;
      };
      addTearDown(() => messageLinkLauncher = original);

      await pumpChat(tester, [message('m1', 'https://example.com/dm')]);
      await tester.tap(find.text('https://example.com/dm', findRichText: true));
      await tester.pump();

      expect(opened, [Uri.parse('https://example.com/dm')]);
    });

    testWidgets('opens a URL inside bold text', (tester) async {
      final opened = <Uri>[];
      final original = messageLinkLauncher;
      messageLinkLauncher = (uri) async {
        opened.add(uri);
        return true;
      };
      addTearDown(() => messageLinkLauncher = original);

      await pumpChat(tester, [message('m1', '**https://example.com/bold**')]);
      await tester.tap(
        find.text('https://example.com/bold', findRichText: true),
      );
      await tester.pump();

      expect(opened, [Uri.parse('https://example.com/bold')]);
    });

    List<String> mockClipboard() {
      final copied = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
            if (call.method == 'Clipboard.setData') {
              copied.add((call.arguments as Map)['text'] as String);
            }
            return null;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null),
      );
      return copied;
    }

    testWidgets('Copy text copies the message without its Markdown marks', (
      tester,
    ) async {
      final copied = mockClipboard();
      await pumpChat(tester, [
        message('m1', '**bold** and *soft* and ~~gone~~ and `code`'),
      ]);

      await tester.longPress(find.textContaining('bold', findRichText: true));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Copy text'));
      await tester.pumpAndSettle();

      expect(copied, ['bold and soft and gone and code']);
    });

    testWidgets('a message with only attachments offers no Copy text', (
      tester,
    ) async {
      await pumpChat(tester, [
        {
          ...message('m1', ''),
          'media': [
            {
              'file_name': 'report.pdf',
              'file_type': 'pdf',
              'file_link': 'https://files.test/report.pdf',
            },
          ],
        },
      ]);

      await tester.longPress(find.text('report.pdf'));
      await tester.pumpAndSettle();

      expect(find.text('Pin message'), findsOneWidget);
      expect(find.text('Copy text'), findsNothing);
    });

    testWidgets('message text can be selected and copied with the keyboard', (
      tester,
    ) async {
      final copied = mockClipboard();
      await pumpChat(tester, [message('m1', 'call me on **0801**')]);

      final text = find.text('call me on 0801', findRichText: true);
      // Drag along the middle of the line: the body style's line height
      // leaves leading above the glyphs.
      final middle = tester.getCenter(text).dy;
      final start = Offset(tester.getTopLeft(text).dx + 1, middle);
      final end = Offset(tester.getTopRight(text).dx - 1, middle);
      final gesture = await tester.startGesture(
        start,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      await gesture.moveTo(end);
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();

      expect(copied.single, contains('call me on 0801'));
      expect(copied.single, isNot(contains('**')));
    });

    testWidgets('the conversation menu says Unmute and Unpin once applied', (
      tester,
    ) async {
      await pumpChat(tester, [message('m1', 'hello')]);

      await tester.tap(find.byTooltip('More options'));
      await tester.pumpAndSettle();
      expect(find.text('Unmute notifications'), findsNothing);
      expect(find.text('Unpin conversation'), findsNothing);
      await tester.tap(find.text('Mute notifications'));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('More options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pin conversation'));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('More options'));
      await tester.pumpAndSettle();
      expect(find.text('Unmute notifications'), findsOneWidget);
      expect(find.text('Mute notifications'), findsNothing);
      expect(find.text('Unpin conversation'), findsOneWidget);
      expect(find.text('Pin conversation'), findsNothing);

      await tester.tap(find.text('Unmute notifications'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('More options'));
      await tester.pumpAndSettle();
      expect(find.text('Mute notifications'), findsOneWidget);
    });

    testWidgets('the conversation menu opens its shared links view', (
      tester,
    ) async {
      await pumpChat(tester, [
        message('m1', '<a href="https://zedu.chat/dm-docs">DM docs</a>'),
      ]);

      await tester.tap(find.byTooltip('More options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('View links'));
      await tester.pumpAndSettle();

      expect(find.text('Ada Lovelace links'), findsOneWidget);
      expect(find.text('https://zedu.chat/dm-docs'), findsOneWidget);
    });

    Finder bubbleDividers(String text) => find.descendant(
      of: find
          .ancestor(
            of: find.text(text, findRichText: true),
            matching: find.byType(IntrinsicWidth),
          )
          .first,
      matching: find.byType(Divider),
    );

    testWidgets('draws a divider line for a --- line after a blank line', (
      tester,
    ) async {
      await pumpChat(tester, [message('m1', 'hello\n\n---\nworld')]);

      expect(find.text('hello', findRichText: true), findsOneWidget);
      expect(find.text('world', findRichText: true), findsOneWidget);
      expect(find.textContaining('---', findRichText: true), findsNothing);
      expect(bubbleDividers('hello'), findsOneWidget);
    });

    testWidgets('draws the divider the composer inserts into an empty box', (
      tester,
    ) async {
      await pumpChat(tester, [message('m1', '---\nworld')]);

      expect(find.text('world', findRichText: true), findsOneWidget);
      expect(find.textContaining('---', findRichText: true), findsNothing);
      expect(bubbleDividers('world'), findsOneWidget);
    });

    testWidgets('keeps --- straight under text as text, as Markdown does', (
      tester,
    ) async {
      await pumpChat(tester, [message('m1', 'hello\n---')]);

      expect(find.text('hello\n---', findRichText: true), findsOneWidget);
      expect(find.byType(IntrinsicWidth), findsNothing);
    });
  });

  group('MessageAttachmentList', () {
    late List<Uri> launched;

    setUp(() {
      launched = [];
      final original = messageLinkLauncher;
      messageLinkLauncher = (uri) async {
        launched.add(uri);
        return true;
      };
      addTearDown(() => messageLinkLauncher = original);
    });

    Future<void> pumpAttachment(WidgetTester tester, String link) =>
        tester.pumpWidget(
          buildTestMaterialApp(
            Scaffold(
              body: MessageAttachmentList(
                media: [
                  {
                    'file_name': 'report.pdf',
                    'file_type': 'pdf',
                    'file_link': link,
                  },
                ],
              ),
            ),
          ),
        );

    GestureDetector attachment(WidgetTester tester) =>
        tester.widget<GestureDetector>(
          find
              .ancestor(
                of: find.text('report.pdf'),
                matching: find.byType(GestureDetector),
              )
              .first,
        );

    testWidgets('opens a web attachment link', (tester) async {
      await pumpAttachment(tester, 'https://files.test/report.pdf');

      await tester.tap(find.text('report.pdf'));
      await tester.pump();

      expect(launched, [Uri.parse('https://files.test/report.pdf')]);
    });

    for (final link in [
      'file:///C:/Windows/System32/calc.exe',
      'javascript:alert(1)',
      'ms-settings:privacy',
      'zedu-evil://open/report.pdf',
    ]) {
      testWidgets('does not open a "$link" attachment link', (tester) async {
        await pumpAttachment(tester, link);

        await tester.tap(find.text('report.pdf'));
        await tester.pump();

        expect(launched, isEmpty);
        expect(attachment(tester).onTap, isNull);
      });
    }
  });
}
