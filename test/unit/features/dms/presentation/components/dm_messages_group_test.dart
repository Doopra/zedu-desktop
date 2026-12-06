import '../../../../../helpers/helpers.dart';

import 'package:zedu/features/features.dart';

void main() {
  Map<String, dynamic> message({
    String userId = 'u-2',
    String at = '2026-12-05T10:00:00Z',
  }) => {'user_id': userId, 'content': 'hi', 'created_at': at};

  bool isMine(Map<String, dynamic> m) => m['user_id'] == 'me-1';

  group('dmMessagesGroup', () {
    test('groups the same sender within five minutes', () {
      expect(
        dmMessagesGroup(
          message(),
          message(at: '2026-12-05T10:04:00Z'),
          isMine: isMine,
        ),
        isTrue,
      );
    });

    test('starts a new group after five minutes', () {
      expect(
        dmMessagesGroup(
          message(),
          message(at: '2026-12-05T10:05:00Z'),
          isMine: isMine,
        ),
        isFalse,
      );
    });

    test('starts a new group for the other person', () {
      expect(
        dmMessagesGroup(message(), message(userId: 'me-1'), isMine: isMine),
        isFalse,
      );
    });

    test("groups the user's own messages, sent or still sending", () {
      // A message still sending carries 'me' instead of the server's id.
      final sending = message(userId: 'me', at: '2026-12-05T10:01:00Z');
      bool mine(Map<String, dynamic> m) =>
          m['user_id'] == 'me-1' || m['user_id'] == 'me';

      expect(
        dmMessagesGroup(message(userId: 'me-1'), sending, isMine: mine),
        isTrue,
      );
    });

    test('never groups messages without a time', () {
      expect(
        dmMessagesGroup({'user_id': 'u-2'}, message(), isMine: isMine),
        isFalse,
      );
    });
  });
}
