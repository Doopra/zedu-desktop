import 'package:flutter_test/flutter_test.dart';
import 'package:zedu/features/dms/domain/notification_service.dart';

void main() {
  group('NotificationService.senderIdOf', () {
    test('reads user_id', () {
      expect(NotificationService.senderIdOf({'user_id': 'u-1'}), 'u-1');
    });

    test('falls back to userId', () {
      expect(NotificationService.senderIdOf({'userId': 'u-2'}), 'u-2');
    });

    test('prefers user_id over userId', () {
      expect(
        NotificationService.senderIdOf({'user_id': 'u-1', 'userId': 'u-2'}),
        'u-1',
      );
    });

    test('returns null when both keys are missing instead of "null"', () {
      expect(NotificationService.senderIdOf({'type': 'system'}), isNull);
    });

    test('returns null for null, empty and whitespace ids', () {
      expect(NotificationService.senderIdOf({'user_id': null}), isNull);
      expect(NotificationService.senderIdOf({'user_id': ''}), isNull);
      expect(NotificationService.senderIdOf({'user_id': '   '}), isNull);
    });

    test('skips a blank user_id and uses userId', () {
      expect(
        NotificationService.senderIdOf({'user_id': ' ', 'userId': 'u-3'}),
        'u-3',
      );
    });

    test('converts non-string ids and trims them', () {
      expect(NotificationService.senderIdOf({'user_id': 42}), '42');
      expect(NotificationService.senderIdOf({'user_id': ' u-4 '}), 'u-4');
    });
  });
}
