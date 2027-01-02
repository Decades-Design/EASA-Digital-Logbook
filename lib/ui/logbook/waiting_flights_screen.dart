import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/model/incomplete_flight.dart';
import '../../domain/repository/flight_read_repository.dart';
import '../providers/flight_question_providers.dart';
import '../providers/repository_providers.dart';
import '../theme/app_colors.dart';
import '../widgets/neu.dart';
import 'incomplete_flights.dart';

/// Lets the pilot choose which waiting entries to change in one way, and
/// changes those together, with an undo.
class WaitingFlightsScreen extends ConsumerStatefulWidget {
  const WaitingFlightsScreen({
    super.key,
    required this.title,
    required this.intro,
    required this.records,
    required this.change,
    required this.ticked,
    required this.untickedNote,
    required this.details,
    required this.action,
    this.summary,
  });

  final String title;
  final String intro;

  /// Entries [change] does not apply to are left out.
  final List<IncompleteFlightRecord> records;

  /// The entry as it becomes, or null where this does not apply.
  final IncompleteFlight? Function(IncompleteFlight flight) change;

  /// Whether an entry starts out chosen.
  final bool Function(IncompleteFlight flight) ticked;

  /// Why some entries do not.
  final String Function(int count) untickedNote;

  /// The lines under an entry's title.
  final List<Widget> Function(BuildContext context, IncompleteFlight flight)
  details;
  final String Function(int count) action;

  /// Said about the chosen entries as they become.
  final String Function(List<IncompleteFlight> changed)? summary;

  @override
  ConsumerState<WaitingFlightsScreen> createState() =>
      _WaitingFlightsScreenState();
}

class _WaitingFlightsScreenState extends ConsumerState<WaitingFlightsScreen> {
  late final _records = [
    for (final record in widget.records)
      if (widget.change(record.flight) case final changed?)
        (record: record, changed: changed),
  ];
  late final _selected = {
    for (final (:record, changed: _) in _records)
      if (widget.ticked(record.flight)) record.id,
  };
  bool _busy = false;

  Future<void> _apply() async {
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    final repository = ref.read(flightRepositoryProvider);
    final aircraft = ref.read(aircraftRepositoryProvider);
    try {
      final applied = await repository.updateIncomplete([
        for (final (:record, :changed) in _records)
          if (_selected.contains(record.id))
            (
              id: record.id,
              flight: changed,
              aircraftId: await aircraft.findIdByRegistration(
                record.flight.aircraftRegistration,
              ),
            ),
      ], asked: await ref.read(flightQuestionsProvider.future));
      final waiting = applied.where((entry) => entry.draft == null).length;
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
            'Nothing was changed: one of these flights has changed. '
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
    final unticked = _records
        .where((entry) => !widget.ticked(entry.record.flight))
        .length;
    final summary = _selected.isEmpty
        ? null
        : widget.summary?.call([
            for (final (:record, :changed) in _records)
              if (_selected.contains(record.id)) changed,
          ]);
    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            PushedScreenBar(title: widget.title),
            Expanded(
              child: CustomScrollView(
                slivers: [
                  SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                          child: Text(
                            widget.intro,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: muted,
                            ),
                          ),
                        ),
                        if (unticked > 0)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                            child: NeuNote(widget.untickedNote(unticked)),
                          ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: Wrap(
                            children: [
                              TextButton(
                                onPressed: () => setState(
                                  () => _selected.addAll([
                                    for (final entry in _records)
                                      entry.record.id,
                                  ]),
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
                      ],
                    ),
                  ),
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
                    sliver: SliverList.builder(
                      itemCount: _records.length,
                      itemBuilder: (context, index) {
                        final record = _records[index].record;
                        return _WaitingFlightTile(
                          flight: record.flight,
                          details: widget.details(context, record.flight),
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
                ],
              ),
            ),
            if (summary != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                child: Text(
                  summary,
                  style: theme.textTheme.bodyMedium?.copyWith(color: muted),
                ),
              ),
            PinnedActions(
              children: [
                NeuButton(
                  label: widget.action(_selected.length),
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

class _WaitingFlightTile extends StatelessWidget {
  const _WaitingFlightTile({
    required this.flight,
    required this.details,
    required this.selected,
    required this.onChanged,
  });

  final IncompleteFlight flight;
  final List<Widget> details;
  final bool selected;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => NeuCard(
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
              ...details,
            ],
          ),
        ),
      ],
    ),
  );
}
