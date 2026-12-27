import 'package:flutter/material.dart';

import '../../../domain/currency/currency_dashboard.dart';
import '../../../domain/model/calendar_date.dart';
import '../../theme/app_typography.dart';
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
    final gradient = row.isNotCurrent ? _lapsed : _dueSoon;
    // "Expired" needs a date it expired on. A recency never met has none.
    final kind = !row.isNotCurrent
        ? 'DUE SOON'
        : days != null && days < 0
        ? 'EXPIRED'
        : 'NOT CURRENT';
    const white = Colors.white;

    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: gradient,
        borderRadius: BorderRadius.circular(_radius),
        // Only a drop shadow: the colour already lifts it off the page.
        boxShadow: const [
          BoxShadow(
            color: Color(0x8C0A0E1E),
            offset: Offset(0, 7),
            blurRadius: 14,
            spreadRadius: -3,
          ),
        ],
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(_radius),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(22, 21, 22, 21),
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
                              fontSize: 22,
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
                              fontSize: 48,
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
                const SizedBox(height: 20),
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
                        trackColor: white.withValues(alpha: 0.3),
                        tickColor: white,
                      );
                    },
                  ),
                  const SizedBox(height: 14),
                  Text(
                    currencyNumericLine(progress, asOf),
                    style: AppMonoText.value(white, size: 14),
                  ),
                  const SizedBox(height: 3),
                ],
                Text(
                  currencyExplanation(row),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: white,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
