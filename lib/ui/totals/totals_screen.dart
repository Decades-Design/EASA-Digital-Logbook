import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/aerodromes/aerodrome_summary.dart';
import '../../domain/model/aerodrome_directory.dart';
import '../../domain/model/calendar_date.dart';
import '../../domain/model/flight_duration.dart';
import '../../domain/model/flight_times.dart';
import '../../domain/model/utc_instant.dart';
import '../../domain/projection/jurisdiction_projection.dart';
import '../../domain/repository/flight_read_repository.dart';
import '../../domain/repository/simulator_session_repository.dart';
import '../../domain/totals/starting_totals.dart';
import '../../domain/totals/totals_summary.dart';
import '../aerodromes/aerodromes_screen.dart';
import '../io/export_choice_sheet.dart';
import '../jurisdiction_display.dart';
import '../logbook/incomplete_flights.dart';
import '../providers/aerodrome_providers.dart';
import '../providers/flight_records_providers.dart';
import '../providers/jurisdiction_projection_providers.dart';
import '../providers/jurisdiction_providers.dart';
import '../providers/pilot_profile_providers.dart';
import '../providers/simulator_session_providers.dart';
import '../settings/pilot_record_screen.dart';
import '../theme/app_colors.dart';
import '../theme/app_typography.dart';
import '../widgets/date_format.dart';
import '../widgets/large_title_scaffold.dart';
import '../widgets/neu.dart';
import '../widgets/neu_dropdown.dart';
import '../widgets/paged_tabs.dart';
import '../widgets/duration_text.dart';

/// #85: totals and summary view (design 3a). The headline total stays put
/// above five pages, one per section, that turn by tab or by swipe.
///
/// Total time of flight, aircraft hours and take-off/landing counts are
/// jurisdiction-agnostic facts computed directly off `Flight`/`PilotCapacity`.
/// Function and Conditions go through `JurisdictionProjection`, so those two
/// pages carry an always-visible dropdown naming the licence in view. It
/// defaults to the **primary** one (CLAUDE.md's multi-jurisdiction UX rule — a
/// switch, never a silent toggle).
///
/// #56: reads real repository-backed data via
/// `jurisdictionProjectionsProvider`/`allFlightRecordsProvider` — held jurisdictions
/// come from whatever `HeldRating` rows exist (see
/// `pilot_profile_providers.dart`), so an empty database genuinely shows
/// zero, not stale sample numbers.
///
/// Totals carried over from a paper logbook (#81) are added to every career
/// figure, and each one says how much of it came from there, or that the
/// paper figure was never entered. The Time page is by date, which they do not
/// have, so it shows flights only.
class TotalsScreen extends ConsumerStatefulWidget {
  const TotalsScreen({super.key});

  @override
  ConsumerState<TotalsScreen> createState() => _TotalsScreenState();
}

class _TotalsScreenState extends ConsumerState<TotalsScreen> {
  Granularity _granularity = Granularity.year;
  final _pages = PageController();

  /// `null` until the pilot explicitly picks a licence from the dropdown —
  /// the primary jurisdiction is then the default, computed fresh in
  /// [build] each time rather than copied into state once, since the
  /// primary licence itself can only be known once the profile has loaded.
  String? _selectedJurisdictionId;

  late final CalendarDate _today;

  @override
  void initState() {
    super.initState();
    _today = CalendarDate.fromUtcInstant(
      UtcInstant.fromDateTime(DateTime.now().toUtc()),
    );
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final projectionsAsync = ref.watch(jurisdictionProjectionsProvider);
    final aerodromesAsync = ref.watch(aerodromeDirectoryProvider);
    final primaryIdAsync = ref.watch(primaryJurisdictionIdProvider);
    final startingAsync = ref.watch(startingTotalsProvider);

    if (startingAsync.isLoading ||
        projectionsAsync.isLoading ||
        aerodromesAsync.isLoading ||
        primaryIdAsync.isLoading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    // Totals without them would be too low and look right.
    if (startingAsync.hasError ||
        projectionsAsync.hasError ||
        aerodromesAsync.hasError ||
        primaryIdAsync.hasError) {
      return const Scaffold(
        body: EmptyStateMessage(
          icon: Icons.error_outline,
          headline: 'Totals could not be loaded',
          caption: 'Something went wrong reading the logbook.',
        ),
      );
    }

    final projections = projectionsAsync.requireValue;
    if (projections.isEmpty) {
      return const Scaffold(
        body: SafeArea(
          child: EmptyStateMessage(
            icon: Icons.query_stats_outlined,
            headline: 'No licence on file yet',
            caption: 'Totals appear once you add a rating you hold.',
            action: AddLicenceButton(),
          ),
        ),
      );
    }
    final aerodromes = aerodromesAsync.requireValue;
    final primaryId = primaryIdAsync.requireValue;
    final selectedId =
        _selectedJurisdictionId ??
        (projections.containsKey(primaryId) ? primaryId : null) ??
        projections.keys.first;
    final projection = projections[selectedId]!;
    final starting = startingAsync.requireValue;

    final flightsAsync = ref.watch(allFlightRecordsProvider);
    return flightsAsync.when(
      loading: () =>
          const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (error, stackTrace) => const Scaffold(
        body: EmptyStateMessage(
          icon: Icons.error_outline,
          headline: 'Totals could not be loaded',
          caption: 'Something went wrong reading the logbook.',
        ),
      ),
      data: (flights) {
        final added = flightsToAdd(flights, starting);
        final licence = NeuDropdown<String>(
          value: selectedId,
          label: jurisdictionLabels[selectedId] ?? selectedId,
          options: {
            for (final id in projections.keys) id: jurisdictionLabels[id] ?? id,
          },
          onChanged: (id) => setState(() => _selectedJurisdictionId = id),
        );
        return Scaffold(
          body: Column(
            children: [
              TabHeader(
                title: 'Totals',
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    NeuIconButton(
                      icon: Icons.location_on_outlined,
                      tooltip: 'Aerodromes',
                      color: context.surfaces.link,
                      onPressed: () => _openAerodromes(context),
                    ),
                    const SizedBox(width: 10),
                    NeuButton(
                      label: 'Export',
                      style: NeuButtonStyle.accent,
                      compact: true,
                      onPressed: () => showExportChoice(context),
                    ),
                  ],
                ),
                below: _Headline(
                  flights: flights,
                  added: added,
                  starting: starting,
                ),
              ),
              Expanded(
                child: PagedTabs(
                  controller: _pages,
                  header: Column(
                    children: [
                      const IncompleteFlightsNotice(
                        consequence: 'Not counted.',
                        dismissKey: 'totals',
                        margin: EdgeInsets.fromLTRB(16, 8, 16, 6),
                      ),
                      if (starting != null && added.length < flights.length)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
                          child: NeuNote(
                            _notAddedAgain(
                              flights.length - added.length,
                              context.dateFormat.format(starting.upTo),
                            ),
                          ),
                        ),
                    ],
                  ),
                  tabFlex: const [9, 12, 13, 16, 8],
                  tabs: const [
                    _TabLabel('Time'),
                    _TabLabel('Aircraft'),
                    _TabLabel('Function'),
                    _TabLabel('Conditions'),
                    _TabLabel('Ops'),
                  ],
                  pages: [
                    _timePage(context, flights, starting),
                    _aircraftPage(context, added, starting),
                    _functionPage(added, projection, licence, starting),
                    _conditionsPage(
                      flights,
                      added,
                      projection,
                      licence,
                      starting,
                    ),
                    _opsPage(context, flights, added, aerodromes, starting),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  static void _openAerodromes(BuildContext context) => Navigator.of(
    context,
  ).push<void>(MaterialPageRoute(builder: (_) => const AerodromesScreen()));

  static String _notAddedAgain(int count, String upTo) => count == 1
      ? '1 flight up to $upTo is already in your starting totals, so it is '
            'not added again.'
      : '$count flights up to $upTo are already in your starting totals, so '
            'they are not added again.';

  /// A career figure: [fromFlights] plus [paper], with a line saying which
  /// part is which. Without starting totals, just the flights.
  static Widget _careerTile(
    String label,
    FlightDuration fromFlights,
    StartingTotals? starting,
    FlightDuration? paper,
  ) => _Tile(
    label,
    (fromFlights + (paper ?? FlightDuration.zero)).text,
    source: starting == null ? null : _PaperPart(paper?.text),
  );

  List<Widget> _timePage(
    BuildContext context,
    List<FlightRecord> flights,
    StartingTotals? starting,
  ) {
    String since(CalendarDate from) =>
        sumBlockTimeInRange(flights, from, _today).text;
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
        child: NeuSegmented<Granularity>(
          value: _granularity,
          expand: true,
          options: const {
            Granularity.year: 'Year',
            Granularity.month: 'Month',
            Granularity.week: 'Week',
          },
          onChanged: (value) => setState(() => _granularity = value),
        ),
      ),
      _ChartCard(buckets: bucketTotals(flights, _granularity, _today)),
      const SectionCaps('RECENT'),
      _TileGrid([
        _Tile('This year', since(CalendarDate(_today.year, 1, 1))),
        _Tile('Last 12 months', since(_today.addDays(-365))),
        _Tile('Last 90 days', since(_today.addDays(-90))),
        _Tile('Last 28 days', since(_today.addDays(-28))),
      ]),
      if (starting != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
          child: Text(
            'This page counts only flights in the app. Your starting totals '
            'have no dates to place them by.',
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: context.inkTiers.muted),
          ),
        ),
    ];
  }

  List<Widget> _aircraftPage(
    BuildContext context,
    List<FlightRecord> flights,
    StartingTotals? starting,
  ) {
    final groups = groupByAircraft(flights);
    final types = {
      for (final record in flights) aircraftTypeLabel(record.aircraft),
    }.length;
    return [
      _PageNote('$types type${types == 1 ? '' : 's'}'),
      for (final group in groups) ...[
        // Only worth saying when there are both kinds to tell apart.
        if (groups.length > 1)
          SectionCaps(
            group.multiPilot ? 'MULTI-PILOT' : 'SINGLE-PILOT',
            trailing: Text(
              group.total.text,
              style: AppMonoText.value(context.inkTiers.muted, size: 12),
            ),
          ),
        for (final classTotal in group.classes)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
            child: _ClassCard(total: classTotal),
          ),
      ],
      if (starting != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
          child: _PaperCard(starting: starting),
        ),
    ];
  }

  List<Widget> _functionPage(
    List<FlightRecord> flights,
    JurisdictionProjection projection,
    Widget licence,
    StartingTotals? starting,
  ) {
    final result = projection.projectAggregate([
      for (final record in flights) (record.flight, record.aircraft),
    ]);
    final rows =
        functionRowsByJurisdiction[projection.jurisdictionId] ?? const [];
    final unsigned = awaitingCountersignatureTime(flights);
    return [
      // No sum of the tiles: an instructor's hour counts in two of them, so it
      // would not match the total above.
      _PageNote(null, leading: licence),
      _TileGrid([
        for (final (name, label) in rows)
          // With no flights yet there is no quantity, but there may be paper.
          if (result[name] != null || starting != null)
            _careerTile(
              label,
              result[name]?.value ?? FlightDuration.zero,
              starting,
              starting?.figure(projection.jurisdictionId, name),
            ),
        _careerTile('Solo', soloTime(flights), starting, starting?.solo),
        if (unsigned != FlightDuration.zero)
          _Tile('Unsigned', unsigned.text, color: context.surfaces.warn),
      ]),
    ];
  }

  List<Widget> _conditionsPage(
    List<FlightRecord> flights,
    List<FlightRecord> added,
    JurisdictionProjection projection,
    Widget licence,
    StartingTotals? starting,
  ) {
    final result = projection.projectAggregate([
      for (final record in added) (record.flight, record.aircraft),
    ]);
    final rows =
        conditionRowsByJurisdiction[projection.jurisdictionId] ?? const [];
    return [
      _PageNote('longest ${longestFlight(flights).text}', leading: licence),
      _TileGrid([
        for (final (name, label) in rows)
          if (result[name] != null || starting != null) ...[
            _careerTile(
              label,
              result[name]?.value ?? FlightDuration.zero,
              starting,
              starting?.figure(projection.jurisdictionId, name),
            ),
            if (name == 'crossCountry')
              _careerTile(
                'Cross-country, of which PIC',
                crossCountryOfWhichPic(added, projection),
                starting,
                starting?.figure(
                  projection.jurisdictionId,
                  crossCountryPicQuantity,
                ),
              ),
          ],
      ]),
    ];
  }

  List<Widget> _opsPage(
    BuildContext context,
    List<FlightRecord> flights,
    List<FlightRecord> added,
    AerodromeDirectory aerodromes,
    StartingTotals? starting,
  ) {
    final counts = opsCounts(added);
    final sessions =
        ref.watch(simulatorSessionsProvider).value ??
        const <SimulatorSessionRecord>[];
    final visited = aerodromesVisited(flights, aerodromes);
    final homeBase = ref.watch(pilotProfileProvider).value?.homeBaseIcao;
    final furthest = homeBase == null
        ? null
        : furthestAerodrome(flights, aerodromes, homeBase);
    final theme = Theme.of(context);
    final link = theme.colorScheme.primary;
    return [
      const SizedBox(height: 8),
      _CircuitsCard(
        title: 'Day',
        takeoffs: (counts.dayFullStopTakeoffs, counts.dayTouchAndGoTakeoffs),
        landings: (counts.dayFullStopLandings, counts.dayTouchAndGoLandings),
        starting: starting,
        paperLandings: starting?.landingsDay,
      ),
      _CircuitsCard(
        title: 'Night',
        takeoffs: (
          counts.nightFullStopTakeoffs,
          counts.nightTouchAndGoTakeoffs,
        ),
        landings: (
          counts.nightFullStopLandings,
          counts.nightTouchAndGoLandings,
        ),
        starting: starting,
        paperLandings: starting?.landingsNight,
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
        child: _Tile(
          'Approaches',
          '${counts.instrumentApproaches + (starting?.approaches ?? 0)}',
          source: starting == null
              ? null
              : _PaperPart(starting.approaches?.toString()),
        ),
      ),
      if (sessions.isNotEmpty || starting?.simulatorTime != null)
        _SimulatorTile(
          fromApp: FlightDuration.sum([
            for (final record in sessions)
              if (!(starting?.coversDate(record.session.date) ?? false))
                record.session.totalTime,
          ]),
          starting: starting,
        ),
      NeuCard(
        margin: const EdgeInsets.symmetric(horizontal: 16),
        padding: const EdgeInsets.fromLTRB(18, 16, 12, 16),
        onTap: () => _openAerodromes(context),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Aerodromes visited',
                    style: theme.textTheme.titleMedium?.copyWith(color: link),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    [
                      '${visited.countries} '
                          'countr${visited.countries == 1 ? 'y' : 'ies'}',
                      if (furthest != null)
                        'furthest ${furthest.nm.round()} nm',
                    ].join(' · '),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: context.inkTiers.muted,
                    ),
                  ),
                ],
              ),
            ),
            Text(
              '${visited.aerodromes}',
              style: AppMonoText.value(link, size: 27, weight: FontWeight.w600),
            ),
            const SizedBox(width: 6),
            Icon(Icons.chevron_right, color: link),
          ],
        ),
      ),
    ];
  }
}

/// Simulator time, on its own because no authority adds it to flight time.
class _SimulatorTile extends StatelessWidget {
  const _SimulatorTile({required this.fromApp, required this.starting});

  final FlightDuration fromApp;
  final StartingTotals? starting;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
    child: _Tile(
      'Simulator, not in flight time',
      (fromApp + (starting?.simulatorTime ?? FlightDuration.zero)).text,
      source: starting == null
          ? null
          : _PaperPart(
              starting!.simulatorTime?.text,
              missing: 'sessions in the app only',
            ),
    ),
  );
}

class _Headline extends StatelessWidget {
  const _Headline({
    required this.flights,
    required this.added,
    required this.starting,
  });

  final List<FlightRecord> flights;

  /// The part of [flights] that [starting] does not already include.
  final List<FlightRecord> added;
  final StartingTotals? starting;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = context.inkTiers.muted;
    final starting = this.starting;
    final total = FlightDuration.sum([
      ?starting?.totalTime,
      for (final record in added) record.flight.blockTime,
    ]);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'TOTAL TIME OF FLIGHT',
                  style: AppMonoText.tag(muted).copyWith(letterSpacing: 1.2),
                ),
                const SizedBox(height: 2),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    total.text,
                    style: AppMonoText.value(
                      theme.colorScheme.onSurface,
                      size: 40,
                      weight: FontWeight.w600,
                    ).copyWith(height: 1.15, letterSpacing: -1),
                  ),
                ),
                if (starting != null)
                  Text(
                    'includes ${starting.totalTime.text} carried over, up to '
                    '${context.dateFormat.format(starting.upTo)}',
                    style: theme.textTheme.bodySmall?.copyWith(color: muted),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '${flights.length}',
                style: AppMonoText.value(
                  theme.colorScheme.onSurface,
                  size: 17,
                  weight: FontWeight.w600,
                ),
              ),
              Text(
                flights.length == 1 ? 'FLIGHT' : 'FLIGHTS',
                style: theme.textTheme.labelSmall?.copyWith(color: muted),
              ),
              const SizedBox(height: 5),
            ],
          ),
        ],
      ),
    );
  }
}

class _TabLabel extends StatelessWidget {
  const _TabLabel(this.label);

  final String label;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Text(
      label,
      style: Theme.of(
        context,
      ).textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w700),
    ),
  );
}

/// The figure a page leads with, and the licence its numbers are read under.
class _PageNote extends StatelessWidget {
  const _PageNote(this.text, {this.leading});

  final String? text;
  final Widget? leading;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 8, 20, 14),
    child: Row(
      children: [
        Expanded(
          child: Align(alignment: Alignment.centerLeft, child: leading),
        ),
        if (text case final text?) ...[
          const SizedBox(width: 10),
          Text(
            text,
            style: AppMonoText.value(context.inkTiers.muted, size: 12.5),
          ),
        ],
      ],
    ),
  );
}

class _Tile extends StatelessWidget {
  const _Tile(this.label, this.value, {this.color, this.source});

  final String label;
  final String value;
  final Color? color;

  /// A line under the value saying where it comes from.
  final Widget? source;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return NeuCard(
      padding: const EdgeInsets.fromLTRB(16, 18, 12, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            label,
            style: theme.textTheme.titleSmall?.copyWith(
              color: color ?? context.inkTiers.muted,
            ),
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: AppMonoText.value(
                color ?? theme.colorScheme.onSurface,
                size: 27,
                weight: FontWeight.w600,
              ),
            ),
          ),
          if (source case final source?) ...[const SizedBox(height: 3), source],
        ],
      ),
    );
  }
}

/// How much of a figure came from the starting totals. A null [part] was never
/// entered, so the figure above it is too low and has to say so.
class _PaperPart extends StatelessWidget {
  const _PaperPart(this.part, {this.missing = 'flights in the app only'});

  final String? part;
  final String missing;

  @override
  Widget build(BuildContext context) => Text(
    part == null ? missing : '$part carried over',
    style: Theme.of(context).textTheme.bodySmall?.copyWith(
      color: part == null ? context.surfaces.warn : context.inkTiers.muted,
    ),
  );
}

/// The starting totals on the Aircraft page, which they cannot be split over.
class _PaperCard extends StatelessWidget {
  const _PaperCard({required this.starting});

  final StartingTotals starting;

  @override
  Widget build(BuildContext context) => NeuCard(
    padding: const EdgeInsets.fromLTRB(18, 16, 18, 17),
    child: NeuRowContent(
      title: 'Carried over',
      subtitle: 'Your starting totals, not split by aircraft',
      trailing: Text(
        starting.totalTime.text,
        style: AppMonoText.value(
          Theme.of(context).colorScheme.onSurface,
          size: 22,
          weight: FontWeight.w600,
        ),
      ),
    ),
  );
}

/// Two tiles a row, each row as tall as its taller one. An odd last tile takes
/// the whole width.
class _TileGrid extends StatelessWidget {
  const _TileGrid(this.tiles);

  final List<Widget> tiles;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < tiles.length; i += 2) ...[
          if (i > 0) const SizedBox(height: 14),
          if (i + 1 == tiles.length)
            tiles[i]
          else
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: tiles[i]),
                  const SizedBox(width: 14),
                  Expanded(child: tiles[i + 1]),
                ],
              ),
            ),
        ],
      ],
    ),
  );
}

/// One bar per period, the current one in the accent colour.
class _ChartCard extends StatelessWidget {
  const _ChartCard({required this.buckets});

  final List<TimeBucket> buckets;

  static const _height = 190.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final surfaces = context.surfaces;
    final muted = context.inkTiers.muted;
    final most = buckets
        .map((b) => b.value.inMinutes)
        .fold(1, (a, b) => a > b ? a : b);
    final shown = FlightDuration.sum([for (final b in buckets) b.value]);

    Widget caption(String text, Color color, FontWeight weight) => FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(
        text,
        style: AppMonoText.value(color, size: 11.5, weight: weight),
      ),
    );

    Widget bar(TimeBucket bucket) {
      final minutes = bucket.value.inMinutes;
      return Expanded(
        child: Semantics(
          label: '${bucket.label}: ${bucket.value.text}',
          excludeSemantics: true,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3.5),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (minutes > 0)
                  caption(
                    minutes < 60
                        ? bucket.value.text
                        : '${(minutes / 60).round()}',
                    theme.colorScheme.onSurface,
                    FontWeight.w600,
                  ),
                const SizedBox(height: 5),
                Container(
                  height: minutes == 0 ? 3 : 8 + minutes / most * _height,
                  decoration: BoxDecoration(
                    color: bucket.isCurrent ? null : surfaces.track,
                    gradient: bucket.isCurrent ? surfaces.accentGradient : null,
                    borderRadius: BorderRadius.circular(minutes == 0 ? 2 : 7),
                  ),
                ),
                const SizedBox(height: 8),
                caption(
                  bucket.label,
                  bucket.isCurrent ? theme.colorScheme.primary : muted,
                  bucket.isCurrent ? FontWeight.w600 : FontWeight.w500,
                ),
              ],
            ),
          ),
        ),
      );
    }

    return NeuCard(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.fromLTRB(12, 14, 12, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '${shown.text} shown, in hours',
            textAlign: TextAlign.right,
            style: AppMonoText.value(muted, size: 11.5),
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [for (final bucket in buckets) bar(bucket)],
          ),
        ],
      ),
    );
  }
}

/// One aircraft class, with a bar per type once there is more than one.
class _ClassCard extends StatelessWidget {
  const _ClassCard({required this.total});

  final AircraftClassTotal total;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final surfaces = context.surfaces;
    final muted = context.inkTiers.muted;
    final ink = theme.colorScheme.onSurface;
    final all = total.total.inMinutes;
    return NeuCard(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 17),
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
                      total.classLabel,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (total.types.length == 1 && !total.isSingleType) ...[
                      const SizedBox(height: 3),
                      Text(
                        total.types.single.typeLabel,
                        style: AppMonoText.value(muted, size: 12),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Text(
                total.total.text,
                style: AppMonoText.value(
                  ink,
                  size: total.types.length > 1 ? 27 : 22,
                  weight: FontWeight.w600,
                ),
              ),
            ],
          ),
          if (total.types.length > 1)
            for (final type in total.types) ...[
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      type.typeLabel,
                      style: AppMonoText.value(muted, size: 13),
                    ),
                  ),
                  Text(
                    type.total.text,
                    style: AppMonoText.value(
                      ink,
                      size: 13,
                      weight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: Container(
                  height: 8,
                  color: surfaces.track,
                  alignment: Alignment.centerLeft,
                  child: FractionallySizedBox(
                    widthFactor: all == 0 ? 0 : type.total.inMinutes / all,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: surfaces.accentGradient,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: const SizedBox.expand(),
                    ),
                  ),
                ),
              ),
            ],
        ],
      ),
    );
  }
}

/// Take-offs and landings by day or by night, each as full stop then
/// touch-and-go, since currency rules count them differently.
class _CircuitsCard extends StatelessWidget {
  const _CircuitsCard({
    required this.title,
    required this.takeoffs,
    required this.landings,
    required this.starting,
    required this.paperLandings,
  });

  final String title;
  final (int, int) takeoffs;
  final (int, int) landings;

  /// Printed logbooks count landings without saying which were full stops, so
  /// [paperLandings] can only join a total of both.
  final StartingTotals? starting;
  final int? paperLandings;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = context.inkTiers.muted;
    Widget figure(String label, (int, int) counts) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: AppMonoText.tag(muted)),
          const SizedBox(height: 3),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              '${counts.$1} / ${counts.$2}',
              style: AppMonoText.value(
                theme.colorScheme.onSurface,
                size: 25,
                weight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
    return NeuCard(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text.rich(
            TextSpan(
              text: title,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
              children: [
                TextSpan(
                  text: '  full stop / touch and go',
                  style: theme.textTheme.bodySmall?.copyWith(color: muted),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              figure('TAKE-OFFS', takeoffs),
              figure('LANDINGS', landings),
            ],
          ),
          if (starting != null) ...[
            const SizedBox(height: 10),
            if (paperLandings case final paper?)
              Text(
                '${landings.$1 + landings.$2 + paper} landings in all, '
                '$paper carried over',
                style: theme.textTheme.bodySmall?.copyWith(color: muted),
              )
            else
              const _PaperPart(null),
          ],
        ],
      ),
    );
  }
}
