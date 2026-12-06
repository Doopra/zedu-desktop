import '../../../../helpers/helpers.dart';
import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';

class MockApiBaseService extends Mock implements ApiBaseService {}

void main() {
  late MockApiBaseService api;
  late ChannelNotificationService service;

  setUp(() {
    api = MockApiBaseService();
    service = ChannelNotificationService(api);
  });

  test('loads the channel preference the way the web reads it', () async {
    when(
      () => api.get<Map<String, dynamic>>(
        path: '/channels/ch-1/notification-preference',
        queryParameters: {'device_type': 'desktop'},
      ),
    ).thenAnswer(
      (_) async => const ApiResponseModel(
        statusCode: 200,
        data: {
          'data': {'at_channel': false, 'at_mentions': true, 'muted': true},
        },
      ),
    );

    final preference = await service.load('ch-1');

    expect(preference.level, ChannelNotificationLevel.mentions);
    expect(preference.muted, isTrue);
  });

  test('lists the channels muted on this device in a workspace', () async {
    when(
      () => api.get<Map<String, dynamic>>(
        path: '/organisations/org-1/channels/notification-preference',
        queryParameters: {'device_type': 'desktop'},
      ),
    ).thenAnswer(
      (_) async => const ApiResponseModel(
        statusCode: 200,
        data: {
          'data': [
            {'channels_id': 'ch-1', 'channel_name': 'general', 'muted': true},
            {'channels_id': 'ch-2', 'channel_name': 'random', 'muted': false},
          ],
        },
      ),
    );

    expect(await service.loadMutedChannelIds('org-1'), {'ch-1'});
  });

  test('reads both flags on as all new messages', () {
    final preference = ChannelNotificationPreference.fromJson(const {
      'at_channel': true,
      'at_mentions': true,
    });
    expect(preference.level, ChannelNotificationLevel.all);
    expect(preference.muted, isFalse);
  });

  test('saves the choice to the channel endpoint', () async {
    when(
      () => api.post<Map<String, dynamic>>(
        path: any(named: 'path'),
        data: any(named: 'data'),
      ),
    ).thenAnswer(
      (_) async => const ApiResponseModel(statusCode: 200, data: {}),
    );

    await service.save(
      'ch-1',
      const ChannelNotificationPreference(
        level: ChannelNotificationLevel.channels,
        muted: false,
      ),
    );

    verify(
      () => api.post<Map<String, dynamic>>(
        path: '/channels/ch-1/notification-preference',
        data: {
          'muted': false,
          'at_mentions': false,
          'at_channel': true,
          'notify_about': 'all_new_messages',
          'device_type': 'desktop',
        },
      ),
    ).called(1);
  });

  test('sends back the notify_about it loaded, so a save never blanks it', () {
    final loaded = ChannelNotificationPreference.fromJson(const {
      'at_channel': true,
      'at_mentions': true,
      'notify_about': 'mentions',
    });
    final saved = loaded.copyWith(muted: true).toJson();
    expect(saved['notify_about'], 'mentions');
    expect(saved['muted'], isTrue);
  });

  test('a missing or blank notify_about saves the backend default', () {
    for (final json in [
      const <String, dynamic>{},
      const <String, dynamic>{'notify_about': ''},
    ]) {
      expect(
        ChannelNotificationPreference.fromJson(json).toJson()['notify_about'],
        'all_new_messages',
      );
    }
  });
}
