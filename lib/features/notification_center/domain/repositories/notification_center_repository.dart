import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';

/// The notifications feed zedu-fe's Notifications page uses, and which of its
/// entries were read, per user and organisation (the feed's own `is_read`
/// plus a local set of ids, like zedu-fe's notification-store).
abstract class NotificationCenterRepository {
  /// One page of the feed (`GET /organisations/{orgId}/users/onesignal`).
  Future<Result<NotificationPage>> load(String orgId, {int page = 1});

  /// Marks one notification read on the server
  /// (`PUT /users/onesignal-notifications/{id}/read`).
  Future<Result<void>> markRead(String notificationId);

  /// Ids read on this device; empty when nothing is stored or it can't be
  /// read.
  Future<Set<String>> readIds(String userId, String orgId);

  /// Stores [ids] as read on this device. Fails quietly: the ids stay read
  /// in memory for this session either way.
  Future<void> saveReadIds(String userId, String orgId, Set<String> ids);

  /// When notifications were first loaded on this device: older ones count
  /// as read, so the first visit isn't a wall of unread history (zedu-fe's
  /// `seenAt`). Null before the first load.
  Future<DateTime?> seenAt(String userId, String orgId);

  /// Records now as [seenAt] and returns it.
  Future<DateTime> markSeenNow(String userId, String orgId);
}
