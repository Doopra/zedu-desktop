import 'package:zedu/features/features.dart';

/// One page of a channel's history, newest first.
class ChannelMessagePage {
  const ChannelMessagePage({
    required this.messages,
    required this.hasMore,
    this.raw = const [],
  });

  final List<ChannelMessage> messages;

  /// The server's JSON for [messages], in the same order, which the local
  /// message store keeps. Empty when the page was not read from the server.
  final List<Map<String, dynamic>> raw;

  /// Whether the backend has an older page after this one.
  final bool hasMore;
}
