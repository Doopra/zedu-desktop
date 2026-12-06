import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';

/// The notifications feed zedu-fe's Notifications page uses.
abstract class NotificationCenterRemoteDataSource {
  /// One page of the feed for the signed-in user in [orgId].
  Future<NotificationPage> fetchPage(String orgId, {int page = 1});

  /// Marks [notificationId] read on the server for the signed-in user, so
  /// Zedu web (which treats `status: read` as read) clears it too.
  Future<void> markRead(String notificationId);
}

class NotificationCenterRemoteDataSourceImpl
    implements NotificationCenterRemoteDataSource {
  NotificationCenterRemoteDataSourceImpl(this._api);

  final ApiBaseService _api;

  static const pageSize = 20;

  @override
  Future<NotificationPage> fetchPage(String orgId, {int page = 1}) async {
    final response = await _api.get<Map<String, dynamic>>(
      path: '/organisations/$orgId/users/onesignal',
      queryParameters: {'page': page, 'limit': pageSize},
    );
    final data = response.data['data'];
    final rawItems = data is Map ? data['notifications'] : null;
    final items = <AppNotification>[
      if (rawItems is List)
        for (final raw in rawItems.whereType<Map<dynamic, dynamic>>())
          AppNotification.fromJson(Map<String, dynamic>.from(raw)),
    ].where((item) => item.id.isNotEmpty).toList();

    final pagination = data is Map ? data['pagination'] : null;
    bool hasMore;
    if (items.isEmpty) {
      hasMore = false;
    } else if (pagination is Map) {
      final current = int.tryParse('${pagination['current_page']}');
      final total = int.tryParse('${pagination['total_pages_count']}');
      hasMore = current != null && total != null
          ? current < total
          : items.length >= pageSize;
    } else {
      hasMore = items.length >= pageSize;
    }
    return (items: items, hasMore: hasMore);
  }

  @override
  Future<void> markRead(String notificationId) async {
    await _api.put<Map<String, dynamic>>(
      path: '/users/onesignal-notifications/$notificationId/read',
    );
  }
}
