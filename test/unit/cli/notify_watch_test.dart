import 'package:flutter_test/flutter_test.dart';
import 'package:zedu/cli/cli.dart';
import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';

class _Workspaces extends WorkspaceNotifier {
  static const org1 = Workspace(id: 'org-1', name: 'One', avatar: '');
  static const org2 = Workspace(id: 'org-2', name: 'Two', avatar: '');

  @override
  WorkspaceState build() =>
      const WorkspaceState(workspaces: [org1, org2], selectedWorkspace: org1);
}

class _SignedIn extends AuthNotifier {
  @override
  AuthState build() => AuthState(
    status: AuthStatus.authenticated,
    user: User(
      id: 'alice',
      firstName: 'Alice',
      lastName: 'Local',
      email: 'alice@example.com',
      phone: '',
      username: 'alice',
      isVerified: true,
      isOnboarded: true,
      createdAt: DateTime(2026),
      currentOrg: 'org-1',
      currentOrganisationSlug: 'one',
      avatarUrl: '',
      defaultAvatarUrl: '',
    ),
  );
}

void main() {
  late ProviderContainer container;

  setUp(() {
    container = ProviderContainer(
      overrides: [
        workspaceProvider.overrideWith(_Workspaces.new),
        authNotifierProvider.overrideWith(_SignedIn.new),
        for (final org in ['org-1', 'org-2']) ...[
          mutedChannelIdsProvider(org).overrideWith((ref) async => {}),
          desktopNotificationPreferencesProvider(
            org,
          ).overrideWith((ref) async => null),
        ],
        notificationServiceProvider.overrideWith(
          (ref) =>
              NotificationService(ref, null, () async {}, () async => true),
        ),
      ],
    );
  });

  tearDown(() => container.dispose());

  Future<Map<String, Object?>> describe(
    String org,
    Map<String, dynamic> event, {
    String open = '',
    bool focused = false,
  }) => describeRealtimeEvent(
    container.read(notificationServiceProvider),
    channel: '$org/alice',
    event: event,
    selectedOrgId: 'org-1',
    openChannelId: open,
    windowFocused: focused,
  );

  Map<String, dynamic> dm(String text) => {
    'notification_type': 'new_message',
    'section': 'thread_message',
    'data': {
      'channel_id': 'dm-1',
      'channel_type': 'DM',
      'user_id': 'bob',
      'thread_id': 't-1',
      'message': '<p>$text</p>',
    },
  };

  test('a DM in the selected workspace notifies, with its text', () async {
    final described = await describe('org-1', dm('hello'));
    expect(described['kind'], 'dm');
    expect(described['action'], 'notify');
    expect(described['reason'], 'show');
    expect(described['text'], 'hello');
    expect(described['sender_id'], 'bob');
  });

  test('the DM on screen in the focused window is suppressed', () async {
    final described = await describe(
      'org-1',
      dm('hi'),
      open: 'dm-1',
      focused: true,
    );
    expect(described['action'], 'suppressed');
    expect(described['reason'], 'conversationOpen');
  });

  test('a DM in another workspace notifies too', () async {
    final described = await describe('org-2', dm('hi'));
    expect(described['action'], 'notify');
    expect(described['org_id'], 'org-2');
  });

  test('a second quick message from the sender is grouped', () async {
    await describe('org-1', dm('one'));
    final described = await describe('org-1', dm('two'));
    expect(described['action'], 'grouped');
    expect(described['reason'], 'throttled');
  });

  test('an unread change in the selected workspace is a badge', () async {
    final described = await describe('org-1', {
      'notification_type': 'unread_thread_change',
      'data': {'channels_id': 'ch-1', 'thread_count': 2},
    });
    expect(described['action'], 'badge');
  });

  test('a thread reply notifies once, though sent twice', () async {
    final seen = <String>{};
    final reply = {
      'notification_type': 'thread_reply',
      'data': {
        'id': 'reply-1',
        'channel_id': 'ch-1',
        'channel_name': 'general',
        'thread_id': 'thread-1',
        'user_id': 'bob',
        'message': '<p>a reply</p>',
      },
    };
    Future<Map<String, Object?>> send() => describeRealtimeEvent(
      container.read(notificationServiceProvider),
      channel: 'org-1/alice',
      event: reply,
      selectedOrgId: 'org-1',
      seenReplyIds: seen,
    );
    final first = await send();
    expect(first['kind'], 'thread');
    expect(first['action'], 'notify');
    expect(first['text'], 'a reply');
    final again = await send();
    expect(again['action'], 'ignored');
    expect(again['reason'], 'duplicate');
  });

  test('events the desktop has no handler for are ignored', () async {
    final described = await describe('org-1', {
      'notification_type': 'channel_mention',
      'data': {'channel_id': 'ch-1', 'user_id': 'bob'},
    });
    expect(described['action'], 'ignored');
    expect(described['reason'], 'notHandledByDesktop');
  });
}
