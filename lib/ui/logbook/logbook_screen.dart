import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/model/flight_duration.dart';
import '../../domain/model/incomplete_flight.dart';
import '../../domain/model/flight_logbook_date.dart';
import '../../domain/model/flight_times.dart';
import '../../domain/repository/flight_read_repository.dart';
import '../../domain/repository/simulator_session_repository.dart';
import '../entry/duplicate_flight_action.dart';
import '../entry/fleet.dart';
import '../entry/missing_facts_label.dart';
import '../entry/new_flight_screen.dart';
import '../io/export_choice_sheet.dart';
import '../providers/aircraft_providers.dart';
import '../providers/flight_records_providers.dart';
import '../providers/jurisdiction_projection_providers.dart';
import '../providers/jurisdiction_providers.dart';
import '../providers/simulator_session_providers.dart';
import '../settings/backup_screen.dart';
import '../sync/sync_screen.dart';
import '../settings/pilot_record_screen.dart';
import '../providers/logbook_export_providers.dart';
import '../simulator/session_display.dart';
import '../simulator/simulator_session_detail_screen.dart';
import '../theme/app_colors.dart';
import '../theme/app_typography.dart';
import '../widgets/large_title_scaffold.dart';
import '../widgets/neu.dart';
import 'delete_flight.dart';
import 'deleted_flights_screen.dart';
import 'flight_detail_screen.dart';
import 'incomplete_flights.dart';
import 'logbook_filter.dart';
import 'logbook_filters_screen.dart';
import 'logbook_view_model.dart';
import '../widgets/date_format.dart';
import '../widgets/duration_text.dart';
import '../widgets/adaptive.dart';
import '../widgets/app_sheet.dart';
import '../site/site_footer.dart';
import '../site/site_page_body.dart';

part 'logbook_table.dart';

/// #57: chronological logbook, primary-jurisdiction figures only — per
/// CLAUDE.md's multi-jurisdiction UX rule, the logbook list is not the
/// place for a jurisdiction toggle. Matches design 1b, one raised card per
/// flight with every figure aligned.
///
/// #56: reads real repository-backed data (drafts and committed flights
/// both — see `logbook_view_model.dart`'s `buildLogbookMonths`) rather than
/// `sample_logbook_data.dart`'s fixture. The `watchFlights` API needs *some*
/// jurisdiction's projection to run at all, so this reads whichever one is
/// available (the primary if one is held) purely as a technical
/// requirement — nothing shown here is jurisdiction-dependent (see
/// `logbook_view_model.dart`'s dartdoc on why `crewRole`/`night` are raw
/// facts, not derived quantities). The "New flight" FAB lives in
/// [AppShell], not here — 1e settled it as a nav-bar fixture, not a
/// per-screen action.
class LogbookScreen extends ConsumerStatefulWidget {
  const LogbookScreen({super.key});

  @override
  ConsumerState<LogbookScreen> createState() => _LogbookScreenState();
}

class _LogbookScreenState extends ConsumerState<LogbookScreen> {
  LogbookScope _scope = LogbookScope.all;
  LogbookFilter get _filter => ref.read(logbookFilterProvider);
  late final _searchController = TextEditingController(
    text: _filter.searchText,
  );
  bool _attentionHidden = false;

  /// Id of the row shown beside the list on a tablet, once one is tapped.
  String? _selectedId;

  /// Keeps the list, with its scroll position, as it moves in and out of a
  /// pane when the tablet is turned.
  final _listKey = GlobalKey();

  /// See [_SlidingRow.openRow].
  final _openRow = ValueNotifier<String?>(null);

  @override
  void initState() {
    super.initState();
    _searchController.addListener(() {
      _setFilter(_filter.copyWith(searchText: _searchController.text));
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    _openRow.dispose();
    super.dispose();
  }

  void _setFilter(LogbookFilter filter) =>
      ref.read(logbookFilterProvider.notifier).set(filter);

  Future<void> _openFilters() async {
    final updated = await openPicker<LogbookFilter>(
      context,
      LogbookFiltersScreen(initial: _filter),
    );
    if (updated != null) _setFilter(updated);
  }

  void _clearAll() {
    _searchController.clear();
    _setFilter(const LogbookFilter());
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(logbookFilterProvider);
    final projectionsAsync = ref.watch(jurisdictionProjectionsProvider);
    if (projectionsAsync.isLoading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (projectionsAsync.hasError) {
      return const Scaffold(
        body: EmptyStateMessage(
          icon: Icons.error_outline,
          headline: 'Logbook could not be loaded',
          caption: 'Something went wrong reading the logbook.',
        ),
      );
    }
    final projections = projectionsAsync.requireValue;
    final primaryId = ref
        .watch(primaryJurisdictionIdProvider)
        .maybeWhen(data: (id) => id, orElse: () => null);
    // Without a licence any will do: nothing it works out is shown.
    final projection =
        projections[primaryId] ??
        projections.values.firstOrNull ??
        ref.watch(easaProjectionProvider).value;
    if (projection == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final draftsAsync = ref.watch(draftFlightRecordsProvider);
    final committedAsync = ref.watch(
      committedFlightRecordsProvider((projection, _filter.toFlightQuery())),
    );
    if (draftsAsync.isLoading || committedAsync.isLoading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (draftsAsync.hasError || committedAsync.hasError) {
      return const Scaffold(
        body: EmptyStateMessage(
          icon: Icons.error_outline,
          headline: 'Logbook could not be loaded',
          caption: 'Something went wrong reading the logbook.',
        ),
      );
    }

    final allSessions =
        ref.watch(simulatorSessionsProvider).value ??
        const <SimulatorSessionRecord>[];
    // The last session may have been deleted while only sessions were shown.
    if (allSessions.isEmpty && _scope == LogbookScope.simulator) {
      _scope = LogbookScope.all;
    }
    final sessions = [
      if (_scope.includesSessions)
        for (final record in allSessions)
          if (_filter.matchesSession(record.session)) record,
    ];

    // `committedAsync` is already SQL-narrowed by `_filter.toFlightQuery()`
    // (date range, aircraft, aerodrome, capacity); `.matches` is the single
    // source of truth (see its own dartdoc) applied uniformly on top —
    // drafts never went through any SQL filtering to begin with.
    final drafts = [
      if (_scope.includesAccepted)
        ...draftsAsync.requireValue.where(_filter.matches),
    ];
    final committed = [
      if (_scope.includesAccepted)
        ...committedAsync.requireValue.where(_filter.matches),
    ];
    final incomplete = [
      if (_scope.includesDrafts)
        for (final record
            in ref.watch(incompleteFlightsProvider).value ??
                const <IncompleteFlightRecord>[])
          if (_filter.matchesIncomplete(record.flight)) record,
    ];
    final count = drafts.length + committed.length + incomplete.length;

    if (count + sessions.length == 0 &&
        _scope == LogbookScope.all &&
        _filter.isEmpty) {
      return Scaffold(
        body: Column(
          children: [
            const TabHeader(title: 'Logbook', wordmark: true),
            Expanded(
              child: EmptyStateMessage(
                icon: Icons.menu_book_outlined,
                headline: 'No flights logged yet',
                caption: 'Flights you log will appear here, newest first.',
                action: Column(
                  children: [
                    if (projections.isEmpty) const AddLicenceButton(),
                    const DeletedFlightsLink(),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    }

    final months = buildLogbookMonths(
      drafts,
      committed,
      incompleteFlights: incomplete,
      sessions: sessions,
      projections: projections,
    );
    final totalTime = FlightDuration.sum([
      for (final record in drafts) record.flight.blockTime,
      for (final record in committed) record.flight.blockTime,
    ]);
    final awaitingSignatureCount = [
      ...drafts,
      ...committed,
    ].where(isPendingCountersignature).length;

    final header = _LogbookHeader(
      flightCount: count,
      totalTime: Duration(minutes: totalTime.inMinutes),
      filtered: !_filter.isEmpty,
      sessionsOnly: _scope == LogbookScope.simulator,
      sessionCount: sessions.length,
      simulatorTime: Duration(
        minutes: FlightDuration.sum([
          for (final record in sessions) record.session.totalTime,
        ]).inMinutes,
      ),
    );
    final search = _SearchAndFilterRow(
      controller: _searchController,
      onOpenFilters: _openFilters,
    );
    Widget scopes({required bool expand}) => NeuSegmented<LogbookScope>(
      value: _scope,
      options: {
        for (final scope in LogbookScope.values)
          if (scope != LogbookScope.simulator || allSessions.isNotEmpty)
            scope: scope.label,
      },
      onChanged: (scope) => setState(() => _scope = scope),
      expand: expand,
    );
    final notices = <Widget>[
      if (!_filter.isEmpty)
        _ActiveFiltersRow(
          filter: _filter,
          onChanged: _setFilter,
          onClearAll: _clearAll,
        ),
      const SyncNotice(),
      const BackupReminder(),
      if (awaitingSignatureCount > 0 || incomplete.isNotEmpty)
        _AttentionBanner(
          awaitingSignatureCount: awaitingSignatureCount,
          incompleteCount: incomplete.length,
          collapsed: _attentionHidden,
          onToggle: () => setState(() => _attentionHidden = !_attentionHidden),
        ),
    ];
    final nothing = Padding(
      padding: const EdgeInsets.all(32),
      child: Center(
        child: Text(
          switch (_scope) {
            _ when !_filter.isEmpty =>
              _scope == LogbookScope.simulator
                  ? 'No sessions match these filters.'
                  : 'No flights match these filters.',
            LogbookScope.accepted => 'No accepted flights yet.',
            _ => 'No drafts. Nothing needs information.',
          },
          textAlign: TextAlign.center,
          style: Theme.of(
            context,
          ).textTheme.bodyMedium?.copyWith(color: context.inkTiers.muted),
        ),
      ),
    );

    if (context.isSitePage && context.isTablet) {
      return _LogbookTable(
        header: header,
        toolbar: Row(
          children: [
            Expanded(child: search),
            Padding(
              padding: const EdgeInsets.fromLTRB(0, 6, 16, 14),
              child: scopes(expand: false),
            ),
          ],
        ),
        notices: notices,
        months: months,
        empty: nothing,
      );
    }

    final openRows = [
      for (final month in months)
        for (final row in month.flights)
          if (row is! IncompleteRowView) row,
    ];
    // Until a row is tapped, and once the tapped one is deleted or filtered
    // out, the newest is shown.
    final selected = !context.hasTwoPanes
        ? null
        : openRows.where((row) => row.id == _selectedId).firstOrNull ??
              openRows.firstOrNull;
    final ValueChanged<String>? onSelect = !context.hasTwoPanes
        ? null
        : (id) => setState(() => _selectedId = id);

    final list = Column(
      key: _listKey,
      children: [
        header,
        Expanded(
          child: CustomScrollView(
            slivers: [
              SliverToBoxAdapter(child: search),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
                  child: scopes(expand: true),
                ),
              ),
              for (final notice in notices) SliverToBoxAdapter(child: notice),
              if (months.isEmpty) SliverToBoxAdapter(child: nothing),
              for (final month in months) ...[
                SliverToBoxAdapter(child: _MonthHeader(month: month)),
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  sliver: SliverList.separated(
                    itemCount: month.flights.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 11),
                    itemBuilder: (context, index) =>
                        switch (month.flights[index]) {
                          final FlightRowView flight => _SlidingRow(
                            key: ValueKey(flight.id),
                            id: flight.id,
                            openRow: _openRow,
                            actions: _flightActions(context, flight.record),
                            child: _FlightRow(
                              flight: flight,
                              selected: flight.id == selected?.id,
                              onSelect: onSelect,
                            ),
                          ),
                          IncompleteRowView(:final record) => _SlidingRow(
                            key: ValueKey(record.id),
                            id: record.id,
                            openRow: _openRow,
                            actions: [
                              _deleteAction(
                                context,
                                () => deleteIncompleteFlight(context, record),
                              ),
                            ],
                            child: _IncompleteRow(record: record),
                          ),
                          SessionRowView(:final record) => _SlidingRow(
                            key: ValueKey(record.id),
                            id: record.id,
                            openRow: _openRow,
                            actions: [
                              _deleteAction(
                                context,
                                () => deleteSession(context, record.id),
                              ),
                            ],
                            child: _SessionRow(
                              record: record,
                              selected: record.id == selected?.id,
                              onSelect: onSelect,
                            ),
                          ),
                        },
                  ),
                ),
              ],
              const SliverPadding(
                padding: EdgeInsets.only(top: 20, bottom: 56),
                sliver: SliverToBoxAdapter(child: DeletedFlightsLink()),
              ),
            ],
          ),
        ),
      ],
    );
    if (!context.hasTwoPanes) return Scaffold(body: list);
    return Scaffold(
      body: Row(
        children: [
          SizedBox(width: _listWidth(context), child: list),
          VerticalDivider(width: 1, color: context.surfaces.hairline),
          Expanded(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: readableWidth),
                // Its list must not answer to the logbook's scrolling.
                child: PrimaryScrollController.none(
                  child: switch (selected) {
                    final FlightRowView flight => FlightDetailScreen(
                      key: ValueKey(flight.id),
                      record: flight.record,
                      isDraft: flight.isDraft,
                      pane: true,
                    ),
                    SessionRowView(:final record) =>
                      SimulatorSessionDetailScreen(
                        key: ValueKey(record.id),
                        record: record,
                        pane: true,
                      ),
                    _ => const SizedBox.shrink(),
                  },
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A little under half of a small tablet, and no wider than a row needs.
double _listWidth(BuildContext context) =>
    (MediaQuery.sizeOf(context).width * 0.4).clamp(380, 480);

class _LogbookHeader extends StatelessWidget {
  const _LogbookHeader({
    required this.flightCount,
    required this.totalTime,
    required this.filtered,
    required this.sessionsOnly,
    required this.sessionCount,
    required this.simulatorTime,
  });

  /// Whether the list holds simulator sessions alone, so that they are what
  /// the header counts. Otherwise it counts flights alone.
  final bool sessionsOnly;
  final int sessionCount;
  final Duration simulatorTime;

  final int flightCount;
  final Duration totalTime;

  /// #64: "result count and filtered totals shown" — [flightCount]/
  /// [totalTime] are already the filtered figures whenever a filter is
  /// active; this only controls the small "matching" label so it's never
  /// mistaken for the whole logbook's own totals.
  final bool filtered;

  @override
  Widget build(BuildContext context) {
    final figure = AppMonoText.value(
      Theme.of(context).colorScheme.onSurface,
      size: 14,
      weight: FontWeight.w600,
    );
    final count = sessionsOnly ? sessionCount : flightCount;
    final noun = sessionsOnly ? 'session' : 'flight';
    return TabHeader(
      title: 'Logbook',
      wordmark: true,
      trailing: Text.rich(
        TextSpan(
          children: [
            TextSpan(text: '$count', style: figure),
            TextSpan(
              text: switch (count) {
                _ when filtered => ' matching · ',
                1 => ' $noun · ',
                _ => ' ${noun}s · ',
              },
              style: AppMonoText.value(context.inkTiers.muted, size: 11.5),
            ),
            TextSpan(
              text: formatHoursMinutes(
                sessionsOnly ? simulatorTime : totalTime,
              ),
              style: figure,
            ),
          ],
        ),
      ),
    );
  }
}

class _SearchAndFilterRow extends StatelessWidget {
  const _SearchAndFilterRow({
    required this.controller,
    required this.onOpenFilters,
  });

  final TextEditingController controller;
  final VoidCallback onOpenFilters;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final surfaces = context.surfaces;
    final ink = context.inkTiers;

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 6, 20, 14),
      child: NeuWell(
        radius: 22,
        child: Row(
          children: [
            const SizedBox(width: 14),
            Icon(Icons.search, size: 18, color: ink.faint),
            const SizedBox(width: 9),
            Expanded(
              child: TextField(
                controller: controller,
                style: theme.textTheme.bodyMedium,
                decoration: const InputDecoration(
                  isDense: true,
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  contentPadding: EdgeInsets.symmetric(vertical: 12),
                  hintText: 'Registration, aerodrome, remark…',
                ),
              ),
            ),
            Container(width: 1, height: 18, color: surfaces.hairline),
            InkWell(
              onTap: onOpenFilters,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 13, 14, 13),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.filter_list, size: 17, color: surfaces.link),
                    const SizedBox(width: 6),
                    Text(
                      'Filters',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: surfaces.link,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// #64: "Filters combinable and the active set clearly visible" — one
/// removable chip per active dimension (free text excluded — it's already
/// visible in the search box itself) plus a blanket "Clear all".
class _ActiveFiltersRow extends StatelessWidget {
  const _ActiveFiltersRow({
    required this.filter,
    required this.onChanged,
    required this.onClearAll,
  });

  final LogbookFilter filter;
  final ValueChanged<LogbookFilter> onChanged;
  final VoidCallback onClearAll;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final ink = context.inkTiers;

    final chips = <(String, LogbookFilter)>[
      if (filter.from != null)
        (
          'From ${context.dateFormat.format(filter.from!)}',
          filter.copyWith(clearFrom: true),
        ),
      if (filter.to != null)
        (
          'To ${context.dateFormat.format(filter.to!)}',
          filter.copyWith(clearTo: true),
        ),
      if (filter.aircraftLabel != null)
        (filter.aircraftLabel!, filter.copyWith(clearAircraft: true)),
      if (filter.aerodromeIdentifier != null)
        (filter.aerodromeIdentifier!, filter.copyWith(clearAerodrome: true)),
      if (filter.ifrFlightPlanFiled != null)
        (
          filter.ifrFlightPlanFiled! ? 'IFR' : 'Not IFR',
          filter.copyWith(clearIfr: true),
        ),
      if (filter.hasNightFlying != null)
        (
          filter.hasNightFlying! ? 'Night' : 'Day only',
          filter.copyWith(clearNight: true),
        ),
      if (filter.capacity != null)
        ('Capacity filters', filter.copyWith(clearCapacity: true)),
    ];

    if (chips.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
      child: Wrap(
        spacing: 7,
        runSpacing: 7,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (final (label, next) in chips)
            Semantics(
              label: 'Remove $label filter',
              button: true,
              excludeSemantics: true,
              child: InkWell(
                onTap: () => onChanged(next),
                borderRadius: BorderRadius.circular(14),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: scheme.primary.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        label,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.primary,
                          fontSize: 11,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(Icons.close, size: 12, color: scheme.primary),
                    ],
                  ),
                ),
              ),
            ),
          for (final (label, onTap) in [
            ('Clear all', onClearAll),
            // An export prints every flight in its dates, so the other filters
            // give it nothing to start from.
            if (filter.from != null || filter.to != null)
              ('Export these dates', () => showExportChoice(context)),
          ])
            InkWell(
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Text(
                  label,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: ink.muted,
                    fontSize: 11,
                    decoration: TextDecoration.underline,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The "N flights need attention" banner — 1b's answer to "not current, no
/// explanation is a bug": every flight it counts is broken out by reason
/// rather than folded into one number.
class _AttentionBanner extends StatelessWidget {
  const _AttentionBanner({
    required this.awaitingSignatureCount,
    required this.incompleteCount,
    required this.collapsed,
    required this.onToggle,
  });

  final int awaitingSignatureCount;

  /// Imported entries still missing a required fact. Their chip opens the list
  /// of all of them, where one can also be deleted.
  final int incompleteCount;

  /// Folded down to its first line. The count stays, so hiding the detail
  /// never hides that something is waiting.
  final bool collapsed;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final semantic = context.semanticColors;
    final surfaces = context.surfaces;
    final needsAttention = awaitingSignatureCount + incompleteCount;

    return Container(
      margin: context.isSitePage
          ? const EdgeInsets.fromLTRB(16, 0, 16, 4)
          : const EdgeInsets.fromLTRB(20, 0, 20, 4),
      decoration: BoxDecoration(
        color: semantic.currencyWarningSurface,
        border: Border.all(color: surfaces.warningEdge.withValues(alpha: 0.35)),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const SizedBox(width: 14),
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: surfaces.warningEdge,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  needsAttention == 1
                      ? '1 flight needs attention'
                      : '$needsAttention flights need attention',
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: semantic.currencyWarning,
                  ),
                ),
              ),
              InkWell(
                onTap: onToggle,
                borderRadius: BorderRadius.circular(12),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 13,
                  ),
                  child: Text(
                    collapsed ? 'Show' : 'Hide',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: semantic.currencyWarning,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (!collapsed)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 13),
              child: Wrap(
                spacing: 9,
                runSpacing: 9,
                children: [
                  if (awaitingSignatureCount > 0)
                    _AttentionChip(
                      count: awaitingSignatureCount,
                      label: 'awaiting signature',
                    ),
                  if (incompleteCount > 0)
                    _AttentionChip(
                      count: incompleteCount,
                      label: incompleteCount == 1
                          ? 'needs information'
                          : 'need information',
                      onTap: () => Navigator.of(context).push<void>(
                        AppPageRoute(
                          builder: (_) => const IncompleteFlightsScreen(),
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

class _AttentionChip extends StatelessWidget {
  const _AttentionChip({required this.count, required this.label, this.onTap});

  final int count;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final color = context.semanticColors.currencyWarning;
    return NeuCard(
      radius: 16,
      depth: NeuDepth.small,
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
      onTap: onTap,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '$count',
            style: AppMonoText.value(color, size: 12, weight: FontWeight.w600),
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              style: Theme.of(
                context,
              ).textTheme.labelMedium?.copyWith(color: color),
            ),
          ),
          if (onTap != null) Icon(Icons.chevron_right, size: 15, color: color),
        ],
      ),
    );
  }
}

class _MonthHeader extends StatelessWidget {
  const _MonthHeader({required this.month});

  final LogbookMonth month;

  @override
  Widget build(BuildContext context) => SectionCaps(
    month.label,
    padding: const EdgeInsets.fromLTRB(24, 20, 24, 11),
    trailing: _MonthTotals(month: month),
  );
}

class _MonthTotals extends StatelessWidget {
  const _MonthTotals({required this.month});

  final LogbookMonth month;

  @override
  Widget build(BuildContext context) => Text(
    [
      if (month.runningCount > 0) ...[
        '${month.runningCount}',
        formatHoursMinutes(month.runningTotal),
      ],
      if (month.simulatorTotal > Duration.zero)
        'sim ${formatHoursMinutes(month.simulatorTotal)}',
    ].join(' · '),
    style: AppMonoText.value(context.inkTiers.muted, size: 11.5),
  );
}

/// One choice behind a [_SlidingRow].
typedef _RowAction = ({
  String label,
  IconData icon,
  Gradient background,
  Color ink,
  VoidCallback onTap,
});

/// "Repeat" and "Reverse", which repeats it the other way round, then "Delete".
List<_RowAction> _flightActions(BuildContext context, FlightRecord record) {
  final surfaces = context.surfaces;
  return [
    (
      label: 'Repeat',
      icon: Icons.add,
      background: surfaces.accentGradient,
      ink: surfaces.onAccent,
      onTap: () => openRepeatedFlight(context, record),
    ),
    if (reversingChangesRoute(record))
      (
        label: 'Reverse',
        icon: Icons.swap_horiz,
        background: LinearGradient(
          colors: [surfaces.secondAction, surfaces.secondAction],
        ),
        ink: Colors.white,
        onTap: () => openRepeatedFlight(context, record, reversed: true),
      ),
    _deleteAction(context, () => deleteFlight(context, record)),
  ];
}

_RowAction _deleteAction(BuildContext context, VoidCallback onTap) {
  final scheme = Theme.of(context).colorScheme;
  return (
    label: 'Delete',
    icon: Icons.delete_outline,
    background: LinearGradient(colors: [scheme.error, scheme.error]),
    ink: scheme.onError,
    onTap: onTap,
  );
}

/// A row that slides left to offer [actions]. They are also announced as
/// actions, since a swipe alone cannot be found by a screen reader.
class _SlidingRow extends StatefulWidget {
  const _SlidingRow({
    super.key,
    required this.id,
    required this.openRow,
    required this.actions,
    required this.child,
  });

  final String id;

  /// Id of the row currently slid open, shared by the list so that opening one
  /// closes the last.
  final ValueNotifier<String?> openRow;

  final List<_RowAction> actions;
  final Widget child;

  @override
  State<_SlidingRow> createState() => _SlidingRowState();
}

class _SlidingRowState extends State<_SlidingRow>
    with SingleTickerProviderStateMixin {
  static const _actionWidth = 88.0;

  late final _slide = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 180),
  );

  double get _actionsWidth => _actionWidth * widget.actions.length;

  @override
  void initState() {
    super.initState();
    widget.openRow.addListener(_closeIfAnotherOpened);
  }

  @override
  void dispose() {
    widget.openRow.removeListener(_closeIfAnotherOpened);
    _slide.dispose();
    super.dispose();
  }

  void _closeIfAnotherOpened() {
    if (widget.openRow.value != widget.id) _slide.reverse();
  }

  void _onDragEnd(DragEndDetails details) {
    final velocity = details.primaryVelocity ?? 0;
    final open = velocity < -200 || (velocity < 200 && _slide.value > 0.4);
    if (open) {
      widget.openRow.value = widget.id;
      _slide.forward();
    } else {
      _slide.reverse();
    }
  }

  void _choose(_RowAction action) {
    _slide.reverse();
    action.onTap();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      customSemanticsActions: {
        for (final action in widget.actions)
          CustomSemanticsAction(label: action.label): () => _choose(action),
      },
      child: GestureDetector(
        onHorizontalDragUpdate: (details) =>
            _slide.value -= (details.primaryDelta ?? 0) / _actionsWidth,
        onHorizontalDragEnd: _onDragEnd,
        child: AnimatedBuilder(
          animation: _slide,
          child: widget.child,
          builder: (context, row) => Stack(
            children: [
              // Only built while showing, so its colour never fringes the
              // rounded corners of a closed row.
              if (_slide.value > 0)
                Positioned.fill(
                  child: Material(
                    color: widget.actions.first.background.colors.first,
                    borderRadius: BorderRadius.circular(18),
                    clipBehavior: Clip.antiAlias,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        for (final action in widget.actions)
                          _RowActionButton(
                            action: action,
                            width: _actionWidth,
                            onTap: () => _choose(action),
                          ),
                      ],
                    ),
                  ),
                ),
              Transform.translate(
                offset: Offset(-_slide.value * _actionsWidth, 0),
                child: row,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RowActionButton extends StatelessWidget {
  const _RowActionButton({
    required this.action,
    required this.width,
    required this.onTap,
  });

  final _RowAction action;
  final double width;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Ink(
      width: width,
      decoration: BoxDecoration(gradient: action.background),
      child: InkWell(
        onTap: onTap,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(action.icon, size: 20, color: action.ink),
            Flexible(
              child: Text(
                action.label,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: action.ink,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0,
                  height: 1.15,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FlightRow extends StatelessWidget {
  const _FlightRow({
    required this.flight,
    required this.selected,
    required this.onSelect,
  });

  final FlightRowView flight;

  /// Shown in the pane beside the list.
  final bool selected;

  /// Called with the row's id where there is a pane to show it in. Null opens
  /// it as a page.
  final ValueChanged<String>? onSelect;

  bool get _isFlagged => flight.badges.contains(FlightRowBadge.unsigned);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final ink = context.inkTiers;
    final detail = theme.textTheme.bodySmall?.copyWith(
      color: ink.muted,
      fontSize: 12,
    );

    return NeuCard(
      radius: 18,
      outline: selected
          ? context.surfaces.link
          : _isFlagged
          ? context.surfaces.warningEdge
          : null,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      onTap: () => onSelect != null
          ? onSelect!(flight.id)
          : Navigator.of(context).push<void>(
              AppPageRoute(
                builder: (_) => FlightDetailScreen(
                  record: flight.record,
                  isDraft: flight.isDraft,
                ),
              ),
            ),
      // #65: "reachable... from the list" without going through detail first.
      onLongPress: () => showDuplicateFlightMenu(context, flight.record),
      child: Row(
        children: [
          _DateColumn(day: flight.day, monthAbbrev: flight.monthAbbrev),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 7,
                  runSpacing: 5,
                  children: [
                    Text(
                      flight.route.join(' → '),
                      style: AppMonoText.value(
                        scheme.onSurface,
                        size: 14.5,
                        weight: FontWeight.w600,
                      ),
                    ),
                    for (final badge in flight.badges) _RowBadge(badge: badge),
                  ],
                ),
                const SizedBox(height: 4),
                Text.rich(
                  TextSpan(
                    style: detail,
                    children: [
                      TextSpan(
                        text: flight.registration,
                        style: AppMonoText.value(ink.muted, size: 11.5),
                      ),
                      TextSpan(text: ' · ${flight.crewRole}'),
                      if (flight.crewNote case final note?)
                        TextSpan(text: ' · $note'),
                    ],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          _TimeColumn(flight: flight),
        ],
      ),
    );
  }
}

class _DateColumn extends StatelessWidget {
  const _DateColumn({required this.day, required this.monthAbbrev});

  final int day;
  final String monthAbbrev;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 32),
      child: Column(
        children: [
          Text(
            '$day'.padLeft(2, '0'),
            style: AppMonoText.value(
              theme.colorScheme.onSurface,
              size: 15,
              weight: FontWeight.w600,
            ),
          ),
          Text(
            monthAbbrev,
            style: theme.textTheme.labelSmall?.copyWith(
              color: context.inkTiers.muted,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

List<RequiredFact> _missingFrom(WidgetRef ref, IncompleteFlight flight) =>
    flight.missing(
      aircraftKnown:
          findFleetAircraft(
            ref.watch(aircraftRecordsProvider).value ?? const [],
            flight.aircraftRegistration,
          ) !=
          null,
    );

/// An imported entry waiting for information. Opens the entry form filled in
/// with what it does have, and shows no time because it counts towards none.
class _IncompleteRow extends ConsumerWidget {
  const _IncompleteRow({required this.record});

  final IncompleteFlightRecord record;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final ink = context.inkTiers;
    final semantic = context.semanticColors;
    final flight = record.flight;
    final date = incompleteFlightDate(flight);
    final registration = flight.aircraftRegistration;
    final missing = _missingFrom(ref, flight);

    return NeuCard(
      radius: 18,
      outline: context.surfaces.warningEdge,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      onTap: () => Navigator.of(context).push<void>(
        AppPageRoute(builder: (_) => NewFlightScreen.complete(record: record)),
      ),
      child: Row(
        children: [
          if (date != null) ...[
            _DateColumn(
              day: dayAndMonth(date).$1,
              monthAbbrev: dayAndMonth(date).$2,
            ),
            const SizedBox(width: 14),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 7,
                  runSpacing: 5,
                  children: [
                    Text(
                      flight.route.isEmpty
                          ? 'No route'
                          : flight.route.join(' → '),
                      style: AppMonoText.value(
                        theme.colorScheme.onSurface,
                        size: 14.5,
                        weight: FontWeight.w600,
                      ),
                    ),
                    NeuTag(
                      'DRAFT',
                      color: semantic.currencyWarningSurface,
                      ink: semantic.currencyWarning,
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  registration.isEmpty ? 'No aircraft' : registration,
                  style: AppMonoText.value(ink.muted, size: 11.5),
                ),
                const SizedBox(height: 2),
                Text(
                  missingFactsLabel(missing),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: semantic.currencyWarning,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            'NOT\nCOUNTED',
            textAlign: TextAlign.right,
            style: theme.textTheme.labelSmall?.copyWith(
              color: ink.muted,
              height: 1.15,
            ),
          ),
        ],
      ),
    );
  }
}

/// A simulator session. Its time is labelled as such, because it is not part of
/// the flight time above it.
class _SessionRow extends StatelessWidget {
  const _SessionRow({
    required this.record,
    required this.selected,
    required this.onSelect,
  });

  final SimulatorSessionRecord record;

  /// Both as in [_FlightRow].
  final bool selected;
  final ValueChanged<String>? onSelect;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ink = context.inkTiers;
    final session = record.session;
    final unsigned = isSessionUnsigned(session);
    final (day, month) = dayAndMonth(session.date);
    final title = sessionTitle(session);

    return NeuCard(
      radius: 18,
      outline: selected ? context.surfaces.link : null,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      onTap: () => onSelect != null
          ? onSelect!(record.id)
          : Navigator.of(context).push<void>(
              AppPageRoute(
                builder: (_) => SimulatorSessionDetailScreen(record: record),
              ),
            ),
      child: Row(
        children: [
          _DateColumn(day: day, monthAbbrev: month),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 7,
                  runSpacing: 5,
                  children: [
                    Text(
                      title,
                      style: AppMonoText.value(
                        theme.colorScheme.onSurface,
                        size: 14.5,
                        weight: FontWeight.w600,
                      ),
                    ),
                    if (record.isDraft)
                      const _RowBadge(badge: FlightRowBadge.notExported),
                    if (unsigned)
                      const _RowBadge(badge: FlightRowBadge.unsigned),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  [
                    if (title != session.device.name) session.device.name,
                    sessionRoleLabel(session.role),
                    if (session.remarks.isNotEmpty) session.remarks,
                  ].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: ink.muted,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                session.totalTime.text,
                style: AppMonoText.value(
                  ink.muted,
                  size: 16,
                  weight: FontWeight.w600,
                ),
              ),
              Text(
                'SIMULATOR',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: ink.muted,
                  height: 1.15,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _RowBadge extends StatelessWidget {
  const _RowBadge({required this.badge});

  final FlightRowBadge badge;

  @override
  Widget build(BuildContext context) {
    final semantic = context.semanticColors;
    NeuTag attention(String label) => NeuTag(
      label,
      color: semantic.currencyWarningSurface,
      ink: semantic.currencyWarning,
    );
    return switch (badge) {
      FlightRowBadge.notExported => const NeuTag('NOT EXPORTED'),
      FlightRowBadge.unsigned => attention('UNSIGNED'),
      FlightRowBadge.mismatch => attention('MISMATCH'),
      FlightRowBadge.night => NeuTag(
        'NIGHT',
        color: semantic.nightBadgeSurface,
        ink: semantic.nightBadgeText,
      ),
      FlightRowBadge.ifr => const NeuTag('IFR'),
    };
  }
}

class _TimeColumn extends StatelessWidget {
  const _TimeColumn({required this.flight});

  final FlightRowView flight;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final ink = context.inkTiers;

    final (
      Color value,
      String label,
      Color labelColor,
    ) = switch (flight.timeState) {
      FlightTimeState.block => (scheme.onSurface, 'BLOCK', ink.muted),
      FlightTimeState.notYetCreditable => (
        ink.muted,
        'NOT YET\nCREDITABLE',
        context.surfaces.warn,
      ),
      FlightTimeState.overridden => (
        scheme.onSurface,
        'OVERRIDDEN',
        context.semanticColors.overriddenText,
      ),
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(
          formatHoursMinutes(flight.totalTime),
          style: AppMonoText.value(value, size: 16, weight: FontWeight.w600),
        ),
        Text(
          label,
          textAlign: TextAlign.right,
          style: theme.textTheme.labelSmall?.copyWith(
            color: labelColor,
            height: 1.15,
          ),
        ),
      ],
    );
  }
}
