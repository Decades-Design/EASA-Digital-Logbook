import 'dart:math';

import 'package:easa_digital_log/ui/aerodromes/map_camera.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const size = Size(360, 500);

  test('showing everything puts every point on the screen', () {
    const points = [Point(0.50, 0.35), Point(0.55, 0.38), Point(0.52, 0.40)];
    final camera = MapCamera.showing(points, size);
    for (final point in points) {
      expect(
        (Offset.zero & size).deflate(50).contains(camera.toScreen(point, size)),
        true,
        reason: '$point',
      );
    }
  });

  test('points on both sides of 180 degrees are shown side by side', () {
    // Fiji and Samoa.
    const points = [Point(0.993, 0.55), Point(0.023, 0.54)];
    final camera = MapCamera.showing(points, size);
    final [fiji, samoa] = [
      for (final point in points) camera.toScreen(point, size),
    ];
    expect(fiji.dx, inInclusiveRange(50, 100));
    expect(samoa.dx, inInclusiveRange(260, 310));
  });

  test('one point is in the middle, without going all the way in', () {
    final camera = MapCamera.showing(const [Point(0.53, 0.37)], size);
    expect(
      camera.toScreen(const Point(0.53, 0.37), size),
      offsetMoreOrLessEquals(size.center(Offset.zero)),
    );
    expect(camera.scale, lessThan(MapCamera.maxScale));
  });

  test('zooming keeps what is under the fingers there', () {
    final camera = MapCamera.showing(const [Point(0.53, 0.37)], size);
    const point = Point(0.532, 0.371);
    final before = camera.toScreen(point, size);
    final after = camera.zoomedBy(1.7, before, size);
    expect(after.scale, closeTo(camera.scale * 1.7, 1e-6));
    expect(after.toScreen(point, size), offsetMoreOrLessEquals(before));
  });

  test('dots all round the world are all on a phone', () {
    // Tokyo, Honolulu, New York, London and Cape Town.
    const points = [
      Point(0.888, 0.394),
      Point(0.061, 0.44),
      Point(0.295, 0.376),
      Point(0.5, 0.333),
      Point(0.552, 0.602),
    ];
    final camera = MapCamera.showing(points, size);
    for (final point in points) {
      expect(
        (Offset.zero & size).contains(camera.toScreen(point, size)),
        true,
        reason: '$point',
      );
    }
  });

  test('zooming out stops at once round the world', () {
    for (final size in const [Size(360, 500), Size(1100, 300)]) {
      final camera = MapCamera.showing(const [], size)
          .zoomedBy(0.001, Offset.zero, size)
          .movedBy(const Offset(0, 9999))
          .within(size);
      expect(camera.scale, size.width);
      // A map lower than the screen is in the middle of it.
      expect(
        camera.toScreen(const Point(0, 0), size).dy,
        closeTo(size.height > size.width ? 70 : 0, 1e-6),
      );
    }
  });

  test('moving across 180 degrees goes the short way', () {
    final half = MapCamera.lerp(
      const MapCamera(Offset(0.98, 0.5), 1000),
      const MapCamera(Offset(0.04, 0.5), 4000),
      0.5,
    );
    expect(half.center.dx, closeTo(1.01, 1e-9));
    expect(half.scale, closeTo(2000, 1e-6));
  });
}
