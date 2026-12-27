import 'package:flutter/material.dart';

/// The small Markdown subset posts use: headings, paragraphs, lists, **bold**, *italic*, `code`,
/// and fenced code blocks (kept line for line, always left-to-right).
enum MdKind { heading, paragraph, bullet, numbered, code }

class MdBlock {
  const MdBlock(this.kind, this.text, {this.level = 0});
  final MdKind kind;
  final String text;
  final int level;
}

final _heading = RegExp(r'^(#{1,6})\s+(.*)$');
final _bullet = RegExp(r'^\s*[-*]\s+(.*)$');
final _numbered = RegExp(r'^\s*\d+[.)]\s+(.*)$');

List<MdBlock> parseMarkdownLite(String src) {
  final out = <MdBlock>[];
  final para = <String>[];
  void flush() {
    if (para.isNotEmpty) out.add(MdBlock(MdKind.paragraph, para.join(' ')));
    para.clear();
  }

  final lines = src.replaceAll('\r\n', '\n').split('\n');
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    if (line.trimLeft().startsWith('```')) {
      flush();
      final code = <String>[];
      i++;
      while (i < lines.length && !lines[i].trimLeft().startsWith('```')) {
        code.add(lines[i]);
        i++;
      }
      out.add(MdBlock(MdKind.code, code.join('\n')));
      continue;
    }
    if (line.trim().isEmpty) {
      flush();
      continue;
    }
    final h = _heading.firstMatch(line);
    if (h != null) {
      flush();
      out.add(MdBlock(MdKind.heading, h[2]!.trim(), level: h[1]!.length));
      continue;
    }
    final b = _bullet.firstMatch(line);
    if (b != null) {
      flush();
      out.add(MdBlock(MdKind.bullet, b[1]!.trim()));
      continue;
    }
    final n = _numbered.firstMatch(line);
    if (n != null) {
      flush();
      out.add(MdBlock(MdKind.numbered, n[1]!.trim()));
      continue;
    }
    para.add(line.trim());
  }
  flush();
  return out;
}

final _inline = RegExp(r'\*\*(.+?)\*\*|`([^`]+)`|\*(.+?)\*');

List<InlineSpan> inlineSpans(String text, TextStyle base, TextStyle code) {
  final spans = <InlineSpan>[];
  var at = 0;
  for (final m in _inline.allMatches(text)) {
    if (m.start > at) spans.add(TextSpan(text: text.substring(at, m.start), style: base));
    if (m[1] != null) {
      spans.add(TextSpan(text: m[1], style: base.copyWith(fontWeight: FontWeight.w700)));
    } else if (m[2] != null) {
      spans.add(TextSpan(text: m[2], style: code));
    } else {
      spans.add(TextSpan(text: m[3], style: base.copyWith(fontStyle: FontStyle.italic)));
    }
    at = m.end;
  }
  if (at < text.length) spans.add(TextSpan(text: text.substring(at), style: base));
  return spans;
}

/// [src] without its Markdown marks, for other apps.
String plainText(String src) => [
      for (final b in parseMarkdownLite(src))
        if (b.kind == MdKind.code) b.text else '${b.kind == MdKind.bullet || b.kind == MdKind.numbered ? '• ' : ''}${TextSpan(children: inlineSpans(b.text, const TextStyle(), const TextStyle())).toPlainText()}'
    ].join('\n\n');

class MarkdownLite extends StatelessWidget {
  const MarkdownLite(this.text, {super.key, this.style});

  final String text;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final base = style ?? theme.textTheme.bodyLarge!.copyWith(height: 1.45);
    final mono = base.copyWith(fontFamily: 'monospace', fontFamilyFallback: const ['Roboto Mono', 'Courier'], fontSize: (base.fontSize ?? 16) - 2);
    final inlineCode = mono.copyWith(backgroundColor: theme.colorScheme.surfaceContainerHighest);
    final children = <Widget>[];
    var number = 0;
    for (final b in parseMarkdownLite(text)) {
      number = b.kind == MdKind.numbered ? number + 1 : 0;
      final Widget w = switch (b.kind) {
        MdKind.heading => Text.rich(TextSpan(children: inlineSpans(b.text, base.copyWith(fontSize: b.level <= 2 ? 19 : 17, fontWeight: FontWeight.w700), inlineCode))),
        MdKind.paragraph => Text.rich(TextSpan(children: inlineSpans(b.text, base, inlineCode))),
        MdKind.bullet || MdKind.numbered => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 22, child: Text(b.kind == MdKind.bullet ? '•' : '$number.', style: base)),
            Expanded(child: Text.rich(TextSpan(children: inlineSpans(b.text, base, inlineCode)))),
          ]),
        MdKind.code => Directionality(
            textDirection: TextDirection.ltr,
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: theme.colorScheme.surfaceContainerHighest, borderRadius: BorderRadius.circular(10)),
              child: SingleChildScrollView(scrollDirection: Axis.horizontal, child: Text(b.text, style: mono, softWrap: false)),
            ),
          ),
      };
      children.add(Padding(padding: const EdgeInsets.only(bottom: 8), child: w));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: children);
  }
}
