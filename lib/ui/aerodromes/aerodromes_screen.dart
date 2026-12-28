import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/aerodromes/aerodrome_summary.dart';
import '../../domain/model/aerodrome_directory.dart';
import '../../domain/model/calendar_date.dart';
import '../../domain/model/utc_instant.dart';
import '../../domain/repository/flight_read_repository.dart';
import '../../domain/totals/totals_summary.dart';
import '../providers/aerodrome_providers.dart';
import '../providers/flight_records_providers.dart';
import '../providers/pilot_profile_providers.dart';
import '../theme/app_colors.dart';
import '../theme/app_typography.dart';
import '../widgets/large_title_scaffold.dart';
import '../widgets/neu.dart';

enum _AeroTab { map, list }

/// The number of ranked rows the List tab shows before "All N aerodromes"
/// must be tapped to reveal the rest — matches the mockup's own "most
/// visited" cut, which stops at 7 rows.
const _collapsedRowCount = 7;

/// Aerodromes screen (#62/Phase 3) — pushed from Totals' "Map" header pill
/// and its Ops tab "Aerodromes visited" row, never a bottom-nav tab (the
/// mockup: "the Totals tab stays lit — this is a push, not a fifth tab").
///
/// The Map tab is a deliberate placeholder for this phase — no mapping
/// package has been added, agreed with the project owner rather than pulled
/// in silently (CLAUDE.md: "ask before adding a dependency"). The List tab
/// ranks by **visits** (flights whose route touched an aerodrome), not
/// landings: [Flight.landings] is a per-flight total, not broken down by
/// which leg of a multi-stop route it happened on, so there is no raw fact
/// attributing a landing to one aerodrome over another on a route with more
/// than two stops. See `aerodrome_summary.dart`.
class AerodromesScreen extends ConsumerStatefulWidget {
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
    final homeBaseIcao = ref.watch(pilotProfileProvider).value?.homeBaseIcao;
    if (flights == null || aerodromes == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _Header(tab: _tab, onTabChanged: (t) => setState(() => _tab = t)),
            Expanded(
              child: _tab == _AeroTab.map
                  ? _MapTab(
                      flights: flights,
                      aerodromes: aerodromes,
                      homeBaseIcao: homeBaseIcao,
                    )
                  : _ListTab(
                      flights: flights,
                      aerodromes: aerodromes,
                      homeBaseIcao: homeBaseIcao,
                      showAll: _showAllAerodromes,
                      onShowAll: () =>
                          setState(() => _showAllAerodromes = true),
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

  final _AeroTab tab;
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

class _MapTab extends StatelessWidget {
  const _MapTab({
    required this.flights,
    required this.aerodromes,
    required this.homeBaseIcao,
  });

  final List<FlightRecord> flights;
  final AerodromeDirectory aerodromes;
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
                  .map((r) => r.flight.offBlocks)
                  .reduce((a, b) => a > b ? a : b),
      ),
    );
    final furthest = homeBaseIcao == null
        ? null
        : furthestAerodrome(flights, aerodromes, homeBaseIcao!);
    final totalDistanceNm = totalDistanceFlownNm(flights, aerodromes);

    return Stack(
      children: [
        Positioned.fill(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
            child: NeuWell(
              radius: 22,
              child: Center(
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: ink.faint,
                            width: 1.5,
                            style: BorderStyle.solid,
                          ),
                        ),
                        child: Center(
                          child: Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: ink.faint,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 9),
                      Text(
                        'Map not available yet',
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: ink.muted,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 40),
                        child: Text(
                          'Every aerodrome you have visited will be plotted here. '
                          'The list has them now.',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: ink.faint,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        Positioned(
          left: 16,
          right: 16,
          bottom: 14,
          child: NeuCard(
            depth: NeuDepth.large,
            child: Column(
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
                    border: Border(
                      top: BorderSide(color: scheme.outlineVariant),
                    ),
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
                                  TextSpan(
                                    text: ' · ${furthest.nm.round()} nm',
                                  ),
                                ],
                              ),
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text.rich(
                        TextSpan(
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: ink.muted,
                          ),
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
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: ink.muted,
                    ),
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
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _ListTab extends StatelessWidget {
  const _ListTab({
    required this.flights,
    required this.aerodromes,
    required this.homeBaseIcao,
    required this.showAll,
    required this.onShowAll,
  });

  final List<FlightRecord> flights;
  final AerodromeDirectory aerodromes;
  final String? homeBaseIcao;
  final bool showAll;
  final VoidCallback onShowAll;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ink = context.inkTiers;
    final ranked = rankAerodromesByVisits(flights, aerodromes);
    final furthest = homeBaseIcao == null
        ? null
        : furthestAerodrome(flights, aerodromes, homeBaseIcao!);
    final visibleCount = showAll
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
            ),
          ),
        if (!showAll && ranked.length > _collapsedRowCount)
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
  });

  final AerodromeVisit visit;
  final bool isHomeBase;
  final bool isFurthest;
  final double? furthestNm;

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
