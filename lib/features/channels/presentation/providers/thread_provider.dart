import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';

/// A channel message whose thread is open beside the channel.
class OpenThread {
  const OpenThread({required this.channelId, required this.parent});

  final String channelId;
  final ChannelMessage parent;

  /// The parent's id, which names the thread on the server.
  String get threadId => parent.threadId ?? parent.id ?? '';
}

/// Which thread, if any, is open in the side panel, as in Slack.
class OpenThreadNotifier extends Notifier<OpenThread?> {
  @override
  OpenThread? build() => null;

  void open(String channelId, ChannelMessage parent) {
    if ((parent.threadId ?? parent.id ?? '').isEmpty) return;
    state = OpenThread(channelId: channelId, parent: parent);
  }

  void close() => state = null;
}

final openThreadProvider = NotifierProvider<OpenThreadNotifier, OpenThread?>(
  OpenThreadNotifier.new,
);

typedef ThreadKey = ({String channelId, String threadId});

/// Every reply in a thread, oldest first.
final threadRepliesProvider = FutureProvider.autoDispose
    .family<List<ChannelMessage>, ThreadKey>((ref, key) async {
      final result = await ref
          .watch(channelRepositoryProvider)
          .fetchThreadReplies(channelId: key.channelId, threadId: key.threadId);
      return switch (result) {
        Success<List<ChannelMessage>>(:final value) => value,
        Failure<List<ChannelMessage>>(:final error) => throw error,
      };
    });

/// Posts a reply into a thread: uploads any files first, then reloads the
/// thread and the channel, whose message now counts one more reply.
/// Returns null on success, or the error to show.
Future<String?> sendThreadReply(
  WidgetRef ref, {
  required ThreadKey thread,
  required String content,
  List<XFile> files = const [],
  List<dynamic>? mentions,
}) async {
  List<Map<String, dynamic>> media = const [];
  if (files.isNotEmpty) {
    try {
      media = await ref.read(dmRepositoryProvider).uploadFiles(files);
    } catch (_) {
      return 'Could not upload the file. Your reply was not sent.';
    }
  }
  final result = await ref
      .read(channelRepositoryProvider)
      .sendThreadReply(
        channelId: thread.channelId,
        threadId: thread.threadId,
        content: content,
        media: media,
        mentions: mentions,
      );
  switch (result) {
    case Success<void>():
      ref.invalidate(threadRepliesProvider(thread));
      ref.invalidate(channelHistoryProvider(thread.channelId));
      return null;
    case Failure<void>(:final error):
      return error.message;
  }
}
