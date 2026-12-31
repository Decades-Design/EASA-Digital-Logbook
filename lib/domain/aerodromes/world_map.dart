import 'dart:math';
import 'dart:typed_data';

import '../model/geo_coordinate.dart';

/// Where [position] lies on the Web Mercator map: a square with 0,0 at its top
/// left and 1,1 at its bottom right. Mercator keeps shapes true, so a familiar
/// coastline looks familiar however far in the map is.
Point<double> mapPoint(GeoCoordinate position) {
  final sine = sin(position.latitude * pi / 180);
  // The map ends at 85 degrees. A pole would be infinitely far beyond that.
  final y = sine.abs() == 1
      ? -sine.sign
      : 0.5 - log((1 + sine) / (1 - sine)) / (4 * pi);
  return Point(position.longitude / 360 + 0.5, y.clamp(0.0, 1.0));
}

/// One square of the map. Every line is x, y, x, y..., in [WorldMap.units]
/// counted from the tile's top left corner.
class MapTile {
  const MapTile({
    required this.land,
    required this.lakes,
    required this.borders,
  });

  static const empty = MapTile(land: [], lakes: [], borders: []);

  /// Outlines to fill together, even-odd: one inside another is a hole.
  final List<Float32List> land;
  final List<Float32List> lakes;
  final List<Float32List> borders;
}

/// Coastlines, lakes and country borders, drawn at several levels of detail and
/// cut into tiles, so that only what is on the screen has to be drawn. Read from
/// `assets/map/world.bin`, which `tool/build_world_map.dart` writes.
///
/// The file is a table of where each tile starts, then the tiles. A tile holds
/// its land, lakes and borders, each as a count of lines, and each line as a
/// count of points followed by the steps from one point to the next. Every
/// number takes as few bytes as it needs, so most steps are two bytes.
class WorldMap {
  WorldMap(this._bytes)
    : _table = ByteData.sublistView(_bytes, 0, 4 * (_tileCount + 1)) {
    if (_table.getUint32(4 * _tileCount, Endian.little) != _bytes.length) {
      throw const FormatException('The world map is not complete.');
    }
  }

  /// The map's width and height. One is about 150 m at the equator.
  static const units = 1 << 18;

  /// Tiles along each side, from the least detail to the most.
  static const tilesPerSide = [1, 8, 32];

  /// How far a drawn line may be from the true one, in [units] at the equator.
  static const tolerances = [120.0, 20.0, 5.0];

  /// How far a tile reaches beyond its edges, so that no gap shows between two.
  static int overlap(int level) => tileUnits(level) ~/ 256;

  static int tileUnits(int level) => units ~/ tilesPerSide[level];

  static final _tileCount = [for (final n in tilesPerSide) n * n].fold(0, _sum);

  static int _sum(int a, int b) => a + b;

  final Uint8List _bytes;
  final ByteData _table;

  MapTile tile(int level, int column, int row) {
    final side = tilesPerSide[level];
    final index =
        [for (final n in tilesPerSide.take(level)) n * n].fold(0, _sum) +
        row * side +
        column;
    final start = _table.getUint32(4 * index, Endian.little);
    if (start == _table.getUint32(4 * (index + 1), Endian.little)) {
      return MapTile.empty;
    }
    var at = start;
    int number() {
      var value = 0;
      for (var shift = 0; ; shift += 7) {
        final byte = _bytes[at++];
        value |= (byte & 0x7f) << shift;
        if (byte < 0x80) return value;
      }
    }

    int step() {
      final value = number();
      return value.isEven ? value ~/ 2 : -(value + 1) ~/ 2;
    }

    List<Float32List> lines() => List.generate(number(), (_) {
      final line = Float32List(2 * number());
      var x = 0;
      var y = 0;
      for (var i = 0; i < line.length; i += 2) {
        line[i] = (x += step()).toDouble();
        line[i + 1] = (y += step()).toDouble();
      }
      return line;
    });

    return MapTile(land: lines(), lakes: lines(), borders: lines());
  }

  /// Writes what the constructor reads. [tiles] are level by level, each row by
  /// row.
  static Uint8List encode(List<MapTile> tiles) {
    final table = ByteData(4 * (_tileCount + 1));
    final body = BytesBuilder();
    void number(int value) {
      var rest = value;
      while (rest >= 0x80) {
        body.addByte(rest & 0x7f | 0x80);
        rest >>= 7;
      }
      body.addByte(rest);
    }

    void step(int value) => number(value >= 0 ? value * 2 : -value * 2 - 1);

    void lines(List<Float32List> lines) {
      number(lines.length);
      for (final line in lines) {
        number(line.length ~/ 2);
        var x = 0;
        var y = 0;
        for (var i = 0; i < line.length; i += 2) {
          step(line[i].toInt() - x);
          step(line[i + 1].toInt() - y);
          x = line[i].toInt();
          y = line[i + 1].toInt();
        }
      }
    }

    void mark(int index) => table.setUint32(
      4 * index,
      table.lengthInBytes + body.length,
      Endian.little,
    );

    for (final (index, tile) in tiles.indexed) {
      mark(index);
      if (tile.land.isEmpty && tile.lakes.isEmpty && tile.borders.isEmpty) {
        continue;
      }
      lines(tile.land);
      lines(tile.lakes);
      lines(tile.borders);
    }
    mark(tiles.length);
    return (BytesBuilder()
          ..add(table.buffer.asUint8List())
          ..add(body.takeBytes()))
        .takeBytes();
  }
}
