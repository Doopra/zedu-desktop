import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:yaml/yaml.dart';
import 'package:zedu/core/core.dart';

/// Runs a YAML script of UI steps inside the app, for end-to-end checks
/// without driving the desktop: `zedu.exe --guitest path/to/script.yaml`.
///
/// Taps are pointer events sent into Flutter itself and screenshots come from
/// Flutter's own layer tree, so the run never touches the mouse, keyboard or
/// screen. Only debug and profile builds honour the flag.
///
/// Every step logs `[GUITEST] PASS` or `[GUITEST] FAIL` to stdout and to
/// `<script folder>/<YYYY-MM-DD>.log`, together with any error the app logs.
/// The process exits 0 when every step passed and 1 otherwise. See
/// `read_me_before_coding.md` for the step types.
class GuiTestRunner {
  GuiTestRunner._(this.scriptFile, this._steps, this._log);

  final File scriptFile;
  final List<Map<String, Object?>> _steps;
  final IOSink _log;
  int _failures = 0;
  int _pointer = 9000;

  /// The script named by `--guitest <path>` in [args], or null when there is
  /// none or this is a release build.
  static String? scriptPathFrom(List<String> args) {
    if (kReleaseMode) return null;
    final index = args.indexOf('--guitest');
    if (index < 0 || index + 1 >= args.length) return null;
    return args[index + 1];
  }

  /// Loads the script and runs it once the first frame is drawn.
  static Future<void> start(String path) async {
    final file = File(path).absolute;
    final now = DateTime.now();
    final date =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-'
        '${now.day.toString().padLeft(2, '0')}';
    final log = File(
      '${file.parent.path}${Platform.pathSeparator}$date.log',
    ).openWrite(mode: FileMode.append);

    List<Map<String, Object?>> steps;
    try {
      final doc = loadYaml(await file.readAsString());
      final list = (doc is YamlMap ? doc['steps'] : null) as YamlList?;
      if (list == null) throw const FormatException('No "steps:" list');
      steps = [
        for (final step in list) Map<String, Object?>.from(step as YamlMap),
      ];
    } catch (error) {
      _write(log, '[GUITEST] FAIL could not read ${file.path}: $error');
      await log.flush();
      quitProcess(2);
      return;
    }

    final runner = GuiTestRunner._(file, steps, log);
    AppLogger.sink = (line) {
      runner._appLines.add(line);
      _write(log, '[APP] $line');
    };
    WidgetsBinding.instance.addPostFrameCallback((_) => runner._run());
  }

  static void _write(IOSink log, String line) {
    final stamped = '${DateTime.now().toIso8601String()} $line';
    stdout.writeln(stamped);
    log.writeln(stamped);
  }

  void _say(String line) => _write(_log, line);

  Future<void> _run() async {
    _say('[GUITEST] START ${scriptFile.path} (${_steps.length} steps)');
    for (var i = 0; i < _steps.length; i++) {
      final step = _steps[i];
      final type = step['type']?.toString() ?? '?';
      final label = 'step ${i + 1} $type ${_describe(step)}';
      final when = step['when']?.toString();
      if (when != null && !_holds(when)) {
        _say('[GUITEST] SKIP $label: not $when');
        continue;
      }
      try {
        final detail = await _runStep(type, step);
        _say('[GUITEST] PASS $label${detail == null ? '' : ': $detail'}');
      } catch (error) {
        // An optional step (signing in when already signed in, say) may
        // fail without failing the run.
        if (step['optional'] == true) {
          _say('[GUITEST] SKIP $label: $error');
          continue;
        }
        _failures++;
        _say('[GUITEST] FAIL $label: $error');
        await _recordFailure(i + 1);
        if (step['continue_on_fail'] != true) break;
      }
    }
    _say('[GUITEST] END ${_failures == 0 ? 'PASSED' : 'FAILED ($_failures)'}');
    AppLogger.sink = null;
    await _log.flush();
    await _log.close();
    quitProcess(_failures == 0 ? 0 : 1);
  }

  /// Puts text into a field: the [field_index]th on-screen text field, or the
  /// one under the element keyed [key]. The text is `value`, or the entry
  /// named by `secret` in the `credentials_file` (KEY=value lines), which is
  /// never logged.
  Future<String?> _enterText(Map<String, Object?> step) async {
    String value;
    final secret = step['secret']?.toString();
    if (secret != null) {
      final path = step['credentials_file']?.toString();
      if (path == null) throw ArgumentError('secret needs credentials_file');
      final file = File(
        File(path).isAbsolute
            ? path
            : '${scriptFile.parent.path}${Platform.pathSeparator}$path',
      );
      final entries = {
        for (final line in await file.readAsLines())
          if (line.contains('='))
            line.substring(0, line.indexOf('=')).trim(): line
                .substring(line.indexOf('=') + 1)
                .trim(),
      };
      value = entries[secret] ?? (throw StateError('no $secret in the file'));
    } else {
      value = step['value']?.toString() ?? '';
    }

    EditableText? field;
    final key = step['key']?.toString();
    if (key != null) {
      final root = _find({'key': key});
      if (root == null) throw StateError('no element with key $key');
      void visit(Element element) {
        if (field != null) return;
        if (element.widget case final EditableText editable) field = editable;
        element.visitChildElements(visit);
      }

      visit(root);
    } else {
      final index = (step['field_index'] as int?) ?? 0;
      var seen = 0;
      for (final element in _elements()) {
        if (element.widget is EditableText && _isLaidOut(element)) {
          if (seen == index) {
            field = element.widget as EditableText;
            break;
          }
          seen++;
        }
      }
    }
    final target = field;
    if (target == null) throw StateError('no text field found');
    target.controller.text = value;
    target.onChanged?.call(value);
    await WidgetsBinding.instance.endOfFrame;
    return secret == null ? null : '$secret entered';
  }

  /// What was on screen when step [number] failed: a screenshot and the
  /// visible text, so a failure can be read without running it again.
  Future<void> _recordFailure(int number) async {
    try {
      final shot = await _screenshot('output/fail_step_$number.png');
      _say('[GUITEST] screen at failure: $shot');
      _say('[GUITEST] visible text:\n  ${_texts().join('\n  ')}');
    } catch (error) {
      _say('[GUITEST] could not record the failure: $error');
    }
  }

  static String _describe(Map<String, Object?> step) => [
    for (final entry in step.entries)
      if (entry.key != 'type' && entry.key != 'when')
        '${entry.key}=${entry.value}',
  ].join(' ');

  Duration _timeout(Map<String, Object?> step) =>
      Duration(milliseconds: (step['timeout_ms'] as int?) ?? 10000);

  /// App log lines since the start or the last `clear_log` step, for
  /// `expect_log`.
  final List<String> _appLines = [];

  /// Waits until an app log line since the last `clear_log` contains
  /// `text_contains`, and returns it.
  Future<String?> _expectLog(Map<String, Object?> step) async {
    final text = step['text_contains']?.toString();
    if (text == null || text.isEmpty) {
      throw ArgumentError('expect_log needs text_contains');
    }
    final deadline = DateTime.now().add(_timeout(step));
    while (true) {
      final line = _appLines.where((l) => l.contains(text)).firstOrNull;
      if (line != null) return line;
      if (DateTime.now().isAfter(deadline)) {
        throw StateError('no app log line contains "$text"');
      }
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }

  Future<String?> _runStep(String type, Map<String, Object?> step) async {
    switch (type) {
      case 'clear_log':
        _appLines.clear();
        return null;
      case 'expect_log':
        return _expectLog(step);
      case 'wait':
        await Future<void>.delayed(
          Duration(milliseconds: (step['duration_ms'] as int?) ?? 1000),
        );
        return null;
      case 'wait_for':
        return _waitFor(step);
      case 'tap':
        final element = _find(step);
        if (element == null) throw StateError('nothing matches');
        await _tap(element);
        return null;
      case 'expect_text':
        if (_find(step) == null) throw StateError('not shown');
        return null;
      case 'expect_no_text':
        if (_find(step) != null) throw StateError('shown');
        return null;
      case 'log_texts':
        final texts = _texts(under: step['under_key']?.toString());
        return '\n  ${texts.join('\n  ')}';
      case 'enter_text':
        return _enterText(step);
      case 'screenshot':
        return _screenshot(step['path']?.toString() ?? 'screenshot.png');
      default:
        throw ArgumentError('unknown step type "$type"');
    }
  }

  /// Whether the `when` condition of a step holds: `logged_in` or
  /// `logged_out`. Read from the screen the router shows.
  static bool _holds(String condition) {
    final onHome = AppRouter.router.state.matchedLocation.startsWith(
      AppRouter.home,
    );
    return switch (condition) {
      'logged_in' => onHome,
      'logged_out' => !onHome,
      _ => throw ArgumentError('unknown condition "$condition"'),
    };
  }

  Future<String?> _waitFor(Map<String, Object?> step) async {
    final deadline = DateTime.now().add(_timeout(step));
    final target = step['target']?.toString();
    bool met() {
      switch (target) {
        case 'app_ready':
          return WidgetsBinding.instance.rootElement != null;
        case 'logged_in':
          // Home only opens for a signed-in user.
          return AppRouter.router.state.matchedLocation.startsWith(
            AppRouter.home,
          );
        case null:
          final shown = _find(step) != null;
          return step['gone'] == true ? !shown : shown;
        default:
          throw ArgumentError('unknown wait target "$target"');
      }
    }

    while (!met()) {
      if (DateTime.now().isAfter(deadline)) {
        throw TimeoutException(
          'not met in ${_timeout(step).inMilliseconds} ms',
        );
      }
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    return null;
  }

  Iterable<Element> _elements() sync* {
    final root = WidgetsBinding.instance.rootElement;
    if (root == null) return;
    final stack = <Element>[root];
    while (stack.isNotEmpty) {
      final element = stack.removeLast();
      yield element;
      final children = <Element>[];
      element.visitChildElements(children.add);
      stack.addAll(children.reversed);
    }
  }

  /// The text a widget shows, if it is a text widget.
  static String? _textOf(Widget widget) => switch (widget) {
    Text(:final data, :final textSpan) => data ?? textSpan?.toPlainText(),
    RichText(:final text) => text.toPlainText(),
    EditableText(:final controller) => controller.text,
    _ => null,
  };

  /// Whether [element] is laid out, though maybe scrolled out of view.
  static bool _isLaidOut(Element element) {
    final box = element.renderObject;
    return box is RenderBox && box.attached && box.hasSize;
  }

  static bool _isOnScreen(Element element) {
    if (!_isLaidOut(element)) return false;
    final box = element.renderObject! as RenderBox;
    final rect = box.localToGlobal(Offset.zero) & box.size;
    return rect.overlaps(Offset.zero & _logicalSize());
  }

  /// The [index]th laid-out element whose key is `key`, whose text equals
  /// `text`, or whose text contains `text_contains`, searched under the
  /// element keyed `under_key` when given. It may be scrolled out of view:
  /// taps scroll it in first.
  Element? _find(Map<String, Object?> step) {
    final key = step['key']?.toString();
    final text = step['text']?.toString();
    final contains = step['text_contains']?.toString();
    final index = (step['index'] as int?) ?? 0;
    if (key == null && text == null && contains == null) {
      throw ArgumentError('give key, text or text_contains');
    }
    var seen = 0;
    for (final element in _scope(step['under_key']?.toString())) {
      final widget = element.widget;
      final bool matches;
      if (key != null) {
        matches = widget.key == ValueKey<String>(key);
      } else {
        final shown = _textOf(widget);
        matches =
            shown != null &&
            (text != null ? shown == text : shown.contains(contains!));
      }
      if (matches && _isLaidOut(element)) {
        if (seen == index) return element;
        seen++;
      }
    }
    return null;
  }

  /// Every element, or those under the element keyed [under].
  Iterable<Element> _scope(String? under) {
    if (under == null) return _elements();
    final root = _find({'key': under});
    if (root == null) throw StateError('no element with key $under');
    final inside = <Element>[];
    void visit(Element element) {
      inside.add(element);
      element.visitChildElements(visit);
    }

    visit(root);
    return inside;
  }

  List<String> _texts({String? under}) {
    return [
      for (final element in _scope(under))
        if (element.widget is Text || element.widget is EditableText)
          if (_textOf(element.widget) case final text?)
            if (text.trim().isNotEmpty && _isOnScreen(element)) text,
    ];
  }

  /// Scrolls every scrollable around [element] so it shows, as a person
  /// would before clicking it.
  static Future<void> _scrollIntoView(Element element) async {
    if (_isOnScreen(element) && Scrollable.maybeOf(element) == null) return;
    await Scrollable.ensureVisible(element, alignment: 0.5);
    await WidgetsBinding.instance.endOfFrame;
  }

  /// A tap at the centre of [element], sent into Flutter's gesture system.
  Future<void> _tap(Element element) async {
    await _scrollIntoView(element);
    final box = element.renderObject! as RenderBox;
    final centre = box.localToGlobal(box.size.center(Offset.zero));
    final pointer = ++_pointer;
    final binding = GestureBinding.instance;
    binding.handlePointerEvent(
      PointerDownEvent(
        pointer: pointer,
        position: centre,
        kind: PointerDeviceKind.touch,
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 50));
    binding.handlePointerEvent(
      PointerUpEvent(
        pointer: pointer,
        position: centre,
        kind: PointerDeviceKind.touch,
      ),
    );
    await WidgetsBinding.instance.endOfFrame;
  }

  /// The window's size in logical pixels.
  static Size _logicalSize() => WidgetsBinding.instance.renderViews.first.size;

  /// Saves the app's current frame as a PNG, relative to the script.
  Future<String> _screenshot(String path) async {
    await WidgetsBinding.instance.endOfFrame;
    final view = WidgetsBinding.instance.renderViews.first;
    final layer = view.debugLayer;
    if (layer is! OffsetLayer) throw StateError('no layer to capture');
    // The root layer already scales logical pixels to physical ones, so the
    // capture takes the physical size at a ratio of 1.
    final image = await layer.toImage(
      Offset.zero & (view.size * view.flutterView.devicePixelRatio),
    );
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    final file = File(
      File(path).isAbsolute
          ? path
          : '${scriptFile.parent.path}${Platform.pathSeparator}$path',
    );
    await file.parent.create(recursive: true);
    await file.writeAsBytes(bytes!.buffer.asUint8List());
    return file.path;
  }
}
