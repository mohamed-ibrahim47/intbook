import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// Pictures like those in books, drawn here: no book's figure is kept in the repository.
Future<Uint8List> _png(Size size, void Function(Canvas c) draw) async {
  final rec = ui.PictureRecorder();
  final c = Canvas(rec)..drawColor(Colors.white, BlendMode.src);
  draw(c);
  final png = await (await rec.endRecording().toImage(size.width.round(), size.height.round())).toByteData(format: ui.ImageByteFormat.png);
  return png!.buffer.asUint8List();
}

void _text(Canvas c, String s, Offset at, {bool bold = false, bool centre = false, String font = 'Roboto'}) {
  final t = TextPainter(
      text: TextSpan(text: s, style: TextStyle(color: Colors.black, fontSize: 30, fontFamily: font, fontWeight: bold ? FontWeight.w700 : FontWeight.w400)),
      textDirection: TextDirection.ltr)
    ..layout();
  t.paint(c, centre ? at - Offset(t.width / 2, t.height / 2) : at);
}

/// 1000 × 420: one write on its way to two followers.
Future<Uint8List> drawnFigure() => _png(const Size(1000, 420), (c) {
      final line = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..color = Colors.black;
      void box(Rect r, String name, [Color fill = Colors.white]) {
        c
          ..drawRect(r, Paint()..color = fill)
          ..drawRect(r, line);
        _text(c, name, r.center, centre: true);
      }

      void arrow(Offset a, Offset b) => c
        ..drawLine(a, b, line)
        ..drawLine(b, b + const Offset(-16, -12), line)
        ..drawLine(b, b + const Offset(-16, 12), line);

      box(const Rect.fromLTWH(20, 150, 240, 120), 'Producer');
      box(const Rect.fromLTWH(380, 150, 220, 120), 'Leader', const Color(0xFFB9D3EC));
      box(const Rect.fromLTWH(740, 40, 240, 120), 'Follower');
      box(const Rect.fromLTWH(740, 260, 240, 120), 'Follower');
      arrow(const Offset(270, 210), const Offset(370, 210));
      arrow(const Offset(610, 190), const Offset(730, 110));
      arrow(const Offset(610, 230), const Offset(730, 310));
    });

/// 1000 × 330: what each setting can lose.
Future<Uint8List> drawnTable() => _png(const Size(1000, 330), (c) {
      const rows = [
        ['Setting', 'Waits for', 'Can lose data'],
        ['acks=0', 'nobody', 'yes, at any time'],
        ['acks=1', 'the leader', 'if the leader dies'],
        ['acks=all', 'every good copy', 'no'],
      ];
      for (final (y, row) in rows.indexed) {
        for (final (x, cell) in row.indexed) {
          _text(c, cell, Offset(12 + [0, 240, 620][x] * 1.0, 20 + y * 80), bold: y == 0);
        }
        if (y > 0) c.drawLine(Offset(0, y * 80 - 2), Offset(1000, y * 80 - 2), Paint()..color = const Color(0xFFBBBBBB));
      }
    });
