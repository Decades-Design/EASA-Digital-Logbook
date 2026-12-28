part of 'logbook_screen.dart';

/// The Logbook on the website: a table with a line per flight, which a window
/// as wide as a printed logbook page has room for. A narrow window shows the
/// phone's cards instead.
class _LogbookTable extends StatelessWidget {
  const _LogbookTable({
    required this.header,
    required this.toolbar,
    required this.notices,
    required this.months,
    required this.empty,
  });

  final Widget header;
  final Widget toolbar;
  final List<Widget> notices;
  final List<LogbookMonth> months;

  /// In place of the table when [months] has nothing.
  final Widget empty;

  @override
  Widget build(BuildContext context) {
    final surfaces = context.surfaces;
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(child: header),
          SliverToBoxAdapter(child: toolbar),
          for (final notice in notices) SliverToBoxAdapter(child: notice),
          if (months.isEmpty)
            SliverToBoxAdapter(child: empty)
          else ...[
            const PinnedHeaderSliver(child: _TableHeadings()),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: DecoratedSliver(
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surface,
                  borderRadius: const BorderRadius.vertical(
                    bottom: Radius.circular(_radius),
                  ),
                  boxShadow: neuShadows(surfaces),
                ),
                sliver: SliverMainAxisGroup(
                  slivers: [
                    for (final month in months) ...[
                      SliverToBoxAdapter(child: _TableMonth(month: month)),
                      SliverList.builder(
                        itemCount: month.flights.length,
                        itemBuilder: (context, index) =>
                            _TableRow(row: month.flights[index]),
                      ),
                    ],
                    const SliverToBoxAdapter(child: SizedBox(height: 8)),
                  ],
                ),
              ),
            ),
          ],
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.only(top: 20),
              child: DeletedFlightsLink(),
            ),
          ),
          const SliverToBoxAdapter(child: SiteFooter()),
        ],
      ),
    );
  }

  static const _radius = 18.0;
}

/// Lays the cells of one line under the headings of the table.
class _TableLine extends StatelessWidget {
  const _TableLine({
    required this.date,
    required this.route,
    required this.aircraft,
    required this.role,
    required this.remarks,
    required this.tags,
    required this.time,
    required this.menu,
  });

  final Widget date;
  final Widget route;
  final Widget aircraft;
  final Widget role;
  final Widget remarks;
  final Widget tags;
  final Widget time;
  final Widget menu;

  @override
  Widget build(BuildContext context) {
    // The remarks give way first, being the one thing cut short anyway.
    final wide = MediaQuery.sizeOf(context).width >= 1080;
    const gap = SizedBox(width: 16);
    return Padding(
      padding: const EdgeInsets.only(left: 20, right: 6),
      child: Row(
        children: [
          SizedBox(width: 92, child: date),
          gap,
          Expanded(flex: 5, child: route),
          gap,
          Expanded(flex: 4, child: aircraft),
          gap,
          SizedBox(width: 82, child: role),
          if (wide) ...[gap, Expanded(flex: 5, child: remarks)],
          gap,
          Expanded(flex: 4, child: tags),
          gap,
          SizedBox(width: 84, child: time),
          const SizedBox(width: 4),
          SizedBox(width: 44, child: menu),
        ],
      ),
    );
  }
}

/// Stays under the menu while the flights scroll.
class _TableHeadings extends StatelessWidget {
  const _TableHeadings();

  @override
  Widget build(BuildContext context) {
    Widget heading(String text, {TextAlign? align}) => Text(
      text,
      textAlign: align,
      style: AppMonoText.tag(
        context.inkTiers.muted,
      ).copyWith(letterSpacing: 1.1),
    );
    return ColoredBox(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: context.surfaces.track.withValues(alpha: 0.45),
            borderRadius: const BorderRadius.vertical(
              top: Radius.circular(_LogbookTable._radius),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 13),
            child: _TableLine(
              date: heading('DATE'),
              route: heading('ROUTE'),
              aircraft: heading('AIRCRAFT'),
              role: heading('ROLE'),
              remarks: heading('REMARKS'),
              tags: heading('STATUS'),
              time: heading('BLOCK', align: TextAlign.right),
              menu: const SizedBox.shrink(),
            ),
          ),
        ),
      ),
    );
  }
}

class _TableMonth extends StatelessWidget {
  const _TableMonth({required this.month});

  final LogbookMonth month;

  @override
  Widget build(BuildContext context) => SectionCaps(
    month.label,
    padding: const EdgeInsets.fromLTRB(20, 20, 54, 8),
    trailing: _MonthTotals(month: month),
  );
}

class _TableRow extends ConsumerWidget {
  const _TableRow({required this.row});

  final LogbookRow row;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ink = context.inkTiers;
    final theme = Theme.of(context);
    final strong = theme.colorScheme.onSurface;
    final format = context.dateFormat;

    Widget mono(String text, {Color? color, FontWeight? weight}) => Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: AppMonoText.value(
        color ?? strong,
        size: 13.5,
        weight: weight ?? FontWeight.w500,
      ),
    );
    Widget plain(String text, {Color? color}) => Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: theme.textTheme.bodyMedium?.copyWith(
        color: color ?? ink.medium,
        fontSize: 13.5,
      ),
    );
    Widget tags(List<Widget> tags) =>
        Wrap(spacing: 6, runSpacing: 5, children: tags);
    Widget time(String text, {String? note, Color? color}) => Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        mono(text, color: color, weight: FontWeight.w600),
        if (note != null)
          Text(
            note,
            textAlign: TextAlign.right,
            style: theme.textTheme.labelSmall?.copyWith(color: ink.muted),
          ),
      ],
    );
    void open(Widget screen) =>
        Navigator.of(context).push<void>(AppPageRoute(builder: (_) => screen));

    final (line, onTap) = switch (row) {
      final FlightRowView flight => (
        _TableLine(
          date: mono(
            format.formatInstant(flight.record.flight.offBlocks),
            color: ink.medium,
          ),
          route: mono(flight.route.join(' → '), weight: FontWeight.w600),
          aircraft: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              mono(flight.registration),
              if (flight.record.aircraft.model.isNotEmpty)
                Text(
                  flight.record.aircraft.model,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(color: ink.muted),
                ),
            ],
          ),
          role: plain(flight.crewRole),
          remarks: plain(flight.crewNote ?? '', color: ink.muted),
          tags: tags([
            for (final badge in flight.badges) _RowBadge(badge: badge),
          ]),
          time: flight.timeState == FlightTimeState.notYetCreditable
              ? time(
                  formatHoursMinutes(flight.totalTime),
                  note: 'not yet creditable',
                  color: ink.muted,
                )
              : time(formatHoursMinutes(flight.totalTime)),
          menu: _RowMenu(actions: _flightActions(context, flight.record)),
        ),
        () => open(
          FlightDetailScreen(record: flight.record, isDraft: flight.isDraft),
        ),
      ),
      IncompleteRowView(:final record) => (
        _TableLine(
          date: mono(switch (incompleteFlightDate(record.flight)) {
            final date? => format.format(date),
            null => 'No date',
          }, color: ink.medium),
          route: mono(
            record.flight.route.isEmpty
                ? 'No route'
                : record.flight.route.join(' → '),
            weight: FontWeight.w600,
          ),
          aircraft: mono(
            record.flight.aircraftRegistration.isEmpty
                ? 'No aircraft'
                : record.flight.aircraftRegistration,
          ),
          role: const SizedBox.shrink(),
          remarks: plain(
            missingFactsLabel(_missingFrom(ref, record.flight)),
            color: context.semanticColors.currencyWarning,
          ),
          tags: tags([
            NeuTag(
              'DRAFT',
              color: context.semanticColors.currencyWarningSurface,
              ink: context.semanticColors.currencyWarning,
            ),
          ]),
          time: time('—', note: 'not counted', color: ink.muted),
          menu: _RowMenu(
            actions: [
              _deleteAction(
                context,
                () => deleteIncompleteFlight(context, record),
              ),
            ],
          ),
        ),
        () => open(NewFlightScreen.complete(record: record)),
      ),
      SessionRowView(:final record) => (
        _TableLine(
          date: mono(format.format(record.session.date), color: ink.medium),
          route: mono(sessionTitle(record.session), weight: FontWeight.w600),
          aircraft: plain(record.session.device.name),
          role: plain(sessionRoleLabel(record.session.role)),
          remarks: plain(record.session.remarks, color: ink.muted),
          tags: tags([
            if (record.isDraft)
              const _RowBadge(badge: FlightRowBadge.notExported),
            if (isSessionUnsigned(record.session))
              const _RowBadge(badge: FlightRowBadge.unsigned),
          ]),
          time: time(
            record.session.totalTime.text,
            note: 'simulator',
            color: ink.muted,
          ),
          menu: _RowMenu(
            actions: [
              _deleteAction(context, () => deleteSession(context, record.id)),
            ],
          ),
        ),
        () => open(SimulatorSessionDetailScreen(record: record)),
      ),
    };

    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 52),
          padding: const EdgeInsets.symmetric(vertical: 6),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: context.surfaces.hairline)),
          ),
          child: line,
        ),
      ),
    );
  }
}

/// What a swipe offers on a phone.
class _RowMenu extends StatelessWidget {
  const _RowMenu({required this.actions});

  final List<_RowAction> actions;

  @override
  Widget build(BuildContext context) => PopupMenuButton<_RowAction>(
    tooltip: actions.length > 1 ? 'Repeat or delete' : 'Delete',
    icon: Icon(Icons.more_horiz, size: 20, color: context.inkTiers.muted),
    position: PopupMenuPosition.under,
    onSelected: (action) => action.onTap(),
    itemBuilder: (_) => [
      for (final action in actions)
        PopupMenuItem(
          value: action,
          child: Row(
            children: [
              Icon(action.icon, size: 18, color: context.inkTiers.muted),
              const SizedBox(width: 12),
              Text(action.label),
            ],
          ),
        ),
    ],
  );
}
