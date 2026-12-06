import 'package:flutter_test/flutter_test.dart';
import 'package:zedu/features/features.dart';

void main() {
  final noon = DateTime(2026, 12, 6, 12);
  final prefs = NotificationPreferences.empty();

  NotificationFacts facts({
    bool isDirect = true,
    String senderId = 'bob',
    bool mentionsUser = false,
    bool mentionsChannel = false,
    bool threadReply = false,
    bool doNotDisturb = false,
    bool senderMuted = false,
    bool channelMuted = false,
    NotificationPreferences? preferences,
    UserStatus? status,
    bool windowFocused = false,
    bool conversationOpen = false,
    DateTime? lastShownFromSender,
    DateTime? now,
  }) => NotificationFacts(
    isDirect: isDirect,
    senderId: senderId,
    currentUserId: 'alice',
    now: now ?? noon,
    mentionsUser: mentionsUser,
    mentionsChannel: mentionsChannel,
    threadReply: threadReply,
    doNotDisturb: doNotDisturb,
    senderMuted: senderMuted,
    channelMuted: channelMuted,
    preferences: preferences,
    status: status,
    windowFocused: windowFocused,
    conversationOpen: conversationOpen,
    lastShownFromSender: lastShownFromSender,
  );

  NotificationReason reason(NotificationFacts f) =>
      decideNotification(f).reason;

  group('decideNotification', () {
    test('a DM from someone else notifies', () {
      expect(decideNotification(facts()).show, isTrue);
    });

    test('never for your own message', () {
      expect(reason(facts(senderId: 'alice')), NotificationReason.ownMessage);
      expect(reason(facts(senderId: '')), NotificationReason.ownMessage);
    });

    test('Do Not Disturb holds everything back', () {
      expect(
        reason(facts(doNotDisturb: true, mentionsUser: true)),
        NotificationReason.doNotDisturb,
      );
    });

    test('a muted sender never notifies', () {
      expect(reason(facts(senderMuted: true)), NotificationReason.senderMuted);
    });

    test(
      'a status that pauses notifications holds them back until it ends',
      () {
        expect(
          reason(facts(status: const UserStatus(pauseNotifications: true))),
          NotificationReason.statusPaused,
        );
        expect(
          reason(
            facts(
              status: UserStatus(
                pauseNotifications: true,
                expiresAt: DateTime(2026),
              ),
            ),
          ),
          NotificationReason.show,
        );
      },
    );

    test('"Nothing" holds back DMs and mentions', () {
      final none = prefs.copyWith(mode: NotificationMode.none);
      expect(
        reason(facts(preferences: none)),
        NotificationReason.preferenceNothing,
      );
      expect(
        reason(facts(isDirect: false, mentionsUser: true, preferences: none)),
        NotificationReason.preferenceNothing,
      );
    });

    test('quiet hours across midnight hold messages back inside them only', () {
      final quiet = prefs.copyWith(
        quietHoursEnabled: true,
        pauseFrom: 22 * 60,
        resumeAt: 7 * 60,
      );
      expect(
        reason(facts(preferences: quiet, now: DateTime(2026, 12, 6, 23))),
        NotificationReason.quietHours,
      );
      expect(
        reason(facts(preferences: quiet, now: DateTime(2026, 12, 6, 6, 59))),
        NotificationReason.quietHours,
      );
      expect(
        reason(facts(preferences: quiet, now: DateTime(2026, 12, 6, 7))),
        NotificationReason.show,
      );
    });

    test('a muted channel never notifies, even for a mention', () {
      expect(
        reason(facts(isDirect: false, channelMuted: true, mentionsUser: true)),
        NotificationReason.channelMuted,
      );
    });

    test('channel mute does not apply to DMs', () {
      expect(reason(facts(channelMuted: true)), NotificationReason.show);
    });

    test('"Mentions" lets through mentions of you and @channel only', () {
      final mentions = prefs.copyWith(mode: NotificationMode.mentionsOnly);
      expect(
        reason(facts(isDirect: false, preferences: mentions)),
        NotificationReason.notMentioned,
      );
      expect(
        reason(
          facts(isDirect: false, preferences: mentions, mentionsUser: true),
        ),
        NotificationReason.show,
      );
      expect(
        reason(
          facts(isDirect: false, preferences: mentions, mentionsChannel: true),
        ),
        NotificationReason.show,
      );
      // A DM counts as a mention.
      expect(reason(facts(preferences: mentions)), NotificationReason.show);
      // So does a reply in one of your threads.
      expect(
        reason(
          facts(isDirect: false, preferences: mentions, threadReply: true),
        ),
        NotificationReason.show,
      );
    });

    test('no banner for the conversation on screen in the focused window', () {
      expect(
        reason(facts(windowFocused: true, conversationOpen: true)),
        NotificationReason.conversationOpen,
      );
      expect(
        reason(facts(conversationOpen: true)),
        NotificationReason.show,
        reason: 'an unfocused window does not count as on screen',
      );
      expect(
        reason(facts(windowFocused: true)),
        NotificationReason.show,
        reason: 'another conversation on screen does not stop it',
      );
    });

    test('one banner per sender every 5 seconds', () {
      expect(
        reason(
          facts(lastShownFromSender: noon.subtract(const Duration(seconds: 4))),
        ),
        NotificationReason.throttled,
      );
      expect(
        reason(facts(lastShownFromSender: noon.subtract(notificationThrottle))),
        NotificationReason.show,
      );
    });

    test('the rules are checked in order', () {
      expect(
        reason(facts(senderId: 'alice', doNotDisturb: true, senderMuted: true)),
        NotificationReason.ownMessage,
      );
      expect(
        reason(facts(doNotDisturb: true, senderMuted: true)),
        NotificationReason.doNotDisturb,
      );
    });
  });

  group('messageMentions', () {
    test('finds the user and @channel', () {
      final mentions = messageMentions({
        'mentions': [
          {'type': 'user', 'id': 'alice'},
          {'type': 'user', 'id': '00000000-0000-0000-0000-000000000000'},
        ],
      }, 'alice');
      expect(mentions.user, isTrue);
      expect(mentions.channel, isTrue);
    });

    test('someone else, or no mentions, is neither', () {
      expect(
        messageMentions({
          'mentions': [
            {'type': 'user', 'id': 'carol'},
          ],
        }, 'alice'),
        (user: false, channel: false),
      );
      expect(messageMentions({}, 'alice'), (user: false, channel: false));
      expect(messageMentions({'mentions': 'not a list'}, 'alice'), (
        user: false,
        channel: false,
      ));
    });

    test('an empty user id matches nobody', () {
      expect(
        messageMentions({
          'mentions': [
            {'type': 'user', 'id': ''},
          ],
        }, '').user,
        isFalse,
      );
    });
  });
}
