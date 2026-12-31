import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import '../../domain/aerodromes/aerodrome_summary.dart';
import '../../domain/aerodromes/world_map.dart';
import '../../domain/model/aerodrome.dart';
import '../theme/app_colors.dart';
import '../theme/app_typography.dart';
import '../widgets/neu.dart';
import 'map_camera.dart';

/// How far from the middle of a dot a tap still counts: half of a 48 pixel
/// target.
const _reach = 24.0;

/// The world with a dot on each of [visits] that has a known position. Drawn
/// from the app's own files, so it needs no connection (`assets/map/README.md`).
class AerodromeMap extends StatefulWidget {
  const AerodromeMap({
    super.key,
    required this.world,
    required this.visits,
    required this.selected,
    required this.onSelected,
  });

  final WorldMap world;

  /// Most visited first: where two codes would overlap, the first one shows.
  final List<AerodromeVisit> visits;

  /// The code of the chosen aerodrome.
  final String? selected;
  final ValueChanged<String?> onSelected;

  @override
  State<AerodromeMap> createState() => _AerodromeMapState();
}

typedef _Dot = ({AerodromeVisit visit, Point<double> at});

class _AerodromeMapState extends State<AerodromeMap>
    with SingleTickerProviderStateMixin {
  late final AnimationController _moving;
  (MapCamera from, MapCamera to)? _journey;

  /// Null shows everything.
  MapCamera? _moved;

  /// Whether the pilot has left the map as it opened, showing everything. It
  /// then still does after the device is turned.
  bool _untouched = true;
  Size _size = Size.zero;
  double _pinched = 1;
  bool _overDot = false;

  late List<_Dot> _dots;
  late _TilePaths _tiles;

  @override
  void initState() {
    super.initState();
    _moving = AnimationController(vsync: this)..addListener(_onMove);
    _tiles = _TilePaths(widget.world);
    _place();
  }

  @override
  void didUpdateWidget(AerodromeMap old) {
    super.didUpdateWidget(old);
    if (old.world != widget.world) _tiles = _TilePaths(widget.world);
    _place();
    if (old.selected != widget.selected && widget.selected != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _goToSelected());
    }
  }

  @override
  void dispose() {
    _moving.dispose();
    super.dispose();
  }

  void _place() => _dots = [
    for (final visit in widget.visits)
      if (visit.aerodrome case final Aerodrome aerodrome)
        (visit: visit, at: mapPoint(aerodrome.position)),
  ];

  MapCamera get _everything =>
      MapCamera.showing([for (final dot in _dots) dot.at], _size);

  MapCamera get _camera => (_moved ?? _everything).within(_size);

  /// Moves to the chosen dot if it is off the map, for one chosen in the list.
  void _goToSelected() {
    if (!mounted) return;
    for (final dot in _dots) {
      if (dot.visit.icao != widget.selected) continue;
      final at = _camera.toScreen(dot.at, _size);
      if (!(Offset.zero & _size).deflate(_reach / 2).contains(at)) {
        _glideTo(_camera.movedBy(_size.center(Offset.zero) - at));
      }
    }
  }

  /// Keeps the chosen dot in view when the map loses some of its room.
  void _resize(Size size) {
    if (size == _size) return;
    // Only turning the device or resizing the window changes the width.
    if (_untouched && size.width != _size.width) _moved = null;
    _size = size;
    for (final dot in _dots) {
      if (dot.visit.icao != widget.selected) continue;
      final at = _camera.toScreen(dot.at, size);
      final inside = Offset(
        at.dx.clamp(_reach, max(_reach, size.width - _reach)),
        at.dy.clamp(_reach, max(_reach, size.height - _reach)),
      );
      if (inside != at) _moved = _camera.movedBy(inside - at);
    }
  }

  void _jumpTo(MapCamera camera) {
    _moving.stop();
    setState(() => _moved = camera.within(_size));
  }

  void _glideTo(MapCamera camera) {
    if (MediaQuery.disableAnimationsOf(context)) return _jumpTo(camera);
    _journey = (_camera, camera.within(_size));
    _moving
      ..duration = const Duration(milliseconds: 350)
      ..forward(from: 0);
  }

  void _onMove() {
    if (_journey case (final from, final to)?) {
      final t = Curves.easeOutCubic.transform(_moving.value);
      setState(() => _moved = MapCamera.lerp(from, to, t));
    }
  }

  void _onPinch(ScaleUpdateDetails details) {
    _untouched = false;
    _jumpTo(
      _camera
          .movedBy(details.focalPointDelta)
          .zoomedBy(details.scale / _pinched, details.localFocalPoint, _size),
    );
    _pinched = details.scale;
  }

  void _onRelease(ScaleEndDetails details) {
    final speed = details.velocity.pixelsPerSecond;
    if (speed.distance > kMinFlingVelocity) {
      _glideTo(_camera.movedBy(speed * 0.12));
    }
  }

  void _onWheel(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    // Otherwise a web page would scroll as well.
    GestureBinding.instance.pointerSignalResolver.register(event, (_) {
      _untouched = false;
      _jumpTo(
        _camera.zoomedBy(
          exp(-event.scrollDelta.dy / 300),
          event.localPosition,
          _size,
        ),
      );
    });
  }

  String? _dotAt(Offset position) {
    String? nearest;
    var least = _reach;
    for (final dot in _dots) {
      final distance = (_camera.toScreen(dot.at, _size) - position).distance;
      if (distance < least) {
        least = distance;
        nearest = dot.visit.icao;
      }
    }
    return nearest;
  }

  void _zoom(double factor) {
    _untouched = false;
    _glideTo(_camera.zoomedBy(factor, _size.center(Offset.zero), _size));
  }

  void _showEverything() {
    _untouched = true;
    _glideTo(_everything);
  }

  @override
  Widget build(BuildContext context) {
    final onPlace = _dots.length;
    return LayoutBuilder(
      builder: (context, constraints) {
        _resize(constraints.biggest);
        return Stack(
          fit: StackFit.expand,
          children: [
            Semantics(
              label:
                  'Map of $onPlace aerodrome${onPlace == 1 ? '' : 's'}. '
                  'The list has them too.',
              child: Listener(
                onPointerSignal: _onWheel,
                child: MouseRegion(
                  cursor: _overDot
                      ? SystemMouseCursors.click
                      : SystemMouseCursors.grab,
                  onHover: (event) {
                    final over = _dotAt(event.localPosition) != null;
                    if (over != _overDot) setState(() => _overDot = over);
                  },
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    excludeFromSemantics: true,
                    onTapUp: (details) {
                      // What opens beside the map may take some of its room,
                      // and the map should not zoom for that.
                      _moved = _camera;
                      widget.onSelected(_dotAt(details.localPosition));
                    },
                    onScaleStart: (_) {
                      _moving.stop();
                      _pinched = 1;
                    },
                    onScaleUpdate: _onPinch,
                    onScaleEnd: _onRelease,
                    child: CustomPaint(
                      painter: _MapPainter(
                        tiles: _tiles,
                        dots: _dots,
                        camera: _camera,
                        selected: widget.selected,
                        surfaces: context.surfaces,
                        ink: Theme.of(context).colorScheme.onSurface,
                        textScaler: MediaQuery.textScalerOf(
                          context,
                        ).clamp(maxScaleFactor: 2),
                        onSelected: widget.onSelected,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              top: 12,
              right: 12,
              bottom: 12,
              // Side by side where the map is too low for all three.
              child: Wrap(
                direction: Axis.vertical,
                textDirection: TextDirection.rtl,
                spacing: 10,
                runSpacing: 10,
                children: [
                  NeuIconButton(
                    icon: Icons.add,
                    tooltip: 'Zoom in',
                    onPressed: () => _zoom(2),
                  ),
                  NeuIconButton(
                    icon: Icons.remove,
                    tooltip: 'Zoom out',
                    onPressed: () => _zoom(0.5),
                  ),
                  NeuIconButton(
                    icon: Icons.zoom_out_map,
                    tooltip: 'Show all aerodromes',
                    onPressed: _showEverything,
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// The map's tiles made ready to draw, each when it is first seen.
class _TilePaths {
  _TilePaths(this._world);

  final WorldMap _world;
  final _ready = <(int, int, int), ({Path land, Path lakes, Path borders})>{};

  ({Path land, Path lakes, Path borders}) at(int level, int column, int row) =>
      _ready[(level, column, row)] ??= () {
        final tile = _world.tile(level, column, row);
        Path path(Iterable<List<double>> lines, {required bool closed}) {
          final path = Path()..fillType = PathFillType.evenOdd;
          for (final line in lines) {
            path.addPolygon([
              for (var i = 0; i < line.length; i += 2)
                Offset(line[i], line[i + 1]),
            ], closed);
          }
          return path;
        }

        return (
          land: path(tile.land, closed: true),
          lakes: path(tile.lakes, closed: true),
          borders: path(tile.borders, closed: false),
        );
      }();
}

class _MapPainter extends CustomPainter {
  const _MapPainter({
    required this.tiles,
    required this.dots,
    required this.camera,
    required this.selected,
    required this.surfaces,
    required this.ink,
    required this.textScaler,
    required this.onSelected,
  });

  final _TilePaths tiles;
  final List<_Dot> dots;
  final MapCamera camera;
  final String? selected;
  final AppSurfaces surfaces;
  final Color ink;
  final TextScaler textScaler;
  final ValueChanged<String?> onSelected;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    canvas.drawColor(surfaces.mapWater, BlendMode.src);
    _paintWorld(canvas, size);
    _paintDots(canvas, size);
  }

  void _paintWorld(Canvas canvas, Size size) {
    // Pixels for each of the map's units.
    final zoom = camera.scale / WorldMap.units;
    var level = 0;
    while (level < WorldMap.tilesPerSide.length - 1 &&
        WorldMap.tolerances[level] * zoom > 0.75) {
      level++;
    }
    final side = WorldMap.tilesPerSide[level];
    final units = WorldMap.tileUnits(level);
    final tileSize = units * zoom;
    final corner = size.center(Offset.zero) - camera.center * camera.scale;
    final land = Paint()..color = surfaces.mapLand;
    final water = Paint()..color = surfaces.mapWater;
    final border = Paint()
      ..color = surfaces.mapBorder
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = 1 / zoom;
    // A tall screen shows more than the whole map. Below it is more Antarctica.
    final bottom = corner.dy + camera.scale;
    if (bottom < size.height) {
      canvas.drawRect(
        Rect.fromLTRB(0, bottom - 1, size.width, size.height),
        land,
      );
    }
    final firstRow = max(0, (-corner.dy / tileSize).floor());
    final lastRow = min(side - 1, (size.height - corner.dy) ~/ tileSize);
    final lastColumn = ((size.width - corner.dx) / tileSize).floor();
    for (var row = firstRow; row <= lastRow; row++) {
      for (
        var column = (-corner.dx / tileSize).floor();
        column <= lastColumn;
        column++
      ) {
        final tile = tiles.at(level, column % side, row);
        canvas
          ..save()
          ..translate(corner.dx + column * tileSize, corner.dy + row * tileSize)
          ..scale(zoom)
          ..drawPath(tile.land, land)
          ..drawPath(tile.lakes, water)
          ..drawPath(tile.borders, border)
          ..restore();
      }
    }
  }

  void _paintDots(Canvas canvas, Size size) {
    final map = Offset.zero & size;
    final screen = map.inflate(_reach);
    final shown = [
      for (final dot in dots)
        if (camera.toScreen(dot.at, size) case final at
            when screen.contains(at))
          (code: dot.visit.icao, at: at),
    ];
    // The chosen one goes on top of the others and keeps its code.
    final chosen = shown.where((dot) => dot.code == selected).toList();
    final others = shown.where((dot) => dot.code != selected).toList();
    void dot(Offset at, double radius) => canvas
      ..drawCircle(at, radius + 2, Paint()..color = surfaces.mapLand)
      ..drawCircle(at, radius, Paint()..color = surfaces.accentStart);

    // Those visited most are drawn last, on top.
    for (final other in others.reversed) {
      dot(other.at, 5);
    }
    for (final dot in chosen) {
      canvas
        ..drawCircle(dot.at, 13, Paint()..color = surfaces.mapLand)
        ..drawCircle(
          dot.at,
          11,
          Paint()
            ..color = surfaces.accentStart
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.5,
        )
        ..drawCircle(dot.at, 6, Paint()..color = surfaces.accentStart);
    }

    // Every dot keeps other codes off it, whether or not it has its own.
    final taken = [
      // The map's buttons.
      Rect.fromLTWH(size.width - 60, 0, 60, 170),
      for (final dot in shown) Rect.fromCircle(center: dot.at, radius: 5),
    ];
    for (final (:code, :at) in [...chosen, ...others]) {
      TextPainter text(Paint? outline) => TextPainter(
        text: TextSpan(
          text: code,
          style: AppMonoText.value(
            ink,
            size: 11.5,
            weight: FontWeight.w600,
          ).merge(outline == null ? null : TextStyle(foreground: outline)),
        ),
        textDirection: TextDirection.ltr,
        textScaler: textScaler,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: 160);
      final name = text(null);
      final gap = code == selected ? 17.0 : 9.0;
      final spot =
          [
                Offset(at.dx + gap, at.dy - name.height / 2),
                Offset(at.dx - gap - name.width, at.dy - name.height / 2),
                Offset(at.dx - name.width / 2, at.dy + gap),
                Offset(at.dx - name.width / 2, at.dy - gap - name.height),
              ]
              .map((spot) => spot & name.size)
              .where(
                (spot) =>
                    map.contains(spot.topLeft) &&
                    map.contains(spot.bottomRight) &&
                    !taken.any(spot.overlaps),
              )
              .firstOrNull;
      if (spot != null) {
        taken.add(spot.inflate(2));
        final outline = text(
          Paint()
            ..color = surfaces.mapLand
            ..style = PaintingStyle.stroke
            ..strokeJoin = ui.StrokeJoin.round
            ..strokeWidth = 3,
        );
        outline
          ..paint(canvas, spot.topLeft)
          ..dispose();
        name.paint(canvas, spot.topLeft);
      }
      name.dispose();
    }
  }

  /// Each dot on the screen is a button to a screen reader.
  @override
  SemanticsBuilderCallback get semanticsBuilder =>
      (size) => [
        for (final dot in dots)
          if (camera.toScreen(dot.at, size) case final at
              when (Offset.zero & size).contains(at))
            CustomPainterSemantics(
              key: ValueKey(dot.visit.icao),
              rect: Rect.fromCircle(center: at, radius: _reach),
              properties: SemanticsProperties(
                label: '${dot.visit.icao}, ${dot.visit.aerodrome!.name}',
                button: true,
                selected: dot.visit.icao == selected,
                textDirection: TextDirection.ltr,
                onTap: () => onSelected(dot.visit.icao),
              ),
            ),
      ];

  @override
  bool shouldRepaint(_MapPainter old) =>
      old.camera != camera ||
      old.dots != dots ||
      old.selected != selected ||
      old.surfaces != surfaces ||
      old.ink != ink ||
      old.textScaler != textScaler ||
      old.tiles != tiles;

  @override
  bool shouldRebuildSemantics(_MapPainter old) => shouldRepaint(old);
}
