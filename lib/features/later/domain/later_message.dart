class LaterMessage {
  const LaterMessage({
    required this.id,
    required this.channelId,
    required this.preview,
    String? savedId,
    this.channelName = '',
    this.sender = '',
    this.isDm = false,
  }) : savedId = savedId ?? id;

  /// The saved message's thread id: what the chat opens and marks as saved.
  final String id;

  /// The bookmark's own id, which removing it from Later needs.
  final String savedId;
  final String channelId;
  final String preview;
  final String channelName;
  final String sender;
  final bool isDm;
  factory LaterMessage.fromJson(Map<String, dynamic> json) => LaterMessage(
    id: (json['thread_id'] ?? json['message_id'] ?? json['id'] ?? '')
        .toString(),
    savedId: (json['id'] ?? json['thread_id'] ?? json['message_id'] ?? '')
        .toString(),
    channelId: (json['channels_id'] ?? json['channel_id'] ?? '').toString(),
    preview: (json['content'] ?? json['message'] ?? '').toString(),
    channelName: (json['channel_name'] ?? '').toString(),
    sender: (json['full_name'] ?? json['sender_name'] ?? '').toString(),
    isDm:
        (json['channel_type'] ?? '').toString().toLowerCase().contains(
          'direct',
        ) ||
        ['dm', 'group_dm'].contains(json['channel_type']),
  );
}
