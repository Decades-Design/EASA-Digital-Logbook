import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/aerodromes/aerodrome_summary.dart';
import '../../domain/model/aerodrome_directory.dart';
import '../../domain/model/calendar_date.dart';
import '../../domain/model/flight.dart';
import '../../domain/model/flight_duration.dart';
import '../../domain/model/flight_times.dart';
import '../../domain/projection/jurisdiction_projection.dart';
import '../../domain/repository/flight_read_repository.dart';
import '../../domain/repository/simulator_session_repository.dart';
import '../../domain/totals/flight_shares.dart';
import '../../domain/totals/starting_totals.dart';
import '../../domain/totals/total_over_time.dart';
import '../../domain/totals/totals_period.dart';
import '../../domain/totals/totals_summary.dart';
import '../aerodromes/aerodromes_screen.dart';
import '../io/export_choice_sheet.dart';
import '../jurisdiction_display.dart';
import '../entry/past_questions_screen.dart';
import '../logbook/incomplete_flights.dart';
import '../progress/progress_screen.dart';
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
import 'figure_flights_screen.dart';
import 'period_sheet.dart';
import 'total_hours_card.dart';
import 'totals_figure.dart';
import '../widgets/adaptive.dart';
import '../site/site_page_body.dart';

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
/// have, so it shows flights only, except that its graph starts from them.
///
/// The period in the header (#85) applies to every page, and is named there for
/// as long as it is not all time. Every figure opens the flights behind it.
class TotalsScreen extends ConsumerStatefulWidget {
  const TotalsScreen({super.key});

  @override
  ConsumerState<TotalsScreen> createState() => _TotalsScreenState();
}

class _TotalsScreenState extends ConsumerState<TotalsScreen> {
  Granularity _granularity = Granularity.year;
  final _pages = PagedTabsController();

  /// `null` until the pilot explicitly picks a licence from the dropdown —
  /// the primary jurisdiction is then the default, computed fresh in
  /// [build] each time rather than copied into state once, since the
  /// primary licence itself can only be known once the profile has loaded.
  String? _selectedJurisdictionId;

  /// Null for dates the pilot chose, which are then in [_chosenDates].
  PeriodPreset? _preset = PeriodPreset.allTime;
  TotalsPeriod _chosenDates = TotalsPeriod.allTime;

  /// Read afresh each time: this tab stays open for days.
  CalendarDate get _today => utcToday();

  TotalsPeriod get _period => _preset?.on(_today) ?? _chosenDates;

  void _setPeriod(PeriodPreset? preset, TotalsPeriod dates) => setState(() {
    _preset = preset;
    _chosenDates = dates;
    _granularity = _granularityFor(_period);
  });

  /// The coarsest bars that still split [period] up.
  Granularity _granularityFor(TotalsPeriod period) {
    final from = period.from;
    if (from == null) return Granularity.year;
    return granularityFor((period.to ?? _today).differenceInDays(from));
  }

  Future<void> _choosePeriod(PeriodPreset? preset) async {
    if (preset != null) {
      _setPeriod(preset, TotalsPeriod.allTime);
      return;
    }
    final dates = await showPeriodSheet(context, initial: _period);
    if (dates == null || !mounted) return;
    dates.isAllTime
        ? _setPeriod(PeriodPreset.allTime, dates)
        : _setPeriod(null, dates);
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
    final aerodromes = aerodromesAsync.requireValue;
    final primaryId = primaryIdAsync.requireValue;
    final selectedId =
        _selectedJurisdictionId ??
        (projections.containsKey(primaryId) ? primaryId : null) ??
        projections.keys.firstOrNull;
    // Null without a licence: the time flown is still worth showing.
    final projection = projections[selectedId];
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
        final period = _period;
        final basis = TotalsBasis(
          flights: flights,
          starting: starting,
          period: period,
        );
        final projected = projection == null
            ? const <ProjectedRecord>[]
            : projectRecords(basis.added, projection);
        final licence = selectedId == null
            ? null
            : NeuDropdown<String>(
                value: selectedId,
                label: jurisdictionLabels[selectedId] ?? selectedId,
                options: {
                  for (final id in projections.keys)
                    id: jurisdictionLabels[id] ?? id,
                },
                onChanged: (id) => setState(() => _selectedJurisdictionId = id),
              );
        final header = TabHeader(
          title: 'Totals',
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (context.isSitePage)
                NeuButton(
                  label: 'Aerodromes',
                  compact: true,
                  onPressed: () => _openAerodromes(context),
                )
              else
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
            basis: basis,
            period: period,
            picker: NeuDropdown<PeriodPreset?>(
              value: _preset,
              label: _periodLabels[_preset]!,
              options: {..._periodLabels, null: 'Choose dates'},
              onChanged: _choosePeriod,
            ),
            onOpen: () => _open(_totalTimeFigure, period),
          ),
        );
        return Scaffold(
          body: Column(
            children: [
              if (!context.isSitePage) header,
              Expanded(
                child: PagedTabs(
                  controller: _pages,
                  header: Column(
                    children: [
                      // A web page's title scrolls away with the rest.
                      if (context.isSitePage) header,
                      const IncompleteFlightsNotice(
                        consequence: 'Not counted.',
                        dismissKey: 'totals',
                        margin: EdgeInsets.fromLTRB(16, 8, 16, 6),
                      ),
                      const PastQuestionsNotice(
                        dismissKey: 'totals',
                        margin: EdgeInsets.fromLTRB(16, 8, 16, 6),
                      ),
                      for (final note in [
                        if (basis.starting case final starting?
                            when basis.added.length < basis.flights.length)
                          alreadyInStartingTotals(
                            basis.flights.length - basis.added.length,
                            context.dateFormat.format(starting.upTo),
                          ),
                        if (basis.startingLeftOut case final left?)
                          startingTotalsLeftOut(
                            context.dateFormat.format(left.upTo),
                          ),
                      ])
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
                          child: NeuNote(note),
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
                    _timePage(context, basis, period),
                    _aircraftPage(context, basis, period),
                    _functionPage(
                      basis,
                      period,
                      projection,
                      projected,
                      licence,
                    ),
                    _conditionsPage(
                      basis,
                      period,
                      projection,
                      projected,
                      licence,
                    ),
                    _opsPage(context, basis, period, aerodromes),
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
  ).push<void>(AppPageRoute(builder: (_) => const AerodromesScreen()));

  static void _openProgress(BuildContext context) => Navigator.of(
    context,
  ).push<void>(AppPageRoute(builder: (_) => const ProgressScreen()));

  void _open<T>(TotalsFigure<T> figure, TotalsPeriod period) =>
      Navigator.of(context).push<void>(
        AppPageRoute(
          builder: (_) =>
              FigureFlightsScreen<T>(figure: figure, period: period),
        ),
      );

  /// [figure] over [period], opening the flights behind it. A career figure
  /// also says how much of it was carried over.
  ///
  /// [shares] are [figure]'s own, passed in where they are already worked out.
  _Tile _tile<T>(
    TotalsFigure<T> figure,
    TotalsBasis basis,
    TotalsPeriod period, {
    List<FlightShare<T>>? shares,
    String? label,
    Color? color,
  }) {
    final behind = shares ?? figure.shares(figure.flightsOf(basis));
    final starting = figure.startingPart == StartingPart.added
        ? basis.starting
        : null;
    final carried = starting == null ? null : figure.starting?.call(starting);
    final unit = figure.unit;
    final fromFlights = unit.sum(behind);
    return _Tile(
      label ?? figure.title,
      unit.text(carried == null ? fromFlights : unit.add(fromFlights, carried)),
      color: color,
      source: starting == null
          ? null
          : _PaperPart(carried == null ? null : unit.text(carried)),
      onTap: behind.isEmpty && carried == null
          ? null
          : () => _open(figure, period),
    );
  }

  List<Widget> _timePage(
    BuildContext context,
    TotalsBasis basis,
    TotalsPeriod period,
  ) {
    final today = _today;
    TotalsFigure<FlightDuration> flown(String title) => TotalsFigure(
      title: title,
      unit: timeUnit,
      shares: blockTimeShares,
      startingPart: StartingPart.ignored,
    );
    final last = period.to;
    final growth = TotalOverTime.of(basis, period, today: today);
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
        child: Align(
          alignment: Alignment.centerLeft,
          child: NeuSegmented<Granularity>(
            value: _granularity,
            expand: !context.isSitePage,
            options: const {
              Granularity.year: 'Year',
              Granularity.month: 'Month',
              Granularity.week: 'Week',
            },
            onChanged: (value) => setState(() => _granularity = value),
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: CardColumns(
          children: [
            _ChartCard(
              buckets: bucketTotals(
                basis.flights,
                _granularity,
                last == null || last > today ? today : last,
                from: period.from,
                today: today,
              ),
              onOpen: (bucket) =>
                  _open(flown('Flight time'), bucket.period.within(period)),
            ),
            if (growth != null)
              TotalHoursCard(
                growth: growth,
                onOpen: (days) => _open(flown('Flight time'), days),
              ),
          ],
        ),
      ),
      // They name periods of their own, so beside a chosen one they confuse.
      if (period.isAllTime) ...[
        const SectionCaps('RECENT'),
        _TileGrid([
          for (final preset in const [
            PeriodPreset.thisYear,
            PeriodPreset.last12Months,
            PeriodPreset.last90Days,
            PeriodPreset.last28Days,
          ])
            _tile(
              flown('Flight time'),
              TotalsBasis(
                flights: basis.flights,
                starting: null,
                period: preset.on(today),
              ),
              preset.on(today),
              label: _periodLabels[preset],
            ),
        ]),
      ],
      // On the website it is in the menu.
      if (!context.isSitePage)
        NeuCard(
          margin: const EdgeInsets.fromLTRB(16, 14, 16, 0),
          padding: const EdgeInsets.fromLTRB(18, 16, 14, 16),
          onTap: () => _openProgress(context),
          child: const NeuRowContent(
            title: 'Progress',
            subtitle:
                'What the next licence or rating asks for, and your own '
                'goals',
            chevron: true,
          ),
        ),
      if (basis.starting != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
          child: Text(
            'The bars and the recent figures count only flights in the app. '
            'Your starting totals have no dates to place them by, so the '
            'graph starts from them.',
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: context.inkTiers.muted),
          ),
        ),
    ];
  }

  List<Widget> _aircraftPage(
    BuildContext context,
    TotalsBasis basis,
    TotalsPeriod period,
  ) {
    final groups = groupByAircraft(basis.added);
    final types = {
      for (final record in basis.added) aircraftTypeLabel(record.aircraft),
    }.length;
    void open(String title, bool Function(FlightRecord record) matches) =>
        _open(
          TotalsFigure(
            title: title,
            unit: timeUnit,
            shares: (flights) => blockTimeShares(flights.where(matches)),
            startingPart: StartingPart.notSplit,
          ),
          period,
        );
    return [
      _PageNote('$types type${types == 1 ? '' : 's'}'),
      for (final group in groups) ...[
        // Only worth saying when there are both kinds to tell apart.
        if (groups.length > 1)
          InkWell(
            onTap: () => open(
              group.multiPilot ? 'Multi-pilot' : 'Single-pilot',
              (record) => isMultiPilot(record) == group.multiPilot,
            ),
            child: SectionCaps(
              group.multiPilot ? 'MULTI-PILOT' : 'SINGLE-PILOT',
              trailing: Text(
                group.total.text,
                style: AppMonoText.value(context.inkTiers.muted, size: 12),
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
          child: CardColumns(
            children: [
              for (final classTotal in group.classes)
                _ClassCard(
                  total: classTotal,
                  onOpen: (type) => open(
                    [
                      type ?? classTotal.classLabel,
                      if (groups.length > 1)
                        group.multiPilot ? 'multi-pilot' : 'single-pilot',
                    ].join(', '),
                    (record) =>
                        isMultiPilot(record) == group.multiPilot &&
                        aircraftClassLabel(record.aircraft) ==
                            classTotal.classLabel &&
                        (type == null ||
                            aircraftTypeLabel(record.aircraft) == type),
                  ),
                ),
            ],
          ),
        ),
      ],
      if (basis.starting case final starting?)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
          child: _PaperCard(starting: starting),
        ),
    ];
  }

  /// The tile of one quantity that [projection] derives.
  Widget _quantityTile(
    TotalsBasis basis,
    TotalsPeriod period,
    JurisdictionProjection projection,
    List<ProjectedRecord> projected, {
    required String title,
    required String startingName,
    required List<FlightShare<FlightDuration>> Function(
      List<ProjectedRecord> projected,
    )
    shares,
  }) => _tile(
    TotalsFigure(
      title: title,
      unit: timeUnit,
      jurisdictionId: projection.jurisdictionId,
      shares: (flights) => shares(projectRecords(flights, projection)),
      starting: (starting) =>
          starting.figure(projection.jurisdictionId, startingName),
    ),
    basis,
    period,
    shares: shares(projected),
  );

  static const _licenceNeeded = Padding(
    padding: EdgeInsets.fromLTRB(28, 8, 28, 24),
    child: LicenceNeeded(),
  );

  List<Widget> _functionPage(
    TotalsBasis basis,
    TotalsPeriod period,
    JurisdictionProjection? projection,
    List<ProjectedRecord> projected,
    Widget? licence,
  ) {
    final rows =
        functionRowsByJurisdiction[projection?.jurisdictionId] ?? const [];
    final unsigned = unsignedShares(basis.added);
    return [
      // No sum of the tiles: an instructor's hour counts in two of them, so it
      // would not match the total above.
      if (projection == null)
        _licenceNeeded
      else
        _PageNote(null, leading: licence),
      _TileGrid([
        for (final (name, label) in rows)
          if (projection != null && _hasFigure(name, projected, basis))
            _quantityTile(
              basis,
              period,
              projection,
              projected,
              title: label,
              startingName: name,
              shares: (projected) => quantityShares(projected, name),
            ),
        _tile(
          TotalsFigure(
            title: 'Solo',
            unit: timeUnit,
            shares: soloShares,
            starting: (starting) => starting.solo,
          ),
          basis,
          period,
        ),
        if (unsigned.isNotEmpty)
          _tile(
            TotalsFigure(
              title: 'Unsigned',
              unit: timeUnit,
              shares: unsignedShares,
              startingPart: StartingPart.notSplit,
            ),
            basis,
            period,
            shares: unsigned,
            color: context.surfaces.warn,
          ),
      ]),
    ];
  }

  /// With no flights there is no quantity, but there may be a starting figure.
  static bool _hasFigure(
    String name,
    List<ProjectedRecord> projected,
    TotalsBasis basis,
  ) =>
      basis.starting != null ||
      projected.any((flight) => flight.$2[name] != null);

  List<Widget> _conditionsPage(
    TotalsBasis basis,
    TotalsPeriod period,
    JurisdictionProjection? projection,
    List<ProjectedRecord> projected,
    Widget? licence,
  ) {
    if (projection == null) return const [_licenceNeeded];
    final rows =
        conditionRowsByJurisdiction[projection.jurisdictionId] ?? const [];
    final longest = longestFlight(basis.flights);
    return [
      _PageNote(
        'longest ${(longest?.flight.blockTime ?? FlightDuration.zero).text}',
        leading: licence,
        onTap: longest == null ? null : () => openFlight(context, ref, longest),
      ),
      _TileGrid([
        for (final (name, label) in rows)
          if (_hasFigure(name, projected, basis)) ...[
            _quantityTile(
              basis,
              period,
              projection,
              projected,
              title: label,
              startingName: name,
              shares: (projected) => quantityShares(projected, name),
            ),
            if (name == 'crossCountry')
              _quantityTile(
                basis,
                period,
                projection,
                projected,
                title: 'Cross-country, of which PIC',
                startingName: crossCountryPicQuantity,
                shares: crossCountryPicShares,
              ),
          ],
      ]),
    ];
  }

  Widget _circuitsCard(
    TotalsBasis basis,
    TotalsPeriod period, {
    required String title,
    required StopCounts Function(CircuitCounts counts) part,
    required int? Function(StartingTotals starting) startingLandings,
  }) {
    TotalsFigure<StopCounts> figure(
      String what,
      CircuitCounts Function(FlightRecord record) countsOf,
    ) => TotalsFigure(
      title: '$title $what',
      unit: stopsUnit,
      shares: (flights) =>
          stopShares(flights, (record) => part(countsOf(record))),
      startingPart: StartingPart.notSplit,
      note: 'Full stop / touch and go.',
    );
    final takeoffs = figure('take-offs', (record) => record.flight.takeoffs);
    final landings = figure('landings', (record) => record.flight.landings);
    final starting = basis.starting;
    return _CircuitsCard(
      title: title,
      takeoffs: stopsUnit.sum(takeoffs.shares(basis.added)),
      landings: stopsUnit.sum(landings.shares(basis.added)),
      starting: starting,
      paperLandings: starting == null ? null : startingLandings(starting),
      onOpenTakeoffs: () => _open(takeoffs, period),
      onOpenLandings: () => _open(landings, period),
    );
  }

  List<Widget> _opsPage(
    BuildContext context,
    TotalsBasis basis,
    TotalsPeriod period,
    AerodromeDirectory aerodromes,
  ) {
    final flights = basis.flights;
    final starting = basis.starting;
    final allSessions =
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
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: CardColumns(
          children: [
            _circuitsCard(
              basis,
              period,
              title: 'Day',
              part: dayStops,
              startingLandings: (starting) => starting.landingsDay,
            ),
            _circuitsCard(
              basis,
              period,
              title: 'Night',
              part: nightStops,
              startingLandings: (starting) => starting.landingsNight,
            ),
            _tile(
              TotalsFigure(
                title: 'Approaches',
                unit: numberUnit,
                shares: approachShares,
                starting: (starting) => starting.approaches,
              ),
              basis,
              period,
            ),
            if (allSessions.isNotEmpty || starting?.simulatorTime != null)
              _SimulatorTile(
                fromApp: FlightDuration.sum([
                  for (final record in sessionsToAdd(
                    allSessions,
                    period,
                    basis,
                  ))
                    record.session.totalTime,
                ]),
                starting: starting,
                onTap: () => Navigator.of(context).push<void>(
                  AppPageRoute(
                    builder: (_) => FigureSessionsScreen(period: period),
                  ),
                ),
              ),
            NeuCard(
              padding: const EdgeInsets.fromLTRB(18, 16, 12, 16),
              // The Aerodromes screen is about the whole logbook, so a period opens
              // the flights that reached these instead.
              onTap: () => period.isAllTime
                  ? _openAerodromes(context)
                  : _open(
                      TotalsFigure(
                        title: 'Aerodromes visited',
                        unit: numberUnit,
                        shares: newAerodromeShares,
                        startingPart: StartingPart.ignored,
                        note:
                            'Beside each flight is how many aerodromes it was the '
                            'first to reach in this period.',
                      ),
                      period,
                    ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Aerodromes visited',
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: link,
                          ),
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
                    style: AppMonoText.value(
                      link,
                      size: 27,
                      weight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Icon(Icons.chevron_right, color: link),
                ],
              ),
            ),
          ],
        ),
      ),
    ];
  }
}

const _periodLabels = {
  PeriodPreset.allTime: 'All time',
  PeriodPreset.last28Days: 'Last 28 days',
  PeriodPreset.last90Days: 'Last 90 days',
  PeriodPreset.last12Months: 'Last 12 months',
  PeriodPreset.thisYear: 'This year',
  PeriodPreset.lastYear: 'Last year',
  null: 'Chosen dates',
};

/// Simulator time, on its own because no authority adds it to flight time.
class _SimulatorTile extends StatelessWidget {
  const _SimulatorTile({
    required this.fromApp,
    required this.starting,
    required this.onTap,
  });

  final FlightDuration fromApp;
  final StartingTotals? starting;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => _Tile(
    'Simulator, not in flight time',
    (fromApp + (starting?.simulatorTime ?? FlightDuration.zero)).text,
    onTap: onTap,
    source: starting == null
        ? null
        : _PaperPart(
            starting!.simulatorTime?.text,
            missing: 'sessions in the app only',
          ),
  );
}

class _Headline extends StatelessWidget {
  const _Headline({
    required this.basis,
    required this.period,
    required this.picker,
    required this.onOpen,
  });

  final TotalsBasis basis;
  final TotalsPeriod period;
  final Widget picker;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = context.inkTiers.muted;
    final starting = basis.starting;
    final small = theme.textTheme.bodySmall?.copyWith(color: muted);
    final total = FlightDuration.sum([
      ?starting?.totalTime,
      for (final record in basis.added) record.flight.blockTime,
    ]);
    final count = basis.flights.length;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'TOTAL TIME OF FLIGHT',
                  style: AppMonoText.tag(muted).copyWith(letterSpacing: 1.2),
                ),
              ),
              const SizedBox(width: 10),
              picker,
            ],
          ),
          InkWell(
            onTap: onOpen,
            borderRadius: BorderRadius.circular(12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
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
                      if (!period.isAllTime)
                        Text(
                          periodDates(period, context.dateFormat),
                          style: small,
                        ),
                      if (starting != null)
                        Text(
                          'includes ${starting.totalTime.text} carried over, '
                          'up to ${context.dateFormat.format(starting.upTo)}',
                          style: small,
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '$count',
                      style: AppMonoText.value(
                        theme.colorScheme.onSurface,
                        size: 17,
                        weight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      count == 1 ? 'FLIGHT' : 'FLIGHTS',
                      style: theme.textTheme.labelSmall?.copyWith(color: muted),
                    ),
                    const SizedBox(height: 5),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.only(left: 4, bottom: 9),
                  child: Icon(Icons.chevron_right, size: 20, color: muted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The number that heads every page, which the starting totals always have.
final _totalTimeFigure = TotalsFigure<FlightDuration>(
  title: 'Total time of flight',
  unit: timeUnit,
  shares: blockTimeShares,
  starting: (starting) => starting.totalTime,
);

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
  const _PageNote(this.text, {this.leading, this.onTap});

  final String? text;

  /// Opens what [text] is about.
  final VoidCallback? onTap;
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
          InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Row(
                children: [
                  Text(
                    text,
                    style: AppMonoText.value(
                      context.inkTiers.muted,
                      size: 12.5,
                    ),
                  ),
                  if (onTap != null)
                    Icon(
                      Icons.chevron_right,
                      size: 16,
                      color: context.inkTiers.muted,
                    ),
                ],
              ),
            ),
          ),
        ],
      ],
    ),
  );
}

class _Tile extends StatelessWidget {
  const _Tile(this.label, this.value, {this.color, this.source, this.onTap});

  final String label;
  final String value;
  final Color? color;

  /// A line under the value saying where it comes from.
  final Widget? source;

  /// Opens the flights behind [value]. Null when there are none.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return NeuCard(
      padding: const EdgeInsets.fromLTRB(16, 18, 12, 18),
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  label,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: color ?? context.inkTiers.muted,
                  ),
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

/// Two tiles a row, each row as tall as its tallest. An odd last tile takes the
/// whole width. A tablet fits up to four a row, and leaves a gap instead.
class _TileGrid extends StatelessWidget {
  const _TileGrid(this.tiles);

  final List<Widget> tiles;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: LayoutBuilder(
      builder: (context, constraints) {
        final columns = _columns(context, constraints.maxWidth);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var row = 0; row < tiles.length; row += columns) ...[
              if (row > 0) const SizedBox(height: 14),
              if (columns == 2 && row + 1 == tiles.length)
                tiles[row]
              else
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = row; i < row + columns; i++) ...[
                        if (i > row) const SizedBox(width: 14),
                        Expanded(
                          child: i < tiles.length
                              ? tiles[i]
                              : const SizedBox.shrink(),
                        ),
                      ],
                    ],
                  ),
                ),
            ],
          ],
        );
      },
    ),
  );

  int _columns(BuildContext context, double width) {
    if (!context.isTablet) return 2;
    var columns = (width ~/ 210).clamp(2, 4);
    // Three and two read better than four and one.
    while (columns > 2 && tiles.length % columns == 1) {
      columns--;
    }
    return columns;
  }
}

/// One bar per period, the current one in the accent colour.
class _ChartCard extends StatelessWidget {
  const _ChartCard({required this.buckets, required this.onOpen});

  final List<TimeBucket> buckets;
  final ValueChanged<TimeBucket> onOpen;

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
          button: minutes > 0,
          onTap: minutes == 0 ? null : () => onOpen(bucket),
          excludeSemantics: true,
          child: InkWell(
            onTap: minutes == 0 ? null : () => onOpen(bucket),
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: buckets.length > 8 ? 2 : 3.5,
              ),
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
                    constraints: const BoxConstraints(maxWidth: 72),
                    height: minutes == 0 ? 3 : 8 + minutes / most * _height,
                    decoration: BoxDecoration(
                      color: bucket.isCurrent ? null : surfaces.track,
                      gradient: bucket.isCurrent
                          ? surfaces.accentGradient
                          : null,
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
        ),
      );
    }

    return NeuCard(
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
  const _ClassCard({required this.total, required this.onOpen});

  final AircraftClassTotal total;

  /// Opens the flights of one type, or of the whole class for null.
  final ValueChanged<String?> onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final surfaces = context.surfaces;
    final muted = context.inkTiers.muted;
    final ink = theme.colorScheme.onSurface;
    final all = total.total.inMinutes;
    return NeuCard(
      onTap: () => onOpen(null),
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
              const SizedBox(width: 4),
              Icon(
                Icons.chevron_right,
                size: 18,
                color: context.inkTiers.faint,
              ),
            ],
          ),
          if (total.types.length > 1)
            for (final type in total.types)
              InkWell(
                onTap: () => onOpen(type.typeLabel),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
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
                          widthFactor: all == 0
                              ? 0
                              : type.total.inMinutes / all,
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
                ),
              ),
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
    required this.onOpenTakeoffs,
    required this.onOpenLandings,
  });

  final String title;
  final StopCounts takeoffs;
  final StopCounts landings;
  final VoidCallback onOpenTakeoffs;
  final VoidCallback onOpenLandings;

  /// Printed logbooks count landings without saying which were full stops, so
  /// [paperLandings] can only join a total of both.
  final StartingTotals? starting;
  final int? paperLandings;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = context.inkTiers.muted;
    Widget figure(String label, StopCounts counts, VoidCallback onOpen) =>
        Expanded(
          child: InkWell(
            onTap: counts == (0, 0) ? null : onOpen,
            borderRadius: BorderRadius.circular(8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(label, style: AppMonoText.tag(muted)),
                    if (counts != (0, 0))
                      Icon(
                        Icons.chevron_right,
                        size: 16,
                        color: context.inkTiers.faint,
                      ),
                  ],
                ),
                const SizedBox(height: 3),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    stopsUnit.text(counts),
                    style: AppMonoText.value(
                      theme.colorScheme.onSurface,
                      size: 25,
                      weight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
    return NeuCard(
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
              figure('TAKE-OFFS', takeoffs, onOpenTakeoffs),
              figure('LANDINGS', landings, onOpenLandings),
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
