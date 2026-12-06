import 'dart:async';
import 'dart:io';

import 'package:zedu/cli/cli.dart';
import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';

/// What a command runs with: the parsed arguments, a provider container
/// holding the same providers the app uses, and where to write.
class CliContext {
  CliContext({required this.args, required this.container, required this.out});

  final CliArgs args;
  final ProviderContainer container;
  final CliOutput out;

  /// How long a command waits for the session, workspaces or a list to load.
  Duration timeout = const Duration(seconds: 30);

  /// Waits until the stored session has been checked, and returns it.
  Future<AuthState> session() => _waitFor(
    authNotifierProvider,
    (state) => state.status != AuthStatus.unknown && !state.isLoading,
    'the session check',
  );

  /// The signed-in user. Throws a [CliError] when nobody is signed in.
  Future<User> signedInUser() async {
    final state = await session();
    final user = state.user;
    if (state.status == AuthStatus.authenticated && user != null) return user;
    if (state.sessionRestoreFailed) {
      throw CliError(
        'Could not check the saved session: ${state.error ?? 'no answer'}.',
      );
    }
    throw const CliError(
      'Not signed in. Run --cli --login --credentials-file <file> first.',
      exitCode: CliExit.notSignedIn,
    );
  }

  /// The loaded workspaces, with the one named by `--org` selected (switching
  /// to it on the server as the app's workspace switcher does).
  Future<WorkspaceState> workspaces() async {
    await signedInUser();
    var state = await _waitFor<WorkspaceState>(
      workspaceProvider,
      (s) => !s.isLoading,
      'the workspaces',
    );
    if (state.workspaces.isEmpty && state.errorMessage != null) {
      throw CliError(state.errorMessage!);
    }
    final orgId = args.options['org'];
    if (orgId != null && state.selectedWorkspace?.id != orgId) {
      final target = state.workspaces.where((w) => w.id == orgId).firstOrNull;
      if (target == null) {
        throw CliError('No workspace with id $orgId.', exitCode: CliExit.usage);
      }
      final error = await container
          .read(workspaceProvider.notifier)
          .switchWorkspace(target);
      if (error != null) throw CliError(error);
      state = container.read(workspaceProvider);
    }
    return state;
  }

  /// The selected workspace's id. Throws when there is none.
  Future<String> orgId() async {
    final selected = (await workspaces()).selectedWorkspace;
    if (selected == null) {
      throw const CliError('This account has no workspace.');
    }
    return selected.id;
  }

  /// The [index]th positional value. Throws a usage error naming [what] when
  /// it is missing.
  String required(int index, String what) {
    final value = args.at(index);
    if (value == null || value.trim().isEmpty) {
      throw CliError('--${args.command} needs $what.', exitCode: CliExit.usage);
    }
    return value;
  }

  Future<T> _waitFor<T>(
    ProviderListenable<T> provider,
    bool Function(T) ready,
    String what,
  ) async {
    final done = Completer<T>();
    final subscription = container.listen<T>(provider, (_, next) {
      if (ready(next) && !done.isCompleted) done.complete(next);
    }, fireImmediately: true);
    try {
      return await done.future.timeout(
        timeout,
        onTimeout: () => throw CliError('Timed out waiting for $what.'),
      );
    } finally {
      subscription.close();
    }
  }
}

typedef CliCommand = Future<Object?> Function(CliContext context);

/// One `--cli` command: its name, how to call it and what it does.
class CliCommandSpec {
  const CliCommandSpec(this.usage, this.summary, this.run);

  final String usage;
  final String summary;
  final CliCommand run;
}

/// Every `--cli` command. Each goes through the same providers and
/// repositories the app's screens use.
final Map<String, CliCommandSpec> cliCommands = {
  'help': CliCommandSpec('--help', 'List the commands.', _help),
  'shell': CliCommandSpec(
    '--shell [--input <file>] [--out <file>] [--session <name>]',
    'Keep running: read commands one per line (from stdin, or lines added to '
        '--input), receive notifications through realtime as the app does, '
        'and print every result, banner and suppressed notification as a '
        'JSON line. Type help inside it.',
    _shell,
  ),
  'auth-status': CliCommandSpec(
    '--auth-status',
    'Whether a session is stored and whose it is.',
    _authStatus,
  ),
  'login': CliCommandSpec(
    '--login --credentials-file <file>',
    'Sign in with EMAIL= and PASSWORD= from the file, and keep the session.',
    _login,
  ),
  'logout': CliCommandSpec(
    '--logout',
    'Sign out and forget the stored session.',
    _logout,
  ),
  'workspaces': CliCommandSpec(
    '--workspaces [--refresh]',
    'The workspaces, and which one is selected. --refresh loads the list '
        'again, e.g. after joining one.',
    _workspaces,
  ),
  'workspace-create': CliCommandSpec(
    '--workspace-create <name> [--type <type>] [--country <country>]',
    'Create a workspace, as Create organization does, and switch to it.',
    _workspaceCreate,
  ),
  'channels': CliCommandSpec(
    '--channels [--org <id>]',
    "The workspace's channels.",
    _channels,
  ),
  'channel-messages': CliCommandSpec(
    '--channel-messages <channel id> [--page <n>]',
    "A page of a channel's messages, newest first.",
    _channelMessages,
  ),
  'dms': CliCommandSpec(
    '--dms [--org <id>]',
    'The direct-message list, as the sidebar shows it.',
    _dms,
  ),
  'dm-open': CliCommandSpec(
    '--dm-open <participant id>',
    'Open (or start) the DM with someone; prints its channel id.',
    _dmOpen,
  ),
  'dm-messages': CliCommandSpec(
    '--dm-messages <channel id> [--page <n>]',
    "A page of a DM's messages, newest first.",
    _dmMessages,
  ),
  'send-dm': CliCommandSpec(
    '--send-dm <channel id> <text>',
    'Send a message to a DM. @username in the text mentions that person, '
        'as the composer does.',
    _sendDm,
  ),
  'send-channel': CliCommandSpec(
    '--send-channel <channel id> <text>',
    'Post a message in a channel. @username and @channel in the text '
        'mention, as the composer does.',
    _sendChannel,
  ),
  'delete-dm': CliCommandSpec(
    '--delete-dm <channel id> <message id>',
    'Delete one of your DM messages.',
    _deleteDm,
  ),
  'db-status': CliCommandSpec(
    '--db-status',
    "Where the local message store is, its size, and what it holds.",
    _dbStatus,
  ),
  'sync-dm': CliCommandSpec(
    '--sync-dm <channel id> [--pages <n>]',
    "Fetch a DM's newest pages into the local message store.",
    _syncDm,
  ),
  'sync-channel': CliCommandSpec(
    '--sync-channel <channel id> [--pages <n>]',
    "Fetch a channel's newest pages into the local message store.",
    _syncChannel,
  ),
  'cached-messages': CliCommandSpec(
    '--cached-messages <channel id> [--limit <n>]',
    'Messages from the local message store only, newest first.',
    _cachedMessages,
  ),
  ...channelCliCommands,
  ...conversationCliCommands,
  ...filesCliCommands,
  ...accountCliCommands,
  ...notificationCliCommands,
};

Future<Object?> _help(CliContext context) async => {
  'usage':
      'zedu.exe --cli <command> [values] [--org <id>] [--out <file>] '
      '[--verbose]',
  'commands': [
    for (final spec in cliCommands.values)
      {'usage': spec.usage, 'summary': spec.summary},
  ],
  'exit_codes': {
    '0': 'ok',
    '1': 'the command failed',
    '2': 'wrong command line',
    '3': 'not signed in',
  },
};

Future<Object?> _shell(CliContext context) => CliShell(context).run();

Future<Object?> _authStatus(CliContext context) async {
  final state = await context.session();
  final user = state.user;
  return {
    'signed_in': state.status == AuthStatus.authenticated,
    'user': user == null ? null : CliJson.user(user),
    if (state.sessionRestoreFailed) 'error': state.error,
  };
}

Future<Object?> _login(CliContext context) async {
  final file = context.args.options['credentials-file'];
  if (file == null || file.isEmpty) {
    throw const CliError(
      '--login needs --credentials-file <file> with EMAIL= and PASSWORD=.',
      exitCode: CliExit.usage,
    );
  }
  final credentials = await readCredentialsFile(file);
  final email = credentials['EMAIL'];
  final password = credentials['PASSWORD'];
  if (email == null || email.isEmpty || password == null || password.isEmpty) {
    throw CliError(
      '$file must set EMAIL= and PASSWORD=.',
      exitCode: CliExit.usage,
    );
  }
  await context.session();
  final notifier = context.container.read(authNotifierProvider.notifier);
  await notifier.login(email: email, password: password);
  final state = context.container.read(authNotifierProvider);
  final user = state.user;
  if (state.status != AuthStatus.authenticated || user == null) {
    throw CliError(state.error ?? 'Sign-in failed.');
  }
  return {'signed_in': true, 'user': CliJson.user(user)};
}

Future<Object?> _logout(CliContext context) async {
  final state = await context.session();
  if (state.status == AuthStatus.authenticated) {
    await context.container.read(authNotifierProvider.notifier).logout();
  } else {
    // A token the server no longer accepts is still forgotten.
    await locator<SecureStorageService>().deleteAccessToken();
  }
  return {'signed_in': false};
}

Future<Object?> _workspaces(CliContext context) async {
  if (context.args.options.containsKey('refresh')) {
    await context.signedInUser();
    await context.container.read(workspaceProvider.notifier).fetchWorkspaces();
  }
  final state = await context.workspaces();
  return {
    'selected': state.selectedWorkspace?.id,
    'workspaces': [for (final w in state.workspaces) CliJson.workspace(w)],
  };
}

Future<Object?> _workspaceCreate(CliContext context) async {
  final name = context.required(0, 'a name');
  await context.workspaces();
  final notifier = context.container.read(userProfileNotifierProvider.notifier);
  await notifier.createOrganization(
    name: name,
    type: context.args.options['type'] ?? 'company',
    country: context.args.options['country'] ?? 'Nigeria',
  );
  final state = context.container.read(userProfileNotifierProvider);
  final created = state.organization;
  if (state.error != null || created == null) {
    throw CliError(state.error ?? 'The workspace was not created.');
  }
  final workspace = context.container
      .read(workspaceProvider)
      .workspaces
      .where((w) => w.id == created.id)
      .firstOrNull;
  // The list shows it selected at once; this also moves the session to it.
  if (workspace != null) {
    final error = await context.container
        .read(workspaceProvider.notifier)
        .switchWorkspace(workspace);
    if (error != null) throw CliError(error);
  }
  return {
    'org_id': created.id,
    'name': created.name,
    'selected': context.container.read(currentOrgIdProvider),
  };
}

Future<Object?> _channels(CliContext context) async {
  final orgId = await context.orgId();
  final channels = await context.container.read(channelProvider.future);
  return {
    'org_id': orgId,
    'channels': [for (final c in channels) CliJson.channel(c)],
  };
}

Future<Object?> _channelMessages(CliContext context) async {
  final channelId = context.required(0, 'a channel id');
  final page = context.args.intOption('page', 1);
  await context.orgId();
  final result = await context.container
      .read(channelRepositoryProvider)
      .fetchChannelMessages(channelId, page: page);
  switch (result) {
    case Success(:final value):
      return {
        'channel_id': channelId,
        'page': page,
        'has_more': value.hasMore,
        'messages': [for (final m in value.messages) CliJson.channelMessage(m)],
      };
    case Failure(:final error):
      throw CliError(error.friendlyMessage);
  }
}

Future<Object?> _dms(CliContext context) async {
  final orgId = await context.orgId();
  final dms = await context.container.read(dmListProvider.future);
  return {
    'org_id': orgId,
    'dms': [for (final dm in dms) CliJson.dm(dm)],
  };
}

Future<Object?> _dmOpen(CliContext context) async {
  final participantId = context.required(0, 'a participant id');
  final orgId = await context.orgId();
  final opened = await cliApi(
    () => context.container
        .read(dmRepositoryProvider)
        .openConversation(orgId: orgId, participantId: participantId),
  );
  return {
    'channel_id': opened.channelId,
    'participant_id': opened.participantId,
  };
}

Future<Object?> _dmMessages(CliContext context) async {
  final channelId = context.required(0, 'a DM channel id');
  final page = context.args.intOption('page', 1);
  await context.orgId();
  final messages = await cliApi(
    () => context.container
        .read(dmRepositoryProvider)
        .getMessages(channelId, page: page),
  );
  return {
    'channel_id': channelId,
    'page': page,
    'messages': [for (final m in messages) CliJson.dmMessage(m)],
  };
}

Future<Object?> _sendDm(CliContext context) => _send(context, isChannel: false);

Future<Object?> _sendChannel(CliContext context) =>
    _send(context, isChannel: true);

Future<Object?> _send(CliContext context, {required bool isChannel}) async {
  final channelId = context.required(0, 'a channel id');
  final text = context.required(1, 'the message text');
  await context.orgId();
  final mentions = await cliMentionsIn(
    context,
    channelId,
    text,
    isChannel: isChannel,
  );
  final threadId = await cliApi(
    () => context.container
        .read(dmRepositoryProvider)
        .sendMessage(channelId, text, isChannel: isChannel, mentions: mentions),
  );
  return {
    'channel_id': channelId,
    'thread_id': threadId,
    'sent': true,
    'mentions': mentions ?? const [],
  };
}

/// The mentions [text] carries, worked out as the composer does: each
/// `@username` of someone in the conversation (the channel's members, or
/// the DM's participants), and `@channel` in a channel.
Future<List<Map<String, String>>?> cliMentionsIn(
  CliContext context,
  String channelId,
  String text, {
  required bool isChannel,
}) async {
  if (!text.contains('@')) return null;
  List<DmParticipant> participants;
  if (isChannel) {
    participants = await context.container.read(
      channelMembersProvider(channelId).future,
    );
  } else {
    final conversations = await context.container.read(dmListProvider.future);
    participants =
        conversations
            .where((c) => c.channelId == channelId)
            .firstOrNull
            ?.participants ??
        const [];
  }
  return composerMentionsIn(
    text,
    participants: participants,
    isChannel: isChannel,
  );
}

Future<Object?> _deleteDm(CliContext context) async {
  final channelId = context.required(0, 'a DM channel id');
  final messageId = context.required(1, 'a message id');
  await context.orgId();
  await cliApi(
    () => context.container
        .read(dmRepositoryProvider)
        .deleteMessage(threadId: messageId, channelId: channelId),
  );
  return {'channel_id': channelId, 'message_id': messageId, 'deleted': true};
}

/// The signed-in user's message store. Throws when there is none.
Future<MessageCache> _cache(CliContext context) async {
  await context.signedInUser();
  final cache = context.container.read(messageCacheProvider);
  if (cache == null) {
    throw const CliError('The local message store could not be opened.');
  }
  return cache;
}

Future<Object?> _dbStatus(CliContext context) async {
  final cache = await _cache(context);
  final path = cache.store.path;
  var bytes = 0;
  if (path != null) {
    for (final suffix in const ['', '-wal']) {
      final file = File('$path$suffix');
      if (file.existsSync()) bytes += file.lengthSync();
    }
  }
  final conversations = cache.store.conversations();
  return {
    'path': path,
    'bytes': bytes,
    'messages': cache.store.messageCount,
    'conversations': [
      for (final c in conversations)
        {
          // Stored as `dm:<id>` or `channel:<id>`.
          'id': c.conversationId.substring(c.kind.length + 1),
          'kind': c.kind,
          'messages': c.messageCount,
          'pages_stored': c.pagesStored,
          'has_older': c.hasOlder,
          'synced_at': c.syncedAt?.toUtc().toIso8601String(),
        },
    ],
  };
}

Future<Object?> _syncDm(CliContext context) => _sync(context, isChannel: false);

Future<Object?> _syncChannel(CliContext context) =>
    _sync(context, isChannel: true);

Future<Object?> _sync(CliContext context, {required bool isChannel}) async {
  final channelId = context.required(0, 'a channel id');
  final pages = context.args.intOption('pages', 1);
  await _cache(context);
  await context.orgId();
  final sync = context.container.read(messageSyncServiceProvider)!;
  final result = await cliApi(
    () => isChannel
        ? sync.syncChannel(channelId, pages: pages)
        : sync.syncDm(channelId, pages: pages),
  );
  return {
    'channel_id': channelId,
    'pages': result.pages,
    'fetched': result.fetched,
    'stored': result.stored,
    'has_older': result.hasOlder,
  };
}

Future<Object?> _cachedMessages(CliContext context) async {
  final channelId = context.required(0, 'a channel id');
  final limit = context.args.intOption('limit', 50);
  final cache = await _cache(context);
  final channel = cache.channelConversation(channelId);
  final stored = channel ?? cache.dmConversation(channelId);
  final isChannel = channel != null;
  return {
    'channel_id': channelId,
    'kind': stored?.kind,
    'source': 'store',
    'messages': isChannel
        ? [
            for (final m in cache.channelMessages(channelId, limit: limit))
              CliJson.channelMessage(m),
          ]
        : [
            for (final m in cache.dmMessages(channelId, limit: limit))
              CliJson.dmMessage(m),
          ],
  };
}

/// Runs a repository call that throws on failure, turning the error into a
/// [CliError] with the message the app would show.
Future<T> cliApi<T>(Future<T> Function() call) async {
  try {
    return await call();
  } on CliError {
    rethrow;
  } catch (error) {
    throw CliError(_describe(error));
  }
}

/// The value of a repository [Result], or a [CliError] with the message the
/// app would show for its failure.
Future<T> cliResult<T>(Future<Result<T>> call) async {
  final result = await cliApi(() => call);
  return switch (result) {
    Success(:final value) => value,
    Failure(:final error) => throw CliError(error.friendlyMessage),
  };
}

String _describe(Object error) {
  if (error is DioException) {
    final status = error.response?.statusCode;
    final path = error.requestOptions.path;
    return 'Request to $path failed'
        '${status == null ? '' : ' with HTTP $status'}: '
        '${error.message ?? error.type.name}';
  }
  return error.toString();
}

/// Reads `KEY=value` lines from [path]. Values are never printed.
Future<Map<String, String>> readCredentialsFile(String path) async {
  final file = File(path);
  if (!await file.exists()) {
    throw CliError('No file at $path.', exitCode: CliExit.usage);
  }
  final values = <String, String>{};
  for (final line in await file.readAsLines()) {
    final trimmed = line.trim();
    if (trimmed.isEmpty || trimmed.startsWith('#')) continue;
    final equals = trimmed.indexOf('=');
    if (equals <= 0) continue;
    var value = trimmed.substring(equals + 1).trim();
    if (value.length >= 2 &&
        (value.startsWith('"') && value.endsWith('"') ||
            value.startsWith("'") && value.endsWith("'"))) {
      value = value.substring(1, value.length - 1);
    }
    values[trimmed.substring(0, equals).trim()] = value;
  }
  return values;
}
