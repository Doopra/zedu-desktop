import 'dart:async';
import 'dart:io';

import 'package:zedu/core/core.dart';

/// Records what happens while the app starts in `logs/startup.log`, so a
/// launch that hangs or fails can be looked at afterwards.
///
/// Each launch overwrites the file. It records the startup steps in [main],
/// and every [AppLogger] message and uncaught error (all levels, release
/// builds included), until [finishAfter] stops it; nothing after startup is
/// written. Lines are flushed one by one, so a launch that hangs still leaves
/// everything up to the step it hung on.
///
/// The folder sits next to the app's other data:
/// - Windows: `%APPDATA%\Zedu\Zedu\logs`
/// - macOS: `~/Library/Logs/Zedu`
/// - Linux: `$XDG_STATE_HOME/zedu/logs` (default `~/.local/state/zedu/logs`)
abstract final class StartupLog {
  StartupLog._();

  static File? _file;
  static final Stopwatch _clock = Stopwatch();
  static bool _active = false;

  /// The log file, once [begin] has created it.
  static File? get file => _file;

  /// Whether startup is still being recorded.
  static bool get isActive => _active;

  /// Starts a fresh log for this launch in [directory] (default
  /// [logsDirectory]). Never throws: without a writable folder the app starts
  /// as usual and nothing is recorded.
  static void begin({Directory? directory}) {
    try {
      final dir = directory ?? logsDirectory();
      if (dir == null) return;
      dir.createSync(recursive: true);
      final file = File('${dir.path}${Platform.pathSeparator}startup.log');
      file.writeAsStringSync('', flush: true);
      _file = file;
      _active = true;
      _clock
        ..reset()
        ..start();
      step(
        'Startup began: ${Platform.operatingSystem} '
        '${Platform.operatingSystemVersion}, '
        '${kReleaseMode ? 'release' : (kProfileMode ? 'profile' : 'debug')} '
        'build, ${Platform.resolvedExecutable}',
      );
    } catch (_) {
      _active = false;
    }
  }

  /// Records one line, with the time since [begin].
  static void step(String message) {
    final file = _file;
    if (!_active || file == null) return;
    final elapsed = _clock.elapsedMilliseconds.toString().padLeft(6);
    try {
      file.writeAsStringSync(
        '${DateTime.now().toIso8601String()} +${elapsed}ms  $message\n',
        mode: FileMode.append,
        flush: true,
      );
    } catch (_) {}
  }

  /// Records [action] as a named step: when it starts, how it ends, and the
  /// error if it fails (which is rethrown).
  static Future<T> run<T>(String name, Future<T> Function() action) async {
    step('$name ...');
    try {
      final result = await action();
      step('$name done');
      return result;
    } catch (error, stackTrace) {
      step('$name FAILED: $error\n$stackTrace');
      rethrow;
    }
  }

  /// Records a log message while startup is being recorded.
  static void record(
    String level,
    String? tag,
    String message, {
    Object? error,
    StackTrace? stackTrace,
  }) {
    if (!_active) return;
    final buffer = StringBuffer('[$level] ${tag ?? 'App'}: $message');
    if (error != null) buffer.write('\n    error: $error');
    if (stackTrace != null) buffer.write('\n$stackTrace');
    step(buffer.toString());
  }

  /// Stops recording [delay] from now, so the log covers the first screens
  /// and the requests they make, but nothing later.
  static void finishAfter(Duration delay) {
    if (!_active) return;
    Timer(delay, () => finish('${delay.inSeconds}s after the first frame'));
  }

  /// Stops recording now.
  static void finish(String reason) {
    if (!_active) return;
    step('Startup log closed ($reason)');
    _active = false;
  }

  static Directory? logsDirectory() {
    final env = Platform.environment;
    String? base;
    if (Platform.isWindows) {
      final appData = env['APPDATA'];
      if (appData != null) base = '$appData\\Zedu\\Zedu\\logs';
    } else if (Platform.isMacOS) {
      final home = env['HOME'];
      if (home != null) base = '$home/Library/Logs/Zedu';
    } else if (Platform.isLinux) {
      final state = env['XDG_STATE_HOME'];
      final home = env['HOME'];
      if (state != null && state.isNotEmpty) {
        base = '$state/zedu/logs';
      } else if (home != null) {
        base = '$home/.local/state/zedu/logs';
      }
    }
    return base == null ? null : Directory(base);
  }
}
