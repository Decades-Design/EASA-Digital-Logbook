import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:easa_digital_log/domain/aerodromes/world_map.dart';
import 'package:easa_digital_log/domain/model/geo_coordinate.dart';

/// Cuts Natural Earth's land, lakes and borders into `assets/map/world.bin`.
/// `assets/map/README.md` says where to download them.
///
///     dart run tool/build_world_map.dart <land> <lakes> <borders> assets/map/world.bin
void main(List<String> args) {
  if (args.length != 4) {
    stderr.writeln(
      'Usage: build_world_map.dart <land.geojson> <lakes.geojson> '
      '<borders.geojson> <output.bin>',
    );
    exitCode = 64;
    return;
  }
  final land = _read(args[0]);
  final lakes = _read(args[1]);
  // The rest are limits at sea and leases, not borders.
  final borders = _read(
    args[2],
    where: (properties) => !const {
      'Overlay limit',
      'Lease limit',
    }.contains(properties['FEATURECLA']),
  );
  final tiles = <MapTile>[];
  for (var level = 0; level < WorldMap.tilesPerSide.length; level++) {
    final landTiles = _tiles(land, level, closed: true);
    final lakeTiles = _tiles(lakes, level, closed: true);
    final borderTiles = _tiles(borders, level, closed: false);
    for (var i = 0; i < landTiles.length; i++) {
      tiles.add(
        MapTile(
          land: landTiles[i],
          lakes: lakeTiles[i],
          borders: borderTiles[i],
        ),
      );
    }
  }
  final bytes = WorldMap.encode(tiles);
  File(args[3]).writeAsBytesSync(bytes);
  stdout.writeln('Wrote ${tiles.length} tiles, ${bytes.length} bytes.');
}

typedef _Line = List<Point<double>>;

/// Every line in a GeoJSON file, in map units.
List<_Line> _read(
  String path, {
  bool Function(Map<String, dynamic> properties)? where,
}) {
  final file =
      jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;
  final lines = <_Line>[];
  void collect(List<dynamic> coordinates) {
    if (coordinates.first case [final List<dynamic> _, ...]) {
      for (final part in coordinates) {
        collect(part as List<dynamic>);
      }
      return;
    }
    lines.add([
      for (final point in coordinates)
        mapPoint(
              GeoCoordinate(
                longitude: ((point as List<dynamic>)[0] as num)
                    .toDouble()
                    .clamp(-180, 180),
                latitude: (point[1] as num).toDouble(),
              ),
            ) *
            WorldMap.units.toDouble(),
    ]);
  }

  for (final feature in file['features'] as List<dynamic>) {
    final {'properties': properties, 'geometry': geometry} =
        feature as Map<String, dynamic>;
    if (geometry == null) continue;
    if (where?.call(properties as Map<String, dynamic>) ?? true) {
      collect((geometry as Map<String, dynamic>)['coordinates'] as List);
    }
  }
  return lines;
}

List<List<Float32List>> _tiles(
  List<_Line> lines,
  int level, {
  required bool closed,
}) {
  final side = WorldMap.tilesPerSide[level];
  final size = WorldMap.tileUnits(level);
  final overlap = WorldMap.overlap(level);
  final tiles = List.generate(side * side, (_) => <Float32List>[]);
  for (final line in lines) {
    final simple = _simplify(line, WorldMap.tolerances[level]);
    // A ring's last point is its first again.
    if (closed && simple.length < 4) continue;
    // The world joins up at 180 degrees, so a tile there overlaps the far side.
    for (final shift in const [-1, 0, 1]) {
      final moved = [
        for (final p in simple) Point(p.x + shift * WorldMap.units, p.y),
      ];
      final xs = moved.map((p) => p.x);
      final ys = moved.map((p) => p.y);
      int tile(double at) => (at / size).floor().clamp(0, side - 1);
      final left = xs.reduce(min) - overlap;
      final right = xs.reduce(max) + overlap;
      if (right < 0 || left > WorldMap.units) continue;
      for (
        var row = tile(ys.reduce(min) - overlap);
        row <= tile(ys.reduce(max) + overlap);
        row++
      ) {
        for (var column = tile(left); column <= tile(right); column++) {
          final box = Rectangle(
            (column * size - overlap).toDouble(),
            (row * size - overlap).toDouble(),
            (size + 2 * overlap).toDouble(),
            (size + 2 * overlap).toDouble(),
          );
          for (final part
              in closed ? [_clipRing(moved, box)] : _clipLine(moved, box)) {
            final rounded = _round(part, column * size, row * size);
            if (rounded.length >= (closed ? 6 : 4)) {
              tiles[row * side + column].add(rounded);
            }
          }
        }
      }
    }
  }
  return tiles;
}

/// Whole units from the tile's corner, without points that fall together.
Float32List _round(_Line line, int left, int top) {
  final numbers = <double>[];
  for (final point in line) {
    final x = (point.x - left).roundToDouble();
    final y = (point.y - top).roundToDouble();
    if (numbers.isEmpty ||
        numbers[numbers.length - 2] != x ||
        numbers.last != y) {
      numbers.addAll([x, y]);
    }
  }
  return Float32List.fromList(numbers);
}

/// Douglas and Peucker's: drops every point nearer than [tolerance] to the line
/// drawn without it. Mercator draws the far north and south much too large, so
/// they get no more detail for it.
_Line _simplify(_Line line, double tolerance) {
  final keep = List.filled(line.length, false);
  keep.first = keep.last = true;
  final spans = [(0, line.length - 1)];
  while (spans.isNotEmpty) {
    final (first, last) = spans.removeLast();
    var furthest = 0.0;
    var at = -1;
    for (var i = first + 1; i < last; i++) {
      final distance = _distance(line[i], line[first], line[last]);
      if (distance > furthest) {
        furthest = distance;
        at = i;
      }
    }
    if (furthest > tolerance * _stretch(line[first])) {
      keep[at] = true;
      spans.addAll([(first, at), (at, last)]);
    }
  }
  return [
    for (final (i, point) in line.indexed)
      if (keep[i]) point,
  ];
}

/// How many times larger than at the equator the map draws what is at [point].
double _stretch(Point<double> point) {
  final north = pi * (1 - 2 * point.y / WorldMap.units);
  return (exp(north) + exp(-north)) / 2;
}

double _distance(Point<double> point, Point<double> from, Point<double> to) {
  final along = to - from;
  final length = along.x * along.x + along.y * along.y;
  if (length == 0) return point.distanceTo(from);
  final offset = point - from;
  final part = (offset.x * along.x + offset.y * along.y) / length;
  return point.distanceTo(from + along * part.clamp(0.0, 1.0));
}

/// Sutherland and Hodgman's: cuts a ring by each side of [box] in turn. Parts
/// that come apart stay joined along the box's edge, where filling hides it.
_Line _clipRing(_Line ring, Rectangle<double> box) {
  var result = ring;
  for (final (vertical, edge, keepsAbove) in [
    (true, box.left, true),
    (true, box.right, false),
    (false, box.top, true),
    (false, box.bottom, false),
  ]) {
    if (result.isEmpty) return result;
    double along(Point<double> p) => vertical ? p.x : p.y;
    bool inside(Point<double> p) =>
        keepsAbove ? along(p) >= edge : along(p) <= edge;
    final next = <Point<double>>[];
    var previous = result.last;
    for (final point in result) {
      if (inside(point) != inside(previous)) {
        final part =
            (edge - along(previous)) / (along(point) - along(previous));
        next.add(previous + (point - previous) * part);
      }
      if (inside(point)) next.add(point);
      previous = point;
    }
    result = next;
  }
  return result;
}

/// The parts of [line] that touch [box], each kept to its ends. One a little
/// longer than the box needs no cutting, since a border is only drawn once more
/// in the same colour.
Iterable<_Line> _clipLine(_Line line, Rectangle<double> box) sync* {
  var part = <Point<double>>[];
  for (var i = 1; i < line.length; i++) {
    final segment = Rectangle.fromPoints(line[i - 1], line[i]);
    if (box.intersects(segment)) {
      if (part.isEmpty) part.add(line[i - 1]);
      part.add(line[i]);
    } else if (part.isNotEmpty) {
      yield part;
      part = [];
    }
  }
  if (part.isNotEmpty) yield part;
}
