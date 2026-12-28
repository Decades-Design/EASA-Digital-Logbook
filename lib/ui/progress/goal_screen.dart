import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/experience/experience_progress.dart';
import '../../domain/model/flight_duration.dart';
import '../../domain/model/simulator_session.dart';
import '../../domain/repository/flight_read_repository.dart';
import '../../domain/totals/flight_shares.dart';
import '../../domain/totals/starting_totals.dart';
import '../../domain/totals/totals_period.dart';
import '../../domain/totals/totals_summary.dart';
import '../currency/widgets/currency_progress_bar.dart';
import '../jurisdiction_display.dart';
import '../providers/jurisdiction_projection_providers.dart';
import '../providers/progress_providers.dart';
import '../theme/app_colors.dart';
import '../theme/app_typography.dart';
import '../totals/figure_flights_screen.dart';
import '../totals/totals_figure.dart';
import '../widgets/adaptive.dart';
import '../widgets/date_format.dart';
import '../widgets/duration_text.dart';
import '../widgets/neu.dart';
import 'goal_text.dart';

/// Everything one licence or rating asks for (#86), with what is missing. A
/// figure opens the flights behind it.
class GoalScreen extends ConsumerWidget {
  const GoalScreen({
    super.key,
    required this.goalId,
    required this.title,
    required this.jurisdictionId,
  });

  final String goalId;
  final String title;
  final String jurisdictionId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final goals = ref.watch(goalProgressProvider(jurisdictionId));
    final progress = goals.value
        ?.where((progress) => progress.goal.id == goalId)
        .firstOrNull;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            PushedScreenBar(title: title),
            Expanded(
              child: progress == null
                  ? Center(
                      child: goals.isLoading
                          ? const CircularProgressIndicator()
                          : const Text('This could not be worked out.'),
                    )
                  : _body(context, progress),
            ),
          ],
        ),
      ),
    );
  }

  Widget _body(BuildContext context, GoalProgress progress) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: context.inkTiers.muted,
    );
    final goal = progress.goal;
    final assumptions = assumptionsOf(progress);
    Widget list(Iterable<String> lines) => NeuCard(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, line) in lines.indexed) ...[
            if (i > 0) const SizedBox(height: 10),
            Text(line, style: theme.textTheme.bodyMedium),
          ],
        ],
      ),
    );
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 40),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '${progress.metCount} of ${progress.neededCount} met',
                style: theme.textTheme.titleLarge,
              ),
            ),
            const SizedBox(width: 12),
            NeuTag(jurisdictionLabels[jurisdictionId] ?? jurisdictionId),
          ],
        ),
        const SizedBox(height: 4),
        Text([?goal.subtitle, goal.citation].join(' · '), style: muted),
        const SizedBox(height: 16),
        for (final requirement in progress.requirements) ...[
          _RequirementCard(requirement, jurisdictionId: jurisdictionId),
          const SizedBox(height: 14),
        ],
        const SectionCaps('ALSO NEEDED, NOT CHECKED BY THE APP'),
        list(goal.checkYourself),
        if (assumptions.isNotEmpty) ...[
          const SectionCaps('HOW THIS IS COUNTED'),
          list(assumptions.map(assumptionText)),
        ],
      ],
    );
  }
}

/// One requirement with all those inside it.
class _RequirementCard extends StatelessWidget {
  const _RequirementCard(this.progress, {required this.jurisdictionId});

  final RequirementProgress progress;
  final String jurisdictionId;

  @override
  Widget build(BuildContext context) => NeuCard(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: _rows(progress, 0),
    ),
  );

  List<Widget> _rows(RequirementProgress progress, int depth) => [
    _RequirementRow(progress, depth: depth, jurisdictionId: jurisdictionId),
    if (progress.amount case EitherAmount(:final options))
      for (final option in options) ..._rows(option, depth + 1),
    for (final inside in progress.ofWhich) ..._rows(inside, depth + 1),
  ];
}

class _RequirementRow extends ConsumerWidget {
  const _RequirementRow(
    this.progress, {
    required this.depth,
    required this.jurisdictionId,
  });

  final RequirementProgress progress;

  /// How many requirements this one is inside.
  final int depth;
  final String jurisdictionId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final muted = context.inkTiers.muted;
    final surfaces = context.surfaces;
    final requirement = progress.requirement;
    final amount = progress.amount;
    final value = amountText(amount);
    final onTap = _onTap(context, ref);
    final small = theme.textTheme.bodySmall?.copyWith(color: muted);
    final group = progress.group?.name;
    final done = amount is SingleFlightAmount && amount.met
        ? 'Done on ${context.dateFormat.format(flightDate(amount.flight!))}'
        : 'Met';

    final notes = [
      if (requirement.onlyIf case final condition?) 'Only if $condition.',
      if (amount is EitherAmount) 'Any one of these is enough.',
      if (group != null && requirement.inOne != null) 'Your most is in $group.',
      if (amount is TimeAmount)
        for (final part in amount.capped)
          'Includes ${part.credited.text}: ${cappedTitle(part)}. '
              '${cappedDetail(part)}.',
      ?requirement.note,
    ];

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.fromLTRB(18 + depth * 14, 9, 14, 9),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    requirement.title,
                    style: depth == 0
                        ? theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          )
                        : theme.textTheme.titleSmall,
                  ),
                ),
                if (onTap != null)
                  Icon(
                    Icons.chevron_right,
                    size: 18,
                    color: context.inkTiers.faint,
                  ),
              ],
            ),
            if (value != null) ...[
              const SizedBox(height: 7),
              CurrencyProgressBar(
                fill: amount.fraction,
                fillColor: amount.met ? surfaces.ok : theme.colorScheme.primary,
              ),
            ],
            const SizedBox(height: 6),
            Wrap(
              spacing: 12,
              runSpacing: 2,
              alignment: WrapAlignment.spaceBetween,
              children: [
                if (value != null)
                  Text(value, style: AppMonoText.value(muted, size: 12)),
                Text(
                  shortfall(progress, context.dateFormat) ?? done,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: amount.met
                        ? surfaces.ok
                        : theme.colorScheme.onSurface,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            for (final warning in [
              ?unsignedText(amount),
              ?pendingText(amount),
            ]) ...[
              const SizedBox(height: 3),
              Text(
                warning,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: surfaces.warn,
                ),
              ),
            ],
            for (final note in notes) ...[
              const SizedBox(height: 3),
              Text(note, style: small),
            ],
            const SizedBox(height: 3),
            Text(
              [
                requirement.citation,
                if (progress.assumptions.contains(Assumption.startingMissing))
                  'app only',
              ].join(' · '),
              style: small,
            ),
          ],
        ),
      ),
    );
  }

  /// Opens what is behind the figure, if anything is.
  VoidCallback? _onTap(BuildContext context, WidgetRef ref) {
    final amount = progress.amount;
    switch (amount) {
      case EitherAmount():
      case SingleFlightAmount(flight: null):
        return null;
      case SingleFlightAmount(:final flight?):
        return () => openFlight(context, ref, flight);
      case TimeAmount():
        final empty =
            amount.shares.isEmpty &&
            amount.capped.isEmpty &&
            amount.carried == null;
        return empty ? null : () => _open(context, ref, _timeFigure);
      case CountAmount():
        return amount.shares.isEmpty
            ? null
            : () => _open(context, ref, _countFigure);
    }
  }

  Future<void> _open<T>(
    BuildContext context,
    WidgetRef ref,
    TotalsFigure<T> Function(_Measure measure) figureOf,
  ) async {
    final evaluator = await ref.read(
      experienceEvaluatorProvider(jurisdictionId).future,
    );
    final projections = await ref.read(jurisdictionProjectionsProvider.future);
    final projection = projections[jurisdictionId];
    if (projection == null || !context.mounted) return;
    final months = progress.requirement.withinMonths;

    // Measured afresh from the flights the list screen has, in case one is
    // edited from there. The class stays the one that was opened.
    Amount measure({
      List<FlightRecord> flights = const [],
      List<SimulatorSession> sessions = const [],
      StartingTotals? starting,
    }) =>
        ExperienceEvaluator(
              flights: projectRecords(flights, projection),
              sessions: sessions,
              starting: starting,
              aerodromes: evaluator.aerodromes,
              today: evaluator.today,
              licenceLevels: evaluator.licenceLevels,
            )
            .measure(
              progress.requirement,
              jurisdictionId,
              within: progress.group,
            )
            .amount;

    await Navigator.of(context).push<void>(
      AppPageRoute(
        builder: (_) => FigureFlightsScreen<T>(
          figure: figureOf(measure),
          period: months == null
              ? TotalsPeriod.allTime
              : TotalsPeriod(from: evaluator.today.addMonths(-months)),
        ),
      ),
    );
  }

  TotalsFigure<int> _countFigure(_Measure measure) => TotalsFigure(
    title: progress.requirement.title,
    unit: numberUnit,
    jurisdictionId: jurisdictionId,
    startingPart: StartingPart.ignored,
    shares: (flights) => [...(measure(flights: flights) as CountAmount).shares],
    note: progress.requirement.note,
  );

  TotalsFigure<FlightDuration> _timeFigure(_Measure measure) {
    TimeAmount time({
      List<FlightRecord> flights = const [],
      List<SimulatorSession> sessions = const [],
      StartingTotals? starting,
    }) =>
        measure(flights: flights, sessions: sessions, starting: starting)
            as TimeAmount;
    return TotalsFigure(
      title: progress.requirement.title,
      unit: timeUnit,
      jurisdictionId: jurisdictionId,
      startingPart: (progress.amount as TimeAmount).usesStarting
          ? StartingPart.added
          : StartingPart.ignored,
      starting: (starting) => time(starting: starting).carried,
      shares: (flights) => [...time(flights: flights).shares],
      extras: (flights, sessions) => [
        for (final part in time(flights: flights, sessions: sessions).capped)
          FigureExtra(
            title: cappedTitle(part),
            detail: cappedDetail(part),
            value: part.credited,
          ),
      ],
      note: progress.requirement.note,
    );
  }
}

typedef _Measure =
    Amount Function({
      List<FlightRecord> flights,
      List<SimulatorSession> sessions,
      StartingTotals? starting,
    });
