import 'dart:convert';
import 'dart:io';

/// Exit codes of a `--cli` run.
abstract final class CliExit {
  static const ok = 0;

  /// The command ran but failed, e.g. the server rejected it.
  static const failed = 1;

  /// The command line was wrong: unknown command, missing value.
  static const usage = 2;

  /// The command needs a signed-in session and there is none.
  static const notSignedIn = 3;
}

/// A failure that ends the command with [exitCode] and [message] on stderr.
class CliError implements Exception {
  const CliError(this.message, {this.exitCode = CliExit.failed});

  final String message;
  final int exitCode;

  @override
  String toString() => message;
}

/// Where a `--cli` run writes: the result as JSON on stdout, errors as JSON
/// on stderr, and (with `--verbose`) the app's own log lines on stderr.
///
/// The engine and some plugins print their own lines to stdout too, so with
/// `--out <file>` the result or error is also written to that file alone:
/// scripts read that.
class CliOutput {
  CliOutput({StringSink? out, StringSink? err})
    : _out = out ?? stdout,
      _err = err ?? stderr;

  final StringSink _out;
  final StringSink _err;

  /// The file the result or error also goes to, set from `--out`.
  String? outFile;

  /// Leaves out the final result (the shell prints its own lines).
  bool quiet = false;

  static const _encoder = JsonEncoder.withIndent('  ');

  void result(Object? json) {
    if (quiet) return;
    final text = _encoder.convert(json);
    _out.writeln(text);
    _writeOutFile(text);
  }

  void error(String message, int exitCode) {
    final text = _encoder.convert({'error': message, 'exit_code': exitCode});
    _err.writeln(text);
    _writeOutFile(text);
  }

  void _writeOutFile(String text) {
    final path = outFile;
    if (path == null || path.isEmpty) return;
    File(path).writeAsStringSync('$text\n');
  }

  void log(String line) => _err.writeln(line);
}
