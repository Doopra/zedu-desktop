import 'package:zedu/core/core.dart';

import '../../../helpers/helpers.dart';

void main() {
  const staging = AppConfig(
    apiBaseUrl: 'https://api.staging.zedu.chat/api/v1/',
    usesMockData: true,
    webAppUrl: 'https://staging.zedu.chat',
  );

  test('--api points the app at another backend and its realtime', () {
    final local = staging.withApiBaseUrl('http://localhost:8080/api/v1');

    expect(local.apiBaseUrl, 'http://localhost:8080/api/v1/');
    expect(
      local.connectUrl,
      'ws://localhost:8080/centrifugo/connection/websocket',
    );
    expect(local.usesMockData, isFalse);
    expect(local.webAppUrl, staging.webAppUrl);
  });

  test('each backend keeps its own session', () {
    expect(
      SecureStorageService.accessTokenKeyFor('http://localhost:8080/api/v1/'),
      'access_token@localhost:8080',
    );
    expect(
      SecureStorageService.accessTokenKeyFor('https://api.zedu.chat/api/v1/'),
      'access_token@api.zedu.chat',
    );
    expect(
      SecureStorageService.accessTokenKeyFor('http://localhost:8080/api/v1/'),
      isNot(SecureStorageService.defaultAccessTokenKey),
    );
  });
}
