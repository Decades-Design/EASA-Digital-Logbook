import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/model/incomplete_flight.dart';
import '../../domain/repository/flight_read_repository.dart';
import '../entry/fleet.dart';
import '../entry/missing_facts_label.dart';
import '../entry/new_flight_screen.dart';
import '../providers/aircraft_providers.dart';
import '../providers/flight_records_providers.dart';
import '../providers/repository_providers.dart';
import '../theme/app_colors.dart';
import '../widgets/date_format.dart';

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
    this.margin = const EdgeInsets.fromLTRB(16, 0, 16, 12),
  });

  /// What being incomplete means here, e.g. "Not counted in these totals."
  final String consequence;
  final EdgeInsets margin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = ref.watch(incompleteFlightsProvider).value?.length ?? 0;
    if (count == 0) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final semantic = context.semanticColors;

    return Padding(
      padding: margin,
      child: Material(
        color: semantic.currencyWarningSurface,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => Navigator.of(context).push<void>(
            MaterialPageRoute(builder: (_) => const IncompleteFlightsScreen()),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        count == 1
                            ? '1 flight needs information'
                            : '$count flights need information',
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: semantic.currencyWarning,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        consequence,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: semantic.currencyWarning,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right, color: semantic.currencyWarning),
              ],
            ),
          ),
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
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 4, 16, 4),
              child: Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.arrow_back),
                    tooltip: 'Back',
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                  Expanded(
                    child: Text(
                      'Needs information',
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
              child: Text(
                'These imported flights are missing details. They are left out '
                'of totals, currency and exports until you fill them in.',
                style: theme.textTheme.bodyMedium?.copyWith(color: ink.muted),
              ),
            ),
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
                    : ListView.separated(
                        padding: const EdgeInsets.only(bottom: 24),
                        itemCount: records.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (context, index) {
                          final record = records[index];
                          final flight = record.flight;
                          final missing = flight.missing(
                            aircraftKnown:
                                findFleetAircraft(
                                  fleet,
                                  flight.aircraftRegistration,
                                ) !=
                                null,
                          );
                          return ListTile(
                            contentPadding: const EdgeInsets.fromLTRB(
                              20,
                              4,
                              8,
                              4,
                            ),
                            title: Text(
                              incompleteFlightTitle(context, flight),
                              style: theme.textTheme.bodyMedium,
                            ),
                            subtitle: Text(
                              missingFactsLabel(missing),
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: context.semanticColors.currencyWarning,
                              ),
                            ),
                            trailing: IconButton(
                              icon: const Icon(Icons.delete_outline),
                              tooltip: 'Delete',
                              onPressed: () => _delete(context, ref, record),
                            ),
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
