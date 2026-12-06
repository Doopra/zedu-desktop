import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zedu/cli/cli.dart';
import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';

class _SignedOut extends AuthNotifier {
  @override
  AuthState build() => const AuthState(status: AuthStatus.unauthenticated);
}

class _OneWorkspace extends WorkspaceNotifier {
  @override
  WorkspaceState build() => const WorkspaceState(
    workspaces: [Workspace(id: 'org-1', name: 'Test org', avatar: '')],
    selectedWorkspace: Workspace(id: 'org-1', name: 'Test org', avatar: ''),
  );
}

// The pollers and realtime are what the shell starts; here they do nothing.
class _IdlePoller extends DmNotificationPollerNotifier {
  @override
  void build() {}
}

class _IdleRealtime extends RealtimeNotificationsNotifier {
  @override
  void build() {}
}

void main() {
  group('splitCommandLine', () {
    test('keeps quoted text together', () {
      expect(
        CliShell.splitCommandLine('send-dm dm-1 "hello there" \'@bob hi\''),
        ['send-dm', 'dm-1', 'hello there', '@bob hi'],
      );
    });

    test('collapses spaces and keeps empty quotes', () {
      expect(CliShell.splitCommandLine('  wait   2  '), ['wait', '2']);
      expect(CliShell.splitCommandLine('x ""'), ['x', '']);
      expect(CliShell.splitCommandLine(''), isEmpty);
    });
  });

  test('tailLines reads lines as they are added to the file', () async {
    final dir = await Directory.systemTemp.createTemp('zedu-shell-test');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/in.txt')..writeAsStringSync('first\n');
    final lines = <String>[];
    final subscription = CliShell.tailLines(
      file,
      every: const Duration(milliseconds: 10),
    ).listen(lines.add);
    addTearDown(subscription.cancel);

    await Future<void>.delayed(const Duration(milliseconds: 50));
    file.writeAsStringSync('second\r\nthi', mode: FileMode.append);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    // A line is only read once it ends.
    expect(lines, ['first', 'second']);
    file.writeAsStringSync('rd\n', mode: FileMode.append);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(lines, ['first', 'second', 'third']);
  });

  test('runs commands in order and prints one JSON line each', () async {
    final container = ProviderContainer(
      overrides: [
        authNotifierProvider.overrideWith(_SignedOut.new),
        workspaceProvider.overrideWith(_OneWorkspace.new),
        dmNotificationPollerProvider.overrideWith(_IdlePoller.new),
        realtimeNotificationsProvider.overrideWith(_IdleRealtime.new),
        channelUnreadPollerProvider.overrideWithValue(null),
      ],
    );
    addTearDown(container.dispose);
    final sink = StringBuffer();
    final parsed = CliArgs.parse([
      '--cli',
      '--shell',
    ], commands: cliCommands.keys.toSet())!;
    final shell = CliShell(
      CliContext(args: parsed, container: container, out: CliOutput()),
      input: Stream.fromIterable([
        '# a comment',
        'focus on',
        'open channel ch-1 general',
        'no-such-command',
        'auth-status',
        'wait 0',
        'quit',
        'focus off',
      ]),
      sink: sink,
    );

    await shell.run();

    final lines = const LineSplitter()
        .convert(sink.toString())
        .map((line) => jsonDecode(line) as Map<String, dynamic>)
        .toList();
    expect(lines.first['type'], 'ready');
    expect(lines.first['user_id'], isNull);
    final answers = lines
        .where((l) => l['type'] == 'result' || l['type'] == 'error')
        .toList();
    expect(answers.map((l) => l['command']), [
      'focus',
      'open',
      'no-such-command',
      'auth-status',
      'wait',
      'quit',
    ]);
    expect(answers.map((l) => l['line']), [1, 2, 3, 4, 5, 6]);
    expect(answers[0]['data'], {'focused': true});
    expect(answers[1]['data'], {
      'sidebar': 'home',
      'dm': null,
      'channel': 'ch-1',
      'thread': null,
      'focused': true,
    });
    expect(answers[2]['type'], 'error');
    expect(answers[2]['exit_code'], CliExit.usage);
    expect(answers[3]['data']['signed_in'], isFalse);
    // Nothing after quit runs.
    expect(lines.last['type'], 'bye');
    // The shell set the app's own state.
    expect(container.read(activeChatProvider).channelId, 'ch-1');
  });

  test('--session keeps a session of its own', () {
    expect(
      SecureStorageService.withSession('access_token@localhost:8080', 'bob'),
      'access_token@localhost:8080#bob',
    );
    expect(
      SecureStorageService.withSession('access_token', null),
      'access_token',
    );
    expect(
      SecureStorageService.withSession('access_token', ' '),
      'access_token',
    );
    expect(ZeduCli.session(['--cli', '--shell', '--session', 'bob']), 'bob');
    expect(ZeduCli.session(['--cli', '--shell']), isNull);
  });
}
