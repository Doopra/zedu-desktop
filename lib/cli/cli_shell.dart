import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:zedu/cli/cli.dart';
import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';

/// `zedu.exe --cli --shell`: the app without a window, kept running.
///
/// It reads one command per line, from stdin or, with `--input <file>`, from
/// lines appended to that file. A line is any `--cli` command without its
/// dashes (`send-dm <channel id> "hello"`), or one of the shell's own:
/// `focus`, `open`, `close`, `wait`, `banners`, `help`, `quit`.
///
/// Realtime runs the whole time, through the app's own providers, so the
/// shell receives notifications exactly as the app does. Every banner the
/// app would show is printed instead of shown, and so is every decision not
/// to show one, with its reason.
///
/// Everything it prints is one JSON object per line, with a `type`:
/// `ready`, `result`, `error`, `banner`, `decision`, `bye`. `--out <file>`
/// appends the same lines to that file, without the engine's own output.
class CliShell {
  CliShell(this.context, {Stream<String>? input, StringSink? sink})
    : _input = input,
      _sink = sink ?? stdout;

  final CliContext context;
  final Stream<String>? _input;
  final StringSink _sink;

  ProviderContainer get _container => context.container;

  /// The banners shown so far, for the `banners` command.
  final List<Map<String, Object?>> banners = [];

  bool _focused = false;
  int _line = 0;
  final _done = Completer<void>();

  static const builtins = {
    'help',
    'focus',
    'open',
    'close',
    'wait',
    'banners',
    'quit',
    'exit',
  };

  /// Runs until `quit` or the end of the input.
  Future<Object?> run() async {
    // The shell writes its own lines to --out; the runner's final result
    // must not replace them.
    context.out.outFile = null;
    context.out.quiet = true;
    final service = _container.read(notificationServiceProvider);
    service
      ..presenter = (banner) {
        final json = {'type': 'banner', ...banner.toJson()};
        banners.add(json);
        emit(json);
      }
      ..onDecision = (report) {
        if (report.decision.show) return;
        emit({'type': 'decision', ...report.toJson()});
      }
      ..focusCheck = () async => _focused;

    // What the running app starts (App.build): the pollers and realtime,
    // and the settings the notification rules read.
    _container
      ..read(dmNotificationPollerProvider)
      ..read(channelUnreadPollerProvider);
    final keepAlive = <ProviderSubscription<Object?>>[
      _container.listen(realtimeNotificationsProvider, (_, _) {}),
      _container.listen(notificationSettingsProvider, (_, _) {}),
      _container.listen(realtimeConnectedProvider, (previous, next) {
        if (previous != next) emit({'type': 'connection', 'connected': next});
      }),
    ];

    final session = await context.session();
    final user = session.user;
    if (user != null && session.status == AuthStatus.authenticated) {
      await _prepare();
    }
    emit({
      'type': 'ready',
      'user_id': user?.id,
      'email': user?.email,
      'org_id': _container.read(currentOrgIdProvider),
      'session': context.args.options['session'],
    });

    final lines = _input ?? _readInput();
    final subscription = lines.listen(null);
    subscription
      ..onData((line) {
        // One command at a time, in order.
        subscription.pause();
        _handle(line).whenComplete(() {
          if (_done.isCompleted) {
            unawaited(subscription.cancel());
          } else {
            subscription.resume();
          }
        });
      })
      ..onDone(() {
        if (!_done.isCompleted) _done.complete();
      });
    await _done.future;
    for (final listener in keepAlive) {
      listener.close();
    }
    service
      ..presenter = null
      ..onDecision = null
      ..focusCheck = null;
    emit({'type': 'bye', 'banners': banners.length});
    return null;
  }

  /// Loads what the notification rules read, for every workspace, the way
  /// the running app has it loaded by the time a message arrives.
  Future<void> _prepare() async {
    final workspaces = await context.workspaces();
    await _container.read(notificationSettingsProvider.notifier).settled;
    for (final workspace in workspaces.workspaces) {
      try {
        await _container.read(
          desktopNotificationPreferencesProvider(workspace.id).future,
        );
        await _container.read(mutedChannelIdsProvider(workspace.id).future);
      } catch (_) {}
    }
  }

  Stream<String> _readInput() {
    final file = context.args.options['input'];
    if (file == null || file.isEmpty) {
      return stdin.transform(utf8.decoder).transform(const LineSplitter());
    }
    return tailLines(File(file));
  }

  /// The lines appended to [file] from now on (and any already in it), read
  /// as they arrive.
  static Stream<String> tailLines(
    File file, {
    Duration every = const Duration(milliseconds: 200),
  }) {
    late StreamController<String> controller;
    Timer? timer;
    var offset = 0;
    var partial = '';
    void poll() {
      if (!file.existsSync()) return;
      final length = file.lengthSync();
      if (length < offset) offset = 0;
      if (length == offset) return;
      final handle = file.openSync();
      try {
        handle.setPositionSync(offset);
        final bytes = handle.readSync(length - offset);
        offset = length;
        final text = partial + utf8.decode(bytes, allowMalformed: true);
        final parts = text.split(RegExp(r'\r?\n'));
        partial = parts.removeLast();
        parts.forEach(controller.add);
      } finally {
        handle.closeSync();
      }
    }

    controller = StreamController<String>(
      onListen: () {
        poll();
        timer = Timer.periodic(every, (_) => poll());
      },
      onPause: () => timer?.cancel(),
      onResume: () {
        poll();
        timer = Timer.periodic(every, (_) => poll());
      },
      onCancel: () => timer?.cancel(),
    );
    return controller.stream;
  }

  /// Runs one input line.
  bool _quitting = false;

  Future<void> _handle(String raw) async {
    final words = splitCommandLine(raw.trim());
    if (words.isEmpty || words.first.startsWith('#')) return;
    final line = ++_line;
    final name = words.first.replaceFirst(RegExp('^--'), '');
    final rest = words.sublist(1);
    try {
      final data = builtins.contains(name)
          ? await _builtin(name, rest)
          : await _command(name, rest);
      emit({'type': 'result', 'line': line, 'command': name, 'data': data});
    } on CliError catch (error) {
      emit({
        'type': 'error',
        'line': line,
        'command': name,
        'error': error.message,
        'exit_code': error.exitCode,
      });
    } on FormatException catch (error) {
      emit({
        'type': 'error',
        'line': line,
        'command': name,
        'error': error.message,
        'exit_code': CliExit.usage,
      });
    } catch (error) {
      emit({
        'type': 'error',
        'line': line,
        'command': name,
        'error': error.toString(),
        'exit_code': CliExit.failed,
      });
    }
    // Stop only once the answer to `quit` is written.
    if (_quitting && !_done.isCompleted) _done.complete();
  }

  Future<Object?> _command(String name, List<String> rest) async {
    if (name == 'shell') {
      throw const CliError('Already in the shell.', exitCode: CliExit.usage);
    }
    final spec = cliCommands[name];
    if (spec == null) {
      throw CliError(
        'Unknown command $name. Type help for the list.',
        exitCode: CliExit.usage,
      );
    }
    final parsed = CliArgs.parse([
      '--cli',
      '--$name',
      ...rest,
    ], commands: cliCommands.keys.toSet())!;
    final wasSignedIn = _signedIn;
    final result = await spec.run(
      CliContext(args: parsed, container: _container, out: context.out),
    );
    // Signing in inside the shell: load what the notification rules need.
    if (!wasSignedIn && _signedIn) await _prepare();
    return result;
  }

  bool get _signedIn =>
      _container.read(authNotifierProvider).status == AuthStatus.authenticated;

  Future<Object?> _builtin(String name, List<String> rest) async {
    switch (name) {
      case 'help':
        return {
          'shell': {
            'focus on|off': 'Whether the (absent) window has the focus.',
            'open dm <channel id>': 'Put a DM on screen, as clicking it does.',
            'open channel <channel id> [name]': 'Put a channel on screen.',
            'open thread <channel id> <thread id>':
                "Open a channel message's thread beside the channel.",
            'close': 'Leave whatever conversation is on screen.',
            'wait <seconds>': 'Wait, letting notifications arrive.',
            'banners': 'The banners shown so far.',
            'quit': 'Stop the shell.',
          },
          'commands': [
            for (final entry in cliCommands.entries)
              if (entry.key != 'shell')
                {
                  'usage': entry.value.usage.replaceFirst('--', ''),
                  'summary': entry.value.summary,
                },
          ],
        };
      case 'focus':
        final value = rest.firstOrNull ?? 'on';
        if (value != 'on' && value != 'off') {
          throw const CliError('focus on or off.', exitCode: CliExit.usage);
        }
        _focused = value == 'on';
        return {'focused': _focused};
      case 'open':
        return _open(rest);
      case 'close':
        _container.read(selectedDmProvider.notifier).select(null);
        _container.read(openThreadProvider.notifier).close();
        _container.read(activeChatProvider.notifier).selectChannelDirectory();
        return _onScreen();
      case 'wait':
        final seconds = double.tryParse(rest.firstOrNull ?? '');
        if (seconds == null || seconds < 0) {
          throw const CliError(
            'wait needs a number of seconds.',
            exitCode: CliExit.usage,
          );
        }
        await Future<void>.delayed(
          Duration(milliseconds: (seconds * 1000).round()),
        );
        return {'waited': seconds};
      case 'banners':
        return {'banners': banners};
      case 'quit' || 'exit':
        _quitting = true;
        return {'quit': true};
    }
    return null;
  }

  Future<Object?> _open(List<String> rest) async {
    final what = rest.firstOrNull;
    final id = rest.length > 1 ? rest[1] : '';
    if (id.isEmpty) {
      throw const CliError(
        'open dm|channel|thread <channel id> [...]',
        exitCode: CliExit.usage,
      );
    }
    switch (what) {
      case 'dm':
        final conversations = await _container.read(dmListProvider.future);
        final conversation =
            conversations.where((c) => c.channelId == id).firstOrNull ??
            DmConversation(
              channelId: id,
              username: '',
              participantId: '',
              previewMessage: '',
              unreadCount: 0,
            );
        _container.read(openThreadProvider.notifier).close();
        _container
            .read(homeSidebarProvider.notifier)
            .setType(HomeSidebarType.dms);
        _container.read(selectedDmProvider.notifier).select(conversation);
      case 'channel':
        _container.read(selectedDmProvider.notifier).select(null);
        _container.read(openThreadProvider.notifier).close();
        _container
            .read(homeSidebarProvider.notifier)
            .setType(HomeSidebarType.home);
        _container
            .read(activeChatProvider.notifier)
            .selectChannel(rest.length > 2 ? rest[2] : '', channelId: id);
      case 'thread':
        final threadId = rest.length > 2 ? rest[2] : '';
        if (threadId.isEmpty) {
          throw const CliError(
            'open thread <channel id> <thread id>',
            exitCode: CliExit.usage,
          );
        }
        _container.read(selectedDmProvider.notifier).select(null);
        _container
            .read(homeSidebarProvider.notifier)
            .setType(HomeSidebarType.home);
        _container
            .read(activeChatProvider.notifier)
            .selectChannel('', channelId: id);
        _container
            .read(openThreadProvider.notifier)
            .open(
              id,
              ChannelMessage(
                id: threadId,
                threadId: threadId,
                senderName: '',
                text: '',
              ),
            );
      default:
        throw const CliError(
          'open dm, channel or thread.',
          exitCode: CliExit.usage,
        );
    }
    return _onScreen();
  }

  Map<String, Object?> _onScreen() {
    final active = _container.read(activeChatProvider);
    final thread = _container.read(openThreadProvider);
    return {
      'sidebar': _container.read(homeSidebarProvider).name,
      'dm': _container.read(selectedDmProvider)?.channelId,
      'channel': active.type == ActiveChatType.channel
          ? active.channelId
          : null,
      'thread': thread?.threadId,
      'focused': _focused,
    };
  }

  /// Writes one JSON line to the output and to `--out`.
  void emit(Map<String, Object?> json) {
    final text = jsonEncode({...json, 'at': DateTime.now().toIso8601String()});
    _sink.writeln(text);
    final path = context.args.options['out'];
    if (path != null && path.isNotEmpty) {
      File(
        path,
      ).writeAsStringSync('$text\n', mode: FileMode.append, flush: true);
    }
  }

  /// Splits a command line into words, keeping "quoted text" and
  /// 'quoted text' together.
  static List<String> splitCommandLine(String line) {
    final words = <String>[];
    final current = StringBuffer();
    String? quote;
    var inWord = false;
    for (final char in line.split('')) {
      if (quote != null) {
        if (char == quote) {
          quote = null;
        } else {
          current.write(char);
        }
      } else if (char == '"' || char == "'") {
        quote = char;
        inWord = true;
      } else if (char.trim().isEmpty) {
        if (inWord) {
          words.add(current.toString());
          current.clear();
          inWord = false;
        }
      } else {
        current.write(char);
        inWord = true;
      }
    }
    if (inWord) words.add(current.toString());
    return words;
  }
}
