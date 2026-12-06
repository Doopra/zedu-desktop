import 'package:flutter_test/flutter_test.dart';
import 'package:zedu/features/features.dart';

Map<String, dynamic> _json({String? lastReadAt}) => {
  'channel_id': 'dm-1',
  'username': 'Ada',
  'participant_id': 'user-1',
  'preview_message': '',
  'last_read_at': lastReadAt,
};

void main() {
  group('DmConversation presence', () {
    test('parses top-level participant presence fields', () {
      final conversation = DmConversation.fromJson({
        ..._json(),
        'participant_online': true,
        'participant_is_deactivated': false,
      });

      expect(conversation.participantOnline, isTrue);
      expect(conversation.participantDeactivated, isFalse);
    });

    test('parses presence from matching participants', () {
      final conversation = DmConversation.fromJson({
        ..._json(),
        'participants': [
          {'user_id': 'someone-else', 'username': 'Other', 'is_online': true},
          {
            'user_id': 'user-1',
            'username': 'Ada',
            'is_online': false,
            'is_deactivated': true,
          },
        ],
      });

      expect(conversation.participantOnline, isFalse);
      expect(conversation.participantDeactivated, isTrue);
    });

    test('omitted or null participant flags fall back to top-level values', () {
      final conversation = DmConversation.fromJson({
        ..._json(),
        'participant_online': '1',
        'participant_deactivated': 1,
        'participants': [
          {'user_id': 'someone-else', 'online': false},
          {'user_id': 'user-1', 'is_online': null},
        ],
      });

      expect(conversation.participantOnline, isTrue);
      expect(conversation.participantDeactivated, isTrue);
    });

    test('an explicit false overrides a top-level true for that flag only', () {
      final conversation = DmConversation.fromJson({
        ..._json(),
        'participant_online': true,
        'participant_is_deactivated': true,
        'participants': [
          {'user_id': 'user-1', 'is_online': '0'},
        ],
      });

      expect(conversation.participantOnline, isFalse);
      expect(conversation.participantDeactivated, isTrue);
    });

    test('preserves presence when creating a latest-message copy', () {
      final conversation = DmConversation(
        channelId: 'dm-1',
        username: 'Ada',
        participantId: 'user-1',
        participantOnline: true,
        participantDeactivated: false,
        previewMessage: 'old',
        unreadCount: 0,
      );

      final updated = conversation.withLatestMessage(
        DmPreviewThread(
          threadId: 'thread-1',
          message: 'new',
          userId: 'user-1',
          username: 'Ada',
          createdAt: DateTime(2026),
        ),
      );

      expect(updated.participantOnline, isTrue);
      expect(updated.participantDeactivated, isFalse);
    });
  });

  group('DmConversation member count', () {
    test('counts participants only for group conversations', () {
      final group = DmConversation.fromJson({
        ..._json(),
        'channel_type': 'group_dm',
        'participants': [
          {'user_id': '1', 'username': 'Ada'},
          {'user_id': '2', 'username': 'Grace'},
          {'user_id': '3', 'username': 'Alan'},
        ],
      });
      final directMessage = DmConversation.fromJson({
        ..._json(),
        'channel_type': 'dm',
        'participants': [
          {'user_id': '1', 'username': 'Ada'},
          {'user_id': '2', 'username': 'Grace'},
        ],
      });

      expect(group.isGroupConversation, isTrue);
      expect(group.memberCount, 3);
      expect(directMessage.isGroupConversation, isFalse);
      expect(directMessage.memberCount, 0);
    });

    test('ignores duplicate user IDs and placeholders', () {
      final group = DmConversation.fromJson({
        ..._json(),
        'channel_type': 'group_dm',
        'participants': [
          {'user_id': '1'},
          {'user_id': '1', 'username': 'Duplicate'},
          {'user_id': '2'},
          {'username': 'Placeholder'},
          {'user_id': '  '},
        ],
      });
      expect(group.memberCount, 2);
    });

    test('uses the latest participants after a conversation refresh', () {
      final conversation = DmConversation.fromJson({
        ..._json(),
        'channel_type': 'group_dm',
        'participants': [
          {'user_id': '1', 'username': 'Ada'},
          {'user_id': '2', 'username': 'Grace'},
          {'user_id': '3', 'username': 'Alan'},
        ],
      });
      final refreshedConversation = DmConversation.fromJson({
        ..._json(),
        'channel_type': 'group_dm',
        'participants': [
          {'user_id': '1', 'username': 'Ada'},
          {'user_id': '2', 'username': 'Grace'},
        ],
      });

      expect(conversation.memberCount, 3);
      expect(refreshedConversation.memberCount, 2);
    });
  });

  group('DmConversation.lastReadAt', () {
    test('treats the Go zero timestamp as no activity', () {
      final conversation = DmConversation.fromJson(
        _json(lastReadAt: '0001-01-01T00:00:00Z'),
      );

      expect(conversation.lastReadAt, isNull);
      expect(conversation.hasActivity, isFalse);
      expect(
        conversation.lastActivityAt,
        DateTime.fromMillisecondsSinceEpoch(0),
      );
    });

    test('treats a null last_read_at as no activity', () {
      final conversation = DmConversation.fromJson(_json());

      expect(conversation.lastReadAt, isNull);
      expect(conversation.hasActivity, isFalse);
    });

    test('treats the 1970 placeholder as no activity', () {
      final conversation = DmConversation.fromJson(
        _json(lastReadAt: '1970-01-01T00:00:00Z'),
      );

      expect(conversation.lastReadAt, isNull);
      expect(conversation.hasActivity, isFalse);
    });

    test('keeps a real last read timestamp', () {
      final conversation = DmConversation.fromJson(
        _json(lastReadAt: '2026-11-05T08:00:00Z'),
      );

      expect(conversation.lastReadAt, isNotNull);
      expect(conversation.lastReadAt!.toUtc(), DateTime.utc(2026, 11, 5, 8));
      expect(conversation.hasActivity, isTrue);
    });
  });

  group('DmPreviewThread.created_at', () {
    Map<String, dynamic> withCreatedAt(Object? createdAt) => {
      ..._json(),
      'preview_thread': [
        {
          'thread_id': 't-1',
          'message': 'hi',
          'user_id': 'user-1',
          'username': 'Ada',
          'created_at': createdAt,
        },
      ],
    };

    for (final bad in <Object?>['', 'not-a-date', 12345]) {
      test('falls back to now for ${bad.runtimeType} "$bad"', () {
        final before = DateTime.now();
        final conversation = DmConversation.fromJson(withCreatedAt(bad));
        final after = DateTime.now();

        final createdAt = conversation.previewThreads.single.createdAt;
        expect(createdAt.isBefore(before), isFalse);
        expect(createdAt.isAfter(after), isFalse);
      });
    }

    test('keeps a valid timestamp', () {
      final conversation = DmConversation.fromJson(
        withCreatedAt('2026-11-05T08:00:00Z'),
      );

      expect(
        conversation.previewThreads.single.createdAt.toUtc(),
        DateTime.utc(2026, 11, 5, 8),
      );
    });
  });
}
