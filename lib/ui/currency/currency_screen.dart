import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../logbook/flight_detail_screen.dart';
import '../../domain/currency/applicable_rules.dart';
import '../../domain/currency/currency_dashboard.dart';
import '../../domain/currency/evaluation_subject.dart';
import '../../domain/model/aircraft.dart';
import '../../domain/model/calendar_date.dart';
import '../../domain/model/utc_instant.dart';
import '../../domain/pilot_record/held_qualification_records.dart';
import '../../domain/pilot_record/licence_order.dart';
import '../../domain/pilot_record/medical_certificate_validity.dart';
import '../../domain/repository/flight_read_repository.dart';
import '../jurisdiction_display.dart';
import '../logbook/incomplete_flights.dart';
import '../preferences/app_preferences.dart';
import '../providers/currency_providers.dart';
import '../providers/flight_records_providers.dart';
import '../providers/pilot_profile_providers.dart';
import '../settings/pilot_record_screen.dart';
import '../theme/app_colors.dart';
import '../theme/app_typography.dart';
import '../widgets/date_format.dart';
import '../widgets/large_title_scaffold.dart';
import '../widgets/neu.dart';
import '../widgets/neu_dropdown.dart';
import '../widgets/paged_tabs.dart';
import 'widgets/currency_hero_card.dart';
import 'widgets/currency_rule_card.dart';

/// #62: the currency dashboard. What is expired or due soon leads, across every
/// licence; below it each held licence has its own page (design 2a). Evaluates the pilot's own flights, ratings and medicals;
/// which rules appear is each rule's own `applies_to` (`applicable_rules.dart`).
///
/// Recency is asked about one aircraft at a time ("am I current to carry
/// passengers in *this*?"), so the header names it: the one flown most
/// recently, until the pilot picks another.
class CurrencyScreen extends ConsumerStatefulWidget {
  const CurrencyScreen({super.key});

  @override
  ConsumerState<CurrencyScreen> createState() => _CurrencyScreenState();
}

class _CurrencyScreenState extends ConsumerState<CurrencyScreen> {
  List<FlightRecord> _flights = const [];
  late final CalendarDate _today;

  /// One page per licence.
  final _pages = PageController();
  bool _heroesCollapsed = false;

  /// `null` until the pilot picks one — the most recently flown is used.
  String? _selectedRegistration;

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

  void _showContributingFlights(CurrencyDashboardRow row) => _showFlights(
    row,
    title: 'Which flights counted',
    flightIds: row.evaluation.result.contributingFlightIds,
  );

  void _showUnconfirmedFlights(CurrencyDashboardRow row) => _showFlights(
    row,
    title: 'Flights to confirm',
    flightIds: row.evaluation.result.unconfirmedFlightIds,
    opensFlight: true,
  );

  void _showFlights(
    CurrencyDashboardRow row, {
    required String title,
    required List<String> flightIds,
    bool opensFlight = false,
  }) {
    final matching = [
      for (final record in _flights)
        if (flightIds.contains(record.id)) record,
    ]..sort((a, b) => b.flight.offBlocks.compareTo(a.flight.offBlocks));

    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => _FlightsSheet(
        row: row,
        title: title,
        flights: matching,
        onOpen: !opensFlight
            ? null
            : (record) {
                final isDraft =
                    ref
                        .read(draftFlightRecordsProvider)
                        .value
                        ?.any((draft) => draft.id == record.id) ??
                    false;
                // Closed first: the list is out of date once one is confirmed.
                Navigator.of(context).pop();
                Navigator.of(this.context).push<void>(
                  MaterialPageRoute(
                    builder: (_) =>
                        FlightDetailScreen(record: record, isDraft: isDraft),
                  ),
                );
              },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final loaderAsync = ref.watch(currencyRuleLoaderProvider);
    final flightsAsync = ref.watch(allFlightRecordsProvider);
    final ratingsAsync = ref.watch(heldRatingsProvider);
    final medicalsAsync = ref.watch(medicalCertificatesProvider);
    final profileAsync = ref.watch(pilotProfileProvider);
    final all = [
      loaderAsync,
      flightsAsync,
      ratingsAsync,
      medicalsAsync,
      profileAsync,
    ];
    if (all.any((value) => value.hasError)) {
      return const Scaffold(
        body: SafeArea(
          child: EmptyStateMessage(
            icon: Icons.error_outline,
            headline: 'Currency could not be loaded',
            caption: 'Something went wrong reading the logbook.',
          ),
        ),
      );
    }
    if (all.any((value) => !value.hasValue)) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final ratings = ratingsAsync.requireValue;
    final medicals = medicalsAsync.requireValue;
    final profile = profileAsync.requireValue;
    if (ratings.isEmpty && medicals.isEmpty) {
      return const Scaffold(
        body: SafeArea(
          child: EmptyStateMessage(
            icon: Icons.verified_outlined,
            headline: 'No licence on file yet',
            caption:
                'Add the ratings and medicals you hold to see which '
                'currency rules apply to you.',
            action: AddLicenceButton(),
          ),
        ),
      );
    }

    _flights = [...flightsAsync.requireValue]
      ..sort((a, b) => b.flight.offBlocks.compareTo(a.flight.offBlocks));

    final titleRow = TabHeader(
      title: 'Currency',
      trailing: Text.rich(
        TextSpan(
          children: [
            const TextSpan(text: 'as at '),
            TextSpan(
              text: context.dateFormat.format(_today),
              style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
            ),
          ],
        ),
        style: AppMonoText.value(context.inkTiers.muted, size: 12),
      ),
    );

    // Before anything is evaluated: with no flights there is no aircraft to ask
    // the passenger rules about, and the engine refuses to guess one.
    if (_flights.isEmpty) {
      return Scaffold(
        body: Column(
          children: [
            titleRow,
            const IncompleteFlightsNotice(
              consequence: 'Not counted towards currency.',
            ),
            const Expanded(
              child: EmptyStateMessage(
                icon: Icons.verified_outlined,
                headline: 'No flights logged yet',
                caption:
                    'Currency requirements will appear here once you log your '
                    'first flight.',
              ),
            ),
          ],
        ),
      );
    }

    // Reversed, so where records of one aircraft differ the newest wins.
    final aircraftFlown = {
      for (final record in _flights.reversed)
        record.aircraft.registration: record.aircraft,
    };
    final referenceAircraft =
        aircraftFlown[_selectedRegistration] ?? _flights.firstOrNull?.aircraft;
    final loader = loaderAsync.requireValue;
    final heldRecords = [
      for (final rating in ratings) heldRatingHeldRecord(rating),
      if (profile != null)
        for (final medical in medicals)
          ...medicalCertificateHeldRecords(medical, profile.dateOfBirth),
    ];
    final dashboard = buildCurrencyDashboard(
      licences: currencyLicences(
        ratings: ratings,
        medicals: medicals,
        rules: applicableRules(
          loader: loader,
          heldRecords: heldRecords,
          referenceAircraft: referenceAircraft,
          asOf: _today,
        ),
        primaryJurisdictionId: profile?.primaryJurisdictionId,
        labels: jurisdictionLabels,
      ),
      loader: loader,
      subject: EvaluationSubject(
        flights: _flights,
        referenceAircraft: referenceAircraft,
        heldRecords: heldRecords,
      ),
      asOf: _today,
    );
    final order = orderLicences(
      [for (final group in dashboard.groups) group.jurisdictionId],
      primaryJurisdictionId: profile?.primaryJurisdictionId,
      savedOrder: ref.watch(licenceOrderProvider),
    );
    final groups = [...dashboard.groups]
      ..sort(
        (a, b) => order
            .indexOf(a.jurisdictionId)
            .compareTo(order.indexOf(b.jurisdictionId)),
      );

    return Scaffold(
      body: Column(
        children: [
          titleRow,
          Expanded(
            child: PagedTabs(
              controller: _pages,
              header: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (referenceAircraft != null)
                    _AircraftChoice(
                      aircraft: referenceAircraft,
                      registrations: aircraftFlown.keys.toList()..sort(),
                      warnTailwheel:
                          groups.any(
                            (g) => g.jurisdictionId == 'us.faa.part61',
                          ) &&
                          !referenceAircraft.requiredQualifications.containsKey(
                            'us.faa.part61',
                          ),
                      onChanged: (registration) =>
                          setState(() => _selectedRegistration = registration),
                    ),
                  const IncompleteFlightsNotice(
                    consequence: 'Not counted towards currency.',
                  ),
                  _HeroCards(
                    groups: groups,
                    asOf: _today,
                    collapsed: _heroesCollapsed,
                    onToggle: () =>
                        setState(() => _heroesCollapsed = !_heroesCollapsed),
                    onOpenLicence: (index) => _pages.animateToPage(
                      index,
                      duration: const Duration(milliseconds: 260),
                      curve: Curves.easeOutCubic,
                    ),
                  ),
                ],
              ),
              tabs: [for (final group in groups) _LicenceTab(group: group)],
              pages: [
                for (final group in groups)
                  [
                    _LicenceHeading(group: group, showName: groups.length == 1),
                    for (final row in group.rows)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 13),
                        child: CurrencyRuleCard(
                          row: row,
                          asOf: _today,
                          onShowContributingFlights: _showContributingFlights,
                          onShowUnconfirmedFlights: _showUnconfirmedFlights,
                        ),
                      ),
                    if (group.rows.isEmpty)
                      Padding(
                        padding: const EdgeInsets.all(20),
                        child: Text(
                          'No currency rule applies to what you hold here.',
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(color: context.inkTiers.muted),
                        ),
                      ),
                  ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Which aircraft the passenger rules are answered for.
class _AircraftChoice extends StatelessWidget {
  const _AircraftChoice({
    required this.aircraft,
    required this.registrations,
    required this.warnTailwheel,
    required this.onChanged,
  });

  final Aircraft aircraft;

  /// Every aircraft flown, offered as "current in which one?".
  final List<String> registrations;

  /// §61.57(a)(2) is stricter for a tailwheel aeroplane, and a missing key
  /// means "never set up", not "nothing required" (see
  /// `Aircraft.requiredQualifications`) — so the assumption is stated.
  final bool warnTailwheel;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 8, 20, 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        NeuDropdown<String>(
          value: aircraft.registration,
          label: 'Passengers in ${aircraft.registration}',
          options: {for (final r in registrations) r: r},
          onChanged: onChanged,
        ),
        if (warnTailwheel) ...[
          const SizedBox(height: 10),
          Text(
            'No FAA requirements are recorded for ${aircraft.registration}, '
            'so it is treated as not being a tailwheel aircraft. If it is '
            'one, set that under Settings, Aircraft.',
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: context.inkTiers.muted),
          ),
        ],
      ],
    ),
  );
}

/// Everything expired or due soon under any licence: what has lapsed first,
/// then what is about to, each in licence order.
class _HeroCards extends StatelessWidget {
  const _HeroCards({
    required this.groups,
    required this.asOf,
    required this.collapsed,
    required this.onToggle,
    required this.onOpenLicence,
  });

  final List<CurrencyLicenceGroup> groups;
  final CalendarDate asOf;
  final bool collapsed;
  final VoidCallback onToggle;

  /// Called with the index of the licence the tapped rule belongs to.
  final ValueChanged<int> onOpenLicence;

  @override
  Widget build(BuildContext context) {
    final atRisk = [
      for (final (index, group) in groups.indexed)
        for (final row in group.rows)
          if (row.isAtRisk) (index, group, row),
    ];
    if (atRisk.isEmpty) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: NeuWell(
          radius: 18,
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Icon(Icons.check, size: 18, color: context.surfaces.ok),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  'Nothing expired or due within 30 days',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
            ],
          ),
        ),
      );
    }
    final ordered = [
      for (final entry in atRisk)
        if (!entry.$3.evaluation.result.satisfied) entry,
      for (final entry in atRisk)
        if (entry.$3.evaluation.result.satisfied) entry,
    ];
    Widget card((int, CurrencyLicenceGroup, CurrencyDashboardRow) entry) =>
        CurrencyHeroCard(
          row: entry.$3,
          authority:
              jurisdictionShortLabels[entry.$2.jurisdictionId] ??
              entry.$2.label,
          asOf: asOf,
          onTap: () => onOpenLicence(entry.$1),
        );

    return Column(
      children: [
        AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: collapsed
              ? const SizedBox(width: double.infinity)
              : ordered.length == 1
              ? Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: card(ordered.single),
                )
              : SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  // Every card as tall as the tallest, whatever the text size.
                  child: IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final (i, entry) in ordered.indexed) ...[
                          if (i > 0) const SizedBox(width: 12),
                          SizedBox(width: 300, child: card(entry)),
                        ],
                      ],
                    ),
                  ),
                ),
        ),
        Tooltip(
          message: collapsed
              ? 'Show what needs attention'
              : 'Hide what needs attention',
          child: InkResponse(
            onTap: onToggle,
            child: SizedBox(
              height: 44,
              width: double.infinity,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (collapsed) ...[
                    Text(
                      '${ordered.length} need attention',
                      style: Theme.of(context).textTheme.labelMedium,
                    ),
                    const SizedBox(width: 4),
                  ],
                  Icon(
                    collapsed ? Icons.expand_more : Icons.expand_less,
                    size: 30,
                    color: context.inkTiers.muted,
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _LicenceTab extends StatelessWidget {
  const _LicenceTab({required this.group});

  final CurrencyLicenceGroup group;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final surfaces = context.surfaces;
    final lapsed = group.rows
        .where((row) => !row.evaluation.result.satisfied && !row.lapsedTier)
        .length;
    final dueSoon = group.rows.where((row) => row.isAtRisk).length - lapsed;
    final (color, status) = lapsed > 0
        ? (surfaces.bad, '$lapsed not current')
        : dueSoon > 0
        ? (surfaces.warn, '$dueSoon due soon')
        : (surfaces.ok, 'all current');
    return Column(
      children: [
        Text(
          jurisdictionShortLabels[group.jurisdictionId] ?? group.label,
          style: theme.textTheme.labelLarge?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 2),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 6),
            Text(
              status,
              style: theme.textTheme.labelSmall?.copyWith(
                fontSize: 11,
                letterSpacing: 0,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// What is held under this licence, and the way to change it.
class _LicenceHeading extends StatelessWidget {
  const _LicenceHeading({required this.group, required this.showName});

  final CurrencyLicenceGroup group;

  /// With one licence there are no tabs to name it.
  final bool showName;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 8, 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              [
                if (showName) group.label,
                if (group.privilegeSummary.isNotEmpty)
                  group.privilegeSummary
                else if (!showName)
                  'No ratings recorded',
              ].join(' · '),
              style: theme.textTheme.bodySmall?.copyWith(
                color: context.inkTiers.muted,
              ),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).push<void>(
              MaterialPageRoute(builder: (_) => const PilotRecordScreen()),
            ),
            child: const Text('Edit'),
          ),
        ],
      ),
    );
  }
}

class _FlightsSheet extends StatelessWidget {
  const _FlightsSheet({
    required this.row,
    required this.title,
    required this.flights,
    this.onOpen,
  });

  final String title;

  /// Null when the flights are only there to read.
  final ValueChanged<FlightRecord>? onOpen;

  final CurrencyDashboardRow row;
  final List<FlightRecord> flights;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ink = context.inkTiers;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: theme.textTheme.titleMedium),
            const SizedBox(height: 4),
            // #62: "which rule was applied, with the citation" — kept to
            // this sheet only (never on the dashboard row itself), a
            // deliberate choice so the compact list stays uncluttered.
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: row.title,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: ink.muted,
                    ),
                  ),
                  TextSpan(
                    text: '  ·  ',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: ink.faint,
                    ),
                  ),
                  TextSpan(
                    text: row.evaluation.citation,
                    style: AppMonoText.value(ink.muted, size: 12),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final record in flights)
                    InkWell(
                      onTap: onOpen == null ? null : () => onOpen!(record),
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                          vertical: onOpen == null ? 6 : 13,
                        ),
                        child: Row(
                          children: [
                            Text(
                              context.dateFormat.formatInstant(
                                record.flight.offBlocks,
                              ),
                              style: AppMonoText.value(ink.medium),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                record.flight.route.join(' → '),
                                style: theme.textTheme.bodyMedium,
                              ),
                            ),
                            Text(
                              record.aircraft.registration,
                              style: AppMonoText.value(ink.muted, size: 12.5),
                            ),
                            if (onOpen != null)
                              Icon(
                                Icons.chevron_right,
                                size: 18,
                                color: ink.muted,
                              ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
