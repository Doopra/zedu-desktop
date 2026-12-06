import 'dart:async';
import 'dart:io';

import 'package:zedu/cli/cli.dart';
import 'package:zedu/core/core.dart';

/// Runs one command without a window and exits:
/// `zedu.exe --cli --dms`, `zedu.exe --cli --channel-messages <id>`.
///
/// The result is JSON on stdout; a failure is JSON on stderr with a non-zero
/// exit code (see [CliExit]). `--out <file>` also writes either one to that
/// file, without the lines the engine prints. Commands use the same providers and
/// repositories as the app, against the backend in `.env`, and share the
/// app's stored session. Only debug builds honour `--cli`; see
/// read_me_before_coding.md.
abstract final class ZeduCli {
  /// Whether [args] ask for a CLI run.
  static bool requested(List<String> args) =>
      kDebugMode && args.contains('--cli');

  /// The backend `--api <url>` points this run at, e.g. a local stack
  /// (`http://localhost:8080/api/v1/`), or null for the build's own. Its
  /// session is kept apart from that one's.
  static String? apiOverride(List<String> args) => _valueAfter(args, '--api');

  /// The session `--session <name>` names for this run, or null.
  /// Each named session is signed in on its own, so several CLIs can run side by
  /// side as different accounts.
  static String? session(List<String> args) => _valueAfter(args, '--session');

  static String? _valueAfter(List<String> args, String option) {
    final i = args.indexOf(option);
    if (i < 0 || i + 1 >= args.length) return null;
    final value = args[i + 1].trim();
    return value.isEmpty || value.startsWith('--') ? null : value;
  }

  /// Runs the command in [args], then ends the process with its exit code.
  static Future<void> runAndExit(List<String> args) async {
    final output = CliOutput();
    final code = await runZoned(
      () => run(args, output: output),
      // Anything the app prints goes to stderr, so stdout holds only JSON.
      zoneSpecification: ZoneSpecification(
        print: (self, parent, zone, line) => stderr.writeln(line),
      ),
    );
    await stdout.flush();
    await stderr.flush();
    quitProcess(code);
  }

  /// Runs the command in [args] and returns its exit code. [container] holds
  /// the providers; tests pass their own.
  static Future<int> run(
    List<String> args, {
    required CliOutput output,
    ProviderContainer? container,
  }) async {
    final parsed = CliArgs.parse(args, commands: cliCommands.keys.toSet());
    if (parsed == null) return CliExit.usage;
    output.outFile = parsed.options['out'];
    final command = parsed.command;
    if (command == null) {
      final unknown = parsed.unknownCommand;
      output.error(
        unknown == null
            ? 'No command given. Run --cli --help for the list.'
            : 'Unknown command --$unknown. Run --cli --help for the list.',
        CliExit.usage,
      );
      return CliExit.usage;
    }
    if (parsed.flags.contains('verbose')) {
      AppLogger.sink = output.log;
    }
    final providers = container ?? ProviderContainer();
    try {
      final result = await cliCommands[command]!.run(
        CliContext(args: parsed, container: providers, out: output),
      );
      output.result(result);
      return CliExit.ok;
    } on CliError catch (error) {
      output.error(error.message, error.exitCode);
      return error.exitCode;
    } on FormatException catch (error) {
      output.error(error.message, CliExit.usage);
      return CliExit.usage;
    } catch (error) {
      output.error(error.toString(), CliExit.failed);
      return CliExit.failed;
    } finally {
      AppLogger.sink = null;
    }
  }
}
