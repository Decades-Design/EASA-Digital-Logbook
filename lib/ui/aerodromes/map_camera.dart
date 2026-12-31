import 'dart:math';
import 'dart:ui';

import '../../domain/aerodromes/world_map.dart';

/// The part of the world map on the screen: [center] on the map, which is 1 wide
/// and 1 high, and how many pixels that 1 takes. The world repeats sideways, so
/// that flights across the Pacific are not torn apart.
class MapCamera {
  const MapCamera(this.center, this.scale);

  /// The camera that shows all of [points], as given by [mapPoint].
  factory MapCamera.showing(Iterable<Point<double>> points, Size size) {
    if (points.isEmpty) {
      // Europe and Africa, wherever the shape of the screen cuts the rest off.
      return MapCamera(const Offset(0.53, 0.42), size.longestSide).within(size);
    }
    // The widest gap between two neighbours, going round the world, is the part
    // to leave out.
    final xs = points.map((p) => p.x).toSet().toList()..sort();
    var left = xs.first;
    var width = xs.last - xs.first;
    for (var i = 1; i < xs.length; i++) {
      final around = 1 - (xs[i] - xs[i - 1]);
      if (around < width) {
        left = xs[i];
        width = around;
      }
    }
    final ys = points.map((p) => p.y);
    final top = ys.reduce(min);
    final height = ys.reduce(max) - top;
    double fit(double pixels, double part) =>
        max(pixels - 2 * _margin, 1) / max(part, 1e-9);
    return MapCamera(
      Offset(left + width / 2, top + height / 2),
      min(_closestFit, min(fit(size.width, width), fit(size.height, height))),
    ).within(size);
  }

  /// Room around the outermost dots, for their codes and the map's buttons.
  static const _margin = 56.0;

  /// As far in as showing everything goes, so that one aerodrome still has some
  /// recognisable coast or border around it: a phone's width is about 200 nm in
  /// southern Europe.
  static const _closestFit = 1.0 * (1 << 15);

  /// Any closer would show how roughly the coast is drawn.
  static const maxScale = 1.0 * (1 << 17);

  final Offset center;
  final double scale;

  /// Kept to the map: at least once round the world across the screen, and not
  /// past the top or bottom unless the screen is taller than the whole map.
  MapCamera within(Size size) {
    final least = max(1.0, size.width);
    final scale = clampDouble(this.scale, least, max(least, maxScale));
    final half = min(0.5, size.height / 2 / scale);
    return MapCamera(
      Offset(
        center.dx - center.dx.floor(),
        clampDouble(center.dy, half, 1 - half),
      ),
      scale,
    );
  }

  /// Where [point] is drawn: of its copies, the one nearest the middle.
  Offset toScreen(Point<double> point, Size size) {
    final across = point.x - center.dx;
    return Offset(
      (across - across.round()) * scale + size.width / 2,
      (point.y - center.dy) * scale + size.height / 2,
    );
  }

  MapCamera movedBy(Offset pixels) => MapCamera(center - pixels / scale, scale);

  /// Zoomed by [factor], with what is at [focus] on the screen staying there.
  MapCamera zoomedBy(double factor, Offset focus, Size size) {
    final to = MapCamera(center, scale * factor).within(size).scale;
    final fromMiddle = focus - size.center(Offset.zero);
    return MapCamera(center + fromMiddle / scale - fromMiddle / to, to);
  }

  /// Part of the way from [a] to [b], the short way round the world.
  static MapCamera lerp(MapCamera a, MapCamera b, double t) {
    final across = b.center.dx - a.center.dx;
    final target = Offset(b.center.dx - across.round(), b.center.dy);
    return MapCamera(
      Offset.lerp(a.center, target, t)!,
      a.scale * pow(b.scale / a.scale, t),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is MapCamera && other.center == center && other.scale == scale;

  @override
  int get hashCode => Object.hash(center, scale);
}
