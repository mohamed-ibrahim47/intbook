import 'package:flutter/material.dart';

/// The E3 icon (docs/mockups/icon-v4.html): a bookmark-ribbon "I" beside a rounded bold "B",
/// white on a black rounded square. Drawn from the mockup's 120×120 SVG.
class IntBookLogo extends StatelessWidget {
  const IntBookLogo({super.key, this.size = 48, this.background = true});

  final double size;

  /// False draws only the white letters (for use on an existing black surface).
  final bool background;

  @override
  Widget build(BuildContext context) =>
      SizedBox.square(dimension: size, child: CustomPaint(painter: LogoPainter(background: background)));
}

class LogoPainter extends CustomPainter {
  const LogoPainter({this.background = true, this.color = const Color(0xFFFFFFFF)});

  final bool background;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 120, size.height / 120);
    if (background) {
      canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(0, 0, 120, 120), const Radius.circular(28)),
          Paint()..color = const Color(0xFF000000));
    }
    final fill = Paint()..color = color;
    final ribbon = Path()
      ..moveTo(18, 27)
      ..arcToPoint(const Offset(25, 20), radius: const Radius.circular(7))
      ..lineTo(30, 20)
      ..arcToPoint(const Offset(37, 27), radius: const Radius.circular(7))
      ..lineTo(37, 102)
      ..lineTo(27.5, 92)
      ..lineTo(18, 102)
      ..close();
    canvas.drawPath(ribbon, fill);
    canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(43, 20, 17, 80), const Radius.circular(7)), fill);
    final b = Path()
      ..moveTo(51, 28.5)
      ..lineTo(72, 28.5)
      ..arcToPoint(const Offset(72, 60), radius: const Radius.circular(15.75))
      ..lineTo(51, 60)
      ..moveTo(51, 60)
      ..lineTo(75, 60)
      ..arcToPoint(const Offset(75, 91.5), radius: const Radius.circular(15.75))
      ..lineTo(51, 91.5);
    canvas.drawPath(
        b,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 17
          ..strokeJoin = StrokeJoin.round);
  }

  @override
  bool shouldRepaint(LogoPainter old) => old.background != background || old.color != color;
}
