import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../logbook/flight_detail_screen.dart';
import '../../domain/currency/applicable_rules.dart';
import '../../domain/currency/currency_dashboard.dart';
import '../../domain/currency/evaluation_subject.dart';
import '../../domain/currency/recency_group.dart';
import '../../domain/model/aircraft.dart';
import '../../domain/model/calendar_date.dart';
import '../../domain/model/flight_logbook_date.dart';
import '../../domain/model/utc_instant.dart';
import '../../domain/pilot_record/held_qualification_records.dart';
import '../../domain/pilot_record/medical_certificate_validity.dart';
import '../../domain/repository/flight_read_repository.dart';
import '../../domain/repository/simulator_session_repository.dart';
import '../aircraft/aircraft_qualification_display.dart';
import '../jurisdiction_display.dart';
import '../entry/past_questions_screen.dart';
import '../logbook/incomplete_flights.dart';
import '../providers/currency_providers.dart';
import '../providers/flight_records_providers.dart';
import '../providers/pilot_profile_providers.dart';
import '../providers/simulator_session_providers.dart';
import '../simulator/simulator_session_detail_screen.dart';
import '../settings/pilot_record_screen.dart';
import '../theme/app_colors.dart';
import '../theme/app_typography.dart';
import '../widgets/brand.dart';
import '../widgets/date_format.dart';
import '../widgets/large_title_scaffold.dart';
import '../widgets/neu.dart';
import '../widgets/neu_dropdown.dart';
import '../widgets/paged_tabs.dart';
import 'not_covered.dart';
import 'widgets/currency_hero_card.dart';
import 'widgets/currency_rule_card.dart';
import '../widgets/adaptive.dart';
import '../widgets/app_sheet.dart';
import '../site/site_page_body.dart';

/// #62: the currency dashboard. What is expired or due soon leads, across every
/// licence; below it each held licence has its own page (design 2a). Evaluates the pilot's own flights, ratings and medicals;
/// which rules appear is each rule's own `applies_to` (`applicable_rules.dart`).
///
/// Recency is asked about one class or type at a time, and the authorities
/// group aircraft differently, so each licence's page has its own choice: the
/// one flown most recently, until the pilot picks another.
class CurrencyScreen extends ConsumerStatefulWidget {
  const CurrencyScreen({super.key});

  @override
  ConsumerState<CurrencyScreen> createState() => _CurrencyScreenState();
}

class _CurrencyScreenState extends ConsumerState<CurrencyScreen> {
  List<FlightRecord> _flights = const [];
  List<SimulatorSessionRecord> _sessions = const [];
  late final CalendarDate _today;

  /// One page per licence.
  final _pages = PagedTabsController();
  bool _heroesCollapsed = false;

  /// The `RecencyGroup.key` picked under each jurisdiction. Where there is
  /// none, the most recently flown is used.
  final _selectedGroups = <String, String>{};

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
    title: 'What counted',
    flightIds: row.evaluation.result.contributingFlightIds,
  );

  void _showUnconfirmedFlights(CurrencyDashboardRow row) => _showFlights(
    row,
    title: 'To confirm',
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
    ]..sort((a, b) => b.flight.logbookOrder.compareTo(a.flight.logbookOrder));
    final sessions = [
      for (final record in _sessions)
        if (flightIds.contains(record.id)) record,
    ];

    // Closed first: the list is out of date once one is confirmed.
    void open(Widget screen) {
      // On the website the list is a dialog, which is not on the page's own
      // navigator.
      Navigator.of(context, rootNavigator: context.isWebsite).pop();
      Navigator.of(context).push<void>(AppPageRoute(builder: (_) => screen));
    }

    showAppSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (_) => _FlightsSheet(
        row: row,
        title: title,
        flights: matching,
        sessions: sessions,
        onOpen: !opensFlight
            ? null
            : (record) => open(
                FlightDetailScreen(
                  record: record,
                  isDraft:
                      ref
                          .read(draftFlightRecordsProvider)
                          .value
                          ?.any((draft) => draft.id == record.id) ??
                      false,
                ),
              ),
        onOpenSession: !opensFlight
            ? null
            : (record) => open(SimulatorSessionDetailScreen(record: record)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final loaderAsync = ref.watch(currencyRuleLoaderProvider);
    final flightsAsync = ref.watch(allFlightRecordsProvider);
    final sessionsAsync = ref.watch(simulatorSessionsProvider);
    final ratingsAsync = ref.watch(heldRatingsProvider);
    final medicalsAsync = ref.watch(medicalCertificatesProvider);
    final profileAsync = ref.watch(pilotProfileProvider);
    final licencesAsync = ref.watch(licencesProvider);
    final all = [
      loaderAsync,
      flightsAsync,
      sessionsAsync,
      ratingsAsync,
      medicalsAsync,
      profileAsync,
      licencesAsync,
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
    final licences = licencesAsync.requireValue;
    if (licences.isEmpty) {
      return const Scaffold(
        body: SafeArea(
          child: EmptyStateMessage(
            icon: Icons.verified_outlined,
            headline: 'No licence on file yet',
            caption:
                'Add the licences, ratings and medicals you hold, or the '
                'licence you are training for, to see which currency rules '
                'apply to you.',
            action: AddLicenceButton(),
          ),
        ),
      );
    }

    _sessions = sessionsAsync.requireValue;
    _flights = [...flightsAsync.requireValue]
      ..sort((a, b) => b.flight.logbookOrder.compareTo(a.flight.logbookOrder));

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

    // Until the first flight only the documents are checked. There is no
    // aircraft to ask the passenger rules about, and hours flown but not
    // entered yet would read as "not current".
    final noFlights = _flights.isEmpty;
    final training = {
      for (final licence in licences)
        if (!licence.held) licence.jurisdictionId,
    };

    final heldRecords = [
      for (final rating in ratings) heldRatingHeldRecord(rating),
      if (profile != null) ...[
        for (final medical in medicals)
          ...medicalCertificateHeldRecords(medical, profile.dateOfBirth),
        // Only with a date of birth: these ask for a medical, and without one
        // a medical on file would be reported as missing.
        for (final licence in licences) ...licenceHeldRecords(licence),
      ],
    ];
    final loader = loaderAsync.requireValue.forHeldRecords(heldRecords);
    final rulesInForce = loader.allInForce(_today);
    final recency = {
      for (final licence in licences)
        licence.jurisdictionId: recencyGroups(
          flown: [
            for (final record in _flights)
              (
                aircraft: record.aircraft,
                multiPilotOperation: record.flight.capacity.multiPilotOperation,
              ),
          ],
          jurisdictionId: licence.jurisdictionId,
          rules: rulesInForce,
        ),
    };
    final chosen = {
      for (final MapEntry(key: id, value: options) in recency.entries)
        if (options.isNotEmpty)
          id: options.firstWhere(
            (group) => group.key == _selectedGroups[id],
            orElse: () => options.first,
          ),
    };
    final latestAircraft = _flights.firstOrNull?.aircraft;
    final dashboard = buildCurrencyDashboard(
      licences: currencyLicences(
        licences: licences,
        rules: [
          for (final id in recency.keys)
            ...applicableRules(
              loader: loader,
              licences: licences,
              heldRecords: heldRecords,
              referenceAircraft: chosen[id]?.reference ?? latestAircraft,
              asOf: _today,
            ).where(
              (rule) =>
                  rule.jurisdictionId == id &&
                  (!noFlights || needsOnlyDocuments(rule)),
            ),
        ],
        labels: jurisdictionLabels,
        referenceAircraft: {
          for (final MapEntry(key: id, value: group) in chosen.entries)
            id: group.reference,
        },
        multiPilotOperation: {
          for (final MapEntry(key: id, value: group) in chosen.entries)
            id: group.multiPilotOperation,
        },
      ),
      loader: loader,
      subject: EvaluationSubject(
        flights: _flights,
        sessions: _sessions,
        referenceAircraft: latestAircraft,
        heldRecords: heldRecords,
      ),
      asOf: _today,
    );
    final groups = dashboard.groups;

    return Scaffold(
      body: Column(
        children: [
          if (!context.isSitePage) titleRow,
          Expanded(
            child: PagedTabs(
              controller: _pages,
              header: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // A web page's title scrolls away with the rest.
                  if (context.isSitePage) titleRow,
                  const IncompleteFlightsNotice(
                    consequence: 'Not counted.',
                    dismissKey: 'currency',
                    margin: EdgeInsets.fromLTRB(16, 6, 16, 8),
                  ),
                  const PastQuestionsNotice(
                    dismissKey: 'currency',
                    margin: EdgeInsets.fromLTRB(16, 6, 16, 8),
                  ),
                  _HeroCards(
                    groups: groups,
                    chosen: chosen,
                    recency: recency,
                    asOf: _today,
                    collapsed: _heroesCollapsed,
                    onToggle: () =>
                        setState(() => _heroesCollapsed = !_heroesCollapsed),
                    onOpenLicence: _pages.show,
                  ),
                ],
              ),
              tabs: [
                for (final group in groups)
                  _LicenceTab(
                    group: group,
                    onlyDocuments:
                        noFlights || training.contains(group.jurisdictionId),
                  ),
              ],
              pages: [
                for (final group in groups)
                  [
                    _LicenceHeading(
                      // With one licence there are no tabs to name it.
                      name: groups.length == 1 ? group.label : null,
                      chosen: group.rows.any((row) => row.asksAboutClass)
                          ? chosen[group.jurisdictionId]
                          : null,
                      options: recency[group.jurisdictionId] ?? const [],
                      onChanged: (key) => setState(
                        () => _selectedGroups[group.jurisdictionId] = key,
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 13),
                      child: CardColumns(
                        gap: 13,
                        children: [
                          for (final row in group.rows)
                            CurrencyRuleCard(
                              row: row,
                              asOf: _today,
                              onShowContributingFlights:
                                  _showContributingFlights,
                              onShowUnconfirmedFlights: _showUnconfirmedFlights,
                            ),
                        ],
                      ),
                    ),
                    if (training.contains(group.jurisdictionId))
                      _NotChecked(
                        reason: group.rows.isEmpty
                            ? _NotCheckedReason.noDateOfBirth
                            : _NotCheckedReason.inTraining,
                      )
                    else if (group.rows.isEmpty || noFlights)
                      _NotChecked(
                        reason:
                            !ratings.any(
                                  (rating) =>
                                      rating.jurisdictionId ==
                                      group.jurisdictionId,
                                ) &&
                                !medicals.any(
                                  (medical) =>
                                      medical.jurisdictionId ==
                                      group.jurisdictionId,
                                )
                            ? _NotCheckedReason.nothingHeld
                            : noFlights
                            ? _NotCheckedReason.noFlights
                            : _NotCheckedReason.noRule,
                      ),
                    NotCoveredButton(
                      jurisdictionId: group.jurisdictionId,
                      label: group.label,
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

/// `SEP(land)`, `ASEL · Tailwheel`, or `SET(land) · multi-pilot` where
/// [options] has to tell the two forms of operation apart.
String _groupLabel(RecencyGroup group, List<RecencyGroup> options) => [
  group.name,
  for (final q in group.qualifications) qualificationInfo[q]!.label,
  if (group.namesFormOfOperation(options))
    group.multiPilotOperation! ? 'multi-pilot' : 'single-pilot',
].join(' · ');

/// Everything expired or due soon under any licence: what has lapsed first,
/// then what is about to, each in licence order.
class _HeroCards extends StatelessWidget {
  const _HeroCards({
    required this.groups,
    required this.chosen,
    required this.recency,
    required this.asOf,
    required this.collapsed,
    required this.onToggle,
    required this.onOpenLicence,
  });

  final List<CurrencyLicenceGroup> groups;

  /// The class or type asked about, by jurisdiction id.
  final Map<String, RecencyGroup> chosen;

  /// Every class and type flown, by jurisdiction id.
  final Map<String, List<RecencyGroup>> recency;
  final CalendarDate asOf;
  final bool collapsed;
  final VoidCallback onToggle;

  /// Called with the index of the licence the tapped rule belongs to.
  final ValueChanged<int> onOpenLicence;

  /// Below, room for the cards' shadows, which are clipped here.
  static const _heroPadding = EdgeInsets.fromLTRB(16, 4, 16, 18);

  @override
  Widget build(BuildContext context) {
    final atRisk = [
      for (final (index, group) in groups.indexed)
        for (final row in group.rows)
          if (row.isAtRisk) (index, group, row),
    ];
    // A tick over a page that checked nothing would read as "current".
    if (groups.every((group) => group.rows.isEmpty)) {
      return const SizedBox.shrink();
    }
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
        if (entry.$3.isNotCurrent) entry,
      for (final entry in atRisk)
        if (!entry.$3.isNotCurrent) entry,
    ];
    // Most of the screen, leaving the edge of the next card to say there is one.
    final cardWidth = min(MediaQuery.sizeOf(context).width - 56, 440.0);
    Widget card((int, CurrencyLicenceGroup, CurrencyDashboardRow) entry) =>
        CurrencyHeroCard(
          row: entry.$3,
          authority: [
            jurisdictionShortLabels[entry.$2.jurisdictionId] ?? entry.$2.label,
            if (chosen[entry.$2.jurisdictionId] case final group?
                when entry.$3.asksAboutClass)
              _groupLabel(group, recency[entry.$2.jurisdictionId]!),
          ].join(' · '),
          asOf: asOf,
          onTap: () => onOpenLicence(entry.$1),
        );

    // Every one in view, with nothing to swipe or fold away.
    if (context.isSitePage) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 26),
        child: CardColumns(
          gap: 16,
          children: [for (final entry in ordered) card(entry)],
        ),
      );
    }

    return Column(
      children: [
        AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: collapsed
              ? const SizedBox(width: double.infinity)
              : ordered.length == 1
              ? Padding(padding: _heroPadding, child: card(ordered.single))
              : SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: _heroPadding,
                  // Every card as tall as the tallest, whatever the text size.
                  child: IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final (i, entry) in ordered.indexed) ...[
                          if (i > 0) const SizedBox(width: 12),
                          SizedBox(width: cardWidth, child: card(entry)),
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

enum _NotCheckedReason {
  /// No rating or medical is entered under the licence.
  nothingHeld(
    'Nothing is checked yet, because no rating or medical is entered under '
    'this licence.',
    addLabel: 'Add ratings and medical',
  ),

  /// The licence is not held yet.
  inTraining(
    "You don't hold this licence yet, so only the medical you need to fly "
    'solo is checked.',
  ),

  /// As [inTraining], where the medical cannot be checked either.
  noDateOfBirth(
    'The medical you need to fly solo is checked once your date of birth is '
    'entered, because how long it lasts depends on your age.',
    addLabel: 'Add date of birth and medical',
  ),
  noFlights(
    'The rules about recent flying are checked once you log your first flight.',
  ),
  noRule('No currency rule applies to what you hold here.');

  const _NotCheckedReason(this.text, {this.addLabel});

  final String text;

  /// On the button to what is missing.
  final String? addLabel;
}

/// Why a licence's page has no rules on it, or only some.
class _NotChecked extends StatelessWidget {
  const _NotChecked({required this.reason});

  final _NotCheckedReason reason;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          reason.text,
          style: Theme.of(
            context,
          ).textTheme.bodyMedium?.copyWith(color: context.inkTiers.muted),
        ),
        if (reason.addLabel case final label?) ...[
          const SizedBox(height: 14),
          AddLicenceButton(label: label),
        ],
      ],
    ),
  );
}

class _LicenceTab extends StatelessWidget {
  const _LicenceTab({required this.group, required this.onlyDocuments});

  final CurrencyLicenceGroup group;

  /// Nothing about recent flying was checked, so nothing may say "current".
  final bool onlyDocuments;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final surfaces = context.surfaces;
    final lapsed = group.rows.where((row) => row.isNotCurrent).length;
    final dueSoon = group.rows.where((row) => row.isAtRisk).length - lapsed;
    final (color, status) = group.rows.isEmpty
        ? (context.inkTiers.muted, 'nothing to check')
        : lapsed > 0
        ? (surfaces.bad, '$lapsed not current')
        : dueSoon > 0
        ? (surfaces.warn, '$dueSoon due soon')
        : (surfaces.ok, onlyDocuments ? 'documents valid' : 'all current');
    return Column(
      children: [
        AuthorityName(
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

/// Which class or type the passenger rules are answered for under one licence,
/// and the way to change what is held under it.
class _LicenceHeading extends StatelessWidget {
  const _LicenceHeading({
    required this.name,
    required this.chosen,
    required this.options,
    required this.onChanged,
  });

  /// Null where a tab already says it.
  final String? name;

  /// Null when none of the rules shown is about a class.
  final RecencyGroup? chosen;

  /// Every class and type flown.
  final List<RecencyGroup> options;

  /// Called with the [RecencyGroup.key] picked.
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: context.inkTiers.muted,
    );
    final chosen = this.chosen;
    final assumption = chosen == null ? null : _assumption(chosen);
    final name = this.name;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 8, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (name != null && chosen != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 0, 8),
              child: Text(name, style: muted),
            ),
          Row(
            children: [
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: chosen != null
                      ? NeuDropdown<String>(
                          value: chosen.key,
                          label:
                              'Passengers in ${_groupLabel(chosen, options)}',
                          options: {
                            for (final g in options)
                              g.key: _groupLabel(g, options),
                          },
                          onChanged: onChanged,
                        )
                      : Padding(
                          padding: const EdgeInsets.only(left: 4),
                          child: Text(name ?? '', style: muted),
                        ),
                ),
              ),
              const SizedBox(width: 8),
              TextButton(
                onPressed: () => Navigator.of(context).push<void>(
                  AppPageRoute(builder: (_) => const PilotRecordScreen()),
                ),
                child: const Text('Edit'),
              ),
            ],
          ),
          if (assumption != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 10, 8, 0),
              child: Text(assumption, style: muted),
            ),
        ],
      ),
    );
  }
}

/// Where a detail was never filled in, the grouping rests on an assumption, so
/// that is said rather than left to look settled. Null when nothing is assumed.
String? _assumption(RecencyGroup group) {
  // Only one is named: a list of aircraft would crowd out the rules.
  String who(List<Aircraft> aircraft) => aircraft.length == 1
      ? aircraft.single.registration
      : '${aircraft.length} aircraft';
  final notes = [
    if (group.unplaced)
      'No class or type rating recorded for ${group.name}.'
    else if (group.unconfirmedClass.isNotEmpty)
      'Assuming ${who(group.unconfirmedClass)} '
          '${group.unconfirmedClass.length == 1 ? 'is' : 'are'} ${group.name}.',
    if (group.unconfirmedQualifications.isNotEmpty)
      'Assuming no tailwheel on ${who(group.unconfirmedQualifications)}.',
  ];
  return notes.isEmpty
      ? null
      : '${notes.join(' ')} Check under Settings, Aircraft.';
}

class _FlightsSheet extends StatelessWidget {
  const _FlightsSheet({
    required this.row,
    required this.title,
    required this.flights,
    required this.sessions,
    this.onOpen,
    this.onOpenSession,
  });

  final String title;

  /// Null when the flights are only there to read.
  final ValueChanged<FlightRecord>? onOpen;
  final ValueChanged<SimulatorSessionRecord>? onOpenSession;

  final CurrencyDashboardRow row;
  final List<FlightRecord> flights;
  final List<SimulatorSessionRecord> sessions;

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
                    _SheetRow(
                      date: context.dateFormat.format(
                        record.flight.logbookDate,
                      ),
                      title: record.flight.route.join(' → '),
                      registration: record.aircraft.registration,
                      onTap: onOpen == null ? null : () => onOpen!(record),
                    ),
                  for (final record in sessions)
                    _SheetRow(
                      date: context.dateFormat.format(record.session.date),
                      title: 'Simulator · ${record.session.device.name}',
                      onTap: onOpenSession == null
                          ? null
                          : () => onOpenSession!(record),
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

/// One flight or simulator session in a [_FlightsSheet]. A null [onTap] leaves
/// it only to read.
class _SheetRow extends StatelessWidget {
  const _SheetRow({
    required this.date,
    required this.title,
    this.registration,
    this.onTap,
  });

  final String date;
  final String title;
  final String? registration;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final ink = context.inkTiers;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: onTap == null ? 6 : 13),
        child: Row(
          children: [
            Text(date, style: AppMonoText.value(ink.medium)),
            const SizedBox(width: 12),
            Expanded(
              child: Text(title, style: Theme.of(context).textTheme.bodyMedium),
            ),
            if (registration case final registration?)
              Text(
                registration,
                style: AppMonoText.value(ink.muted, size: 12.5),
              ),
            if (onTap != null)
              Icon(Icons.chevron_right, size: 18, color: ink.muted),
          ],
        ),
      ),
    );
  }
}
