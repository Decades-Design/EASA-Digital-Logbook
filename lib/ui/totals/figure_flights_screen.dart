import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/model/calendar_date.dart';
import '../../domain/model/flight_duration.dart';
import '../../domain/model/flight_times.dart';
import '../../domain/repository/flight_read_repository.dart';
import '../../domain/repository/simulator_session_repository.dart';
import '../../domain/totals/flight_shares.dart';
import '../../domain/totals/starting_totals.dart';
import '../../domain/totals/totals_period.dart';
import '../../domain/totals/totals_summary.dart';
import '../jurisdiction_display.dart';
import '../logbook/flight_detail_screen.dart';
import '../providers/flight_records_providers.dart';
import '../providers/pilot_profile_providers.dart';
import '../providers/simulator_session_providers.dart';
import '../simulator/session_display.dart';
import '../simulator/simulator_session_detail_screen.dart';
import '../theme/app_colors.dart';
import '../theme/app_typography.dart';
import '../widgets/date_format.dart';
import '../widgets/duration_text.dart';
import '../widgets/neu.dart';
import 'totals_figure.dart';
import '../widgets/adaptive.dart';

/// Every flight behind one number on Totals (#85), newest first, each with what
/// it adds. They come to the number shown, together with any starting total.
class FigureFlightsScreen<T> extends ConsumerWidget {
  const FigureFlightsScreen({
    super.key,
    required this.figure,
    required this.period,
  });

  final TotalsFigure<T> figure;
  final TotalsPeriod period;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final flights = ref.watch(allFlightRecordsProvider);
    final startingTotals = ref.watch(startingTotalsProvider);
    final sessions = figure.extras == null
        ? const AsyncData(<SimulatorSessionRecord>[])
        : ref.watch(simulatorSessionsProvider);
    if (!flights.hasValue || !startingTotals.hasValue || !sessions.hasValue) {
      return _Unready(
        title: figure.title,
        failed:
            flights.hasError || startingTotals.hasError || sessions.hasError,
      );
    }
    final basis = TotalsBasis(
      flights: flights.requireValue,
      starting: startingTotals.requireValue,
      period: period,
    );
    final unit = figure.unit;
    final behind = figure.flightsOf(basis);
    final extras =
        figure.extras?.call(behind, [
          for (final record in sessions.requireValue) record.session,
        ]) ??
        const [];
    final shares = figure.shares(behind)
      ..sort(
        (a, b) =>
            b.record.flight.offBlocks.compareTo(a.record.flight.offBlocks),
      );
    final inApp = [
      for (final extra in extras) extra.value,
    ].fold(unit.sum(shares), unit.add);
    final starting = figure.startingPart == StartingPart.ignored
        ? null
        : basis.starting;
    final carried = starting == null ? null : figure.starting?.call(starting);
    final format = context.dateFormat;

    _Line line(FlightShare<T> share) {
      final record = share.record;
      final value = share.value;
      return _Line(
        title: record.flight.route.join(' → '),
        date: flightDate(record),
        details: record.aircraft.registration,
        value: unit.text(value),
        partOf: value is FlightDuration && value != record.flight.blockTime
            ? record.flight.blockTime.text
            : null,
        notCounted: share.notCounted,
        unsigned: share.unsigned,
        onTap: () => openFlight(context, ref, record),
      );
    }

    return _FigureList(
      title: figure.title,
      jurisdictionId: figure.jurisdictionId,
      period: period,
      total: unit.text(carried == null ? inApp : unit.add(inApp, carried)),
      extras: [
        for (final extra in extras)
          (extra.title, extra.detail, unit.text(extra.value)),
      ],
      noun: 'flight',
      counted: [
        for (final share in shares)
          if (share.counted) line(share),
      ],
      notCounted: [
        for (final share in shares)
          if (!share.counted) line(share),
      ],
      notes: [
        ?figure.note,
        if (unit.unsigned(shares) case final unsigned?)
          'Unsigned: $unsigned of the time in the app.',
        if (starting != null) ...[
          if (figure.startingPart == StartingPart.notSplit)
            'Your starting totals are not split this way, so what you carried '
                'over is not in this figure.'
          else if (carried == null)
            'Your starting totals have no figure for this, so it counts only '
                'flights in the app.',
          if (basis.flights.length > basis.added.length)
            alreadyInStartingTotals(
              basis.flights.length - basis.added.length,
              format.format(starting.upTo),
            ),
        ],
        if (basis.startingLeftOut case final left?)
          startingTotalsLeftOut(format.format(left.upTo)),
      ],
      carried: carried == null ? null : unit.text(carried),
      starting: starting,
    );
  }
}

/// [FigureFlightsScreen] for simulator time, which no flight adds to.
class FigureSessionsScreen extends ConsumerWidget {
  const FigureSessionsScreen({super.key, required this.period});

  final TotalsPeriod period;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    const title = 'Simulator time';
    final sessions = ref.watch(simulatorSessionsProvider);
    final startingTotals = ref.watch(startingTotalsProvider);
    if (!sessions.hasValue || !startingTotals.hasValue) {
      return _Unready(
        title: title,
        failed: sessions.hasError || startingTotals.hasError,
      );
    }
    final basis = TotalsBasis(
      flights: const [],
      starting: startingTotals.requireValue,
      period: period,
    );
    final counted = sessionsToAdd(sessions.requireValue, period, basis)
      ..sort((a, b) => b.session.date.compareTo(a.session.date));
    final carried = basis.starting?.simulatorTime;
    final left = basis.startingLeftOut;
    return _FigureList(
      title: title,
      period: period,
      total: FlightDuration.sum([
        ?carried,
        for (final record in counted) record.session.totalTime,
      ]).text,
      noun: 'session',
      counted: [
        for (final record in counted)
          _Line(
            title: sessionTitle(record.session),
            date: record.session.date,
            details: sessionRoleLabel(record.session.role),
            value: record.session.totalTime.text,
            onTap: () => Navigator.of(context).push<void>(
              AppPageRoute(
                builder: (_) => SimulatorSessionDetailScreen(record: record),
              ),
            ),
          ),
      ],
      notes: [
        'Simulator time is never part of flight time.',
        if (basis.starting != null && carried == null)
          'Your starting totals have no figure for this, so it counts only '
              'sessions in the app.',
        if (left != null)
          startingTotalsLeftOut(context.dateFormat.format(left.upTo)),
      ],
      carried: carried?.text,
      starting: basis.starting,
    );
  }
}

/// The sessions of [period] that the starting totals do not already include.
List<SimulatorSessionRecord> sessionsToAdd(
  List<SimulatorSessionRecord> sessions,
  TotalsPeriod period,
  TotalsBasis basis,
) => [
  for (final record in sessions)
    if (period.includes(record.session.date) &&
        !(basis.starting?.coversDate(record.session.date) ?? false))
      record,
];

void openFlight(BuildContext context, WidgetRef ref, FlightRecord record) {
  final drafts = ref.read(draftFlightRecordsProvider).value ?? const [];
  Navigator.of(context).push<void>(
    AppPageRoute(
      builder: (_) => FlightDetailScreen(
        record: record,
        isDraft: drafts.any((draft) => draft.id == record.id),
      ),
    ),
  );
}

class _Unready extends StatelessWidget {
  const _Unready({required this.title, required this.failed});

  final String title;
  final bool failed;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Column(
        children: [
          PushedScreenBar(title: title),
          Expanded(
            child: Center(
              child: failed
                  ? const Text('The flights behind this could not be loaded.')
                  : const CircularProgressIndicator(),
            ),
          ),
        ],
      ),
    ),
  );
}

/// One flight or session, and what it adds.
class _Line {
  const _Line({
    required this.title,
    required this.date,
    required this.details,
    required this.value,
    required this.onTap,
    this.partOf,
    this.notCounted,
    this.unsigned = false,
  });

  final String title;
  final CalendarDate date;
  final String details;
  final String value;

  /// The whole flight's time, where [value] is only some of it.
  final String? partOf;
  final String? notCounted;
  final bool unsigned;
  final VoidCallback onTap;
}

class _FigureList extends StatelessWidget {
  const _FigureList({
    required this.title,
    required this.period,
    required this.total,
    required this.noun,
    required this.counted,
    required this.notes,
    required this.carried,
    required this.starting,
    this.jurisdictionId,
    this.notCounted = const [],
    this.extras = const [],
  });

  /// Title, detail and value of each [FigureExtra].
  final List<(String, String, String)> extras;
  final String title;
  final String? jurisdictionId;
  final TotalsPeriod period;
  final String total;
  final String noun;
  final List<_Line> counted;
  final List<_Line> notCounted;
  final List<String> notes;
  final String? carried;
  final StartingTotals? starting;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = context.inkTiers.muted;
    final format = context.dateFormat;
    final small = theme.textTheme.bodySmall?.copyWith(color: muted);
    final jurisdictionId = this.jurisdictionId;
    final starting = this.starting;

    final head = [
      Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                total,
                style: AppMonoText.value(
                  theme.colorScheme.onSurface,
                  size: 36,
                  weight: FontWeight.w600,
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          if (jurisdictionId != null)
            NeuTag(jurisdictionLabels[jurisdictionId] ?? jurisdictionId),
        ],
      ),
      const SizedBox(height: 2),
      Text(
        '${counted.length} $noun${counted.length == 1 ? '' : 's'} · '
        '${periodDates(period, format)}',
        style: small,
      ),
      for (final note in notes) ...[
        const SizedBox(height: 8),
        Text(note, style: small),
      ],
      const SizedBox(height: 16),
      for (final (name, detail, value) in [
        if (carried case final carried?)
          (
            'Carried over',
            [
              starting!.source ?? 'Your starting totals',
              'up to ${format.format(starting.upTo)}',
            ].join(', '),
            carried,
          ),
        ...extras,
      ]) ...[
        NeuCard(
          radius: 18,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          child: NeuRowContent(
            title: name,
            subtitle: detail,
            trailing: Text(
              value,
              style: AppMonoText.value(
                theme.colorScheme.onSurface,
                size: 16,
                weight: FontWeight.w600,
              ),
            ),
          ),
        ),
        const SizedBox(height: 11),
      ],
      if (counted.isEmpty &&
          notCounted.isEmpty &&
          extras.isEmpty &&
          carried == null)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 32),
          child: Text(
            'No ${noun}s in this figure.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(color: muted),
          ),
        ),
    ];

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            PushedScreenBar(title: title),
            Expanded(
              child: CustomScrollView(
                slivers: [
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    sliver: SliverList.list(children: head),
                  ),
                  _lines(counted),
                  if (notCounted.isNotEmpty) ...[
                    const SliverToBoxAdapter(
                      child: SectionCaps('NOT COUNTED YET'),
                    ),
                    _lines(notCounted),
                  ],
                  const SliverPadding(padding: EdgeInsets.only(bottom: 40)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  static Widget _lines(List<_Line> lines) => SliverPadding(
    padding: const EdgeInsets.symmetric(horizontal: 16),
    sliver: SliverList.separated(
      itemCount: lines.length,
      separatorBuilder: (_, _) => const SizedBox(height: 11),
      itemBuilder: (_, index) => _LineCard(line: lines[index]),
    ),
  );
}

class _LineCard extends StatelessWidget {
  const _LineCard({required this.line});

  final _Line line;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = context.inkTiers.muted;
    final counted = line.notCounted == null;
    return NeuCard(
      radius: 18,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      onTap: line.onTap,
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  line.title,
                  style: AppMonoText.value(
                    theme.colorScheme.onSurface,
                    size: 14.5,
                    weight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${context.dateFormat.format(line.date)} · ${line.details}',
                  style: AppMonoText.value(muted, size: 11.5),
                ),
                if (line.notCounted ?? (line.unsigned ? 'Unsigned' : null)
                    case final reason?) ...[
                  const SizedBox(height: 3),
                  Text(
                    reason,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: context.surfaces.warn,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                line.value,
                style: AppMonoText.value(
                  counted ? theme.colorScheme.onSurface : muted,
                  size: 16,
                  weight: FontWeight.w600,
                ),
              ),
              if (line.partOf case final whole?)
                Text(
                  'of $whole',
                  style: theme.textTheme.bodySmall?.copyWith(color: muted),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
