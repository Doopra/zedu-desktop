import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';

class NotificationCenterRepositoryImpl implements NotificationCenterRepository {
  NotificationCenterRepositoryImpl({required this.remote, required this.local});

  final NotificationCenterRemoteDataSource remote;
  final NotificationCenterLocalDataSource local;

  static const _tag = 'NotificationCenter';

  @override
  Future<Result<NotificationPage>> load(String orgId, {int page = 1}) =>
      _guard(() => remote.fetchPage(orgId, page: page));

  @override
  Future<Result<void>> markRead(String notificationId) =>
      _guard(() => remote.markRead(notificationId));

  @override
  Future<Set<String>> readIds(String userId, String orgId) async {
    try {
      return await local.readIds(userId, orgId);
    } on Object catch (error) {
      AppLogger.w('Could not read read notifications: $error', tag: _tag);
      return {};
    }
  }

  @override
  Future<void> saveReadIds(String userId, String orgId, Set<String> ids) async {
    try {
      await local.saveReadIds(userId, orgId, ids);
    } on Object catch (error) {
      AppLogger.w('Could not save read notifications: $error', tag: _tag);
    }
  }

  @override
  Future<DateTime?> seenAt(String userId, String orgId) async {
    try {
      return await local.seenAt(userId, orgId);
    } on Object catch (error) {
      AppLogger.w(
        'Could not read when notifications were seen: $error',
        tag: _tag,
      );
      return null;
    }
  }

  @override
  Future<DateTime> markSeenNow(String userId, String orgId) async {
    try {
      return await local.markSeenNow(userId, orgId);
    } on Object catch (error) {
      AppLogger.w(
        'Could not save when notifications were seen: $error',
        tag: _tag,
      );
      return DateTime.now();
    }
  }

  Future<Result<T>> _guard<T>(Future<T> Function() call) async {
    try {
      return Success(await call());
    } on ApiFailure catch (error) {
      return Failure(error);
    } on Object catch (error) {
      return Failure(ApiFailure.unknown(error));
    }
  }
}
