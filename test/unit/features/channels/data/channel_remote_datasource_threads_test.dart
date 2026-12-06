import '../../../../helpers/helpers.dart';
import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';

class MockApiBaseService extends Mock implements ApiBaseService {}

void main() {
  late MockApiBaseService api;
  late ChannelRemoteDataSourceImpl datasource;

  ApiResponseModel<Map<String, dynamic>> ok(Map<String, dynamic> data) =>
      ApiResponseModel<Map<String, dynamic>>(data: data, statusCode: 200);

  setUp(() {
    api = MockApiBaseService();
    datasource = ChannelRemoteDataSourceImpl(
      apiBaseService: api,
      config: AppConfig(
        apiBaseUrl: 'https://example.test',
        usesMockData: false,
      ),
    );
  });

  test('reads a page of replies, each named by its own id', () async {
    when(
      () => api.get<Map<String, dynamic>>(
        path: '/threads/t-1/channels/ch-1',
        queryParameters: {'page': 1, 'limit': 30},
      ),
    ).thenAnswer(
      (_) async => ok({
        'data': [
          {
            'id': 'r-2',
            'thread_id': 't-1',
            'message': 'Second',
            'full_name': 'Kenny',
            'user_id': 'u-2',
            'created_at': '2026-09-28T18:22:00Z',
          },
        ],
      }),
    );

    final page = await datasource.fetchThreadReplies(
      channelId: 'ch-1',
      threadId: 't-1',
    );

    final reply = page.messages.single;
    expect(reply.id, 'r-2');
    expect(reply.parentId, 't-1');
    expect(reply.threadId, 't-1');
    expect(reply.isReply, isTrue);
    expect(reply.text, 'Second');
    expect(page.hasMore, isFalse);
  });

  test('posts a reply to the channel with its thread id', () async {
    when(
      () => api.post<Map<String, dynamic>>(
        path: any(named: 'path'),
        data: any(named: 'data'),
      ),
    ).thenAnswer((_) async => ok({}));

    await datasource.sendThreadReply(
      channelId: 'ch-1',
      threadId: 't-1',
      content: 'On it',
    );

    verify(
      () => api.post<Map<String, dynamic>>(
        path: '/channels/ch-1/messages',
        data: {'content': 'On it', 'thread_id': 't-1'},
      ),
    ).called(1);
  });

  test(
    'edits and deletes a reply through the channel messages route',
    () async {
      when(
        () => api.put<Map<String, dynamic>>(
          path: any(named: 'path'),
          data: any(named: 'data'),
        ),
      ).thenAnswer((_) async => ok({}));
      when(
        () => api.delete<Map<String, dynamic>>(path: any(named: 'path')),
      ).thenAnswer((_) async => ok({}));

      await datasource.editThreadReply(
        channelId: 'ch-1',
        threadId: 't-1',
        messageId: 'r-2',
        content: 'Fixed',
      );
      await datasource.deleteThreadReply(channelId: 'ch-1', messageId: 'r-2');

      verify(
        () => api.put<Map<String, dynamic>>(
          path: '/channels/ch-1/messages',
          data: {'content': 'Fixed', 'thread_id': 't-1', 'message_id': 'r-2'},
        ),
      ).called(1);
      verify(
        () => api.delete<Map<String, dynamic>>(
          path: '/channels/ch-1/messages/r-2',
        ),
      ).called(1);
    },
  );

  test('reacts to a reply as a reply, like the web app', () async {
    when(
      () => api.post<Map<String, dynamic>>(
        path: any(named: 'path'),
        data: any(named: 'data'),
      ),
    ).thenAnswer((_) async => ok({}));

    await datasource.toggleReaction(
      channelId: 'ch-1',
      threadId: 't-1',
      emoji: '👍',
      messageId: 'r-2',
    );

    verify(
      () => api.post<Map<String, dynamic>>(
        path: '/reactions/ch-1',
        data: {
          'reaction': '👍',
          'thread_id': 't-1',
          'message_id': 'r-2',
          'type': 'reply',
        },
      ),
    ).called(1);
  });
}
