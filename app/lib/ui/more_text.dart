import 'package:flutter/material.dart';

import 'markdown_lite.dart';

/// Post text as a feed shows it: the first [lines] lines and "… more", which opens the rest in place. Text
/// that fits is shown whole. The first piece of code stays visible under the closed text.
class MoreText extends StatefulWidget {
  const MoreText(this.text, {super.key, required this.id, this.lines = 3, this.plain = false});

  final String text;

  /// Words of a book, shown as they are: a * or _ in them is no formatting.
  final bool plain;

  /// Remembers an opened post while it is scrolled away.
  final String id;
  final int lines;

  @override
  State<MoreText> createState() => _MoreTextState();
}

class _MoreTextState extends State<MoreText> {
  late bool _open = PageStorage.maybeOf(context)?.readState(context, identifier: 'open ${widget.id}') as bool? ?? false;

  void _show() {
    PageStorage.maybeOf(context)?.writeState(context, true, identifier: 'open ${widget.id}');
    setState(() => _open = true);
  }

  @override
  Widget build(BuildContext context) => AnimatedSize(
        duration: const Duration(milliseconds: 180),
        alignment: Alignment.topCenter,
        child: _open ? (widget.plain ? PlainText(widget.text) : MarkdownLite(widget.text)) : _closed(context),
      );

  Widget _closed(BuildContext context) {
    final blocks = widget.plain ? [for (final p in widget.text.split('\n\n')) MdBlock(MdKind.paragraph, p)] : parseMarkdownLite(widget.text);
    final code = blocks.where((b) => b.kind == MdKind.code).firstOrNull;
    final words = [
      for (final b in blocks)
        if (b.kind != MdKind.code) b.kind == MdKind.bullet || b.kind == MdKind.numbered ? '• ${b.text}' : b.text
    ];
    // Nothing is lost by the closed form: one paragraph, then at most one short piece of code.
    final simple = words.length <= 1 && (code == null || (identical(blocks.last, code) && blocks.length <= 2 && '\n'.allMatches(code.text).length < _codeLines));
    final theme = Theme.of(context);
    final base = theme.textTheme.bodyLarge!.copyWith(height: 1.4);
    final mono = base.copyWith(fontFamily: 'monospace', fontFamilyFallback: const ['Roboto Mono', 'Courier'], fontSize: (base.fontSize ?? 16) - 2, backgroundColor: theme.colorScheme.surfaceContainerHighest);
    final muted = base.copyWith(color: theme.colorScheme.onSurfaceVariant, fontWeight: FontWeight.w600);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      if (words.isNotEmpty)
        LayoutBuilder(builder: (context, box) {
          final spans = widget.plain ? [TextSpan(text: words.join(' '), style: base)] : inlineSpans(words.join(' '), base, mono);
          final cut = _cut(context, spans, muted, box.maxWidth, simple);
          if (cut == null) return Text.rich(TextSpan(children: spans));
          return Semantics(
            button: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _show,
              child: Text.rich(
                TextSpan(children: [...cutSpans(spans, cut), TextSpan(text: _more, style: muted)]),
                maxLines: widget.lines + 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          );
        }),
      if (code != null)
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: GestureDetector(onTap: simple ? null : _show, child: MarkdownLite('```\n${code.text.split('\n').take(_codeLines).join('\n')}\n```')),
        ),
    ]);
  }

  static const _codeLines = 8;
  static const _more = '… more';

  /// Where to cut the text so "… more" still fits on the last line; null when all of it fits and nothing
  /// else is hidden.
  int? _cut(BuildContext context, List<InlineSpan> spans, TextStyle tailStyle, double width, bool simple) {
    final dir = Directionality.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    final full = TextPainter(text: TextSpan(children: spans), textDirection: dir, textScaler: scaler, maxLines: widget.lines)..layout(maxWidth: width);
    final tail = TextPainter(text: TextSpan(text: '$_more ', style: tailStyle), textDirection: dir, textScaler: scaler)..layout();
    try {
      final all = TextSpan(children: spans).toPlainText();
      if (!full.didExceedMaxLines) return simple ? null : all.length;
      final x = dir == TextDirection.rtl ? tail.width : width - tail.width;
      final at = full.getPositionForOffset(Offset(x, full.height - 2)).offset.clamp(0, all.length);
      final space = all.lastIndexOf(' ', at);
      return space > 0 ? space : at;
    } finally {
      full.dispose();
      tail.dispose();
    }
  }
}

/// Paragraphs without any formatting.
class PlainText extends StatelessWidget {
  const PlainText(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        for (final (i, p) in text.split('\n\n').indexed)
          Padding(padding: EdgeInsets.only(top: i == 0 ? 0 : 8), child: Text(p, style: Theme.of(context).textTheme.bodyLarge!.copyWith(height: 1.4))),
      ]);
}

/// The first [length] characters of a line of text spans, styles kept.
List<InlineSpan> cutSpans(List<InlineSpan> spans, int length) {
  final out = <InlineSpan>[];
  var left = length;
  for (final s in spans) {
    if (left <= 0) break;
    final text = (s as TextSpan).text ?? '';
    out.add(text.length <= left ? s : TextSpan(text: text.substring(0, left), style: s.style));
    left -= text.length;
  }
  return out;
}

/// "Think first": the question, then a button that shows the answer.
class QuestionFirst extends StatefulWidget {
  const QuestionFirst({super.key, required this.id, required this.question, required this.answer});
  final String id;
  final String question;
  final String answer;

  @override
  State<QuestionFirst> createState() => _QuestionFirstState();
}

class _QuestionFirstState extends State<QuestionFirst> {
  late bool _open = PageStorage.maybeOf(context)?.readState(context, identifier: 'answer ${widget.id}') as bool? ?? false;

  @override
  Widget build(BuildContext context) => AnimatedSize(
        duration: const Duration(milliseconds: 180),
        alignment: Alignment.topCenter,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          MarkdownLite(widget.question),
          if (_open)
            MarkdownLite(widget.answer)
          else
            OutlinedButton(
              style: OutlinedButton.styleFrom(side: BorderSide(color: Theme.of(context).colorScheme.primary)),
              onPressed: () {
                PageStorage.maybeOf(context)?.writeState(context, true, identifier: 'answer ${widget.id}');
                setState(() => _open = true);
              },
              child: const Text('Show the answer'),
            ),
        ]),
      );
}
