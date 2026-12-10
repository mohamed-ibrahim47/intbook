import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/core/post.dart';
import 'package:intbook/ui/diagram_view.dart';
import 'package:intbook/ui/markdown_lite.dart';
import 'package:intbook/ui/theme.dart';

Diagram diagram(List<String> ids, List<(String, String)> edges, {Set<String> hi = const {}}) => Diagram(
      nodes: [for (final i in ids) DiagramNode(id: i, label: i)],
      edges: [for (final (a, b) in edges) DiagramEdge(from: a, to: b)],
      highlight: hi,
    );

Widget wrap(Widget w) => MaterialApp(theme: intbookTheme(Brightness.dark), home: Scaffold(body: Center(child: w)));

/// Golden captures get the theme's black behind them (a bare RepaintBoundary is transparent).
Widget shot(Widget w) => RepaintBoundary(child: ColoredBox(color: const Color(0xFF000000), child: Padding(padding: const EdgeInsets.all(8), child: w)));

void main() {
  group('markdown-lite', () {
    test('blocks: heading, paragraph joined, list, fenced code keeps its lines', () {
      final blocks = parseMarkdownLite('# Title\nfirst line\nsame paragraph\n\n- one\n- two\n1. first\n```dart\nvoid main() {\n  run();\n}\n```\nafter');
      expect(blocks.map((b) => b.kind), [
        MdKind.heading, MdKind.paragraph, MdKind.bullet, MdKind.bullet, MdKind.numbered, MdKind.code, MdKind.paragraph
      ]);
      expect(blocks[1].text, 'first line same paragraph');
      expect(blocks[5].text, 'void main() {\n  run();\n}');
      expect(blocks[4].text, 'first');
    });

    test('an unclosed fence still renders as code to the end', () {
      final blocks = parseMarkdownLite('intro\n```\nx = 1');
      expect(blocks.last.kind, MdKind.code);
      expect(blocks.last.text, 'x = 1');
    });

    test('inline bold, italic and code become styled spans', () {
      final spans = inlineSpans('a **bold** and *it* with `code` end', const TextStyle(), const TextStyle(fontFamily: 'mono'));
      final texts = spans.map((s) => (s as TextSpan).text).toList();
      expect(texts, ['a ', 'bold', ' and ', 'it', ' with ', 'code', ' end']);
      expect((spans[1] as TextSpan).style!.fontWeight, FontWeight.w700);
      expect((spans[3] as TextSpan).style!.fontStyle, FontStyle.italic);
      expect((spans[5] as TextSpan).style!.fontFamily, 'mono');
    });

    testWidgets('renders code blocks left-to-right and scrollable', (t) async {
      await t.pumpWidget(wrap(const MarkdownLite('para\n```\nlong code line\n```')));
      expect(find.text('long code line'), findsOneWidget);
      final dir = t.widget<Directionality>(find.ancestor(of: find.text('long code line'), matching: find.byType(Directionality)).first);
      expect(dir.textDirection, TextDirection.ltr);
      expect(find.ancestor(of: find.text('long code line'), matching: find.byType(SingleChildScrollView)), findsOneWidget);
    });
  });

  group('diagram layout', () {
    test('edge sources sit left of their targets', () {
      final r = layoutDiagram(diagram(['a', 'b', 'c'], [('a', 'b'), ('b', 'c')]), const Size(300, 200));
      expect(r['a']!.right, lessThanOrEqualTo(r['b']!.left));
      expect(r['b']!.right, lessThanOrEqualTo(r['c']!.left));
    });

    test('12 unconnected nodes fit inside the box without overlapping', () {
      const size = Size(320, 220);
      final ids = [for (var i = 0; i < 12; i++) 'node number $i with a long label'];
      final r = layoutDiagram(diagram(ids, const []), size);
      final rects = r.values.toList();
      for (final a in rects) {
        expect(const Offset(0, 0) & size, predicate<Rect>((box) => box.contains(a.topLeft) && box.contains(a.bottomRight - const Offset(0.01, 0.01))));
        for (final b in rects) {
          if (!identical(a, b)) expect(a.overlaps(b), isFalse);
        }
      }
    });

    test('a cycle does not loop forever and every node gets a box', () {
      final r = layoutDiagram(diagram(['a', 'b', 'c'], [('a', 'b'), ('b', 'c'), ('c', 'a')]), const Size(300, 200));
      expect(r.keys.toSet(), {'a', 'b', 'c'});
    });

    testWidgets('12 nodes with long labels render without overflow errors', (t) async {
      final ids = [for (var i = 0; i < 12; i++) 'a really long label for node $i that wraps'];
      await t.pumpWidget(wrap(SizedBox(width: 320, child: DiagramView(diagram(ids, [(ids[0], ids[1])])))));
      expect(t.takeException(), isNull);
    });

    testWidgets('diagram golden', (t) async {
      final d = diagram(['Producer', 'Leader', 'Follower 1', 'Follower 2'],
          [('Producer', 'Leader'), ('Leader', 'Follower 1'), ('Leader', 'Follower 2')], hi: {'Leader'});
      await t.pumpWidget(wrap(shot(SizedBox(width: 360, child: DiagramView(d)))));
      await expectLater(find.byType(RepaintBoundary).last, matchesGoldenFile('goldens/diagram.png'));
    });

    testWidgets('markdown golden', (t) async {
      await t.pumpWidget(wrap(shot(const SizedBox(
          width: 360,
          child: MarkdownLite('## Leaders\nAll writes go to the **leader** first, then *followers* copy the `log`.\n\n'
              '- ordered writes\n- one leader per partition\n```java\nproducer.send(record);\n```')))));
      await expectLater(find.byType(RepaintBoundary).last, matchesGoldenFile('goldens/markdown.png'));
    });
  });
}
