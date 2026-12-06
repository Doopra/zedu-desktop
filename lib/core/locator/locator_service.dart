import 'package:zedu/core/core.dart';

final locator = GetIt.instance;

/// Registers the app-wide services. [apiBaseUrl] points this run at another
/// backend (`--cli --api <url>`); its session is then stored apart from the
/// default backend's, so signing in there doesn't sign the app out here.
/// [session] (`--cli --session <name>`) keeps one more session apart, so
/// several CLIs can be signed in to different accounts at once.
void setupLocator({String? apiBaseUrl, String? session}) {
  final override = apiBaseUrl?.trim() ?? '';
  final AppConfig Function() makeConfig = override.isEmpty
      ? AppConfig.fromEnvironment
      : () => AppConfig.fromEnvironment().withApiBaseUrl(override);
  final tokenKey = SecureStorageService.withSession(
    override.isEmpty
        ? SecureStorageService.defaultAccessTokenKey
        : SecureStorageService.accessTokenKeyFor(override),
    session,
  );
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
