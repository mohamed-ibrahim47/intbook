import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/post.dart';

/// Lays a diagram out left to right: each node's column is its longest path from a source (cycles
/// are cut after n rounds); a column with too many nodes wraps into extra columns. Pure, for tests.
Map<String, Rect> layoutDiagram(Diagram d, Size size, {double minRowHeight = 40}) {
  final ids = [for (final n in d.nodes) n.id];
  if (ids.isEmpty) return const {};
  final layer = {for (final id in ids) id: 0};
  for (var round = 0; round < ids.length; round++) {
    var changed = false;
    for (final e in d.edges) {
      if (e.from == e.to) continue;
      final want = layer[e.from]! + 1;
      if (want > layer[e.to]! && want < ids.length) {
        layer[e.to] = want;
        changed = true;
      }
    }
    if (!changed) break;
  }
  final maxRows = math.max(1, (size.height / minRowHeight).floor());
  final columns = <List<String>>[];
  for (final l in (layer.values.toSet().toList()..sort())) {
    final members = [for (final id in ids) if (layer[id] == l) id];
    for (var i = 0; i < members.length; i += maxRows) {
      columns.add(members.sublist(i, math.min(i + maxRows, members.length)));
    }
  }
  final colW = size.width / columns.length;
  final out = <String, Rect>{};
  for (var c = 0; c < columns.length; c++) {
    final col = columns[c];
    final rowH = size.height / col.length;
    final w = colW * (columns.length == 1 ? 0.7 : 0.78);
    final h = math.min(rowH * 0.78, 52.0);
    for (var r = 0; r < col.length; r++) {
      final center = Offset(colW * (c + 0.5), rowH * (r + 0.5));
      out[col[r]] = Rect.fromCenter(center: center, width: w, height: h);
    }
  }
  return out;
}

/// Boxes and arrows (design §5.4: diagrams are drawn, never generated images).
class DiagramView extends StatelessWidget {
  const DiagramView(this.diagram, {super.key, this.height = 220});

  final Diagram diagram;
  final double height;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // [height] applies only where the parent leaves the height open; a bounded parent wins.
    return LayoutBuilder(builder: (context, outer) => SizedBox(
      height: outer.maxHeight.isFinite && outer.maxHeight < height ? outer.maxHeight : height,
      child: LayoutBuilder(builder: (context, box) {
        final size = Size(box.maxWidth.isFinite ? box.maxWidth : 320, box.maxHeight);
        final rects = layoutDiagram(diagram, size);
        final labels = {for (final n in diagram.nodes) n.id: n.label};
        return Stack(children: [
          Positioned.fill(child: CustomPaint(painter: _Arrows(diagram, rects, scheme.onSurfaceVariant))),
          for (final e in rects.entries)
            Positioned.fromRect(
              rect: e.value,
              child: _NodeBox(label: labels[e.key] ?? e.key, highlight: diagram.highlight.contains(e.key)),
            ),
        ]);
      }),
    ));
  }
}

class _NodeBox extends StatelessWidget {
  const _NodeBox({required this.label, required this.highlight});
  final String label;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return LayoutBuilder(builder: (context, box) {
      final font = (box.maxHeight / 3.2).clamp(8.0, 13.0);
      return Container(
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 4),
        decoration: BoxDecoration(
          color: highlight ? scheme.primary.withValues(alpha: 0.22) : scheme.surfaceContainer,
          border: Border.all(color: highlight ? scheme.primary : scheme.outlineVariant, width: highlight ? 1.6 : 1),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(label,
            textAlign: TextAlign.center,
            maxLines: box.maxHeight > 30 ? 2 : 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: font, fontWeight: FontWeight.w600, color: scheme.onSurface, height: 1.15)),
      );
    });
  }
}

class _Arrows extends CustomPainter {
  _Arrows(this.d, this.rects, this.color);
  final Diagram d;
  final Map<String, Rect> rects;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..color = color
      ..strokeWidth = 1.4
      ..style = PaintingStyle.stroke;
    final head = Paint()..color = color;
    for (final e in d.edges) {
      final a = rects[e.from], b = rects[e.to];
      if (a == null || b == null || e.from == e.to) continue;
      final forward = b.left >= a.right;
      final start = forward ? a.centerRight : a.bottomCenter;
      final end = forward ? b.centerLeft : b.topCenter;
      final path = Path()..moveTo(start.dx, start.dy);
      if (forward) {
        final mid = (start.dx + end.dx) / 2;
        path.cubicTo(mid, start.dy, mid, end.dy, end.dx, end.dy);
      } else {
        final bend = math.max(a.right, b.right) + 18;
        path.cubicTo(bend, start.dy, bend, end.dy, end.dx, end.dy);
      }
      canvas.drawPath(path, line);
      final dir = forward ? 0.0 : math.pi / 2;
      final tip = end;
      final arrow = Path()
        ..moveTo(tip.dx, tip.dy)
        ..lineTo(tip.dx - 7 * math.cos(dir - 0.45), tip.dy - 7 * math.sin(dir - 0.45))
        ..lineTo(tip.dx - 7 * math.cos(dir + 0.45), tip.dy - 7 * math.sin(dir + 0.45))
        ..close();
      canvas.drawPath(arrow, head);
    }
  }

  @override
  bool shouldRepaint(_Arrows old) => old.d != d || old.rects != rects || old.color != color;
}
