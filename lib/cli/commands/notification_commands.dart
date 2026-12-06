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
        "raise a notification and why not. --open says which conversation "
        "is on screen, --focused that the window has the focus, --raw adds each "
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
/// - `new_message` in the selected workspace, or a channel message in another
///   one: [NotificationService.decide] says whether it notifies (`notify`) or
///   not (`suppressed`), with the reason.
/// - a direct message in another workspace: `ignored`, as the app ignores it.
/// - `unread_thread_change` in the selected workspace: `badge`.
/// - anything else: `ignored`, the desktop has no handler for it.
Future<Map<String, Object?>> describeRealtimeEvent(
  NotificationService service, {
  required String channel,
  required Map<String, dynamic> event,
  required String selectedOrgId,
  String openChannelId = '',
  bool windowFocused = false,
}) async {
  final orgId = channel.split('/').first;
  final type = event['notification_type']?.toString() ?? '';
  final rawData = event['data'];
  final data = rawData is Map<String, dynamic>
      ? rawData
      : const <String, dynamic>{};
  final channelId = (data['channel_id'] ?? data['channels_id'] ?? '')
      .toString();
  final direct = RealtimeNotificationsNotifier.isDirectMessageEvent(data);
  final inSelected = orgId == selectedOrgId;
  final described = <String, Object?>{
    'type': type,
    'section': event['section']?.toString() ?? '',
    'org_id': orgId,
    'channel_id': channelId,
    'sender_id': (data['user_id'] ?? '').toString(),
    'thread_id': (data['thread_id'] ?? data['id'] ?? '').toString(),
    'text': notificationPreview(
      (data['content'] ?? data['message'] ?? '').toString(),
    ),
    'kind': type == 'new_message' ? (direct ? 'dm' : 'channel') : 'other',
  };

  String action;
  String reason;
  if (type == 'new_message' && !(direct && !inSelected)) {
    final message = {...data, 'content': data['content'] ?? data['message']};
    final decision = await service.decide(
      message,
      isDirect: direct,
      channelId: channelId,
      orgId: orgId,
      conversationOpen:
          inSelected && channelId.isNotEmpty && channelId == openChannelId,
      windowFocused: windowFocused,
    );
    action = decision.show ? 'notify' : 'suppressed';
    reason = decision.reason.name;
  } else if (type == 'new_message') {
    action = 'ignored';
    reason = 'dmInOtherWorkspace';
  } else if (type == 'unread_thread_change' && inSelected) {
    action = 'badge';
    reason = 'unreadCount';
  } else {
    action = 'ignored';
    reason = 'notHandledByDesktop';
  }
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
