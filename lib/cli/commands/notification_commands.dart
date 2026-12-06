import 'dart:async';
import 'dart:io';

import 'package:zedu/cli/cli.dart';
import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';

/// Notification commands: watch what the desktop would do with each realtime
/// event, and change the settings that decide it. The decision is the app's
/// own ([NotificationService.decide]); see docs/NOTIFICATIONS.md.
final Map<String, CliCommandSpec> notificationCliCommands = {
  'notify-watch': CliCommandSpec(
    '--notify-watch [--seconds n] [--open <channel id>] [--focused] [--raw]',
    "Listen to the realtime events the desktop gets, in every workspace, "
        "for n seconds (default 20), and say for each one whether it would "
        "raise a notification, group it into the sender's next one, or not, "
        "and why. --open says which conversation or thread is on screen, --focused that the window has the focus, --raw adds each "
        "event as it arrived. Prints "
        "'notify-watch: listening' to stderr once subscribed.",
    _notifyWatch,
  ),
  'notify-dnd': CliCommandSpec(
    '--notify-dnd <minutes|off>',
    'Turn Do Not Disturb on for some minutes, or off (this device).',
    _notifyDnd,
  ),
  'notify-mute-sender': CliCommandSpec(
    '--notify-mute-sender <user id> [--off]',
    'Mute a person on this device, or unmute them with --off.',
    _notifyMuteSender,
  ),
  'channel-notify': CliCommandSpec(
    '--channel-notify <channel id> [--level all|mentions|channels] '
        '[--muted true|false]',
    "A channel's notification choice for this device; with options, change "
        'it first.',
    _channelNotify,
  ),
};

Future<Object?> _notifyWatch(CliContext context) async {
  final user = await context.signedInUser();
  final workspaces = await context.workspaces();
  final selected = workspaces.selectedWorkspace?.id ?? '';
  if (selected.isEmpty) throw const CliError('This account has no workspace.');
  final seconds = int.tryParse(context.args.options['seconds'] ?? '20') ?? 20;
  final open = context.args.options['open'] ?? '';
  final focused = context.args.options.containsKey('focused');
  final raw = context.args.options.containsKey('raw');
  final container = context.container;

  // Load what the decision reads, as the running app has it loaded.
  final settings = container.read(notificationSettingsProvider.notifier);
  await settings.settled;
  final keepAlive = <ProviderSubscription<Object?>>[];
  for (final workspace in workspaces.workspaces) {
    keepAlive
      ..add(
        container.listen(
          desktopNotificationPreferencesProvider(workspace.id),
          (_, _) {},
        ),
      )
      ..add(container.listen(mutedChannelIdsProvider(workspace.id), (_, _) {}));
    await container.read(
      desktopNotificationPreferencesProvider(workspace.id).future,
    );
    await container.read(mutedChannelIdsProvider(workspace.id).future);
  }

  final transport = container.read(realtimeTransportProvider);
  final subscriptions = container.read(realtimeSubscriptionsProvider);
  if (transport == null || subscriptions == null) {
    throw const CliError('Realtime is off (mock data).');
  }
  final channels = {
    for (final workspace in workspaces.workspaces)
      if (workspace.id.isNotEmpty) '${workspace.id}/${user.id}',
  };
  final service = container.read(notificationServiceProvider);
  final events = <Map<String, Object?>>[];
  final seenReplyIds = <String>{};
  final pending = <Future<void>>[];
  final listener = subscriptions.publications.listen((publication) {
    pending.add(
      describeRealtimeEvent(
        service,
        channel: publication.channel,
        event: publication.data,
        selectedOrgId: selected,
        openChannelId: open,
        windowFocused: focused,
        seenReplyIds: seenReplyIds,
      ).then(
        (described) => events.add(
          raw ? {...described, 'raw': publication.data} : described,
        ),
      ),
    );
  });
  try {
    await subscriptions.sync(channels);
    if (!transport.isConnected) await transport.connect();
    stderr.writeln('notify-watch: listening on ${channels.length} channels');
    await Future<void>.delayed(Duration(seconds: seconds));
    await Future.wait(pending);
  } finally {
    await listener.cancel();
    await subscriptions.dispose();
    await transport.dispose();
    for (final subscription in keepAlive) {
      subscription.close();
    }
  }
  return {
    'user_id': user.id,
    'selected_org_id': selected,
    'channels': channels.toList(),
    'seconds': seconds,
    'open': open,
    'focused': focused,
    'events': events,
  };
}

/// What the desktop does with one realtime [event] that arrived on
/// [channel] (`{orgId}/{userId}`), mirroring [RealtimeNotificationsNotifier]:
/// - `new_message`, in any workspace: [NotificationService.decide] says
///   whether it notifies (`notify`), waits to be grouped with the sender's
///   next banner (`grouped`), or doesn't (`suppressed`), with the reason.
/// - `thread_reply` / `thread_notification`: the same, for the reply they
///   carry; a reply already seen in the other event is `duplicate`.
/// - `unread_thread_change` in the selected workspace: `badge`.
/// - anything else: `ignored`, the desktop has no handler for it.
///
/// [openChannelId] is the conversation or thread on screen. [seenReplyIds]
/// carries the replies already described across calls.
Future<Map<String, Object?>> describeRealtimeEvent(
  NotificationService service, {
  required String channel,
  required Map<String, dynamic> event,
  required String selectedOrgId,
  String openChannelId = '',
  bool windowFocused = false,
  Set<String>? seenReplyIds,
}) async {
  final orgId = channel.split('/').first;
  final type = event['notification_type']?.toString() ?? '';
  final rawData = event['data'];
  final data = rawData is Map<String, dynamic>
      ? rawData
      : const <String, dynamic>{};
  final inSelected = orgId == selectedOrgId;
  final reply = RealtimeNotificationsNotifier.threadReplyFromEvent(type, data);
  final direct =
      reply?.isDirect ??
      RealtimeNotificationsNotifier.isDirectMessageEvent(data);
  final source = reply?.message ?? data;
  final channelId =
      reply?.channelId ??
      (data['channel_id'] ?? data['channels_id'] ?? '').toString();
  final threadId =
      reply?.threadId ?? (data['thread_id'] ?? data['id'] ?? '').toString();
  final described = <String, Object?>{
    'type': type,
    'section': event['section']?.toString() ?? '',
    'org_id': orgId,
    'channel_id': channelId,
    'sender_id': (source['user_id'] ?? '').toString(),
    'thread_id': threadId,
    'text': notificationPreview(
      (source['content'] ?? source['message'] ?? '').toString(),
    ),
    'kind': switch (type) {
      'new_message' => direct ? 'dm' : 'channel',
      'thread_reply' || 'thread_notification' => 'thread',
      _ => 'other',
    },
  };

  Future<(String, String)> decide({required bool threadReply}) async {
    final message = {
      ...source,
      'content': source['content'] ?? source['message'],
    };
    final open =
        openChannelId.isNotEmpty &&
        inSelected &&
        (threadReply ? threadId : channelId) == openChannelId;
    final decision = await service.decide(
      message,
      isDirect: direct,
      channelId: direct ? null : channelId,
      orgId: orgId,
      threadReply: threadReply,
      conversationOpen: open,
      windowFocused: windowFocused,
    );
    final action = decision.show
        ? 'notify'
        : decision.reason == NotificationReason.throttled
        ? 'grouped'
        : 'suppressed';
    return (action, decision.reason.name);
  }

  final replyId = (reply?.message['id'] ?? '').toString();
  final duplicate =
      replyId.isNotEmpty && seenReplyIds != null && !seenReplyIds.add(replyId);
  final (String action, String reason) = switch (type) {
    'new_message' => await decide(threadReply: false),
    'thread_reply' ||
    'thread_notification' when reply == null => ('ignored', 'noNewReply'),
    'thread_reply' ||
    'thread_notification' when duplicate => ('ignored', 'duplicate'),
    'thread_reply' || 'thread_notification' => await decide(threadReply: true),
    'unread_thread_change' when inSelected => ('badge', 'unreadCount'),
    _ => ('ignored', 'notHandledByDesktop'),
  };
  return {...described, 'action': action, 'reason': reason};
}

Future<Object?> _notifyDnd(CliContext context) async {
  await context.signedInUser();
  final value = context.required(0, 'minutes or off');
  final notifier = context.container.read(
    notificationSettingsProvider.notifier,
  );
  await notifier.settled;
  if (value == 'off') {
    notifier.clearDndMode();
  } else {
    final minutes = int.tryParse(value);
    if (minutes == null || minutes <= 0) {
      throw const CliError(
        '--notify-dnd needs a number of minutes or off.',
        exitCode: CliExit.usage,
      );
    }
    notifier.setDndMode(Duration(minutes: minutes));
  }
  await notifier.settled;
  final state = context.container.read(notificationSettingsProvider);
  return {
    'dnd_active': state.isDndActive,
    'dnd_until': state.dndUntil?.toUtc().toIso8601String(),
  };
}

Future<Object?> _notifyMuteSender(CliContext context) async {
  await context.signedInUser();
  final userId = context.required(0, 'a user id');
  final off = context.args.options.containsKey('off');
  final notifier = context.container.read(
    notificationSettingsProvider.notifier,
  );
  await notifier.settled;
  if (off) {
    notifier.unmuteParticipant(userId);
  } else {
    notifier.muteParticipant(userId);
  }
  await notifier.settled;
  return {'user_id': userId, 'muted': notifier.isMuted(userId)};
}

Future<Object?> _channelNotify(CliContext context) async {
  await context.orgId();
  final channelId = context.required(0, 'a channel id');
  final service = context.container.read(channelNotificationServiceProvider);
  var preference = await cliApi(() => service.load(channelId));
  final level = context.args.options['level'];
  final muted = context.args.options['muted'];
  if (level != null || muted != null) {
    final parsedLevel = level == null
        ? null
        : ChannelNotificationLevel.values
              .where((l) => l.name == level)
              .firstOrNull;
    if (level != null && parsedLevel == null) {
      throw const CliError(
        '--level is all, mentions or channels.',
        exitCode: CliExit.usage,
      );
    }
    preference = preference.copyWith(
      level: parsedLevel,
      muted: muted == null ? null : muted == 'true',
    );
    await cliApi(() => service.save(channelId, preference));
    preference = await cliApi(() => service.load(channelId));
  }
  return {
    'channel_id': channelId,
    'level': preference.level.name,
    'muted': preference.muted,
  };
}
