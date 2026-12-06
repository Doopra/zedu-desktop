import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zedu/core/core.dart';

void main() {
  group('AppConfig googleClientId defaults', () {
    setUpAll(() {
      // Mirror an empty/absent `.env` value so fromEnvironment can read
      // dotenv keys and still fall through to the built-in default.
      dotenv.loadFromString(envString: 'GOOGLE_CLIENT_ID=');
    });

    test(
      'constructor default and fromEnvironment fallback are the same id',
      () {
        const direct = AppConfig(
          apiBaseUrl: 'https://example.com/',
          usesMockData: false,
        );
        final viaEnvironment = AppConfig.fromEnvironment();

        expect(direct.googleClientId, kDefaultDesktopGoogleClientId);
        expect(
          viaEnvironment.googleClientId,
          direct.googleClientId,
          reason:
              'AppConfig() and AppConfig.fromEnvironment() must resolve to '
              'the same default desktop Google client id',
        );
      },
    );
  });

  group('AppConfig googleClientId placeholder', () {
    setUpAll(() {
      // The template value that used to ship in the bundled .env.example.
      dotenv.loadFromString(
        envString:
            'GOOGLE_CLIENT_ID=your-google-client-id-here.apps.googleusercontent.com',
      );
    });

    test('fromEnvironment falls back to the desktop id', () {
      expect(
        AppConfig.fromEnvironment().googleClientId,
        kDefaultDesktopGoogleClientId,
      );
    });

    test('isUsableGoogleClientId rejects unset and placeholder ids', () {
      expect(isUsableGoogleClientId(null), isFalse);
      expect(isUsableGoogleClientId('  '), isFalse);
      expect(
        isUsableGoogleClientId('your-id.apps.googleusercontent.com'),
        isFalse,
      );
      expect(isUsableGoogleClientId(kDefaultDesktopGoogleClientId), isTrue);
    });

    test('the bundled .env.example sets no Google client id', () {
      final lines = File('.env.example').readAsLinesSync();

      expect(
        lines.where((line) => line.trim().startsWith('GOOGLE_CLIENT_ID=')),
        isEmpty,
      );
    });
  });

  test('Google sign-in is on by default, Store builds included', () {
    expect(kSocialSignInEnabled, isTrue);
  });

  group('AppConfig API host default', () {
    setUpAll(() {
      // Mirror an absent `API_BASE_URL` so fromEnvironment has to fall back.
      dotenv.loadFromString(envString: 'API_BASE_URL=');
    });

    test('release builds default to the production host', () {
      expect(defaultApiBaseUrl(isRelease: true), kProductionApiBaseUrl);
      expect(kProductionApiBaseUrl, 'https://api.zedu.chat/api/v1/');
    });

    test('debug and profile builds default to staging', () {
      expect(defaultApiBaseUrl(isRelease: false), kStagingApiBaseUrl);
      expect(kStagingApiBaseUrl, 'https://api.staging.zedu.chat/api/v1/');
    });

    test('fromEnvironment uses the build-mode default', () {
      final config = AppConfig.fromEnvironment();

      expect(config.apiBaseUrl, defaultApiBaseUrl(isRelease: kReleaseMode));
    });
  });

  group('AppConfig Google client secret', () {
    const leaked = 'leaked-google-client-secret';

    setUpAll(() {
      // A stale `.env` that still carries a client secret must not feed it
      // into the app: desktop Google sign-in sends only the client id and
      // the backend does the token exchange.
      dotenv.loadFromString(
        envString: 'GOOGLE_CLIENT_ID=\nGOOGLE_CLIENT_SECRET=$leaked',
      );
    });

    test('fromEnvironment ignores GOOGLE_CLIENT_SECRET from .env', () {
      final config = AppConfig.fromEnvironment();

      final values = <String>[
        config.apiBaseUrl,
        config.googleClientId,
        config.contactSalesUrl,
        config.webAppUrl,
        config.webBaseUrl,
        config.repoUrl,
        ...config.repoUrls,
        config.connectUrl,
      ];
      expect(values, everyElement(isNot(contains(leaked))));
      expect(config.googleClientId, kDefaultDesktopGoogleClientId);
    });

    test('.env.example no longer asks for a client secret', () {
      final template = File('.env.example').readAsStringSync();

      expect(template, isNot(contains('GOOGLE_CLIENT_SECRET')));
    });
  });

  group('connectUrlForApi', () {
    test('uses the realtime server on the API host', () {
      expect(
        connectUrlForApi('https://api.staging.zedu.chat/api/v1/'),
        'wss://api.staging.zedu.chat/centrifugo/connection/websocket',
      );
      expect(
        connectUrlForApi('https://api.zedu.chat/api/v1/'),
        'wss://api.zedu.chat/centrifugo/connection/websocket',
      );
    });

    test('keeps a local port and plain websocket for http', () {
      expect(
        connectUrlForApi('http://localhost:8019/api/v1/'),
        'ws://localhost:8019/centrifugo/connection/websocket',
      );
    });

    test('falls back to production for an address with no host', () {
      expect(connectUrlForApi('not a url'), kDefaultConnectUrl);
    });

    test('the bundled .env.example leaves CONNECT_URL unset', () {
      final template = File('.env.example').readAsStringSync();

      expect(
        template,
        isNot(contains(RegExp(r'^CONNECT_URL=', multiLine: true))),
      );
    });
  });
}
