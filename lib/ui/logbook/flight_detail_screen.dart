import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/model/aircraft.dart';
import '../../domain/model/countersignature.dart';
import '../../domain/model/flight.dart';
import '../../domain/model/flight_duration.dart';
import '../../domain/model/flight_logbook_date.dart';
import '../../domain/model/flight_question.dart';
import '../../domain/model/flight_times.dart';
import '../../domain/model/instructor_presence.dart';
import '../../domain/model/pilot_capacity.dart';
import '../../domain/model/second_pilot.dart';
import '../../domain/model/utc_instant.dart';
import '../../domain/projection/derived_quantity.dart';
import '../../domain/projection/licence_comparison.dart';
import '../../domain/projection/projection_result.dart';
import '../../domain/repository/flight_read_repository.dart';
import '../entry/duplicate_flight_action.dart';
import '../entry/entry_form_types.dart';
import '../entry/flight_edit_state_mapper.dart';
import '../entry/new_flight_screen.dart';
import '../entry/widgets/crew/crew_with_other_pilot.dart'
    show secondPilotLabels;
import '../entry/widgets/special_operations_fields.dart';
import '../io/export_choice_sheet.dart';
import '../jurisdiction_display.dart';
import '../providers/aerodrome_providers.dart';
import '../providers/flight_records_providers.dart';
import '../providers/jurisdiction_projection_providers.dart';
import '../settings/pilot_record_screen.dart';
import '../theme/app_colors.dart';
import '../theme/app_typography.dart';
import '../widgets/brand.dart';
import '../widgets/detail_row.dart';
import '../widgets/neu.dart';
import 'delete_flight.dart';
import 'logbook_view_model.dart';
import 'revision_history_screen.dart';
import '../widgets/date_format.dart';
import '../widgets/duration_text.dart';
import '../widgets/adaptive.dart';
import '../site/site_page_body.dart';

/// #57's remaining gap: tapping a Logbook row opens the raw facts, and below
/// them what each held licence makes of them, one card per licence in the
/// order set in Settings (design 1f).
///
/// #59: the Edit action reopens [NewFlightScreen]'s wizard, pre-filled from
/// this flight — but only when `flight_edit_state_mapper.dart` can
/// actually represent its crew arrangement; otherwise this shows why not
/// rather than opening a screen that immediately bounces back.
///
/// #60: the committed note opens the full revision chain. Drafts have none, so
/// they show no note rather than an empty history.
class FlightDetailScreen extends ConsumerWidget {
  const FlightDetailScreen({
    super.key,
    required this.record,
    required this.isDraft,
    this.pane = false,
  });

  final FlightRecord record;
  final bool isDraft;

  /// Shown beside the logbook rather than opened over it, so there is nothing
  /// to go back from.
  final bool pane;

  void _handleEdit(BuildContext context, FlightRecord liveRecord) {
    final resolution = resolveEditFormState(
      liveRecord.flight,
      liveRecord.aircraft,
    );
    if (resolution is EditFormUnsupported) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(resolution.reason.message)));
      return;
    }
    Navigator.of(context).push<void>(
      AppPageRoute(
        builder: (_) =>
            NewFlightScreen.edit(record: liveRecord, isDraft: isDraft),
      ),
    );
  }

  Future<void> _handleDelete(BuildContext context, FlightRecord record) async {
    if (await deleteFlight(context, record) && !pane && context.mounted) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // `record` is a snapshot from whenever this screen was navigated to —
    // this screen stays open across an edit made *from* it (Edit pushes
    // NewFlightScreen on top, then pops back here on save), so it needs
    // its own live look-up by id rather than displaying that now-stale
    // snapshot until the pilot backs out to Logbook and reopens it.
    final liveRecord = ref.watch(flightRecordByIdProvider(record.id)) ?? record;
    final flight = liveRecord.flight;
    final projectionsAsync = ref.watch(jurisdictionProjectionsProvider);

    final figures = projectionsAsync.when(
      loading: () => const Padding(
        padding: EdgeInsets.all(20),
        child: Center(child: CircularProgressIndicator()),
      ),
      error: (error, stackTrace) => const Padding(
        padding: EdgeInsets.all(20),
        child: Text('Derived figures could not be loaded.'),
      ),
      data: (projections) => _LicenceCards(
        results: [
          for (final projection in projections.values)
            projection.project(flight, liveRecord.aircraft),
        ],
      ),
    );

    if (context.isSitePage) {
      return _site(context, liveRecord, figures);
    }
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _TopBar(
              canGoBack: !pane,
              onEdit: () => _handleEdit(context, liveRecord),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
                children: [
                  _Hero(record: liveRecord, isDraft: isDraft),
                  const SizedBox(height: 16),
                  _FactsCard(flight: flight),
                  const SizedBox(height: 16),
                  _EverythingRecorded(record: liveRecord),
                  figures,
                  _ExportState(flightId: record.id, exported: !isDraft),
                  const SizedBox(height: 16),
                  Center(
                    child: TextButton.icon(
                      style: TextButton.styleFrom(
                        foregroundColor: Theme.of(context).colorScheme.error,
                      ),
                      onPressed: () => _handleDelete(context, liveRecord),
                      icon: const Icon(Icons.delete_outline, size: 20),
                      label: const Text('Delete this flight'),
                    ),
                  ),
                ],
              ),
            ),
            _BottomBar(record: liveRecord),
          ],
        ),
      ),
    );
  }

  /// What was flown beside what it logs, with everything that can be done to
  /// the flight at the top.
  Widget _site(BuildContext context, FlightRecord record, Widget figures) {
    final facts = [
      _FactsCard(flight: record.flight),
      const SizedBox(height: 16),
      _EverythingRecorded(record: record),
    ];
    final logged = [
      figures,
      _ExportState(flightId: record.id, exported: !isDraft),
    ];
    Widget column(List<Widget> children) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );
    final buttons = Wrap(
      spacing: 12,
      runSpacing: 10,
      children: [
        NeuButton(
          label: 'Edit',
          style: NeuButtonStyle.accent,
          compact: true,
          onPressed: () => _handleEdit(context, record),
        ),
        NeuButton(
          label: 'Repeat',
          compact: true,
          onPressed: () => showDuplicateFlightMenu(context, record),
        ),
        TextButton(
          style: TextButton.styleFrom(
            foregroundColor: Theme.of(context).colorScheme.error,
          ),
          onPressed: () => _handleDelete(context, record),
          child: const Text('Delete'),
        ),
      ],
    );
    return Scaffold(
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 48),
        children: [
          if (context.isTablet)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _Hero(record: record, isDraft: isDraft),
                ),
                const SizedBox(width: 24),
                buttons,
              ],
            )
          else ...[
            _Hero(record: record, isDraft: isDraft),
            const SizedBox(height: 16),
            buttons,
          ],
          const SizedBox(height: 24),
          if (context.isTablet)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: column(facts)),
                const SizedBox(width: 24),
                Expanded(child: column(logged)),
              ],
            )
          else
            column([...facts, ...logged]),
        ],
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.canGoBack, required this.onEdit});

  final bool canGoBack;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 12, 0),
      child: Row(
        children: [
          if (canGoBack)
            Tooltip(
              message: 'Back',
              child: TextButton.icon(
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.chevron_left, size: 24),
                label: const Text('Logbook'),
              ),
            ),
          const Spacer(),
          TextButton(onPressed: onEdit, child: const Text('Edit')),
        ],
      ),
    );
  }
}

class _Hero extends ConsumerWidget {
  const _Hero({required this.record, required this.isDraft});

  final FlightRecord record;
  final bool isDraft;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final ink = context.inkTiers;
    final semantic = context.semanticColors;
    final surfaces = context.surfaces;
    final flight = record.flight;
    final aircraft = record.aircraft;
    final aerodromes = ref.watch(aerodromeDirectoryProvider).value;
    final all = ref.watch(allFlightRecordsProvider).value;
    // Its place in the logbook as it stands, so an older flight added later
    // moves it. Never stored.
    final number = all == null
        ? null
        : 1 +
              all
                  .where((r) => r.flight.logbookOrder < flight.logbookOrder)
                  .length;
    final names = [
      for (final code in flight.route) aerodromes?.byIcao(code)?.name,
    ];
    final nightCircuits =
        flight.takeoffs.nightFullStop +
        flight.takeoffs.nightTouchAndGo +
        flight.landings.nightFullStop +
        flight.landings.nightTouchAndGo;
    final aircraftName = '${aircraft.manufacturer} ${aircraft.model}'.trim();

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${context.dateFormat.format(flight.logbookDate)}'
            '${number == null ? '' : ' · FLIGHT $number'}',
            style: AppMonoText.value(
              ink.muted,
              size: 12,
            ).copyWith(letterSpacing: 1.1),
          ),
          const SizedBox(height: 10),
          Text(
            flight.route.join(' → '),
            style: AppMonoText.value(
              theme.colorScheme.onSurface,
              size: flight.route.length > 2 ? 23 : 29,
              weight: FontWeight.w600,
            ),
          ),
          if (names.every((name) => name != null)) ...[
            const SizedBox(height: 6),
            Text(
              names.join(' → '),
              style: theme.textTheme.bodyMedium?.copyWith(color: ink.muted),
            ),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 9,
            runSpacing: 9,
            children: [
              NeuTag(
                aircraftName.isEmpty
                    ? aircraft.registration
                    : '${aircraft.registration} · $aircraftName',
                ink: theme.colorScheme.onSurface,
              ),
              if (nightCircuits > 0)
                NeuTag(
                  'NIGHT',
                  color: semantic.nightBadgeSurface,
                  ink: semantic.nightBadgeText,
                ),
              if (flight.ifrFlightPlanFiled) const NeuTag('IFR'),
              if (isDraft)
                const NeuTag('NOT EXPORTED')
              else
                NeuTag(
                  'EXPORTED',
                  color: surfaces.okSurface,
                  ink: surfaces.okText,
                ),
            ],
          ),
          if (isPendingCountersignature(record)) ...[
            const SizedBox(height: 14),
            const NeuNote('Countersignature pending. Not yet creditable.'),
          ],
        ],
      ),
    );
  }
}

/// What was flown, as the pilot entered it.
class _FactsCard extends StatelessWidget {
  const _FactsCard({required this.flight});

  final Flight flight;

  @override
  Widget build(BuildContext context) {
    final approaches = [
      for (final approach in flight.approaches)
        '${approach.type.name.toUpperCase()} ${approach.runway} '
            '${approach.aerodromeIcao} ×${approach.count}',
    ];
    final times = flight.blockTimes;
    final oneColumn = columnsThatFit(context, 2) == 1;
    Widget pair(Widget left, Widget right) => oneColumn
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [left, const SizedBox(height: 14), right],
          )
        : Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: left),
              const SizedBox(width: 12),
              Expanded(child: right),
            ],
          );

    return NeuCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (times == null)
            pair(
              const _Fact('Block times', 'not recorded'),
              _Fact('Total', flight.blockTime.text, size: 23),
            )
          else if (oneColumn) ...[
            pair(
              _Fact('Off blocks', _formatUtcTime(times.off), size: 19),
              _Fact('On blocks', _formatUtcTime(times.on), size: 19),
            ),
            const SizedBox(height: 14),
            _Fact('Block', flight.blockTime.text, size: 23),
          ] else
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _Fact(
                    'Off blocks',
                    _formatUtcTime(times.off),
                    size: 19,
                  ),
                ),
                Expanded(
                  child: _Fact('On blocks', _formatUtcTime(times.on), size: 19),
                ),
                _Fact('Block', flight.blockTime.text, size: 23, alignEnd: true),
              ],
            ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 13),
            child: Divider(),
          ),
          if (flight.takeoff != null || flight.landing != null) ...[
            pair(
              _Fact(
                'Take-off',
                flight.takeoff == null ? '—' : _formatUtcTime(flight.takeoff!),
              ),
              _Fact(
                'Landing',
                flight.landing == null ? '—' : _formatUtcTime(flight.landing!),
              ),
            ),
            const SizedBox(height: 14),
          ],
          pair(
            _Fact('Your landings', _circuits(flight.landings)),
            _Fact('Your take-offs', _circuits(flight.takeoffs)),
          ),
          if (!flight.notAsked.contains(
            FlightQuestion.instrumentProcedures,
          )) ...[
            const SizedBox(height: 14),
            pair(
              _Fact(
                'Approaches',
                approaches.isEmpty ? 'none' : approaches.join('\n'),
              ),
              _Fact(
                'Holds · tracking',
                '${flight.holdingProceduresCount} · '
                    '${flight.trackingPerformed ? 'yes' : 'no'}',
              ),
            ),
          ],
          if (flight.remarks.isNotEmpty) ...[
            const SizedBox(height: 14),
            _Fact('Remarks', flight.remarks, mono: false),
          ],
        ],
      ),
    );
  }

  String _circuits(CircuitCounts counts) {
    final parts = [
      if (counts.dayFullStop > 0) '${counts.dayFullStop} day, full stop',
      if (counts.dayTouchAndGo > 0) '${counts.dayTouchAndGo} day, touch and go',
      if (counts.nightFullStop > 0) '${counts.nightFullStop} night, full stop',
      if (counts.nightTouchAndGo > 0)
        '${counts.nightTouchAndGo} night, touch and go',
    ];
    return parts.isEmpty ? 'none' : parts.join('\n');
  }
}

class _Fact extends StatelessWidget {
  const _Fact(
    this.label,
    this.value, {
    this.size = 13.5,
    this.alignEnd = false,
    this.mono = true,
  });

  final String label;
  final String value;
  final double size;
  final bool alignEnd;
  final bool mono;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: alignEnd
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: theme.textTheme.labelMedium?.copyWith(
            color: context.inkTiers.muted,
            letterSpacing: 0,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          value,
          style: mono
              ? AppMonoText.value(
                  theme.colorScheme.onSurface,
                  size: size,
                  weight: FontWeight.w600,
                )
              : theme.textTheme.bodyMedium,
        ),
      ],
    );
  }
}

/// Every raw fact, including the ones the card above leaves out: who held
/// command, who was flying, and each answer that was no.
class _EverythingRecorded extends StatefulWidget {
  const _EverythingRecorded({required this.record});

  final FlightRecord record;

  @override
  State<_EverythingRecorded> createState() => _EverythingRecordedState();
}

class _EverythingRecordedState extends State<_EverythingRecorded> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final FlightRecord(:flight, :aircraft) = widget.record;
    return NeuCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _CardToggle(
            title: 'Everything recorded',
            trailing: _open ? 'Hide' : 'Show',
            onTap: () => setState(() => _open = !_open),
          ),
          if (_open) ...[
            const Divider(),
            _CrewCapacitySection(flight: flight, aircraft: aircraft),
            _CircuitsSection(flight: flight),
            _InstrumentNavigationSection(flight: flight),
            const SizedBox(height: 6),
          ],
        ],
      ),
    );
  }
}

class _CardToggle extends StatelessWidget {
  const _CardToggle({
    required this.title,
    required this.trailing,
    required this.onTap,
    this.below,
    this.isAuthority = false,
  });

  final String title;
  final bool isAuthority;
  final String trailing;
  final VoidCallback onTap;
  final String? below;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = context.inkTiers.muted;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: (isAuthority ? AuthorityName.new : Text.new)(
                    title,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  trailing,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: muted,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            if (below case final below?) ...[
              const SizedBox(height: 7),
              Text(
                below,
                style: theme.textTheme.bodySmall?.copyWith(color: muted),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CrewCapacitySection extends StatelessWidget {
  const _CrewCapacitySection({required this.flight, required this.aircraft});

  final Flight flight;
  final Aircraft aircraft;

  @override
  Widget build(BuildContext context) {
    final capacity = flight.capacity;
    final instructor = capacity.instructor;
    final countersignature = capacity.countersignature;
    final role = capacity.otherPilotRole;
    final anotherPilot =
        instructor == null &&
        !capacity.soleOccupant &&
        !capacity.actingAsInstructor &&
        !capacity.actingAsExaminer &&
        (role != null ||
            capacity.multiPilotOperation ||
            flight.otherPilotName != null);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const DetailSectionHeader(label: 'CREW & CAPACITY'),
        DetailRow(
          label: 'Command authority',
          value: _yesNo(capacity.commandAuthority),
        ),
        DetailRow(
          label: 'Sole manipulator',
          value: _yesNo(capacity.soleManipulator),
        ),
        DetailRow(label: 'Sole occupant', value: _yesNo(capacity.soleOccupant)),
        if (anotherPilot)
          DetailRow(
            label: 'Second pilot required',
            value:
                secondPilotLabels[secondPilotOf(capacity, aircraft)] ??
                'Not recorded',
          )
        else
          DetailRow(
            label: 'Multi-pilot operation',
            value: _yesNo(capacity.multiPilotOperation),
          ),
        if (capacity.manipulationTime != null)
          DetailRow(
            label: 'Manipulation time',
            value: capacity.manipulationTime!.text,
            indent: true,
          ),
        DetailRow(
          label: 'Acting as instructor',
          value: _yesNo(capacity.actingAsInstructor),
        ),
        DetailRow(
          label: 'Acting as examiner',
          value: _yesNo(capacity.actingAsExaminer),
        ),
        if (capacity.actingAsExaminer)
          DetailRow(
            label: "In a pilot's seat",
            value: _yesNoUnknown(capacity.examinerInPilotSeat),
            indent: true,
          ),
        if (capacity.studentPilot != null)
          DetailRow(
            label: 'Flying as a student',
            value: _yesNo(capacity.studentPilot!),
          ),
        if (capacity.soloEndorsementHeld case final held?) ...[
          DetailRow(label: 'Solo endorsement (FAA)', value: _yesNo(held)),
          if (capacity.endorsingInstructorName case final name?)
            DetailRow(label: 'Endorsed by', value: name, indent: true),
        ],
        for (final purpose in purposesOfEvents(
          flight.alternativeComplianceEvents,
        ))
          DetailRow(label: 'Purpose', value: purpose),
        if (capacity.ratedForAircraft != null)
          DetailRow(
            label: 'Rated for the aircraft',
            value: _yesNo(capacity.ratedForAircraft!),
          ),
        if (capacity.safetyPilotTime case final time?)
          DetailRow(
            label: 'Time as safety pilot',
            value: time.toHoursMinutes(),
          ),
        if (flight.assessedRating != null)
          DetailRow(
            label: 'Rating tested',
            value: flight.assessedRating!,
            indent: true,
          ),
        if (flight.assessmentResult != null)
          DetailRow(
            label: 'Result',
            value: assessmentResultText(
              flight.assessmentResult!,
              flight.alternativeComplianceEvents,
            ),
            indent: true,
          ),
        DetailRow(label: 'PICUS claimed', value: _yesNo(capacity.picusClaimed)),
        if (capacity.picusClaimed)
          DetailRow(
            label: 'PIC intervention not required',
            value: _yesNo(capacity.picInterventionNotRequired),
            indent: true,
          ),
        if (instructor != null) ...[
          DetailRow(
            label: instructor.capacity == InstructorCapacity.flightExaminer
                ? 'Examiner aboard'
                : 'Instructor aboard',
            value: instructor.name ?? '—',
          ),
          DetailRow(
            label: 'Influenced flight (SPIC discriminator)',
            value: _yesNo(instructor.influencedFlight),
            indent: true,
          ),
        ],
        if (role == OtherPilotRole.safetyPilot)
          DetailRow(label: 'Other pilot was safety pilot', value: _yesNo(true)),
        if (countersignature != null && !_isPendingDual(capacity))
          DetailRow(
            label: 'Countersignature',
            value: _countersignatureLabel(countersignature.status),
            valueColor:
                countersignature.status == CountersignatureStatus.pending
                ? context.semanticColors.currencyWarning
                : null,
          ),
      ],
    );
  }
}

class _CircuitsSection extends StatelessWidget {
  const _CircuitsSection({required this.flight});

  final Flight flight;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ink = context.inkTiers;

    Widget circuitRow(String label, int takeoffs, int landings) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          Expanded(child: Text(label, style: theme.textTheme.bodyMedium)),
          SizedBox(
            width: 46,
            child: Text(
              '$takeoffs',
              textAlign: TextAlign.right,
              style: AppMonoText.value(theme.colorScheme.onSurface, size: 13.5),
            ),
          ),
          SizedBox(
            width: 46,
            child: Text(
              '$landings',
              textAlign: TextAlign.right,
              style: AppMonoText.value(theme.colorScheme.onSurface, size: 13.5),
            ),
          ),
        ],
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'CIRCUITS',
                  style: AppMonoText.tag(
                    ink.muted,
                  ).copyWith(letterSpacing: 1.1),
                ),
              ),
              SizedBox(
                width: 46,
                child: Text(
                  'T/O',
                  textAlign: TextAlign.right,
                  style: AppMonoText.tag(ink.faint),
                ),
              ),
              SizedBox(
                width: 46,
                child: Text(
                  'LDG',
                  textAlign: TextAlign.right,
                  style: AppMonoText.tag(ink.faint),
                ),
              ),
            ],
          ),
        ),
        circuitRow(
          'Day, full stop',
          flight.takeoffs.dayFullStop,
          flight.landings.dayFullStop,
        ),
        circuitRow(
          'Day, touch & go',
          flight.takeoffs.dayTouchAndGo,
          flight.landings.dayTouchAndGo,
        ),
        circuitRow(
          'Night, full stop',
          flight.takeoffs.nightFullStop,
          flight.landings.nightFullStop,
        ),
        circuitRow(
          'Night, touch & go',
          flight.takeoffs.nightTouchAndGo,
          flight.landings.nightTouchAndGo,
        ),
        if (!flight.landingTypesRecorded &&
            flight.landings != const CircuitCounts())
          const DetailRow(
            label: 'Full stops or touch-and-goes',
            value: 'Not confirmed',
          ),
        if (flight.nightCurrencyTakeoffs != null ||
            flight.nightCurrencyLandings != null)
          circuitRow(
            'Counted for FAA night currency',
            flight.nightCurrencyTakeoffs ?? 0,
            flight.nightCurrencyLandings ?? 0,
          ),
        if (flight.routeSectors case final sectors?)
          DetailRow(label: 'Route sectors', value: '$sectors'),
        if (flight.special.waterTakeoffs != null ||
            flight.special.waterLandings != null)
          circuitRow(
            'On water',
            flight.special.waterTakeoffs ?? 0,
            flight.special.waterLandings ?? 0,
          ),
        if (flight.special.mountainLandings case final landings?)
          DetailRow(label: 'Mountain landings', value: '$landings'),
        if (flight.special.sailplaneTows case final tows?)
          DetailRow(label: 'Glider tows', value: '$tows'),
        if (flight.special.simulatedTows case final tows?)
          DetailRow(label: 'Simulated tows', value: '$tows'),
        if (flight.special.qualifiedTowPilotAboard case final aboard?)
          DetailRow(label: 'Qualified tow pilot aboard', value: _yesNo(aboard)),
        if (flight.special.bannerTows case final tows?)
          DetailRow(label: 'Banner tows', value: '$tows'),
        if (flight.special.launchMethod case final method?)
          DetailRow(label: 'Launched by', value: launchMethodLabel(method)),
      ],
    );
  }
}

class _InstrumentNavigationSection extends StatelessWidget {
  const _InstrumentNavigationSection({required this.flight});

  final Flight flight;

  @override
  Widget build(BuildContext context) {
    String asked(FlightQuestion question, String value) =>
        flight.notAsked.contains(question) ? 'Not asked' : value;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const DetailSectionHeader(label: 'INSTRUMENT & NAVIGATION'),
        if (flight.recordedNight case final night?)
          DetailRow(
            label: 'Night time you entered',
            value: night.toHoursMinutes(),
          ),
        DetailRow(
          label: 'IFR flight plan filed',
          value: asked(FlightQuestion.ifr, _yesNo(flight.ifrFlightPlanFiled)),
        ),
        if (flight.ifrFlightPlanFiled || flight.ifrTime != null)
          DetailRow(
            label: 'IFR time',
            value: flight.ifrTime?.toHoursMinutes() ?? 'Not recorded',
          ),
        DetailRow(
          label: 'Actual instrument',
          value: asked(
            FlightQuestion.instrumentTime,
            flight.actualInstrumentTime.text,
          ),
        ),
        DetailRow(
          label: 'Simulated instrument',
          value: asked(
            FlightQuestion.instrumentTime,
            flight.simulatedInstrumentTime.text,
          ),
        ),
        for (final approach in flight.approaches)
          DetailRow(
            label:
                '${approach.type.name.toUpperCase()} '
                '${approach.aerodromeIcao} ${approach.runway}',
            value: switch (approach.flownOnInstruments) {
              true => '×${approach.count}, on instruments',
              false => '×${approach.count}, visually',
              null => '×${approach.count}',
            },
            indent: true,
          ),
        DetailRow(
          label: 'Holding procedures',
          value: asked(
            FlightQuestion.instrumentProcedures,
            '${flight.holdingProceduresCount}',
          ),
        ),
        DetailRow(
          label: 'Tracking performed',
          value: asked(
            FlightQuestion.instrumentProcedures,
            _yesNo(flight.trackingPerformed),
          ),
        ),
        DetailRow(
          label: 'Pre-planned navigation',
          value: asked(
            FlightQuestion.prePlannedRoute,
            _yesNo(flight.prePlannedNavigation),
          ),
        ),
        if (flight.overflownPoints.isNotEmpty)
          DetailRow(
            label: 'Flown over without landing',
            value: flight.overflownPoints.join(', '),
          ),
        if (flight.ownPowerMovement case final moved?)
          DetailRow(
            label: 'Moved under own power',
            value: '${moved.toIso8601String().substring(11, 16)}Z',
          ),
        if (flight.airworthinessBasis case final basis?)
          DetailRow(label: 'Airworthiness', value: airworthinessLabels[basis]!),
      ],
    );
  }
}

/// What each licence makes of the flight. The first is open; the others say how
/// many of their figures differ from it, so nothing has to be opened to know
/// whether it matters.
class _LicenceCards extends StatelessWidget {
  const _LicenceCards({required this.results});

  final List<ProjectionResult> results;

  @override
  Widget build(BuildContext context) {
    if (results.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 24),
        child: LicenceNeeded(),
      );
    }
    final link = context.surfaces.link;
    return Column(
      children: [
        SectionCaps(
          'WHAT THIS FLIGHT PRODUCES',
          padding: const EdgeInsets.fromLTRB(4, 24, 4, 12),
          trailing: NeuTag(
            '${results.length} licence${results.length == 1 ? '' : 's'}',
            color: link.withValues(alpha: 0.12),
            ink: link,
          ),
        ),
        for (final (i, result) in results.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: _LicenceCard(
              key: ValueKey(result.jurisdictionId),
              result: result,
              initiallyOpen: i == 0,
              differences: i == 0 ? 0 : countDifferences(results.first, result),
            ),
          ),
      ],
    );
  }
}

class _LicenceCard extends StatefulWidget {
  const _LicenceCard({
    super.key,
    required this.result,
    required this.initiallyOpen,
    required this.differences,
  });

  final ProjectionResult result;
  final bool initiallyOpen;

  /// Against the first licence.
  final int differences;

  @override
  State<_LicenceCard> createState() => _LicenceCardState();
}

class _LicenceCardState extends State<_LicenceCard> {
  late bool _open = widget.initiallyOpen;

  @override
  Widget build(BuildContext context) {
    final id = widget.result.jurisdictionId;
    final rows = [
      for (final (name, label) in [
        ...?functionRowsByJurisdiction[id],
        ...?conditionRowsByJurisdiction[id],
      ])
        if (widget.result[name] case final quantity?) (label, quantity),
    ];
    // One that could not be worked out has no time either, but its reason
    // matters, so only a plain zero is folded away.
    bool isNothing(DerivedQuantity q) =>
        q.creditable && q.value == FlightDuration.zero;
    final shown = [
      for (final row in rows)
        if (!isNothing(row.$2)) row,
    ];
    final nothing = [
      for (final (label, quantity) in rows)
        if (isNothing(quantity)) label,
    ];
    final differs = switch (widget.differences) {
      0 => 'Same',
      1 => '1 differs',
      final n => '$n differ',
    };

    return NeuCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _CardToggle(
            title: jurisdictionLabels[id] ?? id,
            isAuthority: true,
            trailing: widget.initiallyOpen
                ? (_open ? 'Hide' : 'Show')
                : '$differs · ${_open ? 'Hide' : 'Show'}',
            onTap: () => setState(() => _open = !_open),
            below: _open
                ? null
                : shown.isEmpty
                ? 'Nothing to log'
                : shown.map((r) => '${r.$1} ${r.$2.value.text}').join(' · '),
          ),
          if (_open) ...[
            for (final (label, quantity) in shown)
              _QuantityRow(label: label, quantity: quantity),
            if (nothing.isNotEmpty) ...[
              const Divider(),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 11, 16, 13),
                child: Text(
                  'No time for ${nothing.join(', ')}.',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: context.inkTiers.muted,
                  ),
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _QuantityRow extends StatelessWidget {
  const _QuantityRow({required this.label, required this.quantity});

  final String label;
  final DerivedQuantity quantity;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final warn = context.surfaces.warn;
    return Column(
      children: [
        const Divider(),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 11, 16, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: theme.textTheme.titleSmall),
                    const SizedBox(height: 2),
                    Text(
                      quantity.creditable
                          ? quantity.explanation
                          : 'Not creditable. ${quantity.explanation}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: quantity.creditable
                            ? context.inkTiers.muted
                            : warn,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Text(
                quantity.value.text,
                style: AppMonoText.value(
                  quantity.creditable ? theme.colorScheme.onSurface : warn,
                  size: 16,
                  weight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Whether an export has locked the flight, and if so the way in to its history.
class _ExportState extends ConsumerWidget {
  const _ExportState({required this.flightId, required this.exported});

  final String flightId;
  final bool exported;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!exported) {
      return const ExportSeal(
        locked: false,
        title: 'Not exported',
        detail: 'You can still change this flight freely.',
      );
    }
    final entries =
        ref.watch(flightHistoryProvider(flightId)).value?.entries ?? const [];
    final commit = entries
        .where((e) => e.kind == FlightRevisionKind.commit)
        .firstOrNull;
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () => Navigator.of(context).push<void>(
        AppPageRoute(builder: (_) => RevisionHistoryScreen(flightId: flightId)),
      ),
      child: ExportSeal(
        locked: true,
        title: 'Locked',
        // The export itself is the first revision.
        detail: [
          'Exported',
          if (commit != null)
            context.dateFormat.formatInstant(commit.recordedAt),
          if (entries.isNotEmpty) '· revision ${entries.length}',
          '\nChanges are added as new revisions.',
        ].join(' ').replaceAll(' \n', '\n'),
        trailing: const Icon(Icons.chevron_right, semanticLabel: 'History'),
      ),
    );
  }
}

class _BottomBar extends StatelessWidget {
  const _BottomBar({required this.record});

  final FlightRecord record;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: context.surfaces.nav,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 10, 18, 12),
          child: Row(
            children: [
              Expanded(
                flex: 2,
                child: NeuButton(
                  label: 'Repeat this flight',
                  onPressed: () => showDuplicateFlightMenu(context, record),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: NeuButton(
                  label: 'Export',
                  style: NeuButtonStyle.dark,
                  onPressed: () => showExportChoice(context),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

String _yesNo(bool value) => value ? 'Yes' : 'No';

String _yesNoUnknown(bool? value) =>
    value == null ? 'Not recorded' : _yesNo(value);

/// Dual instruction counts without a signature, so a missing one is no news.
bool _isPendingDual(PilotCapacity capacity) =>
    receivedInstruction(capacity) &&
    capacity.countersignature?.status == CountersignatureStatus.pending;

String _countersignatureLabel(CountersignatureStatus status) =>
    switch (status) {
      CountersignatureStatus.pending => 'Pending',
      CountersignatureStatus.signed => 'Signed',
      CountersignatureStatus.refused => 'Refused',
    };

String _formatUtcTime(UtcInstant instant) {
  final d = instant.asUtcDateTime;
  final hh = d.hour.toString().padLeft(2, '0');
  final mm = d.minute.toString().padLeft(2, '0');
  return '$hh:${mm}Z';
}
