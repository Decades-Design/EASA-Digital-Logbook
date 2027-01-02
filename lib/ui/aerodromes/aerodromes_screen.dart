import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/aerodromes/aerodrome_summary.dart';
import '../../domain/model/aerodrome_directory.dart';
import '../../domain/model/calendar_date.dart';
import '../../domain/model/flight_logbook_date.dart';
import '../../domain/model/utc_instant.dart';
import '../../domain/repository/flight_read_repository.dart';
import '../../domain/totals/flight_shares.dart';
import '../../domain/totals/totals_period.dart';
import '../../domain/totals/totals_summary.dart';
import '../providers/aerodrome_providers.dart';
import '../providers/aerodrome_search_providers.dart';
import '../providers/flight_records_providers.dart';
import '../providers/pilot_profile_providers.dart';
import '../theme/app_colors.dart';
import '../theme/app_typography.dart';
import '../totals/figure_flights_screen.dart';
import '../totals/totals_figure.dart';
import '../widgets/adaptive.dart';
import '../widgets/date_format.dart';
import '../widgets/large_title_scaffold.dart';
import '../widgets/neu.dart';
import 'aerodrome_map.dart';

enum _AeroTab { map, list }

/// The number of ranked rows the List tab shows before "All N aerodromes"
/// must be tapped to reveal the rest — matches the mockup's own "most
/// visited" cut, which stops at 7 rows.
const _collapsedRowCount = 7;

/// Aerodromes screen (#62/Phase 3) — pushed from Totals' "Map" header pill
/// and its Ops tab "Aerodromes visited" row, never a bottom-nav tab (the
/// mockup: "the Totals tab stays lit — this is a push, not a fifth tab").
///
/// The Map tab puts a dot on each aerodrome (`aerodrome_map.dart`). The List tab
/// ranks by **visits** (flights whose route touched an aerodrome), not
/// landings: [Flight.landings] is a per-flight total, not broken down by
/// which leg of a multi-stop route it happened on, so there is no raw fact
/// attributing a landing to one aerodrome over another on a route with more
/// than two stops. See `aerodrome_summary.dart`.
///
/// Uses the whole of a tablet: a map is better the larger it is, and the column
/// other screens get would take the map's vertical drags for scrolling.
class AerodromesScreen extends ConsumerStatefulWidget implements UsesFullWidth {
  const AerodromesScreen({super.key});

  @override
  ConsumerState<AerodromesScreen> createState() => _AerodromesScreenState();
}

class _AerodromesScreenState extends ConsumerState<AerodromesScreen> {
  _AeroTab _tab = _AeroTab.map;
  bool _showAllAerodromes = false;

  @override
  Widget build(BuildContext context) {
    final flightsAsync = ref.watch(allFlightRecordsProvider);
    final aerodromesAsync = ref.watch(aerodromeDirectoryProvider);
    if (flightsAsync.hasError || aerodromesAsync.hasError) {
      return const Scaffold(
        body: SafeArea(
          child: EmptyStateMessage(
            icon: Icons.error_outline,
            headline: 'Aerodromes could not be loaded',
            caption: 'Something went wrong reading the logbook.',
          ),
        ),
      );
    }
    final flights = flightsAsync.value;
    final aerodromes = aerodromesAsync.value;
    final custom = ref.watch(customAerodromesProvider).value ?? const [];
    final homeBaseIcao = ref.watch(pilotProfileProvider).value?.homeBaseIcao;
    if (flights == null || aerodromes == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final visits = rankAerodromesByVisits(flights, aerodromes, custom: custom);
    void openFlights(AerodromeVisit visit) => Navigator.of(context).push<void>(
      AppPageRoute(
        builder: (_) => FigureFlightsScreen(
          figure: TotalsFigure(
            title: visit.icao,
            unit: timeUnit,
            shares: (flights) => blockTimeShares(
              flights.where((r) => r.flight.route.contains(visit.icao)),
            ),
            startingPart: StartingPart.ignored,
            note: visit.aerodrome?.name,
          ),
          period: TotalsPeriod.allTime,
        ),
      ),
    );

    // A tablet on its side has room for both, so there is nothing to switch.
    final size = MediaQuery.sizeOf(context);
    final both = context.isTablet && size.width > size.height;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _Header(
              tab: both ? null : _tab,
              onTabChanged: (t) => setState(() => _tab = t),
            ),
            Expanded(
              child: both || _tab == _AeroTab.map
                  ? _MapTab(
                      withList: both,
                      flights: flights,
                      aerodromes: aerodromes,
                      visits: visits,
                      homeBaseIcao: homeBaseIcao,
                      onOpenFlights: openFlights,
                    )
                  : Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          maxWidth: readableWidth,
                        ),
                        child: _ListTab(
                          flights: flights,
                          aerodromes: aerodromes,
                          visits: visits,
                          homeBaseIcao: homeBaseIcao,
                          onShowAll: _showAllAerodromes
                              ? null
                              : () => setState(() => _showAllAerodromes = true),
                          onTap: openFlights,
                        ),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.tab, required this.onTabChanged});

  /// Null where both are shown.
  final _AeroTab? tab;
  final ValueChanged<_AeroTab> onTabChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 20, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Reached from Totals and from Settings, so it does not name either.
          TextButton.icon(
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.chevron_left, size: 24),
            label: const Text('Back'),
          ),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.only(left: 12),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  'Aerodromes',
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.displaySmall?.copyWith(fontSize: 27),
                ),
                if (tab case final tab?)
                  NeuSegmented<_AeroTab>(
                    value: tab,
                    options: const {_AeroTab.map: 'Map', _AeroTab.list: 'List'},
                    onChanged: onTabChanged,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MapTab extends ConsumerStatefulWidget {
  const _MapTab({
    required this.withList,
    required this.flights,
    required this.aerodromes,
    required this.visits,
    required this.homeBaseIcao,
    required this.onOpenFlights,
  });

  /// Whether the list goes beside the map.
  final bool withList;
  final List<FlightRecord> flights;
  final AerodromeDirectory aerodromes;
  final List<AerodromeVisit> visits;
  final String? homeBaseIcao;
  final ValueChanged<AerodromeVisit> onOpenFlights;

  @override
  ConsumerState<_MapTab> createState() => _MapTabState();
}

class _MapTabState extends ConsumerState<_MapTab> {
  String? _selected;

  void _select(String? icao) => setState(() => _selected = icao);

  /// Keeps the map where it is when turning the device moves it in the layout.
  final _map = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final world = ref.watch(worldMapProvider);
    // Its last flight may just have been deleted from the list it opened.
    final chosen = widget.visits
        .where((visit) => visit.icao == _selected)
        .firstOrNull;
    final map = NeuWell(
      radius: 22,
      padding: const EdgeInsets.all(5),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(17),
        child: world.when(
          // On the website, dragging would select the text beside the map.
          data: (world) => SelectionContainer.disabled(
            child: AerodromeMap(
              key: _map,
              world: world,
              visits: widget.visits,
              selected: chosen?.icao,
              onSelected: _select,
            ),
          ),
          error: (_, _) => const EmptyStateMessage(
            icon: Icons.error_outline,
            headline: 'The map could not be loaded',
            caption: 'The list has every aerodrome you have visited.',
          ),
          loading: () => const Center(child: CircularProgressIndicator()),
        ),
      ),
    );
    final card = NeuCard(
      depth: NeuDepth.large,
      padding: EdgeInsets.zero,
      child: SingleChildScrollView(
        primary: false,
        padding: const EdgeInsets.all(16),
        child: chosen == null
            ? _MapSummary(
                flights: widget.flights,
                aerodromes: widget.aerodromes,
                visits: widget.visits,
                homeBaseIcao: widget.homeBaseIcao,
              )
            : _ChosenAerodrome(
                visit: chosen,
                flights: widget.flights,
                isHomeBase: chosen.icao == widget.homeBaseIcao,
                onOpenFlights: () => widget.onOpenFlights(chosen),
                onClose: () => _select(null),
              ),
      ),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final cardAtMost = BoxConstraints(
          maxHeight: constraints.maxHeight * 0.55,
        );
        if (widget.withList) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 0, 14),
                  child: map,
                ),
              ),
              SizedBox(
                width: min(368, width * 0.45),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 4, 14, 8),
                      child: ConstrainedBox(
                        constraints: cardAtMost,
                        child: card,
                      ),
                    ),
                    Expanded(
                      child: _ListTab(
                        flights: widget.flights,
                        aerodromes: widget.aerodromes,
                        visits: widget.visits,
                        homeBaseIcao: widget.homeBaseIcao,
                        selected: chosen?.icao,
                        onTap: (visit) => _select(visit.icao),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        }
        // A phone on its side is too low for one above the other. Upright, even
        // a tablet's map needs the whole width: it would be a tall strip, with
        // every dot crowded into the middle.
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
          child: width >= 600 && width > constraints.maxHeight
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: SizedBox.expand(child: map)),
                    const SizedBox(width: 16),
                    SizedBox(width: min(340, width * 0.42), child: card),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: map),
                    const SizedBox(height: 14),
                    ConstrainedBox(constraints: cardAtMost, child: card),
                  ],
                ),
        );
      },
    );
  }
}

/// The aerodrome chosen on the map, or in the list beside it.
class _ChosenAerodrome extends StatelessWidget {
  const _ChosenAerodrome({
    required this.visit,
    required this.flights,
    required this.isHomeBase,
    required this.onOpenFlights,
    required this.onClose,
  });

  final AerodromeVisit visit;
  final List<FlightRecord> flights;
  final bool isHomeBase;
  final VoidCallback onOpenFlights;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ink = context.inkTiers;
    final last = flights
        .where((record) => record.flight.route.contains(visit.icao))
        .map((record) => record.flight.logbookOrder)
        .reduce((a, b) => a > b ? a : b);
    final lastDate = context.dateFormat.format(
      CalendarDate.fromUtcInstant(last),
    );
    final count = visit.visitCount;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                visit.icao,
                style: AppMonoText.value(
                  theme.colorScheme.onSurface,
                  size: 22,
                  weight: FontWeight.w600,
                ),
              ),
            ),
            IconButton(
              tooltip: 'Close',
              icon: const Icon(Icons.close, size: 20),
              color: ink.muted,
              onPressed: onClose,
            ),
          ],
        ),
        Text(
          visit.aerodrome?.name ??
              'Not on the map, because the app doesn’t know where it is',
          style: theme.textTheme.titleMedium,
        ),
        const SizedBox(height: 4),
        Text(
          '${isHomeBase ? 'Home base · ' : ''}Last flight $lastDate',
          style: theme.textTheme.bodySmall?.copyWith(color: ink.muted),
        ),
        const SizedBox(height: 14),
        NeuButton(
          label: count == 1 ? 'See the flight' : 'See all $count flights',
          style: NeuButtonStyle.accent,
          onPressed: onOpenFlights,
        ),
      ],
    );
  }
}

class _MapSummary extends StatelessWidget {
  const _MapSummary({
    required this.flights,
    required this.aerodromes,
    required this.visits,
    required this.homeBaseIcao,
  });

  final List<FlightRecord> flights;
  final AerodromeDirectory aerodromes;
  final List<AerodromeVisit> visits;
  final String? homeBaseIcao;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ink = context.inkTiers;
    final scheme = theme.colorScheme;
    final visited = aerodromesVisited(flights, aerodromes);
    final newThisYear = newAerodromesThisYear(
      flights,
      CalendarDate.fromUtcInstant(
        flights.isEmpty
            ? UtcInstant.fromDateTime(DateTime.now().toUtc())
            : flights
                  .map((r) => r.flight.logbookOrder)
                  .reduce((a, b) => a > b ? a : b),
      ),
    );
    final furthest = homeBaseIcao == null
        ? null
        : furthestAerodrome(flights, aerodromes, homeBaseIcao!);
    final totalDistanceNm = totalDistanceFlownNm(flights, aerodromes);

    final unplaced = [
      for (final visit in visits)
        if (visit.aerodrome == null) visit.icao,
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.end,
          alignment: WrapAlignment.spaceBetween,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'AERODROMES VISITED',
                  style: AppMonoText.tag(
                    ink.muted,
                  ).copyWith(letterSpacing: 1.1),
                ),
                const SizedBox(height: 5),
                Text(
                  '${visited.aerodromes}',
                  style: AppMonoText.value(
                    theme.colorScheme.onSurface,
                    size: 30,
                    weight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  '${visited.countries}',
                  style: AppMonoText.value(
                    theme.colorScheme.onSurface,
                    size: 14,
                    weight: FontWeight.w600,
                  ),
                ),
                Text(
                  'COUNTRIES',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: ink.faint,
                    letterSpacing: 0.7,
                  ),
                ),
              ],
            ),
          ],
        ),
        Container(
          margin: const EdgeInsets.only(top: 12),
          padding: const EdgeInsets.only(top: 11),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: scheme.outlineVariant)),
          ),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 8,
            children: [
              Text.rich(
                furthest == null
                    ? TextSpan(
                        text: 'Furthest — set a home base to see',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: ink.muted,
                        ),
                      )
                    : TextSpan(
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: ink.muted,
                        ),
                        children: [
                          const TextSpan(text: 'Furthest '),
                          TextSpan(
                            text: furthest.icao,
                            style: AppMonoText.value(
                              theme.colorScheme.onSurface,
                              size: 11.5,
                              weight: FontWeight.w500,
                            ),
                          ),
                          TextSpan(text: ' · ${furthest.nm.round()} nm'),
                        ],
                      ),
                overflow: TextOverflow.ellipsis,
              ),
              Text.rich(
                TextSpan(
                  style: theme.textTheme.bodySmall?.copyWith(color: ink.muted),
                  children: [
                    const TextSpan(text: 'New this year '),
                    TextSpan(
                      text: '$newThisYear',
                      style: AppMonoText.value(
                        theme.colorScheme.onSurface,
                        size: 11.5,
                        weight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Text.rich(
          TextSpan(
            style: theme.textTheme.bodySmall?.copyWith(color: ink.muted),
            children: [
              const TextSpan(text: 'Total distance flown '),
              TextSpan(
                text: '${totalDistanceNm.round()} nm',
                style: AppMonoText.value(
                  theme.colorScheme.onSurface,
                  size: 11.5,
                  weight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
        if (unplaced.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(
            'Not on the map, because the app doesn’t know where '
            '${unplaced.length == 1 ? 'it is' : 'they are'}: '
            '${unplaced.take(5).join(', ')}'
            '${unplaced.length > 5 ? ' and ${unplaced.length - 5} more' : ''}.',
            style: theme.textTheme.bodySmall?.copyWith(color: ink.muted),
          ),
        ],
      ],
    );
  }
}

class _ListTab extends StatelessWidget {
  const _ListTab({
    required this.flights,
    required this.aerodromes,
    required this.visits,
    required this.homeBaseIcao,
    required this.onTap,
    this.onShowAll,
    this.selected,
  });

  final List<FlightRecord> flights;
  final AerodromeDirectory aerodromes;
  final List<AerodromeVisit> visits;
  final String? homeBaseIcao;
  final ValueChanged<AerodromeVisit> onTap;

  /// Null shows them all already.
  final VoidCallback? onShowAll;

  /// The code of the one chosen on the map beside the list.
  final String? selected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ink = context.inkTiers;
    final ranked = visits;
    final furthest = homeBaseIcao == null
        ? null
        : furthestAerodrome(flights, aerodromes, homeBaseIcao!);
    final visibleCount = onShowAll == null
        ? ranked.length
        : ranked.length.clamp(0, _collapsedRowCount);

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 28),
      children: [
        SectionCaps(
          'MOST VISITED',
          padding: const EdgeInsets.fromLTRB(10, 10, 10, 12),
          trailing: Text('VISITS', style: AppMonoText.tag(ink.muted)),
        ),
        for (var i = 0; i < visibleCount; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 11),
            child: _AerodromeRow(
              visit: ranked[i],
              isHomeBase: ranked[i].icao == homeBaseIcao,
              isFurthest: ranked[i].icao == furthest?.icao,
              furthestNm: furthest?.nm,
              isSelected: ranked[i].icao == selected,
              onTap: () => onTap(ranked[i]),
            ),
          ),
        if (onShowAll != null && ranked.length > _collapsedRowCount)
          InkWell(
            onTap: onShowAll,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'All ${ranked.length} aerodromes',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.primary,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  Icon(
                    Icons.chevron_right,
                    size: 18,
                    color: theme.colorScheme.primary,
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _AerodromeRow extends StatelessWidget {
  const _AerodromeRow({
    required this.visit,
    required this.isHomeBase,
    required this.isFurthest,
    required this.furthestNm,
    required this.isSelected,
    required this.onTap,
  });

  final AerodromeVisit visit;
  final bool isHomeBase;
  final bool isFurthest;
  final double? furthestNm;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ink = context.inkTiers;
    final name = visit.aerodrome?.name;
    final subtitle = [
      ?name,
      if (isHomeBase) 'home base',
      if (isFurthest && furthestNm != null)
        'furthest ${furthestNm!.round()} nm',
    ].join(' · ');

    return NeuCard(
      radius: 18,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      outline: isSelected ? theme.colorScheme.primary : null,
      onTap: onTap,
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  visit.icao,
                  style: AppMonoText.value(
                    theme.colorScheme.onSurface,
                    size: 14,
                    weight: FontWeight.w600,
                  ),
                ),
                if (subtitle.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: ink.muted,
                    ),
                  ),
                ],
              ],
            ),
          ),
          Text(
            '${visit.visitCount}',
            style: AppMonoText.value(
              theme.colorScheme.onSurface,
              size: 13.5,
              weight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
