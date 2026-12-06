import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zedu/core/core.dart';

void main() {
  late Directory dir;

  setUp(() => dir = Directory.systemTemp.createTempSync('startup_log_test'));
  tearDown(() {
    StartupLog.finish('test over');
    dir.deleteSync(recursive: true);
  });

  String log() => File(
    '${dir.path}${Platform.pathSeparator}startup.log',
  ).readAsStringSync();

  test('each launch starts the log afresh', () {
    StartupLog.begin(directory: dir);
    StartupLog.step('first launch step');
    StartupLog.finish('done');

    StartupLog.begin(directory: dir);
    StartupLog.step('second launch step');

    expect(log(), contains('Startup began'));
    expect(log(), contains('second launch step'));
    expect(log(), isNot(contains('first launch step')));
  });

  test('logger messages are recorded only until startup is over', () {
    StartupLog.begin(directory: dir);
    AppLogger.d('during startup', tag: 'Realtime');
    StartupLog.finish('done');
    AppLogger.d('after startup', tag: 'Realtime');

    expect(log(), contains('[debug] Realtime: during startup'));
    expect(log(), contains('Startup log closed (done)'));
    expect(log(), isNot(contains('after startup')));
  });

  test('a failing step is recorded and rethrown', () async {
    StartupLog.begin(directory: dir);

    await expectLater(
      StartupLog.run<void>('Load .env', () async => throw StateError('no')),
      throwsStateError,
    );
    expect(log(), contains('Load .env ...'));
    expect(log(), contains('Load .env FAILED: Bad state: no'));
  });
}
