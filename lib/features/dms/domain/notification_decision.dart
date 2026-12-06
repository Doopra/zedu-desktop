import 'package:zedu/features/features.dart';

/// Why a message did or didn't raise a desktop notification. The order of
/// the values is the order the rules are checked in; see
/// docs/NOTIFICATIONS.md.
enum NotificationReason {
  /// It notifies.
  show,

  /// The user sent it, from this device or another.
  ownMessage,

  /// Do Not Disturb, set on this device from the DM list.
  doNotDisturb,

  /// The sender is muted on this device.
  senderMuted,

  /// The user's status has "Pause notifications" on.
  statusPaused,

  /// Settings > Notifications is set to "Nothing".
  preferenceNothing,

  /// Inside the quiet hours from Settings > Notifications.
  quietHours,

  /// The channel is muted on this device.
  channelMuted,

  /// "Mentions" is chosen and the channel message mentions neither the user
  /// nor @channel.
  notMentioned,

  /// The conversation is on screen in the focused window.
  conversationOpen,

  /// The same sender raised a notification under 5 seconds ago.
  throttled,
}

/// Everything [decideNotification] needs about one message and the user's
/// situation. Built from the realtime event and the app's state, or by tests
/// and the CLI.
class NotificationFacts {
  const NotificationFacts({
    required this.isDirect,
    required this.senderId,
    required this.currentUserId,
    required this.now,
    this.mentionsUser = false,
    this.mentionsChannel = false,
    this.doNotDisturb = false,
    this.senderMuted = false,
    this.channelMuted = false,
    this.preferences,
    this.status,
    this.windowFocused = false,
    this.conversationOpen = false,
    this.lastShownFromSender,
  });

  /// A direct or group message, not a channel message.
  final bool isDirect;
  final String senderId;
  final String currentUserId;
  final DateTime now;

  /// The message mentions the user by name.
  final bool mentionsUser;

  /// The message mentions @channel.
  final bool mentionsChannel;

  /// Do Not Disturb is on (this device).
  final bool doNotDisturb;

  /// The sender is muted (this device).
  final bool senderMuted;

  /// The channel is muted (this device). Ignored for direct messages.
  final bool channelMuted;

  /// The saved Settings > Notifications for the message's workspace; null
  /// while loading or when they can't be loaded, which means the defaults.
  final NotificationPreferences? preferences;

  final UserStatus? status;

  /// The Zedu window has the focus.
  final bool windowFocused;

  /// The message's conversation is the one on screen.
  final bool conversationOpen;

  /// When this sender last raised a notification, if they have.
  final DateTime? lastShownFromSender;

  /// These facts with the window's focus set to [focused].
  NotificationFacts withWindowFocused(bool focused) => NotificationFacts(
    isDirect: isDirect,
    senderId: senderId,
    currentUserId: currentUserId,
    now: now,
    mentionsUser: mentionsUser,
    mentionsChannel: mentionsChannel,
    doNotDisturb: doNotDisturb,
    senderMuted: senderMuted,
    channelMuted: channelMuted,
    preferences: preferences,
    status: status,
    windowFocused: focused,
    conversationOpen: conversationOpen,
    lastShownFromSender: lastShownFromSender,
  );

  bool get fromSelf =>
      senderId.isEmpty || senderId == currentUserId || senderId == 'me';
}

/// The outcome of [decideNotification].
class NotificationDecision {
  const NotificationDecision(this.reason);

  final NotificationReason reason;

  bool get show => reason == NotificationReason.show;

  @override
  String toString() => 'NotificationDecision(${reason.name})';
}

/// How long one sender's notifications are held back after one shows.
const notificationThrottle = Duration(seconds: 5);

/// Whether a message raises a desktop notification, and why not when it
/// doesn't. The single place the desktop decides; the rules, in order:
///
/// 1. Never for the user's own messages.
/// 2. Never during Do Not Disturb, or from a muted sender.
/// 3. Never while the status pauses notifications, with "Nothing" chosen, or
///    in quiet hours.
/// 4. For a channel message: never in a muted channel, and with "Mentions"
///    chosen only when it mentions the user or @channel. A direct message
///    counts as a mention.
/// 5. Never when the conversation is on screen in the focused window.
/// 6. At most one per sender every [notificationThrottle].
NotificationDecision decideNotification(NotificationFacts facts) {
  NotificationDecision no(NotificationReason reason) =>
      NotificationDecision(reason);

  if (facts.fromSelf) return no(NotificationReason.ownMessage);
  if (facts.doNotDisturb) return no(NotificationReason.doNotDisturb);
  if (facts.senderMuted) return no(NotificationReason.senderMuted);

  final status = facts.status;
  if (status != null && status.pauseNotifications && !status.isExpired) {
    return no(NotificationReason.statusPaused);
  }
  final preferences = facts.preferences;
  if (preferences != null) {
    if (preferences.mode == NotificationMode.none) {
      return no(NotificationReason.preferenceNothing);
    }
    if (preferences.quietHoursEnabled &&
        _inQuietHours(preferences, facts.now)) {
      return no(NotificationReason.quietHours);
    }
  }

  if (!facts.isDirect) {
    if (facts.channelMuted) return no(NotificationReason.channelMuted);
    if (preferences?.mode == NotificationMode.mentionsOnly &&
        !facts.mentionsUser &&
        !facts.mentionsChannel) {
      return no(NotificationReason.notMentioned);
    }
  }

  if (facts.windowFocused && facts.conversationOpen) {
    return no(NotificationReason.conversationOpen);
  }

  final last = facts.lastShownFromSender;
  if (last != null && facts.now.difference(last) < notificationThrottle) {
    return no(NotificationReason.throttled);
  }
  return const NotificationDecision(NotificationReason.show);
}

/// Quiet hours are minutes after midnight. A period whose resume time is at or
/// before its pause time wraps past midnight, e.g. 10:00 PM to 7:00 AM.
bool _inQuietHours(NotificationPreferences preferences, DateTime now) {
  if (!preferences.hasValidQuietHours) return false;
  final minute = now.hour * 60 + now.minute;
  final from = preferences.pauseFrom;
  final to = preferences.resumeAt;
  if (preferences.quietHoursCrossMidnight) {
    return minute >= from || minute < to;
  }
  return minute >= from && minute < to;
}

/// The id the server gives an @channel (and @here, @everyone) mention.
const _channelMentionId = '00000000-0000-0000-0000-000000000000';

/// Who [message]'s `mentions` name: the user [userId], and @channel.
({bool user, bool channel}) messageMentions(
  Map<String, dynamic> message,
  String userId,
) {
  final mentions = message['mentions'];
  if (mentions is! List) return (user: false, channel: false);
  var user = false;
  var channel = false;
  for (final mention in mentions) {
    if (mention is! Map) continue;
    final id = mention['id']?.toString() ?? '';
    if (id == _channelMentionId) channel = true;
    if (userId.isNotEmpty && id == userId) user = true;
  }
  return (user: user, channel: channel);
}
