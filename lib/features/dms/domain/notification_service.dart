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
  return NotificationService(ref);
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

  /// Handles an incoming message and shows a desktop notification.
  ///
  /// When [forceShow] is `true` the focus-check and per-sender throttle are
  /// skipped so that test / manual notifications always fire.
  Future<void> handleIncomingMessage(
    Map<String, dynamic> message,
    String channelId,
    String senderName, {
    bool forceShow = false,
  }) async {
    final senderId = (message['user_id'] ?? message['userId']).toString();

    if (!forceShow) {
      final selectedChannel = _ref.read(selectedDmProvider)?.channelId;
      final decision = await decide(
        message,
        isDirect: true,
        conversationOpen: selectedChannel == channelId,
      );
      if (!decision.show) return;
    } else {
      // A forced banner (tests, manual checks) still honours these.
      final settings = _ref.read(notificationSettingsProvider);
      if (settings.isDndActive || settings.isMuted(senderId)) return;
    }

    final contentPreview = _previewOf(message);

    final notification = LocalNotification(
      title: 'New DM from $senderName',
      body: contentPreview,
    );

    notification.onClick = () => handleNotificationClick(
      channelId: channelId,
      senderName: senderName,
      senderId: senderId,
      contentPreview: contentPreview,
    );

    try {
      await notification.show();
    } catch (_) {}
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
    final currentOrgId = _ref.read(currentOrgIdProvider);
    final messageOrgId = (orgId == null || orgId.isEmpty)
        ? currentOrgId
        : orgId;
    final inSelectedWorkspace = messageOrgId == currentOrgId;

    final active = _ref.read(activeChatProvider);
    final isOpen =
        inSelectedWorkspace &&
        _ref.read(homeSidebarProvider) == HomeSidebarType.home &&
        active.type == ActiveChatType.channel &&
        active.channelId == channelId;
    final decision = await decide(
      message,
      isDirect: false,
      channelId: channelId,
      orgId: messageOrgId,
      conversationOpen: isOpen,
    );
    if (!decision.show) return;

    final text = channelNotificationText(
      workspaceName: _workspaceName(messageOrgId),
      channelName: channelName,
      senderName: senderName,
      preview: _previewOf(message),
    );
    final notification = LocalNotification(title: text.title, body: text.body);
    notification.onClick = () => handleChannelNotificationClick(
      channelId: channelId,
      channelName: channelName,
      orgId: inSelectedWorkspace ? null : messageOrgId,
    );

    try {
      await notification.show();
    } catch (_) {}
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
      now: DateTime.now(),
      mentionsUser: mentions.user,
      mentionsChannel: mentions.channel,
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
    if (orgId != null &&
        orgId.isNotEmpty &&
        orgId != _ref.read(currentOrgIdProvider)) {
      final workspaces = _ref.read(workspaceProvider).workspaces;
      final target = workspaces.where((w) => w.id == orgId).firstOrNull;
      if (target == null) return;
      final error = await _ref
          .read(workspaceProvider.notifier)
          .switchWorkspace(target);
      if (error != null || _ref.read(currentOrgIdProvider) != orgId) return;
    }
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
  }) async {
    await (_bringToFront?.call() ?? _defaultBringToFront());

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
