import 'dart:io' show exit;

import 'package:zedu/core/core.dart';
import 'package:zedu/app/app.dart';
import 'package:zedu/core/window/window_startup.dart';

Future<void> main() async {
  StartupLog.begin();
  WidgetsFlutterBinding.ensureInitialized();
  installGlobalErrorHandlers();
  await StartupLog.run('Window manager', windowManager.ensureInitialized);

  // A second launch must focus the running window, not open another one.
  final singleInstance = SingleInstance(
    onSecondLaunch: () async {
      try {
        if (await windowManager.isMinimized()) {
          await windowManager.restore();
        }
        await windowManager.show();
        await windowManager.focus();
      } catch (error) {
        debugPrint('Failed to focus the running window: $error');
      }
    },
  );
  final isPrimary = await StartupLog.run(
    'Single-instance check',
    singleInstance.ensurePrimary,
  );
  if (!isPrimary) {
    StartupLog.step('Another Zedu window is already running; exiting');
    exit(0);
  }

  await StartupLog.run('Load .env', loadAppEnv);
  setupLocator();
  final config = locator<AppConfig>();
  StartupLog.step(
    'Config: api ${config.apiBaseUrl}, realtime ${config.connectUrl}, '
    'mock data ${config.usesMockData}',
  );
  await StartupLog.run(
    'Restore window bounds',
    WindowBoundsController(
      window: windowManager,
      storage: locator<SecureStorageService>(),
    ).restore,
  );
  await StartupLog.run(
    'Register global hotkey',
    locator<WindowHotkeyController>().start,
  );
  showWindowWhenReady(windowManager);
  AppRouter.startLocation = await StartupLog.run(
    'Resolve start screen',
    () => AppRouter.resolveStartLocation(locator<SecureStorageService>()),
  );
  StartupLog.step('Start screen: ${AppRouter.startLocation}');

  StartupLog.step('runApp');
  runApp(const ProviderScope(child: App()));
  WidgetsBinding.instance.addPostFrameCallback((_) {
    StartupLog.step('First frame drawn on ${currentRouteForLogs()}');
    StartupLog.finishAfter(const Duration(seconds: 20));
  });
}
