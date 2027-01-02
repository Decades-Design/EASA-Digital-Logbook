import 'dart:convert';
import 'dart:math';

import '../domain/model/calendar_date.dart';

/// A signature as drawn with a finger: the strokes, each a list of points with
/// y running down, in whatever units they were drawn in.
///
/// The pilot may keep one on the device to use again. Having one never signs
/// anything: each export is certified by the pilot confirming it for that
/// export's own dates.
class PilotSignature {
  const PilotSignature(this.strokes);

  /// Reads what [toJson] wrote. Null for anything else: a damaged signature is
  /// drawn again, not repaired.
  static PilotSignature? tryParse(String? json) {
    if (json == null) return null;
    try {
      final strokes = [
        for (final stroke in jsonDecode(json) as List)
          [
            for (final point in stroke as List)
              if (point case [final num x, final num y])
                Point(x.toDouble(), y.toDouble())
              else
                throw FormatException('not a point', point),
          ],
      ];
      return strokes.isEmpty || strokes.any((stroke) => stroke.isEmpty)
          ? null
          : PilotSignature(strokes);
    } on Object {
      return null;
    }
  }

  final List<List<Point<double>>> strokes;

  /// To a tenth of the unit it was drawn in, finer than the pen is wide.
  String toJson() => jsonEncode([
    for (final stroke in strokes)
      [
        for (final p in stroke)
          [(p.x * 10).round() / 10, (p.y * 10).round() / 10],
      ],
  ]);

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

/// A signature given for one export, and the day the pilot gave it. The UK CAA
/// wants the date beside it.
class DatedSignature {
  const DatedSignature(this.signature, {required this.on});

  final PilotSignature signature;
  final CalendarDate on;
}
