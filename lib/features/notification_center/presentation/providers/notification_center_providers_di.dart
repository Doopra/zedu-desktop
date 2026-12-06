import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';

final notificationCenterRemoteDataSourceProvider =
    Provider<NotificationCenterRemoteDataSource>(
      (ref) =>
          NotificationCenterRemoteDataSourceImpl(locator<ApiBaseService>()),
    );

final notificationCenterLocalDataSourceProvider =
    Provider<NotificationCenterLocalDataSource>(
      (ref) =>
          NotificationCenterLocalDataSource(locator<SecureStorageService>()),
    );

final notificationCenterRepositoryProvider =
    Provider<NotificationCenterRepository>(
      (ref) => NotificationCenterRepositoryImpl(
        remote: ref.watch(notificationCenterRemoteDataSourceProvider),
        local: ref.watch(notificationCenterLocalDataSourceProvider),
      ),
    );
