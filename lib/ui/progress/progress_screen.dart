import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/repositories/custom_goal_repository.dart';
import '../../domain/experience/experience_progress.dart';
import '../../domain/model/flight_duration.dart';
import '../../domain/totals/totals_period.dart';
import '../currency/widgets/currency_progress_bar.dart';
import '../jurisdiction_display.dart';
import '../providers/flight_records_providers.dart';
import '../providers/jurisdiction_projection_providers.dart';
import '../providers/pilot_profile_providers.dart';
import '../providers/progress_providers.dart';
import '../theme/app_colors.dart';
import '../theme/app_typography.dart';
import '../totals/figure_flights_screen.dart';
import '../totals/totals_figure.dart';
import '../widgets/adaptive.dart';
import '../widgets/date_format.dart';
import '../widgets/large_title_scaffold.dart';
import '../widgets/neu.dart';
import '../widgets/neu_dropdown.dart';
import 'custom_goal_figure.dart';
import 'custom_goal_screen.dart';
import 'goal_screen.dart';
import 'goal_text.dart';
import '../site/site_footer.dart';
import '../site/site_page_body.dart';

/// How far the logbook has got towards further licences and ratings, and
/// towards goals of the pilot's own (#86).
class ProgressScreen extends ConsumerStatefulWidget {
  const ProgressScreen({super.key});

  @override
  ConsumerState<ProgressScreen> createState() => _ProgressScreenState();
}

class _ProgressScreenState extends ConsumerState<ProgressScreen> {
  /// Null until chosen: the first held licence is the primary one.
  String? _chosen;

  @override
  Widget build(BuildContext context) {
    final held = ref.watch(heldJurisdictionIdsProvider);
    final jurisdictions = held.value ?? const [];
    final jurisdictionId = jurisdictions.contains(_chosen)
        ? _chosen
        : jurisdictions.firstOrNull;
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: context.inkTiers.muted,
    );
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            const PushedScreenBar(title: 'Progress'),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 40),
                children: [
                  const _CustomGoals(),
                  const SectionCaps('LICENCES AND RATINGS'),
                  if (held.hasError)
                    const _Failed()
                  else if (held.isLoading)
                    const _Loading()
                  else if (jurisdictionId == null)
                    Text(
                      'Add a licence you hold under Settings to see what the '
                      'next one asks for.',
                      style: muted,
                    )
                  else ...[
                    // Always named, even when it is the only one.
                    Align(
                      alignment: Alignment.centerLeft,
                      child: jurisdictions.length == 1
                          ? NeuTag(
                              jurisdictionLabels[jurisdictionId] ??
                                  jurisdictionId,
                            )
                          : NeuDropdown<String>(
                              value: jurisdictionId,
                              label:
                                  jurisdictionLabels[jurisdictionId] ??
                                  jurisdictionId,
                              options: {
                                for (final id in jurisdictions)
                                  id: jurisdictionLabels[id] ?? id,
                              },
                              onChanged: (id) => setState(() => _chosen = id),
                            ),
                    ),
                    const SizedBox(height: 14),
                    _Goals(jurisdictionId),
                    const SizedBox(height: 16),
                    Text(
                      'Licences and ratings you already hold are not shown. '
                      'This is a guide from your logbook: your school or the '
                      'authority decides what counts.',
                      style: muted,
                    ),
                  ],
                  if (context.isSitePage) const SiteFooter(margin: 0),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.all(32),
    child: Center(child: CircularProgressIndicator()),
  );
}

class _Failed extends StatelessWidget {
  const _Failed();

  @override
  Widget build(BuildContext context) => const EmptyStateMessage(
    icon: Icons.error_outline,
    headline: 'Progress could not be worked out',
    caption: 'Something went wrong reading the logbook.',
  );
}

class _Goals extends ConsumerWidget {
  const _Goals(this.jurisdictionId);

  final String jurisdictionId;

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      switch (ref.watch(goalProgressProvider(jurisdictionId))) {
        AsyncValue(:final value?) => CardColumns(
          children: [for (final goal in value) _GoalCard(goal)],
        ),
        AsyncValue(hasError: true) => const _Failed(),
        _ => const _Loading(),
      };
}

class _GoalCard extends StatelessWidget {
  const _GoalCard(this.progress);

  final GoalProgress progress;

  @override
  Widget build(BuildContext context) {
    final goal = progress.goal;
    final next = progress.needed.where((r) => !r.met).firstOrNull;
    return _ProgressCard(
      title: goal.title,
      subtitle: goal.subtitle,
      fraction: progress.neededCount == 0
          ? 1
          : progress.metCount / progress.neededCount,
      met: progress.met,
      value: '${progress.metCount} of ${progress.neededCount} met',
      detail: switch (next) {
        null => 'All the experience is there',
        RequirementProgress(amount: TimeAmount() || CountAmount()) =>
          '${next.requirement.title}: ${shortfall(next, context.dateFormat)}',
        _ => 'Next: ${next.requirement.title}',
      },
      onTap: () => Navigator.of(context).push<void>(
        AppPageRoute(
          builder: (_) => GoalScreen(
            goalId: goal.id,
            title: goal.title,
            jurisdictionId: goal.jurisdictionId,
          ),
        ),
      ),
    );
  }
}

class _CustomGoals extends ConsumerWidget {
  const _CustomGoals();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void edit([CustomGoalRecord? record]) => Navigator.of(context).push<void>(
      AppPageRoute(builder: (_) => CustomGoalScreen(record: record)),
    );
    final goals = ref.watch(customGoalsProvider);
    final flights = ref.watch(allFlightRecordsProvider);
    final starting = ref.watch(startingTotalsProvider);
    final projections = ref.watch(jurisdictionProjectionsProvider);
    final all = [goals, flights, starting, projections];

    Widget card(CustomGoalRecord record) {
      final goal = record.goal;
      final projection = projections.requireValue[goal.jurisdictionId];
      if (goal.jurisdictionId != null && projection == null) {
        return NeuCard(
          padding: const EdgeInsets.fromLTRB(18, 16, 14, 16),
          onTap: () => edit(record),
          child: NeuRowContent(
            title: goal.title,
            subtitle:
                'Counts ${goal.measureLabel} under '
                '${jurisdictionLabels[goal.jurisdictionId]}, a licence that is '
                'no longer in the app',
            chevron: true,
          ),
        );
      }
      final basis = TotalsBasis(
        flights: flights.requireValue,
        starting: starting.requireValue,
        period: goal.period,
      );
      return measuresTime(goal.measure)
          ? _CustomGoalCard(
              record: record,
              figure: goal.timeFigure(projection),
              basis: basis,
              number: (value) => value.inMinutes,
              value: FlightDuration.new,
              onEdit: () => edit(record),
            )
          : _CustomGoalCard(
              record: record,
              figure: goal.countFigure(),
              basis: basis,
              number: (value) => value,
              value: (number) => number,
              onEdit: () => edit(record),
            );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionCaps(
          'YOUR GOALS',
          trailing: NeuButton(
            label: 'Add goal',
            compact: true,
            onPressed: edit,
          ),
        ),
        if (all.any((value) => value.hasError))
          const _Failed()
        else if (!all.every((value) => value.hasValue))
          const _Loading()
        else if (goals.requireValue.isEmpty)
          Text(
            'Set a goal of your own, such as 100 hours in one type or 50 '
            'landings by summer.',
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: context.inkTiers.muted),
          )
        else
          CardColumns(
            children: [for (final record in goals.requireValue) card(record)],
          ),
      ],
    );
  }
}

class _CustomGoalCard<T> extends StatelessWidget {
  const _CustomGoalCard({
    required this.record,
    required this.figure,
    required this.basis,
    required this.number,
    required this.value,
    required this.onEdit,
  });

  final CustomGoalRecord record;
  final TotalsFigure<T> figure;
  final TotalsBasis basis;
  final int Function(T value) number;
  final T Function(int number) value;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final goal = record.goal;
    final total = figure.totalOf(basis);
    final done = number(total);
    final met = done >= goal.target;
    final format = context.dateFormat;
    final days = goal.by?.differenceInDays(utcToday());
    final jurisdiction = jurisdictionShortLabels[goal.jurisdictionId];
    return _ProgressCard(
      title: goal.title,
      subtitle: [
        [?jurisdiction, goal.measureLabel].join(' '),
        ?goal.aircraftType,
        if (goal.from case final from?) 'from ${format.format(from)}',
      ].join(' · '),
      fraction: goal.target == 0 ? 1 : done / goal.target,
      met: met,
      value:
          '${figure.unit.text(total)} / '
          '${figure.unit.text(value(goal.target))}',
      detail: [
        met
            ? 'Reached'
            : '${figure.unit.text(value(goal.target - done))} to go',
        if (goal.by case final by? when !met)
          days! < 0
              ? 'the date has passed'
              : 'by ${format.format(by)}, $days day${days == 1 ? '' : 's'} left',
        if (figure.unit.unsigned(figure.shares(figure.flightsOf(basis)))
            case final unsigned?)
          'unsigned: $unsigned',
      ].join(', '),
      onEdit: onEdit,
      onTap: () => Navigator.of(context).push<void>(
        AppPageRoute(
          builder: (_) =>
              FigureFlightsScreen<T>(figure: figure, period: goal.period),
        ),
      ),
    );
  }
}

class _ProgressCard extends StatelessWidget {
  const _ProgressCard({
    required this.title,
    required this.subtitle,
    required this.fraction,
    required this.met,
    required this.value,
    required this.detail,
    required this.onTap,
    this.onEdit,
  });

  final String title;
  final String? subtitle;
  final double fraction;
  final bool met;
  final String value;
  final String detail;
  final VoidCallback onTap;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = context.inkTiers.muted;
    final color = met ? context.surfaces.ok : theme.colorScheme.primary;
    return NeuCard(
      padding: const EdgeInsets.fromLTRB(18, 15, 14, 16),
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (subtitle case final subtitle?)
                      Text(
                        subtitle,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: muted,
                        ),
                      ),
                  ],
                ),
              ),
              if (onEdit case final onEdit?)
                IconButton(
                  icon: const Icon(Icons.edit_outlined, size: 19),
                  tooltip: 'Edit goal',
                  color: muted,
                  onPressed: onEdit,
                )
              else
                Icon(
                  Icons.chevron_right,
                  size: 20,
                  color: context.inkTiers.faint,
                ),
            ],
          ),
          const SizedBox(height: 10),
          CurrencyProgressBar(fill: fraction, fillColor: color),
          const SizedBox(height: 9),
          Wrap(
            spacing: 12,
            runSpacing: 2,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Text(value, style: AppMonoText.value(muted, size: 12.5)),
              Text(
                detail,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: met ? color : theme.colorScheme.onSurface,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
