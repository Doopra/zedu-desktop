import 'package:zedu/features/features.dart';

/// Whether a desktop pop-up for a direct message may be shown now, by the
/// saved Settings > Notifications preferences and the "Pause notifications"
/// option of the current status. The preference and status rules of
/// [decideNotification], on their own:
/// - [NotificationMode.none] ("Nothing") never shows a pop-up.
/// - [NotificationMode.mentionsOnly] covers "messages you directly", so a
///   direct message still shows.
/// - Quiet hours hide pop-ups between their pause and resume times.
/// - A status with "Pause notifications" hides pop-ups until it expires.
///
/// Null [preferences] (not loaded yet, or failed to load) fall back to the
/// default, which shows everything.
bool desktopNotificationAllowed({
  required NotificationPreferences? preferences,
  required UserStatus? status,
  required DateTime now,
}) => decideNotification(
  NotificationFacts(
    isDirect: true,
    senderId: 'sender',
    currentUserId: 'user',
    now: now,
    preferences: preferences,
    status: status,
  ),
).show;

/// Whether a channel message may notify: never in a channel [muted] on this
/// device, and with [NotificationMode.mentionsOnly] only when it mentions
/// [userId] or @channel. The rest of the preferences are checked by
/// [desktopNotificationAllowed].
bool channelNotificationAllowed({
  required bool muted,
  required NotificationMode? mode,
  required Map<String, dynamic> message,
  required String userId,
}) {
  if (muted) return false;
  if (mode != NotificationMode.mentionsOnly) return true;
  final mentions = messageMentions(message, userId);
  return mentions.user || mentions.channel;
}
