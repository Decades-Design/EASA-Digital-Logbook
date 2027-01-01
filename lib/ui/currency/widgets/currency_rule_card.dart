import 'package:flutter/material.dart';

import '../../../domain/currency/currency_dashboard.dart';
import '../../../domain/currency/rule_result.dart';
import '../../../domain/model/calendar_date.dart';
import '../../../domain/model/flight_duration.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_typography.dart';
import '../../widgets/date_format.dart';
import '../../widgets/neu.dart';
import 'currency_progress_bar.dart';
import '../../widgets/duration_text.dart';

/// The "current / required" (or "days remaining") readout next to a
/// progress bar — [RuleProgressKind.validity] has no threshold, so it falls
/// back to a bare day count instead of a fraction.
String currencyNumericLine(RuleProgress progress, CalendarDate asOf) {
  switch (progress.kind) {
    case RuleProgressKind.count:
      return '${progress.currentCount} / ${progress.requiredCount}';
    case RuleProgressKind.hours:
      return '${progress.currentHours!.text} / '
          '${progress.requiredHours!.text} hours';
    case RuleProgressKind.validity:
      final until = progress.validUntil;
      if (until == null) return 'no expiry';
      final days = until.differenceInDays(asOf);
      return '$days days remaining';
  }
}

/// The date [row]'s privilege runs out, or ran out. Null when nothing in the
/// record gives one, as for a landing count that was never met.
CalendarDate? currencyLapseDate(CurrencyDashboardRow row) =>
    row.dueBy ??
    row.evaluation.result.expiresOn ??
    row.evaluation.result.progress?.validUntil;

/// What to say about [row] next to its numbers.
String currencyExplanation(CurrencyDashboardRow row) => row.dueBy != null
    ? 'Not done yet. The rating is valid until then.'
    : row.evaluation.result.explanation;

/// One evaluated currency rule, as a card on its licence's page: title and
/// expiry date with the days to it, the fill/tick progress bar when
/// [RuleResult.progress] has one, and what the pilot has against what is
/// wanted.
///
/// A flagged card takes a coloured outline as well as coloured text, and
/// always says why in words (#67: never by colour alone). A tap opens which
/// flights counted.
class CurrencyRuleCard extends StatelessWidget {
  const CurrencyRuleCard({
    super.key,
    required this.row,
    required this.asOf,
    required this.onShowContributingFlights,
    required this.onShowUnconfirmedFlights,
  });

  final CurrencyDashboardRow row;
  final CalendarDate asOf;

  /// Called with [row] itself when the pilot taps — an empty
  /// [RuleResult.contributingFlightIds] leaves the card inert. Passing the
  /// whole row rather than just the flight ids is what lets the resulting
  /// sheet also show which rule was applied and its citation (#62), not
  /// only the flight list.
  final ValueChanged<CurrencyDashboardRow> onShowContributingFlights;

  /// Called when the pilot taps the note about flights that might count.
  final ValueChanged<CurrencyDashboardRow> onShowUnconfirmedFlights;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ink = context.inkTiers;
    final surfaces = context.surfaces;
    final result = row.evaluation.result;
    final progress = result.progress;
    // A lapsed tier of a medical that is still good for other flying is stated,
    // not flagged, and so is a revalidation that is not due yet.
    final flag = row.isNotCurrent
        ? surfaces.bad
        : row.isAtRisk
        ? surfaces.warn
        : null;
    final lapse = currencyLapseDate(row);
    final canDrillDown = result.contributingFlightIds.isNotEmpty;

    final stacked = _isLargeText(context);
    final note = Text(
      _noteText(progress, result),
      textAlign: progress == null || stacked
          ? TextAlign.start
          : TextAlign.right,
      maxLines: 3,
      overflow: TextOverflow.ellipsis,
      style: theme.textTheme.bodySmall?.copyWith(
        color: flag ?? ink.muted,
        fontSize: 12,
      ),
    );

    return NeuCard(
      radius: 18,
      outline: flag,
      padding: const EdgeInsets.fromLTRB(15, 14, 15, 13),
      onTap: canDrillDown ? () => onShowContributingFlights(row) : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _pair(
            context,
            Text(
              row.title,
              style: theme.textTheme.titleSmall?.copyWith(fontSize: 14),
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    lapse == null
                        ? (result.satisfied ? 'no expiry' : '—')
                        : '${context.dateFormat.format(lapse)} '
                              '(${lapse.differenceInDays(asOf)})',
                    style: AppMonoText.value(flag ?? ink.muted, size: 12),
                  ),
                ),
                if (canDrillDown)
                  Icon(
                    Icons.chevron_right,
                    size: 16,
                    color: ink.muted,
                    semanticLabel: 'Which flights counted',
                  ),
              ],
            ),
          ),
          if (progress != null) ...[
            const SizedBox(height: 11),
            _bar(progress, flag ?? surfaces.ok),
          ],
          const SizedBox(height: 10),
          if (progress == null)
            note
          else
            _pair(
              context,
              note,
              Text(
                currencyNumericLine(progress, asOf),
                style: AppMonoText.value(theme.colorScheme.onSurface, size: 12),
              ),
              wideFirst: false,
            ),
          if (result.unsignedInstruction > FlightDuration.zero) ...[
            const SizedBox(height: 11),
            NeuNote(
              'Includes ${result.unsignedInstruction.text} of dual not marked '
              'as signed. The instructor has to sign it in your logbook or an '
              'equivalent record.',
            ),
          ],
          if (_unconfirmedText(result) case final text?) ...[
            const SizedBox(height: 11),
            Semantics(
              button: true,
              child: InkWell(
                onTap: () => onShowUnconfirmedFlights(row),
                borderRadius: BorderRadius.circular(14),
                child: NeuNote(text),
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// Says why flights the pilot may expect to count do not, and what would
  /// settle it.
  static String? _unconfirmedText(RuleResult result) {
    final count = result.unconfirmedFlightIds.length;
    final fact = result.unconfirmedFact;
    if (count == 0 || fact == null) return null;
    final flights = switch (fact) {
      // Flights can be among them, waiting on a fact of their own.
      UnconfirmedFact.simulatorDetails =>
        count == 1 ? '1 simulator session' : '$count entries',
      UnconfirmedFact.assessmentResult =>
        count == 1 ? '1 entry' : '$count entries',
      _ => count == 1 ? '1 flight' : '$count flights',
    };
    final missing = switch (fact) {
      UnconfirmedFact.landingTypes =>
        'the logbook does not say which landings were full stops',
      UnconfirmedFact.nightCurrencyWindow =>
        'the logbook does not say which landings were full stops, made '
            'between 1 hour after sunset and 1 hour before sunrise',
      UnconfirmedFact.approachConditions =>
        'the logbook does not say which approaches were flown on instruments',
      UnconfirmedFact.routeSectors =>
        'the logbook does not say whether the cruise was 15 minutes or longer',
      UnconfirmedFact.ifrTime =>
        'the logbook does not say how much of an IFR flight was under IFR',
      UnconfirmedFact.waterLandings =>
        'the logbook does not say whether an amphibian used land or water',
      UnconfirmedFact.towPilotAboard =>
        'the logbook does not say whether a qualified tow pilot was aboard',
      UnconfirmedFact.launchMethod =>
        'the logbook does not say how the glider was launched',
      UnconfirmedFact.simulatorDetails =>
        'the logbook does not say enough about how the simulator is qualified '
            'or how the session was flown',
      UnconfirmedFact.assessmentResult =>
        'the logbook does not say whether a review was endorsed or a check '
            'passed',
    };
    return '$flights not counted: $missing. Tap to confirm.';
  }

  static bool _isLargeText(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(1) > 1.3;

  /// [wide] beside [narrow], or one under the other at a large text size,
  /// where the two no longer fit on one line of a phone.
  Widget _pair(
    BuildContext context,
    Widget wide,
    Widget narrow, {
    bool wideFirst = true,
  }) {
    if (_isLargeText(context)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          wideFirst ? wide : narrow,
          const SizedBox(height: 4),
          wideFirst ? narrow : wide,
        ],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!wideFirst) ...[narrow, const SizedBox(width: 12)],
        Expanded(child: wide),
        if (wideFirst) ...[const SizedBox(width: 10), narrow],
      ],
    );
  }

  Widget _bar(RuleProgress progress, Color color) {
    final (:fill, :tick) = currencyProgressFillAndTick(progress, asOf);
    return CurrencyProgressBar(fill: fill, tick: tick, fillColor: color);
  }

  /// The trailing context note. Never null — #67's "currency status never
  /// conveyed by colour alone" rule means a satisfied rule needs *some*
  /// word here too, not just its neutral title and a green bar.
  ///
  /// A satisfied [RuleProgressKind.validity] rule's own
  /// [RuleResult.explanation] is just `Currently-valid "$kind" held...` —
  /// a raw [HeldRecord.kind] identifier restating the date already shown
  /// above it, not genuine context, so it reads "Current" instead.
  String _noteText(RuleProgress? progress, RuleResult result) {
    if (progress?.kind == RuleProgressKind.validity && result.satisfied) {
      return 'Current';
    }
    return currencyExplanation(row);
  }
}
