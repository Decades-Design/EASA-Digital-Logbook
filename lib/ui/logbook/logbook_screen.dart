import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/model/flight_duration.dart';
import '../../domain/model/flight_times.dart';
import '../entry/duplicate_flight_action.dart';
import '../providers/flight_records_providers.dart';
import '../providers/jurisdiction_projection_providers.dart';
import '../providers/jurisdiction_providers.dart';
import '../settings/pilot_record_screen.dart';
import '../theme/app_colors.dart';
import '../theme/app_typography.dart';
import '../widgets/large_title_scaffold.dart';
import '../widgets/neu.dart';
import 'flight_detail_screen.dart';
import 'incomplete_flights.dart';
import 'logbook_filter.dart';
import 'logbook_filters_screen.dart';
import 'logbook_view_model.dart';
import '../widgets/date_format.dart';
import '../widgets/duration_text.dart';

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
  LogbookFilter _filter = const LogbookFilter();
  final _searchController = TextEditingController();
  bool _attentionHidden = false;

  /// See [_RepeatableRow.openRow].
  final _openRow = ValueNotifier<String?>(null);

  @override
  void initState() {
    super.initState();
    _searchController.addListener(() {
      setState(
        () => _filter = _filter.copyWith(searchText: _searchController.text),
      );
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    _openRow.dispose();
    super.dispose();
  }

  Future<void> _openFilters() async {
    final updated = await Navigator.of(context).push<LogbookFilter>(
      MaterialPageRoute(builder: (_) => LogbookFiltersScreen(initial: _filter)),
    );
    if (updated != null) {
      setState(() => _filter = updated);
    }
  }

  void _clearAll() {
    _searchController.clear();
    setState(() => _filter = const LogbookFilter());
  }

  @override
  Widget build(BuildContext context) {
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
    if (projections.isEmpty) {
      return const Scaffold(
        body: SafeArea(
          child: EmptyStateMessage(
            icon: Icons.menu_book_outlined,
            headline: 'No licence on file yet',
            caption: 'The logbook opens once you add a rating you hold.',
            action: AddLicenceButton(),
          ),
        ),
      );
    }
    final primaryId = ref
        .watch(primaryJurisdictionIdProvider)
        .maybeWhen(data: (id) => id, orElse: () => null);
    final projection = projections[primaryId] ?? projections.values.first;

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

    // `committedAsync` is already SQL-narrowed by `_filter.toFlightQuery()`
    // (date range, aircraft, aerodrome, capacity); `.matches` is the single
    // source of truth (see its own dartdoc) applied uniformly on top —
    // drafts never went through any SQL filtering to begin with.
    final drafts = draftsAsync.requireValue.where(_filter.matches).toList();
    final committed = committedAsync.requireValue
        .where(_filter.matches)
        .toList();

    if (drafts.isEmpty && committed.isEmpty && _filter.isEmpty) {
      return const Scaffold(
        body: Column(
          children: [
            TabHeader(title: 'Logbook'),
            IncompleteFlightsNotice(
              consequence: 'Tap to fill in what is missing.',
              margin: EdgeInsets.fromLTRB(16, 12, 16, 0),
            ),
            Expanded(
              child: EmptyStateMessage(
                icon: Icons.menu_book_outlined,
                headline: 'No flights logged yet',
                caption: 'Flights you log will appear here, newest first.',
              ),
            ),
          ],
        ),
      );
    }

    final incompleteCount =
        ref.watch(incompleteFlightsProvider).value?.length ?? 0;
    final months = buildLogbookMonths(
      drafts,
      committed,
      projections: projections,
    );
    final flightCount = drafts.length + committed.length;
    final totalTime = FlightDuration.sum([
      for (final record in drafts) record.flight.blockTime,
      for (final record in committed) record.flight.blockTime,
    ]);
    final awaitingSignatureCount = committed
        .where(isPendingCountersignature)
        .length;

    return Scaffold(
      body: Column(
        children: [
          _LogbookHeader(
            flightCount: flightCount,
            totalTime: Duration(minutes: totalTime.inMinutes),
            filtered: !_filter.isEmpty,
          ),
          Expanded(
            child: CustomScrollView(
              slivers: [
                SliverToBoxAdapter(
                  child: _SearchAndFilterRow(
                    controller: _searchController,
                    onOpenFilters: _openFilters,
                  ),
                ),
                if (!_filter.isEmpty)
                  SliverToBoxAdapter(
                    child: _ActiveFiltersRow(
                      filter: _filter,
                      onChanged: (updated) => setState(() => _filter = updated),
                      onClearAll: _clearAll,
                    ),
                  ),
                if (drafts.isNotEmpty ||
                    awaitingSignatureCount > 0 ||
                    incompleteCount > 0)
                  SliverToBoxAdapter(
                    child: _AttentionBanner(
                      draftCount: drafts.length,
                      awaitingSignatureCount: awaitingSignatureCount,
                      incompleteCount: incompleteCount,
                      collapsed: _attentionHidden,
                      onToggle: () =>
                          setState(() => _attentionHidden = !_attentionHidden),
                    ),
                  ),
                if (months.isEmpty)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.all(32),
                      child: Center(
                        child: Text(
                          'No flights match these filters.',
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(color: context.inkTiers.muted),
                        ),
                      ),
                    ),
                  ),
                for (final month in months) ...[
                  SliverToBoxAdapter(child: _MonthHeader(month: month)),
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    sliver: SliverList.separated(
                      itemCount: month.flights.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 11),
                      itemBuilder: (context, index) => _RepeatableRow(
                        key: ValueKey(month.flights[index].id),
                        flight: month.flights[index],
                        openRow: _openRow,
                      ),
                    ),
                  ),
                ],
                const SliverPadding(padding: EdgeInsets.only(bottom: 56)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _LogbookHeader extends StatelessWidget {
  const _LogbookHeader({
    required this.flightCount,
    required this.totalTime,
    required this.filtered,
  });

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
    return TabHeader(
      title: 'Logbook',
      trailing: Text.rich(
        TextSpan(
          children: [
            TextSpan(text: '$flightCount', style: figure),
            TextSpan(
              text: filtered ? ' matching · ' : ' flights · ',
              style: AppMonoText.value(context.inkTiers.muted, size: 11.5),
            ),
            TextSpan(text: formatHoursMinutes(totalTime), style: figure),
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
          InkWell(
            onTap: onClearAll,
            child: Text(
              'Clear all',
              style: theme.textTheme.labelMedium?.copyWith(
                color: ink.muted,
                fontSize: 11,
                decoration: TextDecoration.underline,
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
    required this.draftCount,
    required this.awaitingSignatureCount,
    required this.incompleteCount,
    required this.collapsed,
    required this.onToggle,
  });

  final int draftCount;
  final int awaitingSignatureCount;

  /// Imported entries still missing a required fact. They are not in the
  /// flight count above the list, so their chip opens them.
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
    final needsAttention =
        draftCount + awaitingSignatureCount + incompleteCount;

    return Container(
      margin: const EdgeInsets.fromLTRB(20, 0, 20, 4),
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
                  if (draftCount > 0)
                    _AttentionChip(count: draftCount, label: 'drafts'),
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
                        MaterialPageRoute(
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
          Text(
            label,
            style: Theme.of(
              context,
            ).textTheme.labelMedium?.copyWith(color: color),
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
    trailing: Text(
      '${month.runningCount} · ${formatHoursMinutes(month.runningTotal)}',
      style: AppMonoText.value(context.inkTiers.muted, size: 11.5),
    ),
  );
}

/// A flight row that slides left to offer "Repeat" and "Repeat reversed"
/// (design 1i). The same choices stay on a long press, and are announced as
/// actions, since a swipe alone cannot be found by a screen reader.
class _RepeatableRow extends StatefulWidget {
  const _RepeatableRow({
    super.key,
    required this.flight,
    required this.openRow,
  });

  final FlightRowView flight;

  /// Id of the row currently slid open, shared by the list so that opening one
  /// closes the last.
  final ValueNotifier<String?> openRow;

  @override
  State<_RepeatableRow> createState() => _RepeatableRowState();
}

class _RepeatableRowState extends State<_RepeatableRow>
    with SingleTickerProviderStateMixin {
  static const _actionWidth = 88.0;

  late final _slide = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 180),
  );

  bool get _canReverse => reversingChangesRoute(widget.flight.record);

  double get _actionsWidth => _actionWidth * (_canReverse ? 2 : 1);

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
    if (widget.openRow.value != widget.flight.id) _slide.reverse();
  }

  void _onDragEnd(DragEndDetails details) {
    final velocity = details.primaryVelocity ?? 0;
    final open = velocity < -200 || (velocity < 200 && _slide.value > 0.4);
    if (open) {
      widget.openRow.value = widget.flight.id;
      _slide.forward();
    } else {
      _slide.reverse();
    }
  }

  void _repeat({required bool reversed}) {
    _slide.reverse();
    openRepeatedFlight(context, widget.flight.record, reversed: reversed);
  }

  @override
  Widget build(BuildContext context) {
    final surfaces = context.surfaces;
    return Semantics(
      customSemanticsActions: {
        const CustomSemanticsAction(label: 'Repeat'): () =>
            _repeat(reversed: false),
        if (_canReverse)
          const CustomSemanticsAction(label: 'Repeat reversed'): () =>
              _repeat(reversed: true),
      },
      child: GestureDetector(
        onHorizontalDragUpdate: (details) =>
            _slide.value -= (details.primaryDelta ?? 0) / _actionsWidth,
        onHorizontalDragEnd: _onDragEnd,
        child: AnimatedBuilder(
          animation: _slide,
          child: _FlightRow(flight: widget.flight),
          builder: (context, row) => Stack(
            children: [
              // Only built while showing, so its colour never fringes the
              // rounded corners of a closed row.
              if (_slide.value > 0)
                Positioned.fill(
                  child: Material(
                    color: surfaces.accentStart,
                    borderRadius: BorderRadius.circular(18),
                    clipBehavior: Clip.antiAlias,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        _RowAction(
                          label: 'Repeat',
                          icon: Icons.add,
                          width: _actionWidth,
                          background: surfaces.accentGradient,
                          onTap: () => _repeat(reversed: false),
                        ),
                        if (_canReverse)
                          _RowAction(
                            label: 'Repeat reversed',
                            icon: Icons.swap_horiz,
                            width: _actionWidth,
                            background: LinearGradient(
                              colors: [surfaces.link, surfaces.link],
                            ),
                            onTap: () => _repeat(reversed: true),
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

class _RowAction extends StatelessWidget {
  const _RowAction({
    required this.label,
    required this.icon,
    required this.width,
    required this.background,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final double width;
  final Gradient background;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ink = context.surfaces.onAccent;
    return Ink(
      width: width,
      decoration: BoxDecoration(gradient: background),
      child: InkWell(
        onTap: onTap,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 20, color: ink),
            Flexible(
              child: Text(
                label,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: ink,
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
  const _FlightRow({required this.flight});

  final FlightRowView flight;

  bool get _isFlagged => flight.badges.contains(FlightRowBadge.draft);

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
      outline: _isFlagged ? context.surfaces.warningEdge : null,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      onTap: () => Navigator.of(context).push<void>(
        MaterialPageRoute(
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
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 32),
            child: Column(
              children: [
                Text(
                  '${flight.day}'.padLeft(2, '0'),
                  style: AppMonoText.value(
                    scheme.onSurface,
                    size: 15,
                    weight: FontWeight.w600,
                  ),
                ),
                Text(
                  flight.monthAbbrev,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: ink.muted,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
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
      FlightRowBadge.draft => attention('DRAFT'),
      FlightRowBadge.unsigned => attention('UNSIGNED'),
      FlightRowBadge.mismatch => attention('⇄ MISMATCH'),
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
