import 'package:flutter/material.dart';

import '../../../domain/currency/rule_result.dart';
import '../../../domain/model/calendar_date.dart';
import '../../theme/app_colors.dart';

/// Fill fraction and tick position for [progress], per the design's own
/// caption: fill is what you have, the tick is what the rule wants.
///
/// [RuleProgressKind.count]/[RuleProgressKind.hours] normalize against
/// `max(current, required, 1)` rather than clamping the fill at 1.0 — an
/// overshoot (4 of 3 landings) still fits on the bar this way, with the
/// tick sitting short of the fill's full width, instead of losing the
/// overshoot entirely.
///
/// [RuleProgressKind.validity] has no threshold to tick — it fills by how
/// much of its own validity span has elapsed as of [asOf]; never expiring
/// (`validUntil == null`) reads as a full bar.
({double fill, double? tick}) currencyProgressFillAndTick(
  RuleProgress progress,
  CalendarDate asOf,
) {
  switch (progress.kind) {
    case RuleProgressKind.count:
      final current = progress.currentCount!;
      final required = progress.requiredCount!;
      final scale = [current, required, 1].reduce((a, b) => a > b ? a : b);
      return (fill: current / scale, tick: required / scale);

    case RuleProgressKind.hours:
      final current = progress.currentHours!.inMinutes;
      final required = progress.requiredHours!.inMinutes;
      final scale = [current, required, 1].reduce((a, b) => a > b ? a : b);
      return (fill: current / scale, tick: required / scale);

    case RuleProgressKind.validity:
      final validFrom = progress.validFrom!;
      final validUntil = progress.validUntil;
      if (validUntil == null) return (fill: 1, tick: null);
      final totalDays = validUntil.differenceInDays(validFrom);
      if (totalDays <= 0) return (fill: 1, tick: null);
      final elapsedDays = asOf.differenceInDays(validFrom);
      return (fill: (elapsedDays / totalDays).clamp(0, 1), tick: null);
  }
}

/// The horizontal fill-and-tick bar every rule card and hero card shows — see
/// [currencyProgressFillAndTick] for what [fill]/[tick] mean.
class CurrencyProgressBar extends StatelessWidget {
  const CurrencyProgressBar({
    super.key,
    required this.fill,
    this.tick,
    required this.fillColor,
    this.trackColor,
    this.tickColor,
  });

  final double fill;
  final double? tick;
  final Color fillColor;
  final Color? trackColor;
  final Color? tickColor;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 9,
    width: double.infinity,
    child: CustomPaint(
      painter: _BarPainter(
        fill: fill.clamp(0, 1).toDouble(),
        tick: tick?.clamp(0, 1).toDouble(),
        fillColor: fillColor,
        trackColor: trackColor ?? context.surfaces.track,
        tickColor: tickColor ?? context.surfaces.tick,
      ),
    ),
  );
}

class _BarPainter extends CustomPainter {
  const _BarPainter({
    required this.fill,
    required this.tick,
    required this.fillColor,
    required this.trackColor,
    required this.tickColor,
  });

  final double fill;
  final double? tick;
  final Color fillColor;
  final Color trackColor;
  final Color tickColor;

  @override
  void paint(Canvas canvas, Size size) {
    final track = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(size.height / 2),
    );
    canvas.save();
    canvas.clipRRect(track);
    canvas.drawRRect(track, Paint()..color = trackColor);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        // Even nothing at all leaves a sliver, so an empty bar still says
        // which state it is in.
        Rect.fromLTWH(0, 0, fill == 0 ? 6 : size.width * fill, size.height),
        Radius.circular(size.height / 2),
      ),
      Paint()..color = fillColor,
    );
    canvas.restore();
    if (tick case final tick?) {
      canvas.drawRRect(
        RRect.fromLTRBR(
          size.width * tick - 1,
          -4,
          size.width * tick + 1,
          size.height + 4,
          const Radius.circular(1),
        ),
        Paint()..color = tickColor,
      );
    }
  }

  @override
  bool shouldRepaint(_BarPainter old) =>
      old.fill != fill ||
      old.tick != tick ||
      old.fillColor != fillColor ||
      old.trackColor != trackColor ||
      old.tickColor != tickColor;
}
