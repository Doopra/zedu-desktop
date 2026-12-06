import 'dart:async';

import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';

/// Shortens [text] for a notification banner: over 80 characters, it keeps the
/// first 77 and adds "...". It counts characters as people see them (grapheme
/// clusters), so an emoji or accented letter at the cut is never split.
String notificationPreview(String text) {
  // Messages from another client can carry HTML. Strip the markup and decode
  // entities *before* truncating, so the cut never lands inside a tag or an
  // escaped character and the banner shows what the sender wrote.
  final plain = _notificationPlainText(text);
  final characters = plain.characters;
  if (characters.length <= 80) return plain;
  return '${characters.take(77)}...';
}

/// Tags become a space so words on either side do not run together, entities
/// are decoded until decoding no longer changes the text, and the whitespace
/// that leaves behind is collapsed.
String _notificationPlainText(String raw) {
  if (raw.isEmpty) return '';
  var text = raw.replaceAll(RegExp(r'<[^>]*>'), ' ');
  const entities = {
    '&nbsp;': ' ',
    '&amp;': '&',
    '&lt;': '<',
    '&gt;': '>',
    '&quot;': '"',
    '&#39;': "'",
    '&apos;': "'",
  };
  for (var i = 0; i < 3; i++) {
    final before = text;
    entities.forEach((k, v) => text = text.replaceAll(k, v));
    if (text == before) break;
  }
  return text.replaceAll(RegExp(r'\s+'), ' ').trim();
}

final notificationServiceProvider = Provider<NotificationService>((ref) {
  final service = NotificationService(ref);
  ref.onDispose(service.dispose);
  return service;
});

/// The saved Settings > Notifications preferences for a workspace, by its id,
/// or null while loading or when they cannot be loaded. Refreshed when the
/// preferences are saved.
final desktopNotificationPreferencesProvider =
    FutureProvider.family<NotificationPreferences?, String>((ref, orgId) async {
      final result = await ref
          .watch(userProfileRepositoryProvider)
          .getNotificationPreferences(orgId: orgId.isEmpty ? null : orgId);
      return switch (result) {
        Success<NotificationPreferences>() => result.value,
        Failure<NotificationPreferences>() => null,
      };
    });

/// The ids of the channels muted on this device in a workspace, by its id;
/// empty when they cannot be loaded. Loaded once and refreshed when a
/// channel's notification choice is saved. The server sends a channel message
/// when any of the user's devices wants it, so the desktop applies its own
/// mute on top.
final mutedChannelIdsProvider = FutureProvider.family<Set<String>, String>((
  ref,
  orgId,
) async {
  if (orgId.isEmpty) return const {};
  try {
    return await ref
        .watch(channelNotificationServiceProvider)
        .loadMutedChannelIds(orgId);
  } catch (_) {
    return const {};
  }
});

/// The title and body of a channel message's desktop notification, worded
/// like the web's: "Acme - message from #general" and "Ada: hello".
({String title, String body}) channelNotificationText({
  required String workspaceName,
  required String channelName,
  required String senderName,
  required String preview,
}) {
  final workspace = workspaceName.trim();
  final channel = channelName.trim().isEmpty ? '' : '#${channelName.trim()}';
  final title = switch ((workspace.isEmpty, channel.isEmpty)) {
    (false, false) => '$workspace - message from $channel',
    (true, false) => 'Message from $channel',
    (false, true) => workspace,
    (true, true) => senderName,
  };
  return (title: title, body: '$senderName: $preview');
}

class NotificationService {
  final Ref _ref;
  final GoRouter? _router;
  final Future<void> Function()? _bringToFront;
  final Future<bool> Function()? _isFocused;
  final Map<String, DateTime> _lastNotificationTimes = {};
  final Map<String, _HeldBanner> _held = {};
  final Set<String> _seenReplyIds = {};

  /// The clock the rules read; tests move it.
  @visibleForTesting
  DateTime Function() now = DateTime.now;

  NotificationService(
    this._ref, [
    this._router,
    this._bringToFront,
    this._isFocused,
  ]);

  static Future<void> _defaultBringToFront() async {
    try {
      await windowManager.show();
      await windowManager.focus();
    } catch (_) {}
  }

  static Future<bool> _defaultIsFocused() async {
    try {
      return await windowManager.isFocused();
    } catch (_) {
      return false;
    }
  }

  Future<void> init() async {
    await localNotifier.setup(
      appName: 'Zedu',
      shortcutPolicy: ShortcutPolicy.requireCreate,
    );
  }

  /// Handles an incoming direct message and shows a desktop notification.
  ///
  /// [orgId] is the workspace it was sent in; null or empty means the
  /// selected one. A DM from another workspace names that workspace, and
  /// clicking it switches there first.
  ///
  /// When [forceShow] is `true` the focus-check and per-sender throttle are
  /// skipped so that test / manual notifications always fire.
  Future<void> handleIncomingMessage(
    Map<String, dynamic> message,
    String channelId,
    String senderName, {
    bool forceShow = false,
    String? orgId,
  }) async {
    final senderId = (message['user_id'] ?? message['userId']).toString();
    final where = _workspaceOf(orgId);

    Future<void> show(int more) async {
      final contentPreview = _previewOf(message);
      final notification = LocalNotification(
        title: where.inSelected
            ? 'New DM from $senderName'
            : 'New DM from $senderName in ${_workspaceName(where.orgId)}',
        body: _withMore(contentPreview, more),
      );
      notification.onClick = () => handleNotificationClick(
        channelId: channelId,
        senderName: senderName,
        senderId: senderId,
        contentPreview: contentPreview,
        orgId: where.inSelected ? null : where.orgId,
      );
      try {
        await notification.show();
      } catch (_) {}
    }

    if (forceShow) {
      // A forced banner (tests, manual checks) still honours these.
      final settings = _ref.read(notificationSettingsProvider);
      if (settings.isDndActive || settings.isMuted(senderId)) return;
      return show(0);
    }

    Future<void> attempt(int more) async {
      final selectedChannel = _ref.read(selectedDmProvider)?.channelId;
      final decision = await decide(
        message,
        isDirect: true,
        orgId: where.orgId,
        conversationOpen: where.inSelected && selectedChannel == channelId,
      );
      await _deliver(senderId, decision, show, attempt, more);
    }

    await attempt(0);
  }

  /// Shows a desktop notification for a message in a channel, with the same
  /// rules as a DM: never for your own messages, Do Not Disturb, mutes, the
  /// saved preferences, the channel being open in a focused window, and one
  /// banner per sender every 5 seconds. A channel muted on this device stays
  /// quiet, and with "Mentions" chosen in Settings > Notifications only
  /// messages that mention the user or @channel show. The title names the
  /// workspace and the channel, the body the sender. Clicking it opens the
  /// channel.
  ///
  /// [orgId] is the workspace the message was posted in; null or empty means
  /// the selected one.
  Future<void> handleIncomingChannelMessage(
    Map<String, dynamic> message, {
    required String channelId,
    required String channelName,
    required String senderName,
    String? orgId,
  }) async {
    final senderId = (message['user_id'] ?? message['userId'])?.toString();
    final where = _workspaceOf(orgId);

    Future<void> show(int more) async {
      final text = channelNotificationText(
        workspaceName: _workspaceName(where.orgId),
        channelName: channelName,
        senderName: senderName,
        preview: _previewOf(message),
      );
      final notification = LocalNotification(
        title: text.title,
        body: _withMore(text.body, more),
      );
      notification.onClick = () => handleChannelNotificationClick(
        channelId: channelId,
        channelName: channelName,
        orgId: where.inSelected ? null : where.orgId,
      );
      try {
        await notification.show();
      } catch (_) {}
    }

    Future<void> attempt(int more) async {
      final decision = await decide(
        message,
        isDirect: false,
        channelId: channelId,
        orgId: where.orgId,
        conversationOpen: where.inSelected && _channelOnScreen(channelId),
      );
      await _deliver(senderId, decision, show, attempt, more);
    }

    await attempt(0);
  }

  /// Shows a desktop notification for a reply in a thread the user started,
  /// replied in or was mentioned in. It counts as a mention, so it shows with
  /// "Mentions" chosen, and the other rules are the channel's (or the DM's,
  /// when [isDirect]). It doesn't show while that thread is open on screen.
  /// The server can send the same reply twice (as `thread_reply` and
  /// `thread_notification`); it shows once.
  Future<void> handleIncomingThreadReply(
    Map<String, dynamic> message, {
    required String channelId,
    required String channelName,
    required String threadId,
    required String senderName,
    bool isDirect = false,
    String? orgId,
  }) async {
    final messageId = (message['id'] ?? '').toString();
    if (messageId.isNotEmpty) {
      if (_seenReplyIds.contains(messageId)) return;
      _seenReplyIds.add(messageId);
      if (_seenReplyIds.length > 200) _seenReplyIds.remove(_seenReplyIds.first);
    }
    final senderId = (message['user_id'] ?? message['userId'])?.toString();
    final where = _workspaceOf(orgId);

    Future<void> show(int more) async {
      final workspace = where.inSelected ? '' : _workspaceName(where.orgId);
      final place = isDirect || channelName.trim().isEmpty
          ? 'a thread'
          : '#${channelName.trim()}';
      final notification = LocalNotification(
        title: workspace.isEmpty
            ? 'New reply in $place'
            : '$workspace - new reply in $place',
        body: _withMore('$senderName: ${_previewOf(message)}', more),
      );
      notification.onClick = isDirect
          ? () => handleNotificationClick(
              channelId: channelId,
              senderName: senderName,
              senderId: senderId ?? '',
              contentPreview: _previewOf(message),
              orgId: where.inSelected ? null : where.orgId,
            )
          : () => handleChannelNotificationClick(
              channelId: channelId,
              channelName: channelName,
              orgId: where.inSelected ? null : where.orgId,
            );
      try {
        await notification.show();
      } catch (_) {}
    }

    Future<void> attempt(int more) async {
      final openThread = _ref.read(openThreadProvider);
      final decision = await decide(
        message,
        isDirect: isDirect,
        channelId: isDirect ? null : channelId,
        orgId: where.orgId,
        threadReply: true,
        conversationOpen:
            where.inSelected &&
            openThread != null &&
            openThread.threadId == threadId &&
            _channelOnScreen(openThread.channelId),
      );
      await _deliver(senderId, decision, show, attempt, more);
    }

    await attempt(0);
  }

  /// Shows the banner when [decision] allows it. A message the throttle held
  /// back waits, with any others from the same sender, until the throttle
  /// ends; then the latest one is decided again and, if it shows, its banner
  /// says how many more there were. [more] is how many were held before it.
  Future<void> _deliver(
    String? senderId,
    NotificationDecision decision,
    Future<void> Function(int more) show,
    Future<void> Function(int more) retry,
    int more,
  ) async {
    if (decision.show) return show(more);
    if (decision.reason != NotificationReason.throttled || senderId == null) {
      return;
    }
    final held = _held.remove(senderId);
    held?.timer.cancel();
    final count = (held?.count ?? 0) + more + 1;
    final last = _lastNotificationTimes[senderId] ?? now();
    var wait = notificationThrottle - now().difference(last);
    if (wait < const Duration(milliseconds: 50)) {
      wait = const Duration(milliseconds: 50);
    }
    _held[senderId] = _HeldBanner(
      count,
      Timer(wait, () {
        final due = _held.remove(senderId);
        if (due != null) unawaited(retry(due.count - 1));
      }),
    );
  }

  /// How many messages from each sender are waiting for the throttle to end.
  int heldFrom(String senderId) => _held[senderId]?.count ?? 0;

  /// Cancels the banners still waiting for the throttle.
  void dispose() {
    for (final held in _held.values) {
      held.timer.cancel();
    }
    _held.clear();
  }

  static String _withMore(String body, int more) =>
      more <= 0 ? body : '$body (+$more more)';

  /// The workspace a message came from, and whether it is the selected one.
  ({String orgId, bool inSelected}) _workspaceOf(String? orgId) {
    final current = _ref.read(currentOrgIdProvider);
    final id = (orgId == null || orgId.isEmpty) ? current : orgId;
    return (orgId: id, inSelected: id == current);
  }

  /// Whether the channel is the conversation shown in the main view.
  bool _channelOnScreen(String channelId) {
    final active = _ref.read(activeChatProvider);
    return _ref.read(homeSidebarProvider) == HomeSidebarType.home &&
        active.type == ActiveChatType.channel &&
        active.channelId == channelId;
  }

  /// Decides whether [message] raises a desktop notification, from the app's
  /// state, with [decideNotification]. [conversationOpen] is whether its
  /// conversation is the one on screen; [orgId] its workspace (default: the
  /// selected one); [channelId] its channel, for a channel message. When it
  /// lets one through, the sender's time is recorded for the throttle.
  ///
  /// Public so the CLI (`--notify-watch`) decides exactly as the app does.
  Future<NotificationDecision> decide(
    Map<String, dynamic> message, {
    required bool isDirect,
    required bool conversationOpen,
    String? channelId,
    String? orgId,
    bool? windowFocused,
    bool threadReply = false,
  }) async {
    final senderId = (message['user_id'] ?? message['userId'])?.toString();
    final currentUserId = _ref.read(authNotifierProvider).user?.id ?? '';
    final workspaceId = (orgId == null || orgId.isEmpty)
        ? _ref.read(currentOrgIdProvider)
        : orgId;
    final settings = _ref.read(notificationSettingsProvider);
    final mentions = messageMentions(message, currentUserId);
    final channelMuted =
        !isDirect &&
        channelId != null &&
        (await _mutedChannelIds(workspaceId)).contains(channelId);
    // Built again after every await, so the throttle sees a notification
    // another message raised meanwhile.
    NotificationFacts factsNow({required bool focused}) => NotificationFacts(
      isDirect: isDirect,
      senderId: senderId ?? '',
      currentUserId: currentUserId,
      now: now(),
      mentionsUser: mentions.user,
      mentionsChannel: mentions.channel,
      threadReply: threadReply,
      doNotDisturb: settings.isDndActive,
      senderMuted: senderId != null && settings.isMuted(senderId),
      channelMuted: channelMuted,
      preferences: _ref
          .read(desktopNotificationPreferencesProvider(workspaceId))
          .value,
      status: _ref.read(authNotifierProvider).user?.status,
      windowFocused: focused,
      conversationOpen: conversationOpen,
      lastShownFromSender: senderId == null
          ? null
          : _lastNotificationTimes[senderId],
    );

    var facts = factsNow(focused: windowFocused ?? false);
    var decision = decideNotification(facts);
    // The window's focus is only asked for once the earlier rules let the
    // message through.
    if (windowFocused == null &&
        (decision.show || decision.reason == NotificationReason.throttled)) {
      final focused = await (_isFocused?.call() ?? _defaultIsFocused());
      facts = factsNow(focused: focused);
      decision = decideNotification(facts);
    }
    if (decision.show && senderId != null) {
      _lastNotificationTimes[senderId] = facts.now;
    }
    return decision;
  }

  Future<Set<String>> _mutedChannelIds(String orgId) async {
    try {
      return await _ref.read(mutedChannelIdsProvider(orgId).future);
    } catch (_) {
      return const {};
    }
  }

  String _workspaceName(String orgId) {
    for (final workspace in _ref.read(workspaceProvider).workspaces) {
      if (workspace.id == orgId) return workspace.name;
    }
    final selected = _ref.read(workspaceProvider).selectedWorkspace;
    return selected?.id == orgId ? selected!.name : '';
  }

  static String _previewOf(Map<String, dynamic> message) {
    final content = (message['content'] ?? '').toString();
    if (content.isNotEmpty) return notificationPreview(content);
    final media = message['media'];
    return media is List && media.isNotEmpty
        ? 'Sent an attachment'
        : 'New message';
  }

  /// Opens the channel a notification was about. [orgId] is its workspace
  /// when that is not the selected one: the app switches to it first, and
  /// stays where it is if the switch fails.
  Future<void> handleChannelNotificationClick({
    required String channelId,
    required String channelName,
    String? orgId,
  }) async {
    await (_bringToFront?.call() ?? _defaultBringToFront());
    if (!await _switchTo(orgId)) return;
    _ref.read(homeSidebarProvider.notifier).setType(HomeSidebarType.home);
    _ref
        .read(activeChatProvider.notifier)
        .selectChannel(channelName, channelId: channelId);
    _goHome();
  }

  /// Handles a user clicking on a desktop notification.
  ///
  /// Selects the DM conversation via [selectedDmProvider], switches the
  /// sidebar to [HomeSidebarType.dms], and navigates to [AppRouter.home]
  /// if not already on the home screen.
  Future<void> handleNotificationClick({
    required String channelId,
    required String senderName,
    required String senderId,
    required String contentPreview,
    String? orgId,
  }) async {
    await (_bringToFront?.call() ?? _defaultBringToFront());
    if (!await _switchTo(orgId)) return;

    _ref.read(homeSidebarProvider.notifier).setType(HomeSidebarType.dms);

    final conversations = _ref.read(dmListProvider).value ?? const [];
    DmConversation? conversation;
    for (final c in conversations) {
      if (c.channelId == channelId) {
        conversation = c;
        break;
      }
    }
    conversation ??= DmConversation(
      channelId: channelId,
      username: senderName,
      participantId: senderId,
      previewMessage: contentPreview,
      unreadCount: 0,
    );

    _ref.read(selectedDmProvider.notifier).select(conversation);
    _goHome();
  }

  /// Switches to workspace [orgId] when it is not the selected one. False
  /// when it can't, and the app stays where it is.
  Future<bool> _switchTo(String? orgId) async {
    if (orgId == null ||
        orgId.isEmpty ||
        orgId == _ref.read(currentOrgIdProvider)) {
      return true;
    }
    final workspaces = _ref.read(workspaceProvider).workspaces;
    final target = workspaces.where((w) => w.id == orgId).firstOrNull;
    if (target == null) return false;
    final error = await _ref
        .read(workspaceProvider.notifier)
        .switchWorkspace(target);
    return error == null && _ref.read(currentOrgIdProvider) == orgId;
  }

  void _goHome() {
    final router =
        _router ??
        (locator.isRegistered<GoRouter>()
            ? locator<GoRouter>()
            : AppRouter.router);

    try {
      final location = router.routerDelegate.currentConfiguration.uri;
      if (location.path != AppRouter.home) {
        router.go(AppRouter.home);
      }
    } catch (_) {
      router.go(AppRouter.home);
    }
  }
}

class _HeldBanner {
  _HeldBanner(this.count, this.timer);

  final int count;
  final Timer timer;
}
