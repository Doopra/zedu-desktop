import 'package:zedu/core/core.dart';

class DmConversation {
  final String channelId;
  final String username;
  final String participantId;
  final String? participantEmail;
  final String? avatarUrl;
  final String? defaultAvatarUrl;
  final bool participantOnline;
  final bool participantDeactivated;
  final String channelType;
  final bool isFavourite;
  final int threadCount;
  final String? lastThreadId;
  final DateTime? lastReadAt;
  final String previewMessage;
  final List<DmPreviewThread> previewThreads;
  final List<DmParticipant> participants;
  final int unreadCount;

  DmConversation({
    required this.channelId,
    required this.username,
    required this.participantId,
    this.participantEmail,
    this.avatarUrl,
    this.defaultAvatarUrl,
    this.participantOnline = false,
    this.participantDeactivated = false,
    this.channelType = 'dm',
    this.isFavourite = false,
    this.threadCount = 0,
    this.lastThreadId,
    this.lastReadAt,
    required this.previewMessage,
    this.previewThreads = const [],
    this.participants = const [],
    required this.unreadCount,
  });

  String get displayName => username.isNotEmpty ? username : 'Unknown';

  bool get isGroupConversation => channelType.toLowerCase().contains('group');

  int get memberCount => isGroupConversation
      ? participants
            .map((member) => member.userId.trim())
            .where((id) => id.isNotEmpty)
            .toSet()
            .length
      : 0;

  /// True when this is the signed-in user's own space: a DM with themselves.
  bool isOwnSpaceFor(String? userId) =>
      userId != null && userId.isNotEmpty && participantId == userId;

  /// Tells conversations apart for selection and drafts. Someone you haven't
  /// messaged yet has no channel, so their row is identified by the person.
  String get conversationKey =>
      channelId.isNotEmpty ? channelId : 'new-dm:$participantId';

  String? get effectiveAvatarUrl => (avatarUrl != null && avatarUrl!.isNotEmpty)
      ? avatarUrl
      : defaultAvatarUrl;

  /// False when the conversation has no messages and was never read, so
  /// [lastActivityAt] is only the epoch-0 placeholder used for sorting.
  bool get hasActivity => previewThreads.isNotEmpty || lastReadAt != null;

  /// Whether the conversation has messages the user has not read yet.
  bool get isUnread => unreadCount > 0;

  DateTime get lastActivityAt {
    if (previewThreads.isNotEmpty) {
      return previewThreads.first.createdAt;
    }
    return lastReadAt ?? DateTime.fromMillisecondsSinceEpoch(0);
  }

  /// This conversation with [thread] as its newest message, so its preview
  /// and [lastActivityAt] show it.
  DmConversation withLatestMessage(
    DmPreviewThread thread, {
    int? unreadCount,
  }) => _withUnread(unreadCount ?? this.unreadCount, thread: thread);

  DmConversation withUnreadCount(int count) => _withUnread(count);

  /// This conversation once the server has given it [channelId], for a DM
  /// that had no channel yet.
  DmConversation withChannel(String channelId) =>
      _withUnread(unreadCount, channelId: channelId);

  DmConversation _withUnread(
    int count, {
    DmPreviewThread? thread,
    String? channelId,
  }) => DmConversation(
    channelId: channelId ?? this.channelId,
    username: username,
    participantId: participantId,
    participantEmail: participantEmail,
    avatarUrl: avatarUrl,
    defaultAvatarUrl: defaultAvatarUrl,
    participantOnline: participantOnline,
    participantDeactivated: participantDeactivated,
    channelType: channelType,
    isFavourite: isFavourite,
    threadCount: threadCount,
    lastThreadId: lastThreadId,
    lastReadAt: lastReadAt,
    previewMessage: thread == null || thread.message.isEmpty
        ? previewMessage
        : thread.message,
    previewThreads: thread == null
        ? previewThreads
        : [thread, ...previewThreads],
    participants: participants,
    unreadCount: count,
  );

  factory DmConversation.fromJson(Map<String, dynamic> json) {
    final rawThreads = json['preview_thread'];
    final threads = (rawThreads is List ? rawThreads : const <dynamic>[])
        .whereType<Map<String, dynamic>>()
        .map(DmPreviewThread.fromJson)
        .toList();

    final rawParticipants = json['participants'];
    final participants =
        (rawParticipants is List ? rawParticipants : const <dynamic>[])
            .whereType<Map<String, dynamic>>();
    final participantId = json['participant_id'] as String? ?? '';
    Map<String, dynamic>? matchingParticipant;
    final participantsList = <DmParticipant>[];
    for (final participant in participants) {
      participantsList.add(DmParticipant.fromJson(participant));
      if (matchingParticipant == null &&
          participant['user_id'] == participantId) {
        matchingParticipant = participant;
      }
    }
    final matchingOnline = matchingParticipant == null
        ? null
        : readPresenceFlag(matchingParticipant, onlinePresenceKeys);
    final matchingDeactivated = matchingParticipant == null
        ? null
        : readPresenceFlag(matchingParticipant, deactivatedPresenceKeys);

    return DmConversation(
      channelId: json['channel_id'] as String? ?? '',
      username: json['username'] as String? ?? '',
      participantId: participantId,
      participantEmail: json['participant_email'] as String?,
      avatarUrl: _nonEmpty(json['avatar_url']),
      defaultAvatarUrl: _nonEmpty(json['default_avatar_url']),
      participantOnline:
          matchingOnline ??
          readPresenceFlag(json, const [
            'participant_online',
            'participant_is_online',
            ...onlinePresenceKeys,
          ]) ??
          false,
      participantDeactivated:
          matchingDeactivated ??
          readPresenceFlag(json, const [
            'participant_deactivated',
            'participant_is_deactivated',
            ...deactivatedPresenceKeys,
          ]) ??
          false,
      channelType: json['channel_type'] as String? ?? 'dm',
      isFavourite: json['is_favourite'] as bool? ?? false,
      threadCount: json['thread_count'] as int? ?? 0,
      lastThreadId: json['last_thread_id'] as String?,
      lastReadAt: _parseLastReadAt(json['last_read_at']),
      previewMessage: json['preview_message'] as String? ?? '',
      previewThreads: threads,
      participants: participantsList,
      unreadCount:
          json['unread_count'] as int? ?? json['thread_count'] as int? ?? 0,
    );
  }

  /// A Go zero time arrives as 0001-01-01T00:00:00Z. Treat it, and the old
  /// 1970 epoch placeholder, as "never read" so empty DMs have no time label.
  static DateTime? _parseLastReadAt(dynamic value) {
    if (value is! String) return null;
    final parsed = DateTime.tryParse(value);
    if (parsed == null || parsed.year < 2000) return null;
    return parsed.toLocal();
  }

  static String? _nonEmpty(dynamic value) {
    if (value == null) return null;
    final str = value.toString();
    return str.isNotEmpty ? str : null;
  }
}

class DmPreviewThread {
  final String threadId;
  final String message;
  final String userId;
  final String username;
  final DateTime createdAt;
  final int messageCount;

  DmPreviewThread({
    required this.threadId,
    required this.message,
    required this.userId,
    required this.username,
    required this.createdAt,
    this.messageCount = 0,
  });

  factory DmPreviewThread.fromJson(Map<String, dynamic> json) {
    return DmPreviewThread(
      threadId: json['thread_id'] as String? ?? '',
      message: json['message'] as String? ?? '',
      userId: json['user_id'] as String? ?? '',
      username: json['username'] as String? ?? '',
      createdAt: _parseCreatedAt(json['created_at']),
      messageCount: json['message_count'] as int? ?? 0,
    );
  }

  static DateTime _parseCreatedAt(dynamic value) {
    if (value is! String) return DateTime.now();
    return DateTime.tryParse(value)?.toLocal() ?? DateTime.now();
  }
}

class DmParticipant {
  final String userId;
  final String username;
  final String email;
  final String? avatarUrl;
  final String? defaultAvatarUrl;
  final String userType;
  final bool online;
  final bool deactivated;

  DmParticipant({
    required this.userId,
    required this.username,
    required this.email,
    this.avatarUrl,
    this.defaultAvatarUrl,
    this.userType = 'user',
    this.online = false,
    this.deactivated = false,
  });

  factory DmParticipant.fromJson(Map<String, dynamic> json) {
    return DmParticipant(
      userId: json['user_id'] as String? ?? '',
      username: json['username'] as String? ?? '',
      email: json['email'] as String? ?? '',
      avatarUrl: json['avatar_url'] as String?,
      defaultAvatarUrl: json['default_avatar_url'] as String?,
      userType: json['user_type'] as String? ?? 'user',
      online: readPresenceFlag(json, onlinePresenceKeys) ?? false,
      deactivated: readPresenceFlag(json, deactivatedPresenceKeys) ?? false,
    );
  }
}
