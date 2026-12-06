import 'package:flutter_test/flutter_test.dart';
import 'package:zedu/cli/cli.dart';

void main() {
  final commands = cliCommands.keys.toSet();
  CliArgs? parse(List<String> args) => CliArgs.parse(args, commands: commands);

  test('no --cli means no CLI run', () {
    expect(parse(['--guitest', 'x.yaml']), isNull);
  });

  test('reads the command, its values and options', () {
    final args = parse([
      '--cli',
      '--send-dm',
      'dm-1',
      'hello there',
      '--org',
      'org-1',
      '--verbose',
    ])!;
    expect(args.command, 'send-dm');
    expect(args.positional, ['dm-1', 'hello there']);
    expect(args.options, {'org': 'org-1'});
    expect(args.flags, {'verbose'});
  });

  test('the command may come after options', () {
    final args = parse(['--cli', '--org', 'org-1', '--dms'])!;
    expect(args.command, 'dms');
    expect(args.options, {'org': 'org-1'});
    expect(args.unknownCommand, isNull);
  });

  test('a mistyped command is reported, not taken as an option', () {
    final args = parse(['--cli', '--dmz'])!;
    expect(args.command, isNull);
    expect(args.unknownCommand, 'dmz');
  });

  test('--help alone is the help command', () {
    expect(parse(['--cli', '--help'])!.command, 'help');
  });

  test('an option with no value does not swallow the next option', () {
    final args = parse([
      '--cli',
      '--dms',
      'a',
      '--permanent',
      '--out',
      'result.json',
    ])!;
    expect(args.options, {'permanent': '', 'out': 'result.json'});
    expect(args.positional, ['a']);
  });

  test('intOption rejects anything but a positive whole number', () {
    final args = parse(['--cli', '--dms', '--page', '0'])!;
    expect(() => args.intOption('page', 1), throwsFormatException);
    expect(parse(['--cli', '--dms'])!.intOption('page', 1), 1);
    expect(parse(['--cli', '--dms', '--page', '3'])!.intOption('page', 1), 3);
  });
}
