import 'package:zedu/cli/cli.dart';
import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';

/// DM extras, message search, Threads, Later and the Inbox. Each command goes
/// through the provider or repository the matching screen uses.
final Map<String, CliCommandSpec> conversationCliCommands = {
  'dm-conversations': CliCommandSpec(
    '--dm-conversations [--page <n>] [--search <text>] [--recent <true|false>]',
    'One page of the DM list as the server sends it, with its paging.',
    _dmConversations,
  ),
  'dm-message': CliCommandSpec(
    '--dm-message <channel id> <message id> [--pages <n>]',
    "One DM message from the newest pages, with its edited and pinned flags.",
    _dmMessage,
  ),
  'dm-search': CliCommandSpec(
    '--dm-search <channel id> <query>',
    "Search one conversation's whole history on the server.",
    _dmSearch,
  ),
  'dm-edit': CliCommandSpec(
    '--dm-edit <channel id> <message id> <text>',
    'Edit one of your DM messages.',
    _dmEdit,
  ),
  'dm-pin': CliCommandSpec(
    '--dm-pin <channel id> <message id>',
    'Pin a DM message for everyone in the conversation.',
    _dmPin,
  ),
  'dm-forward': CliCommandSpec(
    '--dm-forward <channel id> <message id> <destination channel id> '
        '[--pages <n>]',
    'Forward a DM message (text, files and mentions) to a DM or channel.',
    _dmForward,
  ),
  'group-dm-create': CliCommandSpec(
    '--group-dm-create <user id> <user id> [<user id> ...]',
    'Create (or reuse) the group DM with these people and you; prints its '
        'channel id.',
    _groupDmCreate,
  ),
  'search-messages': CliCommandSpec(
    '--search-messages <query> [--page <n>]',
    'Search every channel and conversation in the workspace, newest first.',
    _searchMessages,
  ),
  'group-dm-messages': CliCommandSpec(
    '--group-dm-messages <channel id> [--page <n>]',
    "A page of a group DM's messages, newest first (the /group-dms route).",
    _groupDmMessages,
  ),
  'threads': CliCommandSpec(
    '--threads [--page <n>]',
    "One page of the workspace's Threads view.",
    _threads,
  ),
  'later-list': CliCommandSpec(
    '--later-list',
    'Messages saved for Later (stored on the server).',
    _laterList,
  ),
  'later-save': CliCommandSpec(
    '--later-save <channel id> <message id>',
    'Save a message for Later.',
    _laterSave,
  ),
  'later-remove': CliCommandSpec(
    '--later-remove <saved id>',
    'Remove a message from Later, by its id or the saved_id --later-list prints.',
    _laterRemove,
  ),
  'later-locate': CliCommandSpec(
    '--later-locate <saved id>',
    'Find a saved message in its conversation, as opening it in Later does.',
    _laterLocate,
  ),
  'inbox': CliCommandSpec(
    '--inbox [--limit <n>]',
    "Every workspace's conversations merged, newest first.",
    _inbox,
  ),
};

Future<Object?> _dmConversations(CliContext context) async {
  final page = context.args.intOption('page', 1);
  final search = context.args.options['search'];
  final recent = _boolOption(context, 'recent');
  final orgId = await context.orgId();
  final result = await cliApi(
    () => context.container
        .read(dmRepositoryProvider)
        .getConversations(
          orgId: orgId,
          page: page,
          recentDm: recent ?? false,
          search: search,
        ),
  );
  return {
    'org_id': orgId,
    'page': result.currentPage,
    'total_pages': result.totalPages,
    'total_items': result.totalItems,
    'has_more': result.hasMore,
    'dms': [for (final dm in result.conversations) CliJson.dm(dm)],
  };
}

Future<Object?> _dmMessage(CliContext context) async {
  final channelId = context.required(0, 'a DM channel id');
  final messageId = context.required(1, 'a message id');
  await context.orgId();
  final message = await _findDmMessage(context, channelId, messageId);
  return {'channel_id': channelId, 'message': _dmMessageDetail(message)};
}

Future<Object?> _groupDmCreate(CliContext context) async {
  final ids = context.args.positional;
  if (ids.length < 2) {
    throw const CliError(
      'Name at least two user ids.',
      exitCode: CliExit.usage,
    );
  }
  final orgId = await context.orgId();
  final channelId = await cliApi(
    () => context.container
        .read(dmRepositoryProvider)
        .createGroupDm(orgId: orgId, participantIds: ids),
  );
  return {'channel_id': channelId, 'participants': ids};
}

Future<Object?> _dmSearch(CliContext context) async {
  final channelId = context.required(0, 'a channel id');
  final query = context.required(1, 'a query');
  await context.orgId();
  final hits = await cliApi(
    () => context.container
        .read(dmRepositoryProvider)
        .searchMessages(channelId: channelId, query: query),
  );
  return {
    'channel_id': channelId,
    'query': query,
    'hits': [for (final hit in hits) _searchHit(hit)],
  };
}

Future<Object?> _dmEdit(CliContext context) async {
  final channelId = context.required(0, 'a DM channel id');
  final messageId = context.required(1, 'a message id');
  final text = context.required(2, 'the new text');
  await context.orgId();
  // As the chat does: the path takes the conversation, the body the thread.
  await cliApi(
    () => context.container
        .read(dmRepositoryProvider)
        .editMessage(channelId, content: text, threadId: messageId),
  );
  return {'channel_id': channelId, 'message_id': messageId, 'edited': true};
}

Future<Object?> _dmPin(CliContext context) async {
  final channelId = context.required(0, 'a DM channel id');
  final messageId = context.required(1, 'a message id');
  await context.orgId();
  await cliApi(
    () => context.container
        .read(dmRepositoryProvider)
        .pinMessage(threadId: messageId, channelId: channelId),
  );
  return {'channel_id': channelId, 'message_id': messageId, 'pinned': true};
}

Future<Object?> _dmForward(CliContext context) async {
  final channelId = context.required(0, 'a DM channel id');
  final messageId = context.required(1, 'a message id');
  final destinationId = context.required(2, 'a destination channel id');
  await context.orgId();
  // The forward dialog sends the message as loaded: its raw content, files
  // and mentions.
  final message = await _findDmMessage(context, channelId, messageId);
  await cliApi(
    () => context.container
        .read(dmRepositoryProvider)
        .forwardMessage(
          sourceChannelId: channelId,
          destinationId: destinationId,
          threadId: (message['thread_id'] ?? message['id']).toString(),
          content: message['content']?.toString() ?? '',
          media: message['media'] is List
              ? message['media'] as List<dynamic>
              : const [],
          mentions: message['mentions'] is List
              ? message['mentions'] as List<dynamic>
              : const [],
        ),
  );
  return {
    'channel_id': channelId,
    'message_id': messageId,
    'destination_id': destinationId,
    'forwarded': true,
  };
}

Future<Object?> _searchMessages(CliContext context) async {
  final text = context.required(0, 'a query');
  final page = context.args.intOption('page', 1);
  final orgId = await context.orgId();
  // The query the Search messages dialog sends for typed words, no filters.
  final query = buildMessageSearchQuery(
    text,
    MessageSearchFilters.none,
    now: DateTime.now(),
  );
  final result = await cliApi(
    () => context.container
        .read(messageSearchServiceProvider)
        .search(orgId: orgId, query: query, page: page),
  );
  return {
    'org_id': orgId,
    'query': query,
    'page': page,
    'has_more': result.hasMore,
    'results': [for (final r in result.results) _searchResult(r)],
  };
}

Future<Object?> _threads(CliContext context) async {
  final page = context.args.intOption('page', 1);
  final orgId = await context.orgId();
  final result = await cliApi(
    () => context.container
        .read(threadsRepositoryProvider)
        .load(orgId, page: page),
  );
  return {
    'org_id': orgId,
    'page': page,
    'has_more': result.hasMore,
    'unseen_count': result.unseenCount,
    'threads': [for (final t in result.threads) _thread(t)],
  };
}

Future<Object?> _laterList(CliContext context) async {
  final orgId = await context.orgId();
  final items = await cliApi(
    () => context.container.read(laterRepositoryProvider).load(orgId),
  );
  return {
    'org_id': orgId,
    'items': [for (final item in items) _laterItem(item)],
  };
}

Future<Object?> _laterSave(CliContext context) async {
  final channelId = context.required(0, 'a channel id');
  final messageId = context.required(1, 'a message id');
  final orgId = await context.orgId();
  await cliApi(
    () => context.container
        .read(laterRepositoryProvider)
        .save(orgId, channelId, messageId),
  );
  return {'channel_id': channelId, 'message_id': messageId, 'saved': true};
}

Future<Object?> _laterRemove(CliContext context) async {
  final id = context.required(0, 'a saved message id');
  final orgId = await context.orgId();
  final repository = context.container.read(laterRepositoryProvider);
  // Takes the message's id or the bookmark's own one, as the bookmark
  // button finds the bookmark from the message it sits on.
  final items = await cliApi(() => repository.load(orgId));
  final item = items.where((i) => i.id == id || i.savedId == id).firstOrNull;
  final savedId = item?.savedId ?? id;
  await cliApi(() => repository.remove(orgId, savedId));
  return {'id': item?.id ?? id, 'saved_id': savedId, 'removed': true};
}

Future<Object?> _laterLocate(CliContext context) async {
  final id = context.required(0, 'a saved message id');
  final orgId = await context.orgId();
  final repository = context.container.read(laterRepositoryProvider);
  final items = await cliApi(() => repository.load(orgId));
  final item = items.where((i) => i.id == id).firstOrNull;
  if (item == null) throw CliError('Nothing saved for Later with id $id.');
  // As the Later view does: a DM when the server says so or when the DM list
  // holds the conversation.
  final dms = await cliApi(() => context.container.read(dmListProvider.future));
  final isDm = item.isDm || dms.any((c) => c.channelId == item.channelId);
  final message = await cliApi(() => repository.locate(item, isDm: isDm));
  return {
    'id': id,
    'channel_id': item.channelId,
    'is_dm': isDm,
    'found': message != null,
    'message': message == null
        ? null
        : _dmMessageDetail(DmRepository.threadToMessage(message)),
  };
}

Future<Object?> _inbox(CliContext context) async {
  final limit = context.args.intOption('limit', 50);
  final workspaces = (await context.workspaces()).workspaces;
  final snapshot = await cliApi(
    () => context.container.read(inboxProvider.future),
  );
  return {
    'workspaces': workspaces.length,
    'failed_workspaces': snapshot.failedWorkspaces,
    'count': snapshot.items.length,
    'total_unread': snapshot.totalUnread,
    'items': [for (final item in snapshot.items.take(limit)) _inboxItem(item)],
  };
}

/// The DM message [messageId] (its id or thread id) from the newest
/// `--pages` pages (5 by default). Throws when it isn't there.
Future<Map<String, dynamic>> _findDmMessage(
  CliContext context,
  String channelId,
  String messageId,
) async {
  final pages = context.args.intOption('pages', 5);
  final repository = context.container.read(dmRepositoryProvider);
  for (var page = 1; page <= pages; page++) {
    final messages = await cliApi(
      () => repository.getMessages(channelId, page: page),
    );
    for (final message in messages) {
      if (message['id']?.toString() == messageId ||
          message['thread_id']?.toString() == messageId) {
        return message;
      }
    }
    if (messages.length < DmRepository.pageSize) break;
  }
  throw CliError(
    'No message $messageId in the newest $pages pages of $channelId.',
  );
}

bool? _boolOption(CliContext context, String name) {
  final raw = context.args.options[name];
  if (raw == null) return null;
  return switch (raw.toLowerCase()) {
    'true' => true,
    'false' => false,
    _ => throw CliError(
      '--$name must be true or false.',
      exitCode: CliExit.usage,
    ),
  };
}

Map<String, Object?> _dmMessageDetail(Map<String, dynamic> message) {
  final pinned = message['is_pinned'] ?? message['pinned'];
  return {
    'id': message['id'],
    'thread_id': message['thread_id'],
    'user_id': message['user_id'],
    'sender': message['username'],
    'text': message['content'],
    'created_at': message['created_at'],
    'edited': messageWasEdited(message),
    // Null when the server sends no pin flag.
    'pinned': pinned is bool ? pinned : null,
    'media_count': message['media'] is List
        ? (message['media'] as List).length
        : 0,
    // The fields the server sent, to see what a message carries.
    'keys': message.keys.toList()..sort(),
  };
}

Map<String, Object?> _searchHit(ConversationSearchHit hit) => {
  'message_id': hit.messageId,
  'thread_id': hit.threadId,
  'sender': hit.userName,
  'text': hit.text,
  'sent_at': hit.sentAt?.toUtc().toIso8601String(),
};

Map<String, Object?> _searchResult(SearchResultModel result) => {
  'id': result.id,
  'channel_id': result.channelId,
  'channel_name': result.channelName,
  'channel_type': result.channelType,
  'sender': result.senderName,
  'text': result.content,
  'created_at': result.createdAt?.toUtc().toIso8601String(),
};

Map<String, Object?> _thread(InboxThread thread) => {
  'id': thread.id,
  'channel_id': thread.channelId,
  'channel_name': thread.channelName,
  'message_count': thread.messages.length,
  'first_author': thread.messages.first.author,
  'first_text': thread.messages.first.content,
};

Map<String, Object?> _laterItem(LaterMessage item) => {
  'id': item.id,
  'saved_id': item.savedId,
  'channel_id': item.channelId,
  'channel_name': item.channelName,
  'sender': item.sender,
  'preview': item.preview,
  'is_dm': item.isDm,
};

Map<String, Object?> _inboxItem(InboxItem item) => {
  'workspace_id': item.workspaceId,
  'workspace_name': item.workspaceName,
  'channel_id': item.channelId,
  'participant_id': item.participantId,
  'title': item.title,
  'kind': item.kind.name,
  'unread_count': item.unreadCount,
  'preview': item.preview,
  'last_activity_at': item.lastActivityAt.toUtc().toIso8601String(),
};

Future<Object?> _groupDmMessages(CliContext context) async {
  final channelId = context.required(0, 'a group DM channel id');
  final page = context.args.intOption('page', 1);
  await context.orgId();
  final messages = await cliApi(
    () => context.container
        .read(dmRepositoryProvider)
        .getMessages(channelId, page: page, isGroup: true),
  );
  return {
    'channel_id': channelId,
    'page': page,
    'messages': [for (final m in messages) CliJson.dmMessage(m)],
  };
}
