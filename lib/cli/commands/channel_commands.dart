import 'package:zedu/cli/cli.dart';
import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';

/// Channel administration, thread and reaction commands. Each goes through
/// [channelRepositoryProvider] (or the notifier the screen uses), as the
/// channel screens do.
final Map<String, CliCommandSpec> channelCliCommands = {
  'channel-create': CliCommandSpec(
    '--channel-create <name> [--description <text>] [--topic <text>] '
        '[--visibility private|public]',
    'Create a channel (private unless --visibility public); prints it.',
    _create,
  ),
  'channel-info': CliCommandSpec(
    '--channel-info <channel id>',
    'One channel from the channel list (or the archived list), with its '
        'topic and description.',
    _info,
  ),
  'channel-update': CliCommandSpec(
    '--channel-update <channel id> [--topic <text>] [--description <text>]',
    "Change a channel's topic and/or description.",
    _update,
  ),
  'channel-archive': CliCommandSpec(
    '--channel-archive <channel id>',
    'Archive a channel.',
    (context) => _archive(context, archived: true),
  ),
  'channel-unarchive': CliCommandSpec(
    '--channel-unarchive <channel id>',
    'Unarchive a channel.',
    (context) => _archive(context, archived: false),
  ),
  'channel-archived': CliCommandSpec(
    '--channel-archived [--org <id>]',
    "The workspace's archived channels.",
    _archivedList,
  ),
  'channel-star-toggle': CliCommandSpec(
    '--channel-star-toggle <channel id>',
    'Star a channel, or unstar it if it is starred, as the channel header '
        'menu does; prints whether it is starred now.',
    _toggleStar,
  ),
  'channel-join': CliCommandSpec(
    '--channel-join <channel id>',
    'Join a channel.',
    _join,
  ),
  'channel-leave': CliCommandSpec(
    '--channel-leave <channel id>',
    'Leave a channel.',
    _leave,
  ),
  'channel-export': CliCommandSpec(
    '--channel-export <channel id>',
    "Start exporting a channel's history (or return the running export).",
    (context) => _export(context, start: true),
  ),
  'channel-export-status': CliCommandSpec(
    '--channel-export-status <channel id>',
    "The latest export of a channel's history.",
    (context) => _export(context, start: false),
  ),
  'channel-org-member-ids': CliCommandSpec(
    '--channel-org-member-ids [--org <id>]',
    'The ids of the people in the workspace, as "Add everyone" reads them.',
    _orgMemberIds,
  ),
  'channel-member-ids': CliCommandSpec(
    '--channel-member-ids <channel id>',
    'The ids of the people in a channel.',
    _memberIds,
  ),
  'channel-members': CliCommandSpec(
    '--channel-members <channel id>',
    'The people in a channel.',
    _members,
  ),
  'channel-add-members': CliCommandSpec(
    '--channel-add-members <channel id> <user id> [<user id> ...]',
    'Add people to a channel.',
    _addMembers,
  ),
  'channel-message-edit': CliCommandSpec(
    '--channel-message-edit <channel id> <thread id> <text>',
    'Replace the text of one of your channel messages.',
    _editMessage,
  ),
  'channel-message-delete': CliCommandSpec(
    '--channel-message-delete <channel id> <thread id>',
    'Delete one of your channel messages, with its thread.',
    _deleteMessage,
  ),
  'channel-thread-replies': CliCommandSpec(
    '--channel-thread-replies <channel id> <thread id>',
    'Every reply in a thread, oldest first.',
    _threadReplies,
  ),
  'channel-reply': CliCommandSpec(
    '--channel-reply <channel id> <thread id> <text>',
    "Reply in a message's thread; prints the reply's id when it can be "
        'found. @username and @channel in the text mention.',
    _reply,
  ),
  'channel-reply-edit': CliCommandSpec(
    '--channel-reply-edit <channel id> <thread id> <reply id> <text>',
    'Replace the text of one of your thread replies.',
    _editReply,
  ),
  'channel-reply-delete': CliCommandSpec(
    '--channel-reply-delete <channel id> <reply id>',
    'Delete one of your thread replies.',
    _deleteReply,
  ),
  'channel-reaction-toggle': CliCommandSpec(
    '--channel-reaction-toggle <channel id> <thread id> <emoji> '
        '[--reply <reply id>]',
    'Add your reaction to a message (or a reply), or remove it if it is '
        'there.',
    _toggleReaction,
  ),
  'channel-reactions': CliCommandSpec(
    '--channel-reactions <channel id> <thread id> [--pages <n>]',
    "A channel message's reactions, with their reaction ids.",
    _reactions,
  ),
  'channel-reaction-users': CliCommandSpec(
    '--channel-reaction-users <thread id> <reaction id>',
    'The usernames of the people who reacted with one reaction.',
    _reactionUsers,
  ),
  'channel-unread': CliCommandSpec(
    '--channel-unread [--org <id>]',
    'Unread counts of the channels the user is in, by channel id.',
    _unread,
  ),
};

ChannelRepository _repository(CliContext context) =>
    context.container.read(channelRepositoryProvider);

Future<Object?> _create(CliContext context) async {
  final name = context.required(0, 'a channel name');
  final visibility = context.args.options['visibility'] ?? 'private';
  if (visibility != 'private' && visibility != 'public') {
    throw const CliError(
      '--visibility must be private or public.',
      exitCode: CliExit.usage,
    );
  }
  await context.signedInUser();
  await context.orgId();
  // The create dialog goes through the notifier, which adds the username.
  final channel = await cliResult(
    context.container
        .read(channelProvider.notifier)
        .createChannel(
          name: name,
          description: context.args.options['description'] ?? '',
          isPrivate: visibility == 'private',
          topic: context.args.options['topic'],
        ),
  );
  if (channel.id.isEmpty) {
    throw const CliError('The server returned the channel without an id.');
  }
  return {'channel': _channel(channel)};
}

Future<Object?> _info(CliContext context) async {
  final channelId = context.required(0, 'a channel id');
  await context.orgId();
  final channels = await context.container.read(channelProvider.future);
  var channel = channels.where((c) => c.id == channelId).firstOrNull;
  var source = 'channels';
  if (channel == null) {
    final archived = await context.container.read(
      archivedChannelsProvider.future,
    );
    channel = archived.where((c) => c.id == channelId).firstOrNull;
    source = 'archived';
  }
  if (channel == null) {
    throw CliError('No channel with id $channelId in this workspace.');
  }
  return {'source': source, 'channel': _channel(channel)};
}

Future<Object?> _update(CliContext context) async {
  final channelId = context.required(0, 'a channel id');
  final topic = context.args.options['topic'];
  final description = context.args.options['description'];
  if (topic == null && description == null) {
    throw const CliError(
      '--channel-update needs --topic <text> and/or --description <text>.',
      exitCode: CliExit.usage,
    );
  }
  await context.orgId();
  await cliResult(
    _repository(context).updateChannelTopicOrDescription(
      channelId: channelId,
      topic: topic,
      description: description,
    ),
  );
  return {
    'channel_id': channelId,
    'topic': ?topic,
    'description': ?description,
    'updated': true,
  };
}

Future<Object?> _archive(CliContext context, {required bool archived}) async {
  final channelId = context.required(0, 'a channel id');
  await context.orgId();
  await cliResult(_repository(context).archiveChannel(channelId, archived));
  return {'channel_id': channelId, 'archived': archived};
}

Future<Object?> _archivedList(CliContext context) async {
  final orgId = await context.orgId();
  final channels = await context.container.read(
    archivedChannelsProvider.future,
  );
  return {
    'org_id': orgId,
    'channels': [for (final c in channels) _channel(c)],
  };
}

Future<Object?> _toggleStar(CliContext context) async {
  final channelId = context.required(0, 'a channel id');
  await context.orgId();
  await context.container.read(channelProvider.future);
  final starred = await cliResult(
    context.container.read(channelProvider.notifier).toggleStar(channelId),
  );
  return {'channel_id': channelId, 'starred': starred};
}

Future<Object?> _join(CliContext context) async {
  final channelId = context.required(0, 'a channel id');
  await context.orgId();
  await cliResult(_repository(context).joinChannel(channelId));
  return {'channel_id': channelId, 'joined': true};
}

Future<Object?> _leave(CliContext context) async {
  final channelId = context.required(0, 'a channel id');
  await context.orgId();
  await cliResult(_repository(context).leaveChannel(channelId));
  return {'channel_id': channelId, 'left': true};
}

Future<Object?> _export(CliContext context, {required bool start}) async {
  final channelId = context.required(0, 'a channel id');
  await context.orgId();
  final repository = _repository(context);
  final export = await cliResult(
    start
        ? repository.startChannelExport(channelId)
        : repository.fetchChannelExportStatus(channelId),
  );
  return {'channel_id': channelId, 'export': _channelExport(export)};
}

Future<Object?> _orgMemberIds(CliContext context) async {
  final orgId = await context.orgId();
  final ids = await cliResult(
    _repository(context).fetchOrganisationMemberIds(orgId),
  );
  return {'org_id': orgId, 'count': ids.length, 'user_ids': ids};
}

Future<Object?> _memberIds(CliContext context) async {
  final channelId = context.required(0, 'a channel id');
  await context.orgId();
  final ids = await cliResult(
    _repository(context).fetchChannelMemberIds(channelId),
  );
  return {'channel_id': channelId, 'count': ids.length, 'user_ids': ids};
}

Future<Object?> _members(CliContext context) async {
  final channelId = context.required(0, 'a channel id');
  await context.orgId();
  final members = await cliResult(
    _repository(context).fetchChannelMembers(channelId),
  );
  return {
    'channel_id': channelId,
    'count': members.length,
    'members': [for (final m in members) _member(m)],
  };
}

Future<Object?> _addMembers(CliContext context) async {
  final channelId = context.required(0, 'a channel id');
  context.required(1, 'at least one user id');
  final userIds = [
    for (final id in context.args.positional.skip(1))
      if (id.trim().isNotEmpty) id.trim(),
  ];
  await context.orgId();
  await cliResult(
    _repository(
      context,
    ).addMembersToChannel(channelId: channelId, userIds: userIds),
  );
  return {'channel_id': channelId, 'user_ids': userIds, 'added': true};
}

Future<Object?> _editMessage(CliContext context) async {
  final channelId = context.required(0, 'a channel id');
  final threadId = context.required(1, 'a thread id');
  final text = context.required(2, 'the new text');
  await context.orgId();
  await cliResult(
    _repository(context).editChannelMessage(
      channelId: channelId,
      threadId: threadId,
      content: text,
    ),
  );
  return {'channel_id': channelId, 'thread_id': threadId, 'edited': true};
}

Future<Object?> _deleteMessage(CliContext context) async {
  final channelId = context.required(0, 'a channel id');
  final threadId = context.required(1, 'a thread id');
  await context.orgId();
  await cliResult(
    _repository(
      context,
    ).deleteChannelMessage(channelId: channelId, threadId: threadId),
  );
  return {'channel_id': channelId, 'thread_id': threadId, 'deleted': true};
}

Future<Object?> _threadReplies(CliContext context) async {
  final channelId = context.required(0, 'a channel id');
  final threadId = context.required(1, 'a thread id');
  await context.orgId();
  final replies = await cliResult(
    _repository(
      context,
    ).fetchThreadReplies(channelId: channelId, threadId: threadId),
  );
  return {
    'channel_id': channelId,
    'thread_id': threadId,
    'replies': [for (final r in replies) _replyJson(r)],
  };
}

Future<Object?> _reply(CliContext context) async {
  final channelId = context.required(0, 'a channel id');
  final threadId = context.required(1, 'a thread id');
  final text = context.required(2, 'the reply text');
  final user = await context.signedInUser();
  await context.orgId();
  final repository = _repository(context);
  final mentions = await cliMentionsIn(
    context,
    channelId,
    text,
    isChannel: true,
  );
  await cliResult(
    repository.sendThreadReply(
      channelId: channelId,
      threadId: threadId,
      content: text,
      mentions: mentions,
    ),
  );
  // The send route returns no id, so read the thread back for it.
  String? replyId;
  final replies = await repository.fetchThreadReplies(
    channelId: channelId,
    threadId: threadId,
  );
  if (replies case Success(:final value)) {
    replyId = value.reversed
        .where((r) => r.userId == user.id && r.text == text.trim())
        .firstOrNull
        ?.id;
  }
  return {
    'channel_id': channelId,
    'thread_id': threadId,
    'reply_id': replyId,
    'sent': true,
  };
}

Future<Object?> _editReply(CliContext context) async {
  final channelId = context.required(0, 'a channel id');
  final threadId = context.required(1, 'a thread id');
  final replyId = context.required(2, 'a reply id');
  final text = context.required(3, 'the new text');
  await context.orgId();
  await cliResult(
    _repository(context).editThreadReply(
      channelId: channelId,
      threadId: threadId,
      messageId: replyId,
      content: text,
    ),
  );
  return {
    'channel_id': channelId,
    'thread_id': threadId,
    'reply_id': replyId,
    'edited': true,
  };
}

Future<Object?> _deleteReply(CliContext context) async {
  final channelId = context.required(0, 'a channel id');
  final replyId = context.required(1, 'a reply id');
  await context.orgId();
  await cliResult(
    _repository(
      context,
    ).deleteThreadReply(channelId: channelId, messageId: replyId),
  );
  return {'channel_id': channelId, 'reply_id': replyId, 'deleted': true};
}

Future<Object?> _toggleReaction(CliContext context) async {
  final channelId = context.required(0, 'a channel id');
  final threadId = context.required(1, 'a thread id');
  final emoji = context.required(2, 'an emoji');
  final replyId = context.args.options['reply'];
  if (replyId != null && replyId.trim().isEmpty) {
    throw const CliError('--reply needs a reply id.', exitCode: CliExit.usage);
  }
  await context.orgId();
  // As the message list does: a reply is reacted to through its parent's
  // thread, named by its own id.
  // zedu-be answers 201 with no body either way, so the repository's answer
  // can't say which way it went; read --channel-reactions for that, as the
  // message list reloads the history.
  await cliResult(
    _repository(context).toggleReaction(
      channelId: channelId,
      threadId: threadId,
      emoji: emoji,
      messageId: replyId,
    ),
  );
  return {
    'channel_id': channelId,
    'thread_id': threadId,
    'reply_id': replyId,
    'emoji': emoji,
    'toggled': true,
  };
}

Future<Object?> _reactions(CliContext context) async {
  final channelId = context.required(0, 'a channel id');
  final threadId = context.required(1, 'a thread id');
  final pages = context.args.intOption('pages', 3);
  await context.orgId();
  final repository = _repository(context);
  for (var page = 1; page <= pages; page++) {
    final result = await cliResult(
      repository.fetchChannelMessages(channelId, page: page),
    );
    final message = result.messages
        .where((m) => m.id == threadId || m.threadId == threadId)
        .firstOrNull;
    if (message != null) {
      return {
        'channel_id': channelId,
        'thread_id': threadId,
        'reactions': [for (final r in message.reactions) _reaction(r)],
      };
    }
    if (!result.hasMore) break;
  }
  throw CliError(
    'No message $threadId in the newest $pages page(s) of $channelId.',
  );
}

Future<Object?> _reactionUsers(CliContext context) async {
  final threadId = context.required(0, 'a thread id');
  final reactionId = context.required(1, 'a reaction id');
  await context.orgId();
  final usernames = await cliResult(
    _repository(
      context,
    ).fetchReactionUsers(reactionId: reactionId, threadId: threadId),
  );
  return {
    'thread_id': threadId,
    'reaction_id': reactionId,
    'usernames': usernames,
  };
}

Future<Object?> _unread(CliContext context) async {
  final orgId = await context.orgId();
  final counts = await cliApi(
    () => _repository(context).fetchChannelUnreadCounts(orgId),
  );
  return {'org_id': orgId, 'unread': counts};
}

Map<String, Object?> _channel(Channel channel) => {
  ...CliJson.channel(channel),
  'topic': channel.topic,
  'description': channel.description,
  'owner_id': channel.ownerId,
};

Map<String, Object?> _member(DmParticipant member) => {
  'id': member.userId,
  'username': member.username,
  'email': member.email,
};

Map<String, Object?> _replyJson(ChannelMessage reply) => {
  ...CliJson.channelMessage(reply),
  'parent_id': reply.parentId,
  'reactions': [for (final r in reply.reactions) _reaction(r)],
};

Map<String, Object?> _reaction(ChannelReaction reaction) => {
  'emoji': reaction.emoji,
  'reaction_id': reaction.reactionId,
  'count': reaction.count,
};

Map<String, Object?> _channelExport(ChannelExport export) => {
  'id': export.id,
  'status': switch (export.status) {
    ChannelExportStatus.pending => 'pending',
    ChannelExportStatus.inProgress => 'in_progress',
    ChannelExportStatus.completed => 'completed',
    ChannelExportStatus.failed => 'failed',
  },
  'running': export.isRunning,
  'file_url': export.fileUrl,
  'error': export.errorMessage,
};
