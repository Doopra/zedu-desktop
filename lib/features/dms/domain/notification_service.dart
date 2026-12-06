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

  /// Reads the sender id from [message] (`user_id`, then `userId`).
  ///
  /// Returns `null` when neither key holds a non-blank value, so callers
  /// never treat a missing author as the literal string "null".
  static String? senderIdOf(Map<String, dynamic> message) {
    for (final key in const ['user_id', 'userId']) {
      final value = message[key];
      if (value == null) continue;
      final id = value.toString().trim();
      if (id.isNotEmpty) return id;
    }
    return null;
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
    final settings = _ref.read(notificationSettingsProvider);
    final authState = _ref.read(authNotifierProvider);
    final currentUserId = authState.user?.id ?? '';

    final rawSenderId = senderIdOf(message);
    // System, event and other id-less entries are not a DM from anyone.
    if (rawSenderId == null && !forceShow) return;
    final senderId = rawSenderId ?? '';

    // Never notify about our own messages (unless forced for testing).
    if (!forceShow && (senderId == currentUserId || senderId == 'me')) return;

    if (settings.isDndActive) return;
    if (settings.isMuted(senderId)) return;

    if (!forceShow) {
      final selectedChannel = _ref.read(selectedDmProvider)?.channelId;
      final allowed = await _passesGates(
        senderId: senderId,
        isOpen: selectedChannel == channelId,
      );
      if (!allowed) return;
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
    final senderId = senderIdOf(message);
    if (senderId == null) return;
    final currentUserId = _ref.read(authNotifierProvider).user?.id ?? '';
    if (senderId == currentUserId || senderId == 'me') return;
    if (_ref.read(notificationSettingsProvider).isDndActive) return;
    if (_ref.read(notificationSettingsProvider).isMuted(senderId)) return;

    final currentOrgId = _ref.read(currentOrgIdProvider);
    final messageOrgId = (orgId == null || orgId.isEmpty)
        ? currentOrgId
        : orgId;
    final inSelectedWorkspace = messageOrgId == currentOrgId;

    if (!channelNotificationAllowed(
      muted: (await _mutedChannelIds(messageOrgId)).contains(channelId),
      mode: _ref
          .read(desktopNotificationPreferencesProvider(messageOrgId))
          .value
          ?.mode,
      message: message,
      userId: currentUserId,
    )) {
      return;
    }

    final active = _ref.read(activeChatProvider);
    final isOpen =
        inSelectedWorkspace &&
        _ref.read(homeSidebarProvider) == HomeSidebarType.home &&
        active.type == ActiveChatType.channel &&
        active.channelId == channelId;
    if (!await _passesGates(
      senderId: senderId,
      isOpen: isOpen,
      orgId: messageOrgId,
    )) {
      return;
    }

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

  /// The preferences, focus and per-sender throttle checks shared by DM and
  /// channel notifications. [isOpen] is whether the conversation is the one
  /// on screen. Records the time when it lets a notification through.
  Future<bool> _passesGates({
    required String senderId,
    required bool isOpen,
    String? orgId,
  }) async {
    final allowed = desktopNotificationAllowed(
      preferences: _ref
          .read(
            desktopNotificationPreferencesProvider(
              orgId ?? _ref.read(currentOrgIdProvider),
            ),
          )
          .value,
      status: _ref.read(authNotifierProvider).user?.status,
      now: DateTime.now(),
    );
    if (!allowed) return false;

    final isFocused = await (_isFocused?.call() ?? _defaultIsFocused());
    if (isFocused && isOpen) return false;

    final now = DateTime.now();
    final lastTime = _lastNotificationTimes[senderId];
    if (lastTime != null && now.difference(lastTime).inSeconds < 5) {
      return false;
    }
    _lastNotificationTimes[senderId] = now;
    return true;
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
