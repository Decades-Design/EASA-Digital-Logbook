import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/repositories/aircraft_repository.dart';
import '../../domain/model/calendar_date.dart';
import '../../domain/repository/flight_read_repository.dart';
import '../aerodromes/aerodrome_picker_screen.dart';
import '../entry/widgets/entry_section_label.dart';
import '../entry/widgets/entry_top_bar.dart';
import '../providers/aircraft_providers.dart';
import '../widgets/date_format.dart';
import 'logbook_filter.dart';
import '../widgets/neu.dart';
import '../widgets/neu_field.dart';
import '../widgets/adaptive.dart';

/// #64: the structured side of Logbook's search/filter — date range,
/// aircraft, aerodrome, capacity dimensions, day/night, IFR. Free text
/// stays on the Logbook screen's own search box, not duplicated here.
///
/// Returns the edited [LogbookFilter] via `Navigator.pop` on Apply, or
/// `null` if cancelled.
class LogbookFiltersScreen extends ConsumerStatefulWidget {
  const LogbookFiltersScreen({super.key, required this.initial});

  final LogbookFilter initial;

  @override
  ConsumerState<LogbookFiltersScreen> createState() =>
      _LogbookFiltersScreenState();
}

class _LogbookFiltersScreenState extends ConsumerState<LogbookFiltersScreen> {
  late LogbookFilter _filter;

  @override
  void initState() {
    super.initState();
    _filter = widget.initial;
  }

  Future<void> _pickDate({required bool isFrom}) async {
    final now = DateTime.now();
    final current = isFrom ? _filter.from : _filter.to;
    final picked = await showAppDatePicker(
      context: context,
      initialDate: current == null
          ? now
          : DateTime(current.year, current.month, current.day),
      firstDate: DateTime(1944),
      lastDate: DateTime(now.year + 1),
    );
    if (picked == null) return;
    final date = CalendarDate(picked.year, picked.month, picked.day);
    setState(() {
      _filter = isFrom
          ? _filter.copyWith(from: date)
          : _filter.copyWith(to: date);
    });
  }

  Future<void> _pickAircraft() async {
    final records = [...?ref.read(aircraftRecordsProvider).value]
      ..sort(
        (a, b) => a.aircraft.registration.compareTo(b.aircraft.registration),
      );
    final archived = records.where((r) => r.aircraft.archived);

    Widget tile(BuildContext context, AircraftRecord record) => ListTile(
      title: Text(record.aircraft.registration),
      subtitle: Text(
        '${record.aircraft.manufacturer} ${record.aircraft.model}',
      ),
      onTap: () => Navigator.of(context).pop(record.id),
    );

    final selected = await showModalBottomSheet<String?>(
      context: context,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(
              title: const Text('Any aircraft'),
              onTap: () => Navigator.of(context).pop(''),
            ),
            for (final record in records)
              if (!record.aircraft.archived) tile(context, record),
            // Sold or written off, but still in the flights being searched.
            if (archived.isNotEmpty) ...[
              const SectionCaps('ARCHIVED'),
              for (final record in archived) tile(context, record),
            ],
          ],
        ),
      ),
    );
    if (selected == null) return;
    if (selected.isEmpty) {
      setState(() => _filter = _filter.copyWith(clearAircraft: true));
      return;
    }
    final record = records.firstWhere((r) => r.id == selected);
    setState(
      () => _filter = _filter.copyWith(
        aircraftId: record.id,
        aircraftLabel: record.aircraft.registration,
      ),
    );
  }

  Future<void> _pickAerodrome() async {
    final identifier = await Navigator.of(
      context,
    ).push<String>(AppPageRoute(builder: (_) => const AerodromePickerScreen()));
    if (identifier == null) return;
    setState(() => _filter = _filter.copyWith(aerodromeIdentifier: identifier));
  }

  @override
  Widget build(BuildContext context) {
    // Watched, so that the list is there when the aircraft field is tapped.
    ref.watch(aircraftRecordsProvider);
    final capacity = _filter.capacity ?? const CapacityFilter();

    void setCapacity(CapacityFilter Function(CapacityFilter) update) {
      setState(() => _filter = _filter.copyWith(capacity: update(capacity)));
    }

    Widget field(String label, String value, VoidCallback onTap) => NeuField(
      label: label,
      onTap: onTap,
      child: Text(value, overflow: TextOverflow.ellipsis),
    );

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            EntryTopBar(
              title: 'Filters',
              onSaveDraft: () => Navigator.of(context).pop(_filter),
              saveLabel: 'Apply',
            ),
            Expanded(
              child: ListView(
                padding: EdgeInsets.zero,
                children: [
                  EntrySection(
                    label: 'Date range',
                    child: EntryGrid(
                      children: [
                        field(
                          'From',
                          _formatDate(context, _filter.from),
                          () => _pickDate(isFrom: true),
                        ),
                        field(
                          'To',
                          _formatDate(context, _filter.to),
                          () => _pickDate(isFrom: false),
                        ),
                      ],
                    ),
                  ),
                  EntrySection(
                    label: 'Aircraft and aerodrome',
                    child: EntryGrid(
                      children: [
                        field(
                          'Aircraft',
                          _filter.aircraftLabel ?? 'Any',
                          _pickAircraft,
                        ),
                        field(
                          'Aerodrome',
                          _filter.aerodromeIdentifier ?? 'Any',
                          _pickAerodrome,
                        ),
                      ],
                    ),
                  ),
                  EntrySection(
                    label: 'Conditions',
                    child: Column(
                      children: [
                        _TriStateRow(
                          label: 'Night flying',
                          value: _filter.hasNightFlying,
                          onChanged: (v) => setState(
                            () => _filter = v == null
                                ? _filter.copyWith(clearNight: true)
                                : _filter.copyWith(hasNightFlying: v),
                          ),
                        ),
                        _TriStateRow(
                          label: 'IFR flight plan filed',
                          value: _filter.ifrFlightPlanFiled,
                          onChanged: (v) => setState(
                            () => _filter = v == null
                                ? _filter.copyWith(clearIfr: true)
                                : _filter.copyWith(ifrFlightPlanFiled: v),
                          ),
                        ),
                      ],
                    ),
                  ),
                  EntrySection(
                    label: 'Crew and capacity',
                    child: Column(
                      children: [
                        _TriStateRow(
                          label: 'Command authority',
                          value: capacity.commandAuthority,
                          onChanged: (v) => setCapacity(
                            (c) => c.copyWith(commandAuthority: v),
                          ),
                        ),
                        _TriStateRow(
                          label: 'Sole manipulator',
                          value: capacity.soleManipulator,
                          onChanged: (v) => setCapacity(
                            (c) => c.copyWith(soleManipulator: v),
                          ),
                        ),
                        _TriStateRow(
                          label: 'Sole occupant',
                          value: capacity.soleOccupant,
                          onChanged: (v) =>
                              setCapacity((c) => c.copyWith(soleOccupant: v)),
                        ),
                        _TriStateRow(
                          label: 'Multi-pilot operation',
                          value: capacity.multiPilotOperation,
                          onChanged: (v) => setCapacity(
                            (c) => c.copyWith(multiPilotOperation: v),
                          ),
                        ),
                        _TriStateRow(
                          label: 'Acting as instructor',
                          value: capacity.actingAsInstructor,
                          onChanged: (v) => setCapacity(
                            (c) => c.copyWith(actingAsInstructor: v),
                          ),
                        ),
                        _TriStateRow(
                          label: 'Acting as examiner',
                          value: capacity.actingAsExaminer,
                          onChanged: (v) => setCapacity(
                            (c) => c.copyWith(actingAsExaminer: v),
                          ),
                        ),
                        _TriStateRow(
                          label: 'PICUS claimed',
                          value: capacity.picusClaimed,
                          onChanged: (v) =>
                              setCapacity((c) => c.copyWith(picusClaimed: v)),
                        ),
                      ],
                    ),
                  ),
                  if (!_filter.isEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 8, 18, 0),
                      child: NeuButton(
                        label: 'Clear all filters',
                        onPressed: () => setState(
                          () => _filter = LogbookFilter(
                            searchText: _filter.searchText,
                          ),
                        ),
                      ),
                    ),
                  const SizedBox(height: 32),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Any / Yes / No — every structured toggle in this screen is this same
/// three-state shape (`null` = don't filter on this dimension at all,
/// never a silently-defaulted "no").
class _TriStateRow extends StatelessWidget {
  const _TriStateRow({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final bool? value;
  final ValueChanged<bool?> onChanged;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      children: [
        Expanded(
          child: Text(label, style: Theme.of(context).textTheme.bodyLarge),
        ),
        const SizedBox(width: 8),
        NeuSegmented<bool?>(
          value: value,
          options: const {null: 'Any', true: 'Yes', false: 'No'},
          onChanged: onChanged,
        ),
      ],
    ),
  );
}

String _formatDate(BuildContext context, CalendarDate? date) =>
    date == null ? 'Any' : context.dateFormat.format(date);
