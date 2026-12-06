import 'package:zedu/core/core.dart';
import 'package:zedu/features/dms/presentation/components/composer/composer.dart';

import '../../../../../../helpers/helpers.dart';

const _base = TextStyle(fontSize: 14);

/// Leaf runs of [span] as (text, style) pairs, in order.
List<(String, TextStyle)> _runs(InlineSpan span) {
  final runs = <(String, TextStyle)>[];
  void walk(InlineSpan s, TextStyle inherited) {
    if (s is! TextSpan) return;
    final style = inherited.merge(s.style);
    if (s.text != null && s.text!.isNotEmpty) runs.add((s.text!, style));
    for (final child in s.children ?? const <InlineSpan>[]) {
      walk(child, style);
    }
  }

  walk(span, const TextStyle());
  return runs;
}

bool _hidden((String, TextStyle) run) => run.$2.color == Colors.transparent;

List<(String, TextStyle)> _visible(InlineSpan span) =>
    _runs(span).where((r) => !_hidden(r)).toList();

String _visibleText(InlineSpan span) => _visible(span).map((r) => r.$1).join();

bool _isBold(TextStyle s) => s.fontWeight == FontWeight.bold;
bool _isItalic(TextStyle s) => s.fontStyle == FontStyle.italic;

void main() {
  group('buildInlineMarkdownSpan', () {
    test('bold then italic (***word***) renders bold and italic', () {
      // Toolbar: Bold wraps `test` in **, then Italic wraps that in *.
      final span = buildInlineMarkdownSpan('***test***', _base);

      expect(_visibleText(span), 'test');
      final run = _visible(span).single;
      expect(_isBold(run.$2), isTrue);
      expect(_isItalic(run.$2), isTrue);
    });

    test('italic then bold gives the same text and both styles', () {
      // Toolbar: Italic wraps `test` in *, then Bold wraps that in **.
      const text =
          '**'
          '*test*'
          '**';
      final span = buildInlineMarkdownSpan(text, _base);

      expect(_visibleText(span), 'test');
      final run = _visible(span).single;
      expect(_isBold(run.$2), isTrue);
      expect(_isItalic(run.$2), isTrue);
    });

    test('keepMarkers keeps the raw text but hides every marker', () {
      const text = 'say ***hi*** now';
      final span = buildInlineMarkdownSpan(text, _base, keepMarkers: true);

      // Cursor offsets in the composer index into the raw text.
      expect(span.toPlainText(), text);
      expect(_visibleText(span), 'say hi now');
      expect(
        _runs(span).where(_hidden).every((r) => r.$1.contains('*')),
        isTrue,
      );
    });

    test('plain bold, italic, strike and code still work', () {
      final span = buildInlineMarkdownSpan('**b** *i* ~~s~~ `c`', _base);
      final runs = _visible(span);

      expect(_visibleText(span), 'b i s c');
      expect(_isBold(runs.firstWhere((r) => r.$1 == 'b').$2), isTrue);
      expect(_isItalic(runs.firstWhere((r) => r.$1 == 'i').$2), isTrue);
      expect(
        runs.firstWhere((r) => r.$1 == 's').$2.decoration,
        TextDecoration.lineThrough,
      );
      expect(runs.firstWhere((r) => r.$1 == 'c').$2.fontFamily, 'monospace');
    });

    test('italic inside bold and bold inside italic both nest', () {
      final a = _visible(buildInlineMarkdownSpan('**a *b* c**', _base));
      expect(a.map((r) => r.$1).join(), 'a b c');
      expect(a.every((r) => _isBold(r.$2)), isTrue);
      expect(_isItalic(a.firstWhere((r) => r.$1 == 'b').$2), isTrue);
      expect(_isItalic(a.firstWhere((r) => r.$1 == 'a ').$2), isFalse);

      final b = _visible(buildInlineMarkdownSpan('*a **b** c*', _base));
      expect(b.map((r) => r.$1).join(), 'a b c');
      expect(b.every((r) => _isItalic(r.$2)), isTrue);
      expect(_isBold(b.firstWhere((r) => r.$1 == 'b').$2), isTrue);
    });

    test('strike around bold nests; code stays literal', () {
      final strike = _visible(buildInlineMarkdownSpan('~~**x**~~', _base));
      expect(strike.single.$1, 'x');
      expect(_isBold(strike.single.$2), isTrue);
      expect(strike.single.$2.decoration, TextDecoration.lineThrough);

      final code = _visible(buildInlineMarkdownSpan('`**x**`', _base));
      expect(code.single.$1, '**x**');
      expect(_isBold(code.single.$2), isFalse);
    });

    test('a multi-line code span keeps its lines in one code run', () {
      final code = _visible(
        buildInlineMarkdownSpan('`if (a) {\n  b();\n}`', _base),
      );
      expect(code.single.$1, 'if (a) {\n  b();\n}');
      expect(code.single.$2.fontFamily, 'monospace');
    });

    test('bold-italic works next to other text, emoji and newlines', () {
      const text = '👋 ***héllo wörld 🎉***\nnext ***line***';
      final span = buildInlineMarkdownSpan(text, _base, keepMarkers: true);

      expect(span.toPlainText(), text);
      expect(_visibleText(span), '👋 héllo wörld 🎉\nnext line');
      for (final run in _visible(span)) {
        final styled = run.$1 == 'héllo wörld 🎉' || run.$1 == 'line';
        expect(_isBold(run.$2) && _isItalic(run.$2), styled, reason: run.$1);
      }
    });

    test('empty markers from a collapsed toolbar click show nothing', () {
      for (final text in ['**', '****', '******']) {
        final span = buildInlineMarkdownSpan(text, _base, keepMarkers: true);
        expect(span.toPlainText(), text);
        expect(_visibleText(span), '', reason: text);
      }
    });

    test('unmatched markers stay as plain text', () {
      for (final text in ['a * b', '***x', '2*3', '*open']) {
        final span = buildInlineMarkdownSpan(text, _base);
        expect(_visibleText(span), text, reason: text);
      }
    });

    test('a lone ** in a message keeps its asterisks (#2879)', () {
      for (final text in ['2 ** 3 = 8', '**', 'glob: **/*.dart', 'a ** b']) {
        final span = buildInlineMarkdownSpan(text, _base);
        expect(_visibleText(span), text, reason: text);
        expect(
          _visible(span).any((r) => _isBold(r.$2) || _isItalic(r.$2)),
          isFalse,
          reason: text,
        );
      }
    });

    test('code keeps its asterisks', () {
      final span = buildInlineMarkdownSpan('run `2 ** 3` now', _base);
      expect(_visibleText(span), 'run 2 ** 3 now');
    });

    test('valid formatting next to a lone ** still formats', () {
      final span = buildInlineMarkdownSpan('**bold** then ** and *it*', _base);
      expect(_visibleText(span), 'bold then ** and it');
      final runs = _visible(span);
      expect(_isBold(runs.firstWhere((r) => r.$1 == 'bold').$2), isTrue);
      expect(_isItalic(runs.firstWhere((r) => r.$1 == 'it').$2), isTrue);
      expect(_visibleText(buildInlineMarkdownSpan('***x***', _base)), 'x');
    });

    test('empty text gives an empty span', () {
      expect(buildInlineMarkdownSpan('', _base).toPlainText(), '');
    });

    test('named link passes label, url and nested label spans to the hook', () {
      final calls = <(String, String, String)>[];
      final span = buildInlineMarkdownSpan(
        'see [the **docs**](https://zedu.chat/docs) now',
        _base,
        link: (label, url, style, children) {
          final text = children.map((c) => c.toPlainText()).join();
          calls.add((label, url, text));
          return TextSpan(style: style, children: children);
        },
      );

      expect(_visibleText(span), 'see the docs now');
      expect(calls.single.$1, 'the **docs**');
      expect(calls.single.$2, 'https://zedu.chat/docs');
      expect(calls.single.$3, 'the docs');
      final bold = _visible(span).firstWhere((r) => r.$1 == 'docs');
      expect(_isBold(bold.$2), isTrue);
    });

    test('named link without a hook renders its raw text', () {
      const text = '[the docs](https://zedu.chat/docs)';
      expect(_visibleText(buildInlineMarkdownSpan(text, _base)), text);
    });

    test('named link keepMarkers hides the syntax but keeps the raw text', () {
      const text = 'see [the docs](https://zedu.chat/docs) now';
      final span = buildInlineMarkdownSpan(text, _base, keepMarkers: true);

      expect(span.toPlainText(), text);
      expect(_visibleText(span), 'see the docs now');
    });

    test('link-shaped text inside code stays literal', () {
      const text = '`[x](https://zedu.chat)`';
      final span = buildInlineMarkdownSpan(
        text,
        _base,
        link: (label, url, style, children) =>
            TextSpan(style: style, children: children),
      );

      expect(_visibleText(span), '[x](https://zedu.chat)');
    });

    test('long text with many markers stays fast', () {
      final text = List.filled(2000, '***word*** *a* **b** ').join();
      final watch = Stopwatch()..start();
      final span = buildInlineMarkdownSpan(text, _base, keepMarkers: true);
      watch.stop();

      expect(span.toPlainText(), text);
      expect(watch.elapsedMilliseconds, lessThan(2000));
    });
  });

  group('RichTextController', () {
    testWidgets('composer hides the markers of bold and italic text', (
      tester,
    ) async {
      final controller = RichTextController(text: '***test***');
      addTearDown(controller.dispose);
      late TextSpan span;
      await tester.pumpWidget(
        buildTestMaterialApp(
          Builder(
            builder: (context) {
              span = controller.buildTextSpan(
                context: context,
                style: _base,
                withComposing: false,
              );
              return const SizedBox();
            },
          ),
        ),
      );

      expect(span.toPlainText(), '***test***');
      final run = _visible(span).single;
      expect(run.$1, 'test');
      expect(_isBold(run.$2) && _isItalic(run.$2), isTrue);
    });
  });

  group('mentions', () {
    const colors = AppPalette.light;
    const highlight = MentionHighlight(colors: colors, selfUsername: 'me_user');
    final mentionBackgrounds = {colors.mentionBg, colors.mentionHighlightBg};

    List<(String, TextStyle)> mentionRuns(String text) => _runs(
      buildInlineMarkdownSpan(text, _base, mentions: highlight),
    ).where((r) => mentionBackgrounds.contains(r.$2.backgroundColor)).toList();

    test('each @name and @channel is its own highlighted span', () {
      final runs = mentionRuns('hi @ada and @channel, see you');

      expect(runs.map((r) => r.$1), ['@ada', '@channel']);
      expect(runs[0].$2.backgroundColor, colors.mentionBg);
      expect(runs[0].$2.color, colors.mention);
      expect(runs[1].$2.backgroundColor, colors.mentionHighlightBg);
      expect(runs[1].$2.color, colors.channelMention);
    });

    test('a mention of the signed-in user gets the yellow highlight', () {
      final runs = mentionRuns('ping @Me_User.');

      expect(runs.single.$1, '@Me_User');
      expect(runs.single.$2.backgroundColor, colors.mentionHighlightBg);
    });

    test('the text around a mention is kept as it was', () {
      final span = buildInlineMarkdownSpan(
        'hi @ada and @channel',
        _base,
        mentions: highlight,
      );

      expect(span.toPlainText(), 'hi @ada and @channel');
    });

    test('an email, a URL or inline code is not a mention', () {
      expect(
        mentionRuns('mail a@b.com or https://x.com/@ada or `@ada`'),
        isEmpty,
      );
    });

    test('mentions stay plain without a highlight', () {
      final runs = _runs(buildInlineMarkdownSpan('hi @ada', _base));

      expect(
        runs.where((r) => mentionBackgrounds.contains(r.$2.backgroundColor)),
        isEmpty,
      );
    });

    test('a mention inside bold text is highlighted and bold', () {
      final runs = mentionRuns('**hey @ada**');

      expect(runs.single.$1, '@ada');
      expect(_isBold(runs.single.$2), isTrue);
    });
  });
}
