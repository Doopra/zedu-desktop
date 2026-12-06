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

class _SignedIn extends AuthNotifier {
  @override
  AuthState build() => AuthState(
    status: AuthStatus.authenticated,
    user: User(
      id: 'user-1',
      firstName: 'Test',
      lastName: 'User',
      email: 'test@example.com',
      phone: '',
      username: 'tester',
      isVerified: true,
      isOnboarded: true,
      createdAt: DateTime.utc(2026),
      currentOrg: 'org-1',
      currentOrganisationSlug: 'org',
      avatarUrl: '',
      defaultAvatarUrl: '',
    ),
  );
}

void main() {
  late StringBuffer out;
  late StringBuffer err;
  late CliOutput output;

  setUp(() {
    out = StringBuffer();
    err = StringBuffer();
    output = CliOutput(out: out, err: err);
  });

  Future<int> run(List<String> args, AuthNotifier Function() auth) {
    final container = ProviderContainer(
      overrides: [authNotifierProvider.overrideWith(auth)],
    );
    addTearDown(container.dispose);
    return ZeduCli.run(
      ['--cli', ...args],
      output: output,
      container: container,
    );
  }

  test('help prints every command as JSON', () async {
    expect(await run(['--help'], _SignedOut.new), CliExit.ok);
    final json = jsonDecode(out.toString()) as Map<String, dynamic>;
    expect((json['commands'] as List).length, cliCommands.length);
    expect(err.toString(), isEmpty);
  });

  test('an unknown command is a usage error on stderr', () async {
    expect(await run(['--nope'], _SignedOut.new), CliExit.usage);
    expect(out.toString(), isEmpty);
    final json = jsonDecode(err.toString()) as Map<String, dynamic>;
    expect(json['error'], contains('--nope'));
    expect(json['exit_code'], CliExit.usage);
  });

  test('a signed-in command while signed out exits 3', () async {
    expect(await run(['--dms'], _SignedOut.new), CliExit.notSignedIn);
  });

  test('a missing value is a usage error before any request', () async {
    expect(await run(['--dm-messages'], _SignedIn.new), CliExit.usage);
  });

  test('auth-status reports the signed-in user', () async {
    expect(await run(['--auth-status'], _SignedIn.new), CliExit.ok);
    final json = jsonDecode(out.toString()) as Map<String, dynamic>;
    expect(json['signed_in'], isTrue);
    expect((json['user'] as Map)['email'], 'test@example.com');
  });

  test('--out also writes the result to a file', () async {
    final dir = await Directory.systemTemp.createTemp('zedu_cli_test');
    addTearDown(() => dir.delete(recursive: true));
    final file = '${dir.path}${Platform.pathSeparator}out.json';
    expect(await run(['--auth-status', '--out', file], _SignedIn.new), 0);
    final json = jsonDecode(await File(file).readAsString()) as Map;
    expect(json['signed_in'], isTrue);
  });

  test('credentials files are read as KEY=value lines', () async {
    final dir = await Directory.systemTemp.createTemp('zedu_cli_test');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}${Platform.pathSeparator}creds.env');
    await file.writeAsString(
      '# test account\nEMAIL=a@b.c\nPASSWORD="p=ss word"\n\n',
    );
    expect(await readCredentialsFile(file.path), {
      'EMAIL': 'a@b.c',
      'PASSWORD': 'p=ss word',
    });
  });
}
