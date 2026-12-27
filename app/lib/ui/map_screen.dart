import 'package:flutter/material.dart';

import '../core/map_model.dart';
import 'app_scope.dart';
import 'feed_screen.dart' show EmptyMessage;

const _cellW = 170.0, _cellH = 64.0, _boxW = 140.0, _boxH = 46.0, _pad = 16.0;

/// The Map tab (design §5.8): Graph (boxes + arrows, zoom, filter by book, "in 2 books") or
/// Learning path (topics with % and "next").
class MapScreen extends StatefulWidget {
  const MapScreen({super.key});

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  bool _graph = true;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final model = state.mapModel;
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Map', style: TextStyle(fontWeight: FontWeight.w800)),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: SegmentedButton<bool>(
              showSelectedIcon: false,
              segments: const [ButtonSegment(value: true, label: Text('Graph')), ButtonSegment(value: false, label: Text('Path'))],
              selected: {_graph},
              onSelectionChanged: (v) => setState(() => _graph = v.first),
            ),
          ),
        ],
      ),
      body: model == null || model.nodes.isEmpty && state.mapBook == null
          ? ListView(children: const [
              EmptyMessage(icon: Icons.hub_outlined, title: 'No map yet', text: 'Add a book in Library. Its concept map grows here as the book is read.'),
            ])
          : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              SizedBox(
                height: 48,
                child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12), children: [
                  _chip(context, 'All', state.mapBook == null, () => state.setMapBook(null)),
                  for (final b in state.books)
                    _chip(context, b.paused ? '${_short(b.title)} · paused' : _short(b.title), state.mapBook == b.id, () => state.setMapBook(b.id),
                        dim: b.paused),
                ]),
              ),
              Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 6), child: _Legend(theme)),
              Expanded(child: _graph ? _Graph(model) : _Path(model)),
            ]),
    );
  }

  static String _short(String title) => title.length > 28 ? '${title.substring(0, 27)}…' : title;

  Widget _chip(BuildContext context, String label, bool selected, VoidCallback onTap, {bool dim = false}) => Padding(
        padding: const EdgeInsets.only(right: 8),
        child: Opacity(opacity: dim ? 0.6 : 1, child: ChoiceChip(label: Text(label), selected: selected, onSelected: (_) => onTap())),
      );
}

class _Legend extends StatelessWidget {
  const _Legend(this.theme);
  final ThemeData theme;

  @override
  Widget build(BuildContext context) {
    final p = theme.colorScheme.primary;
    final style = theme.textTheme.labelSmall!.copyWith(color: theme.colorScheme.onSurfaceVariant);
    Widget dot(Color fill, Color border) =>
        Container(width: 10, height: 10, margin: const EdgeInsets.only(right: 4), decoration: BoxDecoration(color: fill, shape: BoxShape.circle, border: Border.all(color: border)));
    return Wrap(spacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [
      Row(mainAxisSize: MainAxisSize.min, children: [dot(Colors.transparent, theme.colorScheme.outline), Text('not seen', style: style)]),
      Row(mainAxisSize: MainAxisSize.min, children: [dot(p.withValues(alpha: 0.3), p), Text('seen', style: style)]),
      Row(mainAxisSize: MainAxisSize.min, children: [dot(p, p), Text('passed', style: style)]),
      Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.bookmark, size: 12, color: p), Text(' next', style: style)]),
    ]);
  }
}

class _Graph extends StatefulWidget {
  const _Graph(this.model);
  final MapModel model;

  @override
  State<_Graph> createState() => _GraphState();
}

class _GraphState extends State<_Graph> {
  final _view = TransformationController();
  String? _centredOn;
  MapModel? _builtFor;
  Widget? _built;

  @override
  void dispose() {
    _view.dispose();
    super.dispose();
  }

  /// Opens (and re-opens when "next" changes) with the next concept in view, not the far left.
  void _centre(Map<String, Offset> at, Size viewport) {
    final id = widget.model.nextId;
    if (id == _centredOn) return;
    _centredOn = id;
    final p = id == null ? null : at[id];
    if (p == null) return;
    final dx = (viewport.width / 2 - (p.dx + _boxW / 2)).clamp(-double.maxFinite, 0.0);
    final dy = (viewport.height / 3 - (p.dy + _boxH / 2)).clamp(-double.maxFinite, 0.0);
    _view.value = Matrix4.translationValues(dx, dy, 0);
  }

  @override
  Widget build(BuildContext context) {
    final model = widget.model;
    final scheme = Theme.of(context).colorScheme;
    final at = {for (final n in model.nodes) n.id: Offset(_pad + n.col * _cellW, _pad + n.row * _cellH)};
    final size = Size(_pad * 2 + model.columns * _cellW, _pad * 2 + model.rows * _cellH);
    // The same widget instance for the same model: feed actions that notify AppState don't rebuild
    // or relayout thousands of node boxes in this (always mounted) tab (M6 review I-4).
    if (!identical(model, _builtFor) || _built == null) {
      _builtFor = model;
      _built = SizedBox.fromSize(
        size: size,
        child: Stack(children: [
          Positioned.fill(child: CustomPaint(painter: _MapArrows(model.edges, at, scheme.outline))),
          for (final n in model.nodes) Positioned(left: at[n.id]!.dx, top: at[n.id]!.dy, width: _boxW, height: _boxH, child: _NodeBox(n)),
        ]),
      );
    }
    return LayoutBuilder(builder: (context, box) {
      _centre(at, box.biggest);
      return InteractiveViewer(
        transformationController: _view,
        constrained: false,
        minScale: 0.3,
        maxScale: 2.5,
        boundaryMargin: const EdgeInsets.all(120),
        child: _built!,
      );
    });
  }
}

class _NodeBox extends StatelessWidget {
  const _NodeBox(this.n);
  final MapNode n;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final passed = n.state == ConceptState.passed;
    final fill = switch (n.state) {
      ConceptState.passed => scheme.primary,
      ConceptState.seen => scheme.primary.withValues(alpha: 0.22),
      ConceptState.notSeen => scheme.surfaceContainer,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: n.next ? scheme.primary : (n.state == ConceptState.notSeen ? scheme.outlineVariant : scheme.primary), width: n.next ? 3 : 1),
      ),
      child: Row(children: [
        Expanded(
          child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(n.name,
                maxLines: n.inOtherBook ? 1 : 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, height: 1.15, fontWeight: FontWeight.w600, color: passed ? scheme.onPrimary : scheme.onSurface)),
            if (n.inOtherBook)
              Text('2 books', style: TextStyle(fontSize: 9, color: passed ? scheme.onPrimary : scheme.onSurfaceVariant)),
          ]),
        ),
        if (n.next) Icon(Icons.bookmark, size: 16, color: scheme.primary),
      ]),
    );
  }
}

class _MapArrows extends CustomPainter {
  _MapArrows(this.edges, this.at, this.color);
  final List<MapEdge> edges;
  final Map<String, Offset> at;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..color = color
      ..strokeWidth = 1.2
      ..style = PaintingStyle.stroke;
    for (final e in edges) {
      final a = at[e.from], b = at[e.to];
      if (a == null || b == null) continue;
      final start = a + const Offset(_boxW, _boxH / 2);
      final end = b + const Offset(0, _boxH / 2);
      final mid = (start.dx + end.dx) / 2;
      canvas.drawPath(Path()..moveTo(start.dx, start.dy)..cubicTo(mid, start.dy, mid, end.dy, end.dx, end.dy), line);
      canvas.drawPath(
          Path()
            ..moveTo(end.dx, end.dy)
            ..lineTo(end.dx - 6, end.dy - 4)
            ..lineTo(end.dx - 6, end.dy + 4)
            ..close(),
          Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(_MapArrows old) => !identical(old.edges, edges) || old.color != color;
}

class _Path extends StatelessWidget {
  const _Path(this.model);
  final MapModel model;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
      itemCount: model.path.length,
      itemBuilder: (context, i) {
        final t = model.path[i];
        return Card(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text(t.title, style: theme.textTheme.titleMedium!.copyWith(fontWeight: FontWeight.w700))),
                Text('${(t.percent * 100).round()}%', style: theme.textTheme.labelLarge!.copyWith(color: scheme.primary)),
              ]),
              const SizedBox(height: 6),
              ClipRRect(borderRadius: BorderRadius.circular(3), child: LinearProgressIndicator(value: t.percent, minHeight: 6)),
              const SizedBox(height: 8),
              for (final s in t.steps)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(children: [
                    Icon(
                      s.next
                          ? Icons.play_circle
                          : switch (s.state) {
                              ConceptState.passed => Icons.check_circle,
                              ConceptState.seen => Icons.radio_button_checked,
                              ConceptState.notSeen => Icons.radio_button_unchecked,
                            },
                      size: 20,
                      color: s.state == ConceptState.notSeen && !s.next ? scheme.outline : scheme.primary,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(s.next ? '${s.name} · next' : s.name,
                          style: theme.textTheme.bodyMedium!.copyWith(fontWeight: s.next ? FontWeight.w700 : FontWeight.w400)),
                    ),
                  ]),
                ),
            ]),
          ),
        );
      },
    );
  }
}
