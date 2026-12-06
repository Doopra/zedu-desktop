/// The arguments of a `--cli` run, for example
/// `--cli --dm-messages <channel id> --page 2 --org <org id>`.
///
/// The first `--name` after `--cli` that is a known command is the command,
/// wherever it stands. Words after the command that don't start with `--` are
/// its positional values. Every other `--name` is an option, followed by its value unless it
/// is a known flag.
class CliArgs {
  CliArgs._(
    this.command,
    this.positional,
    this.options,
    this.flags,
    this.unknownCommand,
  );

  /// Options that never take a value.
  static const flagNames = {'verbose', 'help'};

  /// The command, without its leading dashes, or null when none was given.
  final String? command;
  final List<String> positional;
  final Map<String, String> options;
  final Set<String> flags;

  /// The first `--name` when it came before any known command and isn't a
  /// known flag, e.g. a mistyped command. Null otherwise.
  final String? unknownCommand;

  /// Parses [args], the process arguments. Returns null when they don't ask
  /// for a CLI run.
  static CliArgs? parse(List<String> args, {required Set<String> commands}) {
    final start = args.indexOf('--cli');
    if (start < 0) return null;
    final rest = args.sublist(start + 1);
    final commandAt = rest.indexWhere(
      (word) => word.startsWith('--') && commands.contains(word.substring(2)),
    );
    String? command = commandAt < 0 ? null : rest[commandAt].substring(2);
    String? unknownCommand;
    final positional = <String>[];
    final options = <String, String>{};
    final flags = <String>{};
    for (var i = 0; i < rest.length; i++) {
      if (i == commandAt) continue;
      final word = rest[i];
      if (!word.startsWith('--')) {
        if (commandAt >= 0 && i > commandAt) positional.add(word);
        continue;
      }
      final name = word.substring(2);
      if (flagNames.contains(name)) {
        flags.add(name);
      } else if (command == null && unknownCommand == null && i == 0) {
        // No known command anywhere: the first word was meant as one.
        unknownCommand = name;
      } else if (i + 1 < rest.length && !rest[i + 1].startsWith('--')) {
        options[name] = rest[++i];
      } else {
        // An option with no value (last, or followed by another `--name`):
        // a switch such as `--permanent`, or a value the command reports as
        // missing. It never swallows the next option.
        options[name] = '';
      }
    }
    if (command == null && flags.contains('help')) command = 'help';
    return CliArgs._(command, positional, options, flags, unknownCommand);
  }

  /// The [index]th positional value, or null.
  String? at(int index) => index < positional.length ? positional[index] : null;

  /// The integer value of option [name], or [fallback] when it isn't given.
  /// Throws a [FormatException] when it isn't a positive whole number.
  int intOption(String name, int fallback) {
    final raw = options[name];
    if (raw == null) return fallback;
    final value = int.tryParse(raw);
    if (value == null || value < 1) {
      throw FormatException('--$name must be a whole number above 0.');
    }
    return value;
  }
}
