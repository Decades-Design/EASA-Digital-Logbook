import 'package:flutter/material.dart';

import '../../../domain/currency/currency_dashboard.dart';
import '../../../domain/model/calendar_date.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_typography.dart';
import '../../widgets/neu.dart';
import 'currency_progress_bar.dart';
import 'currency_rule_card.dart';

/// One at-risk rule, called out above the licence pages: never a healthy one.
/// Red for lapsed, amber for due soon, the same in light and dark mode, with
/// white text that clears 4.5:1 over the whole of either gradient.
class CurrencyHeroCard extends StatelessWidget {
  const CurrencyHeroCard({
    super.key,
    required this.row,
    required this.authority,
    required this.asOf,
    required this.onTap,
  });

  final CurrencyDashboardRow row;

  /// Short name of the licence the rule belongs to. These cards mix licences,
  /// so each one has to say (CLAUDE.md rule 5). Followed by the class or type
  /// where the answer is for one.
  final String authority;
  final CalendarDate asOf;
  final VoidCallback onTap;

  static const _radius = 24.0;

  static const _lapsed = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFFB4232A), Color(0xFF7A1F5C)],
  );
  static const _dueSoon = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF8A5200), Color(0xFF7C3410)],
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final result = row.evaluation.result;
    final progress = result.progress;
    final days = currencyLapseDate(row)?.differenceInDays(asOf);
    final gradient = result.satisfied ? _dueSoon : _lapsed;
    // "Expired" needs a date it expired on. A recency never met has none.
    final kind = result.satisfied
        ? 'DUE SOON'
        : days != null && days < 0
        ? 'EXPIRED'
        : 'NOT CURRENT';
    const white = Colors.white;

    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: gradient,
        borderRadius: BorderRadius.circular(_radius),
        boxShadow: neuShadows(context.surfaces),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(_radius),
          child: CustomPaint(
            painter: const _BevelPainter(_radius),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 15, 18, 15),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '$kind · $authority',
                              style: AppMonoText.tag(
                                white,
                              ).copyWith(letterSpacing: 1.1),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              row.title,
                              style: theme.textTheme.titleLarge?.copyWith(
                                color: white,
                                fontWeight: FontWeight.w700,
                                height: 1.2,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (days != null) ...[
                        const SizedBox(width: 12),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              '${days.abs()}',
                              style: theme.textTheme.displayLarge?.copyWith(
                                color: white,
                                fontSize: 40,
                                fontWeight: FontWeight.w800,
                                height: 1,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              '${days.abs() == 1 ? 'DAY' : 'DAYS'} '
                              '${days < 0 ? 'AGO' : 'LEFT'}',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: white,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 14),
                  if (progress != null) ...[
                    Builder(
                      builder: (context) {
                        final (:fill, :tick) = currencyProgressFillAndTick(
                          progress,
                          asOf,
                        );
                        return CurrencyProgressBar(
                          fill: fill,
                          tick: tick,
                          fillColor: white,
                          // Darker than the card, so it reads as a groove cut into it.
                          trackColor: Colors.black.withValues(alpha: 0.3),
                          tickColor: white,
                        );
                      },
                    ),
                    const SizedBox(height: 11),
                    Text(
                      currencyNumericLine(progress, asOf),
                      style: AppMonoText.value(white, size: 12.5),
                    ),
                    const SizedBox(height: 3),
                  ],
                  Text(
                    result.explanation,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: white,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Light catching the top-left edge and shade along the bottom-right, the same
/// direction as `neuShadows`. The page's own cards get this from sharing its
/// colour; on a gradient it has to be drawn.
class _BevelPainter extends CustomPainter {
  const _BevelPainter(this.radius);

  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final shape = RRect.fromRectAndRadius(rect, Radius.circular(radius));
    final outside = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(rect.inflate(20))
      ..addRRect(shape);
    void shade(Color color, double offset) => canvas.drawPath(
      outside.shift(Offset(offset, offset)),
      Paint()
        ..color = color
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2),
    );
    canvas.save();
    canvas.clipRRect(shape);
    shade(Colors.black.withValues(alpha: 0.32), -3);
    shade(Colors.white.withValues(alpha: 0.38), 3);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BevelPainter old) => old.radius != radius;
}
