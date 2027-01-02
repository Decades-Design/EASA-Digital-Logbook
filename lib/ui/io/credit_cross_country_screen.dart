import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/model/flight_times.dart';
import '../../domain/repository/flight_read_repository.dart';
import '../providers/flight_records_providers.dart';
import '../providers/repository_providers.dart';
import '../theme/app_colors.dart';
import '../widgets/date_format.dart';
import '../widgets/neu.dart';
import '../../domain/model/flight_logbook_date.dart';

/// A flight already in the logbook that a file being imported marks as
/// cross-country, though it is stored as not having followed a pre-planned
/// route. [exported] ones keep a history of changes.
typedef CrossCountryCandidate = ({FlightRecord record, bool exported});

/// Lets the pilot choose which of [candidates] to record as having followed a
/// pre-planned route, which is what EASA cross-country needs (FCL.010).
///
/// Imports used to answer that with "no" for every flight. An exported flight
/// starts unticked, because changing it changes a record already handed over.
class CreditCrossCountryScreen extends ConsumerStatefulWidget {
  const CreditCrossCountryScreen({
    super.key,
    required this.candidates,
    required this.sourceLabel,
  });

  final List<CrossCountryCandidate> candidates;
  final String sourceLabel;

  @override
  ConsumerState<CreditCrossCountryScreen> createState() =>
      _CreditCrossCountryScreenState();
}

class _CreditCrossCountryScreenState
    extends ConsumerState<CreditCrossCountryScreen> {
  late final _selected = {
    for (final (:record, :exported) in widget.candidates)
      if (!exported) record.id,
  };
  bool _busy = false;

  Future<void> _apply() async {
    setState(() => _busy = true);
    // The undo outlives this screen, so it can't use [ref].
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final repository = ref.read(flightRepositoryProvider);
    final ids = _selected.toList();
    try {
      await repository.setPrePlannedNavigation(
        ids,
        value: true,
        reason: 'Marked as cross-country in ${widget.sourceLabel}',
      );
    } on StateError {
      messenger.showSnackBar(
        const SnackBar(
          content: Text(
            'Nothing was changed: one of these flights has changed. '
            'Go back and try again.',
          ),
        ),
      );
      if (mounted) setState(() => _busy = false);
      return;
    }
    container.invalidate(flightHistoryProvider);
    messenger.showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 10),
        persist: false,
        content: Text(
          '${ids.length} flight(s) now count as EASA cross-country.',
        ),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () async {
            try {
              await repository.setPrePlannedNavigation(
                ids,
                value: false,
                reason: 'Undid the cross-country change',
              );
              container.invalidate(flightHistoryProvider);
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
    if (mounted) navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = context.inkTiers.muted;
    final exportedCount = widget.candidates.where((c) => c.exported).length;
    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const PushedScreenBar(title: 'Cross-country'),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                    child: Text(
                      'Your file has cross-country time for these flights, but '
                      'your logbook says they did not follow a pre-planned '
                      'route. Ticked flights will count as EASA '
                      'cross-country. Untick any where that is wrong.',
                      style: theme.textTheme.bodyMedium?.copyWith(color: muted),
                    ),
                  ),
                  if (exportedCount > 0)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: NeuNote(
                        '$exportedCount not ticked: already exported. You can '
                        'still tick them, and the change is kept in their '
                        'history.',
                      ),
                    ),
                  Wrap(
                    children: [
                      TextButton(
                        onPressed: () => setState(
                          () => _selected.addAll([
                            for (final c in widget.candidates) c.record.id,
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
                  for (final candidate in widget.candidates)
                    _CandidateTile(
                      candidate: candidate,
                      selected: _selected.contains(candidate.record.id),
                      onChanged: (selected) => setState(
                        () => selected
                            ? _selected.add(candidate.record.id)
                            : _selected.remove(candidate.record.id),
                      ),
                    ),
                ],
              ),
            ),
            PinnedActions(
              children: [
                NeuButton(
                  label: 'Credit ${_selected.length} flight(s)',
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

class _CandidateTile extends StatelessWidget {
  const _CandidateTile({
    required this.candidate,
    required this.selected,
    required this.onChanged,
  });

  final CrossCountryCandidate candidate;
  final bool selected;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final flight = candidate.record.flight;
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
                Text(
                  '${context.dateFormat.format(flight.logbookDate)} · '
                  '${flight.aircraftRegistration} · '
                  '${flight.route.join(' → ')}',
                ),
                const SizedBox(height: 2),
                Text(
                  '${flight.blockTime.toHoursMinutes()}'
                  '${candidate.exported ? ' · Already exported' : ''}',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: context.inkTiers.muted,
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
