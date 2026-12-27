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
import '../settings/pilot_record_screen.dart';
import '../theme/app_colors.dart';
import '../theme/app_typography.dart';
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

    if (projectionsAsync.isLoading ||
        aerodromesAsync.isLoading ||
        primaryIdAsync.isLoading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (projectionsAsync.hasError ||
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
                below: _Headline(flights: flights),
              ),
              Expanded(
                child: PagedTabs(
                  controller: _pages,
                  header: const IncompleteFlightsNotice(
                    consequence: 'Not counted.',
                    dismissKey: 'totals',
                    margin: EdgeInsets.fromLTRB(16, 8, 16, 6),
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
                    _timePage(flights),
                    _aircraftPage(context, flights),
                    _functionPage(context, flights, projection, licence),
                    _conditionsPage(context, flights, projection, licence),
                    _opsPage(context, flights, aerodromes),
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

  List<Widget> _timePage(List<FlightRecord> flights) {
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
    ];
  }

  List<Widget> _aircraftPage(BuildContext context, List<FlightRecord> flights) {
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
    ];
  }

  List<Widget> _functionPage(
    BuildContext context,
    List<FlightRecord> flights,
    JurisdictionProjection projection,
    Widget licence,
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
          if (result[name] case final quantity?)
            _Tile(label, quantity.value.text),
        _Tile('Solo', soloTime(flights).text),
        if (unsigned != FlightDuration.zero)
          _Tile('Unsigned', unsigned.text, color: context.surfaces.warn),
      ]),
    ];
  }

  List<Widget> _conditionsPage(
    BuildContext context,
    List<FlightRecord> flights,
    JurisdictionProjection projection,
    Widget licence,
  ) {
    final result = projection.projectAggregate([
      for (final record in flights) (record.flight, record.aircraft),
    ]);
    final rows =
        conditionRowsByJurisdiction[projection.jurisdictionId] ?? const [];
    return [
      _PageNote('longest ${longestFlight(flights).text}', leading: licence),
      _TileGrid([
        for (final (name, label) in rows)
          if (result[name] case final quantity?) ...[
            _Tile(label, quantity.value.text),
            if (name == 'crossCountry')
              _Tile(
                'Cross-country, of which PIC',
                crossCountryOfWhichPic(flights, projection).text,
              ),
          ],
      ]),
    ];
  }

  List<Widget> _opsPage(
    BuildContext context,
    List<FlightRecord> flights,
    AerodromeDirectory aerodromes,
  ) {
    final counts = opsCounts(flights);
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
      ),
      // FSTD sessions have no persistence or read path yet (#28), so there is
      // no tile for them rather than a zero that would read as a fact.
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
        child: _Tile('Approaches', '${counts.instrumentApproaches}'),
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

class _Headline extends StatelessWidget {
  const _Headline({required this.flights});

  final List<FlightRecord> flights;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = context.inkTiers.muted;
    final total = FlightDuration.sum([
      for (final record in flights) record.flight.blockTime,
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
  const _Tile(this.label, this.value, {this.color});

  final String label;
  final String value;
  final Color? color;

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
        ],
      ),
    );
  }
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
  });

  final String title;
  final (int, int) takeoffs;
  final (int, int) landings;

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
        ],
      ),
    );
  }
}
