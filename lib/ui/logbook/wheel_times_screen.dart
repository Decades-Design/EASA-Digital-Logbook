import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/model/flight_duration.dart';
import '../../domain/model/incomplete_flight.dart';
import '../../domain/model/utc_instant.dart';
import '../../domain/repository/flight_read_repository.dart';
import '../providers/repository_providers.dart';
import '../theme/app_colors.dart';
import '../widgets/neu.dart';
import 'incomplete_flights.dart';
import '../widgets/adaptive.dart';

List<IncompleteFlightRecord> _switchable(
  List<IncompleteFlightRecord> records,
) => [
  for (final record in records)
    if (record.flight.wheelTimesAsBlockTimes != null) record,
];

/// Says how many of [records] have wheel times but no block times, and opens
/// [WheelTimesScreen]. Takes no space when there are none.
class WheelTimesOffer extends StatelessWidget {
  const WheelTimesOffer({super.key, required this.records});

  final List<IncompleteFlightRecord> records;

  @override
  Widget build(BuildContext context) {
    final switchable = _switchable(records);
    if (switchable.isEmpty) return const SizedBox.shrink();
    return NeuCard(
      radius: 18,
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      onTap: () => Navigator.of(context).push<void>(
        AppPageRoute(builder: (_) => WheelTimesScreen(records: records)),
      ),
      child: NeuRowContent(
        title: 'Use wheel times as block times',
        subtitle: switchable.length == 1
            ? '1 flight has wheels off and on times but no block times.'
            : '${switchable.length} flights have wheels off and on times but '
                  'no block times.',
        chevron: true,
      ),
    );
  }
}

/// Lets the pilot choose which entries logged their block times as wheel
/// times, and switches those. Everything is ticked except an entry whose
/// imported total says its wheel times are what they claim to be.
class WheelTimesScreen extends ConsumerStatefulWidget {
  const WheelTimesScreen({super.key, required this.records});

  final List<IncompleteFlightRecord> records;

  @override
  ConsumerState<WheelTimesScreen> createState() => _WheelTimesScreenState();
}

class _WheelTimesScreenState extends ConsumerState<WheelTimesScreen> {
  late final _records = _switchable(widget.records);
  late final _selected = {
    for (final record in _records)
      if (!record.flight.wheelTimesDisagreeWithTotal) record.id,
  };
  bool _busy = false;

  Future<void> _apply() async {
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    final repository = ref.read(flightRepositoryProvider);
    final aircraft = ref.read(aircraftRepositoryProvider);
    try {
      final applied = await repository.updateIncomplete([
        for (final record in _records)
          if (_selected.contains(record.id))
            (
              id: record.id,
              flight: record.flight.wheelTimesAsBlockTimes!,
              aircraftId: await aircraft.findIdByRegistration(
                record.flight.aircraftRegistration,
              ),
            ),
      ]);
      final waiting = applied.where((entry) => entry.draftId == null).length;
      final done = applied.length - waiting;
      messenger.showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 10),
          persist: false,
          content: Text(
            '$done flight(s) completed.'
            '${waiting == 0 ? '' : ' $waiting still need other details.'}',
          ),
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () async {
              try {
                await repository.undoIncompleteUpdates(applied);
              } on StateError {
                messenger.showSnackBar(
                  const SnackBar(
                    content: Text(
                      'Not undone: one of these flights has changed since.',
                    ),
                  ),
                );
              }
            },
          ),
        ),
      );
      if (mounted) Navigator.of(context).pop();
    } on StateError {
      messenger.showSnackBar(
        const SnackBar(
          content: Text(
            'Nothing was switched: one of these flights has changed. '
            'Go back and try again.',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = context.inkTiers.muted;
    final disagreeing = _records
        .where((record) => record.flight.wheelTimesDisagreeWithTotal)
        .length;
    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const PushedScreenBar(title: 'Wheel times'),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
              child: Text(
                'Tick the flights where you logged your block times as wheels '
                'off and on. Those times become the block times, and the air '
                'times are left empty.',
                style: theme.textTheme.bodyMedium?.copyWith(color: muted),
              ),
            ),
            if (disagreeing > 0)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: NeuNote(
                  '$disagreeing not ticked: the total in your import does not '
                  'match the wheel times, so they may really be air time.',
                ),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Wrap(
                children: [
                  TextButton(
                    onPressed: () => setState(
                      () => _selected.addAll([for (final r in _records) r.id]),
                    ),
                    child: const Text('Select all'),
                  ),
                  TextButton(
                    onPressed: () => setState(_selected.clear),
                    child: const Text('Select none'),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
                itemCount: _records.length,
                itemBuilder: (context, index) {
                  final record = _records[index];
                  return _WheelTimesTile(
                    flight: record.flight,
                    selected: _selected.contains(record.id),
                    onChanged: (selected) => setState(
                      () => selected
                          ? _selected.add(record.id)
                          : _selected.remove(record.id),
                    ),
                  );
                },
              ),
            ),
            PinnedActions(
              children: [
                NeuButton(
                  label: 'Switch ${_selected.length} flight(s)',
                  style: NeuButtonStyle.accent,
                  busy: _busy,
                  onPressed: _selected.isEmpty || _busy ? null : _apply,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _WheelTimesTile extends StatelessWidget {
  const _WheelTimesTile({
    required this.flight,
    required this.selected,
    required this.onChanged,
  });

  final IncompleteFlight flight;
  final bool selected;
  final ValueChanged<bool> onChanged;

  static String _time(UtcInstant instant) {
    final time = instant.asUtcDateTime;
    return '${time.hour.toString().padLeft(2, '0')}:'
        '${time.minute.toString().padLeft(2, '0')}Z';
  }

  @override
  Widget build(BuildContext context) {
    final small = Theme.of(context).textTheme.bodySmall;
    final (off, on) = (flight.takeoff!, flight.landing!);
    final total = flight.sourceTotal;
    return NeuCard(
      radius: 18,
      margin: const EdgeInsets.only(bottom: 11),
      padding: const EdgeInsets.fromLTRB(6, 8, 14, 10),
      onTap: () => onChanged(!selected),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Checkbox(value: selected, onChanged: (v) => onChanged(v ?? false)),
          const SizedBox(width: 4),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(incompleteFlightTitle(context, flight)),
                const SizedBox(height: 2),
                Text(
                  '${_time(off)}–${_time(on)} · '
                  '${FlightDuration(on.minutesSince(off)).toHoursMinutes()}',
                  style: small?.copyWith(color: context.inkTiers.muted),
                ),
                if (total != null && flight.wheelTimesDisagreeWithTotal)
                  Text(
                    'Imported total: ${total.toHoursMinutes()}',
                    style: small?.copyWith(
                      color: context.semanticColors.currencyWarning,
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
