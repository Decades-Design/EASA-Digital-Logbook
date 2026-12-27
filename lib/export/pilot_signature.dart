import 'dart:math';

/// A signature as drawn with a finger: the strokes, each a list of points with
/// y running down, in whatever units they were drawn in.
///
/// Never stored. The pilot draws it afresh for each export, because drawing it
/// is what certifies those entries: one kept and reapplied would certify pages
/// nobody had looked at.
class PilotSignature {
  const PilotSignature(this.strokes);

  final List<List<Point<double>>> strokes;

  /// The strokes scaled to sit centred on the bottom edge of a box, as large as
  /// fits without changing their proportions.
  List<List<Point<double>>> fittedTo(double width, double height) {
    final points = strokes.expand((stroke) => stroke);
    if (points.isEmpty) return const [];
    final left = points.map((p) => p.x).reduce(min);
    final right = points.map((p) => p.x).reduce(max);
    final top = points.map((p) => p.y).reduce(min);
    final bottom = points.map((p) => p.y).reduce(max);
    // A flat or upright line has no size one way, and a dot has none at all.
    final scale = min(
      width / max(right - left, 1),
      height / max(bottom - top, 1),
    );
    final offset = (width - (right - left) * scale) / 2;
    return [
      for (final stroke in strokes)
        [
          for (final p in stroke)
            Point(
              offset + (p.x - left) * scale,
              height - (bottom - p.y) * scale,
            ),
        ],
    ];
  }
}
