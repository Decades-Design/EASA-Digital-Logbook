import 'dart:io';
import 'dart:typed_data';

import 'package:easa_digital_log/domain/aerodromes/world_map.dart';
import 'package:easa_digital_log/domain/model/geo_coordinate.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the map is a square with Greenwich and the equator in its middle', () {
    final middle = mapPoint(GeoCoordinate(latitude: 0, longitude: 0));
    expect(middle.x, 0.5);
    expect(middle.y, closeTo(0.5, 1e-12));
    // Web Mercator's own limit.
    final corner = mapPoint(
      GeoCoordinate(latitude: 85.0511287798, longitude: -180),
    );
    expect(corner.x, 0);
    expect(corner.y, closeTo(0, 1e-9));
  });

  test('the poles stay on the edges of the map', () {
    expect(mapPoint(GeoCoordinate(latitude: 90, longitude: 0)).y, 0);
    expect(mapPoint(GeoCoordinate(latitude: -90, longitude: 0)).y, 1);
  });

  test('what is written is read back, tile by tile', () {
    final count = [
      for (final side in WorldMap.tilesPerSide) side * side,
    ].reduce((a, b) => a + b);
    final tiles = List.filled(count, MapTile.empty);
    // The second tile of the second row, one level down.
    tiles[1 + WorldMap.tilesPerSide[1] + 1] = MapTile(
      land: [
        Float32List.fromList([-3, 0, 64, -65, 9000, 32768]),
      ],
      lakes: const [],
      borders: [
        Float32List.fromList([1, 2, 1, 1]),
        Float32List.fromList([0, 0, 5, 5]),
      ],
    );
    final map = WorldMap(WorldMap.encode(tiles));
    final tile = map.tile(1, 1, 1);
    expect(tile.land.single, [-3, 0, 64, -65, 9000, 32768]);
    expect(tile.lakes, isEmpty);
    expect(tile.borders, [
      [1, 2, 1, 1],
      [0, 0, 5, 5],
    ]);
    expect(map.tile(1, 0, 1).land, isEmpty);
    expect(map.tile(2, 31, 31).borders, isEmpty);
  });

  test('a file cut short is refused', () {
    final whole = File('assets/map/world.bin').readAsBytesSync();
    expect(
      () => WorldMap(Uint8List.sublistView(whole, 0, whole.length - 1)),
      throwsFormatException,
    );
  });

  group('the bundled map', () {
    final map = WorldMap(File('assets/map/world.bin').readAsBytesSync());

    /// Whether [lines], filled even-odd, cover the point.
    bool covers(List<Float32List> lines, double x, double y) {
      var inside = false;
      for (final line in lines) {
        var j = line.length - 2;
        for (var i = 0; i < line.length; j = i, i += 2) {
          if ((line[i + 1] > y) != (line[j + 1] > y) &&
              x <
                  (line[j] - line[i]) *
                          (y - line[i + 1]) /
                          (line[j + 1] - line[i + 1]) +
                      line[i]) {
            inside = !inside;
          }
        }
      }
      return inside;
    }

    ({bool land, bool lake}) at(int level, double latitude, double longitude) {
      final point = mapPoint(
        GeoCoordinate(latitude: latitude, longitude: longitude),
      );
      final size = WorldMap.tileUnits(level);
      final x = point.x * WorldMap.units;
      final y = point.y * WorldMap.units;
      final tile = map.tile(level, x ~/ size, y ~/ size);
      return (
        land: covers(tile.land, x % size, y % size),
        lake: covers(tile.lakes, x % size, y % size),
      );
    }

    for (var level = 0; level < WorldMap.tilesPerSide.length; level++) {
      test('has land and sea where they are, at detail $level', () {
        for (final (name, latitude, longitude) in [
          ('Madrid', 40.4, -3.7),
          ('Denver', 39.7, -105.0),
          ('Alice Springs', -23.7, 133.9),
          ('Chukotka, beyond 180 degrees', 67.0, -175.0),
          ('Antarctica', -80.0, 60.0),
        ]) {
          expect(at(level, latitude, longitude), (
            land: true,
            lake: false,
          ), reason: name);
        }
        for (final (name, latitude, longitude) in [
          ('Tyrrhenian Sea', 40.0, 12.0),
          ('North Sea', 56.0, 3.0),
          ('Pacific Ocean', 0.0, 180.0),
        ]) {
          expect(at(level, latitude, longitude).land, false, reason: name);
        }
        expect(at(level, 47.6, -87.5).lake, true, reason: 'Lake Superior');
      });
    }

    test('has the border between Spain and Portugal', () {
      final point = mapPoint(GeoCoordinate(latitude: 40, longitude: -7));
      final size = WorldMap.tileUnits(1);
      final tile = map.tile(
        1,
        point.x * WorldMap.units ~/ size,
        point.y * WorldMap.units ~/ size,
      );
      expect(tile.borders, isNotEmpty);
    });
  });
}
