import 'package:zedu/core/core.dart';

final locator = GetIt.instance;

/// Registers the app-wide services. [apiBaseUrl] points this run at another
/// backend (`--cli --api <url>`); its session is then stored apart from the
/// default backend's, so signing in there doesn't sign the app out here.
void setupLocator({String? apiBaseUrl}) {
  final override = apiBaseUrl?.trim() ?? '';
  final AppConfig Function() makeConfig = override.isEmpty
      ? AppConfig.fromEnvironment
      : () => AppConfig.fromEnvironment().withApiBaseUrl(override);
  final tokenKey = override.isEmpty
      ? SecureStorageService.defaultAccessTokenKey
      : SecureStorageService.accessTokenKeyFor(override);
  locator
    ..registerLazySingleton<AppConfig>(makeConfig)
    ..registerLazySingleton<SecureStorageService>(
      () => SecureStorageService(accessTokenKey: tokenKey),
    );

  final config = locator<AppConfig>();
  final storage = locator<SecureStorageService>();

  final authInterceptor = AuthInterceptor(storage: storage);
  locator.registerLazySingleton<AuthInterceptor>(() => authInterceptor);

  final baseUrl = config.apiBaseUrl.endsWith('/')
      ? config.apiBaseUrl
      : '${config.apiBaseUrl}/';
  final dio = Dio(ApiBaseService.createOptions(baseUrl));
  dio.interceptors.add(authInterceptor);

  locator.registerLazySingleton<ApiBaseService>(
    () => ApiBaseService(config: config, dio: dio),
  );

  locator.registerLazySingleton<WindowHotkeyController>(
    () => WindowHotkeyController(window: windowManager, storage: storage),
  );
}
