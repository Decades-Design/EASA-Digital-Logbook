import 'package:flutter/material.dart';

enum TabGlyph { lines, ring, bars, sliders }

/// The redesign's own tab icons: plain strokes, matched to the bars, rings and
/// rules used on the screens they open.
class TabIcon extends StatelessWidget {
  const TabIcon(this.glyph, {super.key, required this.color});

  final TabGlyph glyph;
  final Color color;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: const Size.square(22),
    painter: _GlyphPainter(glyph: glyph, color: color),
  );
}

class _GlyphPainter extends CustomPainter {
  const _GlyphPainter({required this.glyph, required this.color});

  final TabGlyph glyph;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round;
    final fill = Paint()..color = color;
    void line(double x1, double y1, double x2, double y2) =>
        canvas.drawLine(Offset(x1, y1), Offset(x2, y2), stroke);
    switch (glyph) {
      case TabGlyph.lines:
        line(2, 5, 20, 5);
        line(2, 11, 20, 11);
        line(2, 17, 13, 17);
      case TabGlyph.ring:
        canvas.drawCircle(size.center(Offset.zero), 8.5, stroke);
      case TabGlyph.bars:
        stroke.strokeWidth = 3.4;
        line(4, 15, 4, 18.5);
        line(11, 9, 11, 18.5);
        line(18, 4, 18, 18.5);
      case TabGlyph.sliders:
        line(2, 6.5, 20, 6.5);
        line(2, 15.5, 20, 15.5);
        canvas.drawCircle(const Offset(8, 6.5), 3.8, fill);
        canvas.drawCircle(const Offset(14, 15.5), 3.8, fill);
    }
  }

  @override
  bool shouldRepaint(_GlyphPainter old) =>
      old.glyph != glyph || old.color != color;
}
