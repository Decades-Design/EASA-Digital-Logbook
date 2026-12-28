import 'package:flutter/material.dart';

import '../../brand.dart';
import '../jurisdiction_display.dart';
import '../theme/app_colors.dart';
import '../theme/app_typography.dart';

/// The logo's two slashes: before the name of an authority, and before each
/// section of a form. Decoration, so it is not read out.
class SlashMark extends StatelessWidget {
  const SlashMark({super.key, this.height = 9, this.hollow = false, this.ink});

  final double height;

  /// Outlines only, for what is not locked yet.
  final bool hollow;

  /// One colour for both slashes, where the mark stands on a filled shape.
  final Color? ink;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size(height * 8 / 9, height),
    painter: _MarkPainter(
      ink: ink ?? Theme.of(context).colorScheme.onSurface,
      accent: ink ?? context.surfaces.accentStart,
      hollow: hollow,
    ),
  );
}

class _MarkPainter extends CustomPainter {
  const _MarkPainter({
    required this.ink,
    required this.accent,
    required this.hollow,
  });

  final Color ink;
  final Color accent;
  final bool hollow;

  static final _first = _outline(markSlashes.$1);
  static final _second = _outline(markSlashes.$2);

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.height / 9;
    canvas.scale(scale);
    final paint = Paint()
      ..style = hollow ? PaintingStyle.stroke : PaintingStyle.fill
      ..strokeWidth = 1 / scale;
    canvas
      ..drawPath(_first, paint..color = ink)
      ..drawPath(_second, paint..color = accent);
  }

  @override
  bool shouldRepaint(_MarkPainter old) =>
      ink != old.ink || accent != old.accent || hollow != old.hollow;
}

/// An authority's name after the slashes.
class AuthorityName extends StatelessWidget {
  const AuthorityName(this.name, {super.key, this.style});

  final String name;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      const SlashMark(),
      const SizedBox(width: 6),
      Flexible(child: Text(name, style: style)),
    ],
  );
}

/// Names the authority whose rules a figure beside it was worked out by.
class AuthorityPill extends StatelessWidget {
  const AuthorityPill({super.key, required this.jurisdictionId});

  final String jurisdictionId;

  @override
  Widget build(BuildContext context) {
    final onAccent = context.surfaces.onAccent;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
      decoration: BoxDecoration(
        color: context.surfaces.accentStart,
        borderRadius: BorderRadius.circular(7),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SlashMark(ink: onAccent),
          const SizedBox(width: 7),
          Flexible(
            child: Text(
              jurisdictionLabels[jurisdictionId] ?? jurisdictionId,
              style: AppMonoText.value(
                onAccent,
                size: 12,
                weight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Whether a flight can still be changed freely, or is locked because an export
/// included it: hollow and dashed against solid, so it reads without colour.
class ExportSeal extends StatelessWidget {
  const ExportSeal({
    super.key,
    required this.locked,
    required this.title,
    required this.detail,
    this.trailing,
  });

  final bool locked;
  final String title;
  final String detail;
  final Widget? trailing;

  static const _radius = 16.0;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ink = locked ? scheme.surface : scheme.onSurface;
    final content = Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
      child: Row(
        children: [
          SlashMark(height: 28, hollow: !locked, ink: ink),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title.toUpperCase(),
                  semanticsLabel: title,
                  style: AppMonoText.value(
                    ink,
                    size: 13,
                    weight: FontWeight.w600,
                  ).copyWith(letterSpacing: 1),
                ),
                const SizedBox(height: 2),
                Text(detail, style: AppMonoText.value(ink, size: 11.5)),
              ],
            ),
          ),
          if (trailing case final trailing?)
            IconTheme.merge(
              data: IconThemeData(color: ink),
              child: trailing,
            ),
        ],
      ),
    );
    return locked
        ? DecoratedBox(
            decoration: BoxDecoration(
              color: scheme.onSurface,
              borderRadius: BorderRadius.circular(_radius),
            ),
            child: content,
          )
        : CustomPaint(painter: _DashedBorder(ink, _radius), child: content);
  }
}

class _DashedBorder extends CustomPainter {
  const _DashedBorder(this.color, this.radius);

  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final outline = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          (Offset.zero & size).deflate(0.75),
          Radius.circular(radius),
        ),
      );
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    for (final metric in outline.computeMetrics()) {
      for (var at = 0.0; at < metric.length; at += 8) {
        canvas.drawPath(metric.extractPath(at, at + 4.5), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorder old) =>
      color != old.color || radius != old.radius;
}

/// The brand kit's shapes are straight lines between absolute points.
Path _outline(String data) => Path()
  ..addPolygon([
    for (final point in RegExp(r'([\d.]+) ([\d.]+)').allMatches(data))
      Offset(double.parse(point[1]!), double.parse(point[2]!)),
  ], true);
