import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/model/flight_times.dart';
import '../../domain/repository/flight_read_repository.dart';
import '../providers/flight_records_providers.dart';
import '../theme/app_colors.dart';
import '../theme/app_typography.dart';
import '../widgets/date_format.dart';
import '../widgets/duration_text.dart';
import '../widgets/neu.dart';
import 'delete_flight.dart';
import 'revision_history_screen.dart';

/// Deleted flights that had been exported, which is why they are still here.
class DeletedFlightsScreen extends ConsumerWidget {
  const DeletedFlightsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final muted = context.inkTiers.muted;
    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const PushedScreenBar(title: 'Deleted flights'),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
              child: Text(
                'These flights were in an exported logbook, so a record of '
                'them is kept. They count towards nothing.',
                style: Theme.of(
                  context,
                ).textTheme.bodyMedium?.copyWith(color: muted),
              ),
            ),
            Expanded(
              child: ref
                  .watch(deletedFlightsProvider)
                  .when(
                    loading: () =>
                        const Center(child: CircularProgressIndicator()),
                    error: (_, _) => const Padding(
                      padding: EdgeInsets.all(20),
                      child: Text('Deleted flights could not be loaded.'),
                    ),
                    data: (records) => records.isEmpty
                        ? const Padding(
                            padding: EdgeInsets.all(20),
                            child: Text('No deleted flights.'),
                          )
                        : ListView.separated(
                            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                            itemCount: records.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(height: 11),
                            itemBuilder: (_, index) =>
                                _DeletedFlightCard(record: records[index]),
                          ),
                  ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DeletedFlightCard extends StatelessWidget {
  const _DeletedFlightCard({required this.record});

  final FlightRecord record;

  @override
  Widget build(BuildContext context) {
    final flight = record.flight;
    return NeuCard(
      radius: 18,
      padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
      onTap: () => Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => RevisionHistoryScreen(flightId: record.id),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  flight.route.join(' → '),
                  style: AppMonoText.value(
                    Theme.of(context).colorScheme.onSurface,
                    size: 14.5,
                    weight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${context.dateFormat.formatInstant(flight.offBlocks)} · '
                  '${record.aircraft.registration} · ${flight.blockTime.text}',
                  style: AppMonoText.value(context.inkTiers.muted, size: 11.5),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: () => restoreFlight(context, record.id),
            child: const Text('Restore'),
          ),
        ],
      ),
    );
  }
}

/// Opens [DeletedFlightsScreen]. Absent while there is nothing deleted.
class DeletedFlightsLink extends ConsumerWidget {
  const DeletedFlightsLink({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = ref.watch(deletedFlightsProvider).value?.length ?? 0;
    if (count == 0) return const SizedBox.shrink();
    return Center(
      child: TextButton.icon(
        onPressed: () => Navigator.of(context).push<void>(
          MaterialPageRoute(builder: (_) => const DeletedFlightsScreen()),
        ),
        icon: const Icon(Icons.delete_outline, size: 18),
        label: Text('Deleted flights ($count)'),
      ),
    );
  }
}
