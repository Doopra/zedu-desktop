import 'package:zedu/features/features.dart';

/// The JSON shapes `--cli` prints. Kept small and stable so test scripts can
/// rely on them.
abstract final class CliJson {
  static Map<String, Object?> user(User user) => {
    'id': user.id,
    'email': user.email,
    'username': user.username,
    'current_org': user.currentOrg,
  };

  static Map<String, Object?> workspace(Workspace workspace) => {
    'id': workspace.id,
    'name': workspace.name,
    'unread_count': workspace.unreadCount,
    'members_count': workspace.membersCount,
  };

  static Map<String, Object?> channel(Channel channel) => {
    'id': channel.id,
    'name': channel.name,
    'private': channel.isPrivate,
    'archived': channel.archived,
    'unread_count': channel.unreadCount,
    'members_count': channel.membersCount,
    'has_access': channel.hasAccess,
    'starred': channel.isStarred,
  };

  static Map<String, Object?> dm(DmConversation dm) => {
    'channel_id': dm.channelId,
    'participant_id': dm.participantId,
    'username': dm.username,
    'channel_type': dm.channelType,
    'unread_count': dm.unreadCount,
    'preview': dm.previewMessage,
    'started': dm.channelId.isNotEmpty,
  };

  static Map<String, Object?> channelMessage(ChannelMessage message) => {
    'id': message.id,
    'thread_id': message.threadId,
    'user_id': message.userId,
    'sender': message.senderName,
    'text': message.text,
    'created_at': message.createdAt?.toUtc().toIso8601String(),
    'edited': message.edited,
    'reply_count': message.replyCount,
  };

  /// A DM message as the DM history reads it (see `DmRepository.getMessages`).
  static Map<String, Object?> dmMessage(Map<String, dynamic> message) => {
    'id': message['id'],
    'user_id': message['user_id'],
    'sender': message['username'],
    'text': message['content'],
    'created_at': message['created_at'],
  };
}
