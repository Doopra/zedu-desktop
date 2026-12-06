import '../../../../../helpers/helpers.dart';

import 'package:zedu/features/features.dart';

void main() {
  final start = DateTime(2026, 12, 5, 10);

  ChannelMessage message({
    String sender = 'Ada',
    String? userId = 'u-1',
    Duration after = Duration.zero,
    String? type,
  }) => ChannelMessage(
    senderName: sender,
    text: 'hi',
    userId: userId,
    createdAt: start.add(after),
    type: type,
  );

  group('channelMessagesGroup', () {
    test('groups the same sender within five minutes', () {
      expect(
        channelMessagesGroup(
          message(),
          message(after: const Duration(minutes: 4)),
        ),
        isTrue,
      );
    });

    test('starts a new group after five minutes', () {
      expect(
        channelMessagesGroup(
          message(),
          message(after: const Duration(minutes: 5)),
        ),
        isFalse,
      );
    });

    test('starts a new group for another sender', () {
      expect(
        channelMessagesGroup(message(), message(sender: 'Bo', userId: 'u-2')),
        isFalse,
      );
    });

    test('compares names when a user id is missing', () {
      expect(channelMessagesGroup(message(userId: null), message()), isTrue);
      expect(
        channelMessagesGroup(message(userId: null), message(sender: 'Bo')),
        isFalse,
      );
    });

    test('never groups system notices', () {
      expect(channelMessagesGroup(message(type: 'system'), message()), isFalse);
    });

    test('never groups messages without a time', () {
      const untimed = ChannelMessage(senderName: 'Ada', text: 'hi');
      expect(channelMessagesGroup(untimed, message()), isFalse);
    });
  });
}
