import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/model/incomplete_flight.dart';
import '../../domain/repository/flight_read_repository.dart';
import '../entry/fleet.dart';
import '../entry/missing_facts_label.dart';
import '../entry/new_flight_screen.dart';
import '../preferences/app_preferences.dart';
import '../providers/aircraft_providers.dart';
import '../providers/flight_records_providers.dart';
import '../providers/repository_providers.dart';
import '../theme/app_colors.dart';
import '../widgets/date_format.dart';
import '../widgets/neu.dart';
import 'wheel_times_screen.dart';

/// One line identifying [flight] from whatever it does have.
String incompleteFlightTitle(BuildContext context, IncompleteFlight flight) => [
  flight.date == null ? 'No date' : context.dateFormat.format(flight.date!),
  flight.aircraftRegistration.isEmpty
      ? 'No aircraft'
      : flight.aircraftRegistration,
  flight.route.isEmpty ? 'No route' : flight.route.join(' → '),
].join(' · ');

/// Says how many imported entries are waiting for information, and that they
/// are left out of whatever this is shown above. Shown wherever flights are
/// added up or exported, since a silently short total would be wrong. Takes no
/// space when there are none.
class IncompleteFlightsNotice extends ConsumerWidget {
  const IncompleteFlightsNotice({
    super.key,
    required this.consequence,
    this.dismissKey,
    this.margin = const EdgeInsets.fromLTRB(16, 0, 16, 12),
  });

  /// What being incomplete means here, e.g. "Not counted."
  final String consequence;

  /// Names the screen, where the notice can be closed. It returns once an
  /// entry is added that it did not cover. Null where it always shows: an
  /// export goes to an authority, so what it leaves out is always said.
  final String? dismissKey;
  final EdgeInsets margin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final waiting = ref.watch(incompleteFlightsProvider).value ?? [];
    final ids = [for (final record in waiting) record.id];
    final count = ids.length;
    if (count == 0) return const SizedBox.shrink();
    final dismissKey = this.dismissKey;
    if (dismissKey != null &&
        ref.watch(dismissedIncompleteProvider(dismissKey)).containsAll(ids)) {
      return const SizedBox.shrink();
    }
    final theme = Theme.of(context);
    final ink = context.semanticColors.currencyWarning;

    return Padding(
      padding: margin,
      child: NeuCard(
        color: context.semanticColors.currencyWarningSurface,
        radius: 14,
        depth: NeuDepth.small,
        padding: EdgeInsets.zero,
        onTap: () => Navigator.of(context).push<void>(
          MaterialPageRoute(builder: (_) => const IncompleteFlightsScreen()),
        ),
        child: Row(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 8, 4, 8),
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: count == 1
                            ? '1 flight needs information. '
                            : '$count flights need information. ',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      TextSpan(text: consequence),
                    ],
                  ),
                  style: theme.textTheme.bodySmall?.copyWith(color: ink),
                ),
              ),
            ),
            if (dismissKey == null)
              Padding(
                padding: const EdgeInsets.only(right: 10),
                child: Icon(Icons.chevron_right, size: 20, color: ink),
              )
            else
              IconButton(
                tooltip: 'Dismiss',
                icon: Icon(Icons.close, size: 18, color: ink),
                onPressed: () => ref
                    .read(dismissedIncompleteProvider(dismissKey).notifier)
                    .dismiss(ids),
              ),
          ],
        ),
      ),
    );
  }
}

/// Every imported entry still missing a required fact. Opening one goes to the
/// ordinary entry form, filled in with what the import did have.
class IncompleteFlightsScreen extends ConsumerWidget {
  const IncompleteFlightsScreen({super.key});

  Future<void> _delete(
    BuildContext context,
    WidgetRef ref,
    IncompleteFlightRecord record,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete this entry?'),
        content: Text(
          '${incompleteFlightTitle(context, record.flight)}\n\n'
          'It will be removed from this app. Your import file is not changed.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await ref.read(flightRepositoryProvider).deleteIncomplete(record.id);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final ink = context.inkTiers;
    final records = ref.watch(incompleteFlightsProvider);
    final fleet = ref.watch(aircraftRecordsProvider).value ?? const [];

    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const PushedScreenBar(title: 'Needs information'),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
              child: Text(
                'These imported flights are missing details. They are left out '
                'of totals, currency and exports until you fill them in.',
                style: theme.textTheme.bodyMedium?.copyWith(color: ink.muted),
              ),
            ),
            WheelTimesOffer(records: records.value ?? const []),
            Expanded(
              child: records.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (_, _) => const Padding(
                  padding: EdgeInsets.all(20),
                  child: Text('These flights could not be loaded.'),
                ),
                data: (records) => records.isEmpty
                    ? const Padding(
                        padding: EdgeInsets.all(20),
                        child: Text('Nothing left to fill in.'),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                        itemCount: records.length,
                        itemBuilder: (context, index) {
                          final record = records[index];
                          final flight = record.flight;
                          return IncompleteFlightCard(
                            flight: flight,
                            missing: flight.missing(
                              aircraftKnown:
                                  findFleetAircraft(
                                    fleet,
                                    flight.aircraftRegistration,
                                  ) !=
                                  null,
                            ),
                            onDelete: () => _delete(context, ref, record),
                            onTap: () => Navigator.of(context).push<void>(
                              MaterialPageRoute(
                                builder: (_) =>
                                    NewFlightScreen.complete(record: record),
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One entry of [IncompleteFlightsScreen]: what it is and what it lacks.
class IncompleteFlightCard extends StatelessWidget {
  const IncompleteFlightCard({
    super.key,
    required this.flight,
    required this.missing,
    required this.onTap,
    required this.onDelete,
  });

  final IncompleteFlight flight;
  final List<RequiredFact> missing;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return NeuCard(
      radius: 18,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(16, 12, 6, 12),
      onTap: onTap,
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  incompleteFlightTitle(context, flight),
                  style: theme.textTheme.titleSmall,
                ),
                const SizedBox(height: 3),
                Text(
                  missingFactsLabel(missing),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: context.semanticColors.currencyWarning,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            icon: const Icon(Icons.delete_outline),
            tooltip: 'Delete',
            onPressed: onDelete,
          ),
        ],
      ),
    );
  }
}
