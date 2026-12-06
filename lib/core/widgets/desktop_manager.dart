import 'package:zedu/core/core.dart';
import 'package:zedu/features/dms/domain/notification_service.dart';
import 'package:zedu/features/dms/presentation/providers/notification_settings_provider.dart';

/// Tray menu keys.
const trayShowWindowKey = 'show_window';
const trayExitKey = 'exit_app';
const trayPauseNotificationsKey = 'pause_notifications';
const trayResumeNotificationsKey = 'resume_notifications';

/// How long "Pause notifications for 1 hour" pauses them for.
const trayPauseDuration = Duration(hours: 1);

/// The tray menu: Show, a Pause or Resume item for notifications, and Exit.
/// [paused] says whether notifications are paused right now (the same pause
/// the user menu sets), so the menu offers Resume instead of Pause.
Menu buildTrayMenu({required bool paused}) {
  return Menu(
    items: [
      MenuItem(key: trayShowWindowKey, label: 'Show Zedu'),
      MenuItem.separator(),
      paused
          ? MenuItem(
              key: trayResumeNotificationsKey,
              label: 'Resume notifications',
            )
          : MenuItem(
              key: trayPauseNotificationsKey,
              label: 'Pause notifications for 1 hour',
            ),
      MenuItem.separator(),
      MenuItem(key: trayExitKey, label: 'Exit'),
    ],
  );
}

/// Pauses or resumes notifications for the tray item with [key], through the
/// same settings the user menu uses. Returns whether [key] was one of them.
bool applyTrayNotificationAction(
  String? key,
  NotificationSettingsNotifier notifier,
) {
  switch (key) {
    case trayPauseNotificationsKey:
      notifier.setDndMode(trayPauseDuration);
      return true;
    case trayResumeNotificationsKey:
      notifier.clearDndMode();
      return true;
  }
  return false;
}

/// Whether the app runs as a desktop app, where [DesktopManager] is mounted.
bool get isDesktopApp =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.macOS ||
        defaultTargetPlatform == TargetPlatform.linux);

/// The tray icon, as a bundled asset: the tray plugin looks icons up in the
/// app's assets. Windows needs an .ico; macOS and Linux take a PNG.
String trayIconAsset(TargetPlatform platform) =>
    platform == TargetPlatform.windows
    ? 'assets/pngs/tray_icon.ico'
    : 'assets/pngs/zedu_logo.png';

/// Keeps the desktop app running in the tray: closing the window hides it,
/// the tray icon and menu bring it back or quit, and desktop notifications are
/// set up.
class DesktopManager extends ConsumerStatefulWidget {
  final Widget child;

  const DesktopManager({super.key, required this.child});

  @override
  ConsumerState<DesktopManager> createState() => _DesktopManagerState();
}

class _DesktopManagerState extends ConsumerState<DesktopManager>
    with WindowListener, TrayListener {
  final _closeNotice = TrayCloseNotice();

  /// Whether a tray icon was put up, so the first-close notice only points at
  /// an icon that is there.
  bool _trayIconShown = false;

  @override
  void initState() {
    super.initState();
    windowManager.addListener(this);
    trayManager.addListener(this);
    // The pause can start or end anywhere (user menu, this menu, running
    // out), so the tray menu follows the setting.
    ref.listenManual(
      notificationSettingsProvider.select((settings) => settings.isDndActive),
      (_, _) => _updateTrayMenu(),
    );
    _initDesktop();
  }

  @override
  void dispose() {
    windowManager.removeListener(this);
    trayManager.removeListener(this);
    super.dispose();
  }

  Future<void> _initDesktop() async {
    // Make sure window doesn't close completely when clicking X
    try {
      await windowManager.setPreventClose(true);
    } catch (e) {
      debugPrint('Failed to setPreventClose: $e');
    }

    try {
      await trayManager.setIcon(trayIconAsset(defaultTargetPlatform));
      _trayIconShown = true;

      await trayManager.setContextMenu(
        buildTrayMenu(
          paused: ref.read(notificationSettingsProvider).isDndActive,
        ),
      );
    } catch (e) {
      debugPrint('Tray manager init failed: $e');
    }

    try {
      await ref.read(notificationServiceProvider).init();
    } catch (e) {
      debugPrint('Local notifier setup failed: $e');
    }
  }

  Future<void> _updateTrayMenu() async {
    try {
      await trayManager.setContextMenu(
        buildTrayMenu(
          paused: ref.read(notificationSettingsProvider).isDndActive,
        ),
      );
    } catch (e) {
      debugPrint('Tray menu update failed: $e');
    }
  }

  @override
  void onWindowClose() async {
    await windowManager.hide();
    await _closeNotice.showIfFirstClose(
      trayIconShown: _trayIconShown,
      platform: defaultTargetPlatform,
    );
  }

  @override
  void onTrayIconMouseDown() async {
    await windowManager.show();
    await windowManager.focus();
  }

  // Windows and Linux don't open the tray menu on their own; without this the
  // menu (and its Exit item) is unreachable once X hides the window.
  @override
  void onTrayIconRightMouseDown() {
    trayManager.popUpContextMenu();
  }

  @override
  void onTrayMenuItemClick(MenuItem menuItem) async {
    if (menuItem.key == trayShowWindowKey) {
      await windowManager.show();
      await windowManager.focus();
    } else if (menuItem.key == trayExitKey) {
      // Closing is prevented so X can hide to the tray; Exit must really quit.
      await windowManager.setPreventClose(false);
      await windowManager.destroy();
    } else {
      applyTrayNotificationAction(
        menuItem.key,
        ref.read(notificationSettingsProvider.notifier),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return widget.child;
  }
}
