import 'dart:convert';

import 'package:zedu/core/core.dart';

/// Which notifications were read on this device, and since when the feed has
/// been seen, per user and organisation, like zedu-fe's notification-store.
class NotificationCenterLocalDataSource {
  NotificationCenterLocalDataSource(this._storage);

  final SecureStorageService _storage;

  static const _maxStoredIds = 500;

  static String _readKey(String userId, String orgId) =>
      'zedu_read_notifications_${userId}_$orgId';
  static String _seenAtKey(String userId, String orgId) =>
      'zedu_notifications_seen_at_${userId}_$orgId';

  Future<Set<String>> readIds(String userId, String orgId) async {
    final raw = await _storage.readData(_readKey(userId, orgId));
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      return decoded is List ? decoded.map((id) => '$id').toSet() : {};
    } on FormatException {
      return {};
    }
  }

  Future<void> saveReadIds(String userId, String orgId, Set<String> ids) {
    // Newest last, so the oldest are dropped when the cap is reached.
    final list = ids.toList();
    final kept = list.length > _maxStoredIds
        ? list.sublist(list.length - _maxStoredIds)
        : list;
    return _storage.writeData(_readKey(userId, orgId), jsonEncode(kept));
  }

  Future<DateTime?> seenAt(String userId, String orgId) async {
    final raw = await _storage.readData(_seenAtKey(userId, orgId));
    final millis = int.tryParse(raw ?? '');
    return millis == null ? null : DateTime.fromMillisecondsSinceEpoch(millis);
  }

  Future<DateTime> markSeenNow(String userId, String orgId) async {
    final now = DateTime.now();
    await _storage.writeData(
      _seenAtKey(userId, orgId),
      '${now.millisecondsSinceEpoch}',
    );
    return now;
  }
}
