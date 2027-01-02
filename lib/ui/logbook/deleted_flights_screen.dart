import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/model/flight_times.dart';
import '../providers/flight_records_providers.dart';
import '../providers/simulator_session_providers.dart';
import '../simulator/session_display.dart';
import '../simulator/simulator_session_detail_screen.dart';
import '../theme/app_colors.dart';
import '../theme/app_typography.dart';
import '../widgets/date_format.dart';
import '../widgets/duration_text.dart';
import '../widgets/neu.dart';
import 'delete_flight.dart';
import 'revision_history_screen.dart';
import '../widgets/adaptive.dart';
import '../../domain/model/flight_logbook_date.dart';

/// Deleted flights and simulator sessions that had been exported, which is why
/// they are still here.
class DeletedFlightsScreen extends ConsumerWidget {
  const DeletedFlightsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final flights = ref.watch(deletedFlightsProvider);
    final sessions = ref.watch(deletedSessionsProvider);
    final format = context.dateFormat;
    void open(Widget screen) =>
        Navigator.of(context).push<void>(AppPageRoute(builder: (_) => screen));

    final Widget body;
    if (flights.hasError || sessions.hasError) {
      body = const Padding(
        padding: EdgeInsets.all(20),
        child: Text('Deleted flights could not be loaded.'),
      );
    } else if (flights.isLoading || sessions.isLoading) {
      body = const Center(child: CircularProgressIndicator());
    } else {
      final cards = [
        for (final record in flights.requireValue)
          _DeletedCard(
            title: record.flight.route.join(' → '),
            details:
                '${format.format(record.flight.logbookDate)} · '
                '${record.aircraft.registration} · '
                '${record.flight.blockTime.text}',
            onTap: () => open(RevisionHistoryScreen(flightId: record.id)),
            onRestore: () => restoreFlight(context, record.id),
          ),
        for (final record in sessions.requireValue)
          _DeletedCard(
            title: sessionTitle(record.session),
            details:
                '${format.format(record.session.date)} · Simulator · '
                '${record.session.totalTime.text}',
            onTap: () => open(SimulatorSessionDetailScreen(record: record)),
            onRestore: () => restoreSession(context, record.id),
          ),
      ];
      body = cards.isEmpty
          ? const Padding(
              padding: EdgeInsets.all(20),
              child: Text('Nothing deleted.'),
            )
          : ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
              itemCount: cards.length,
              separatorBuilder: (_, _) => const SizedBox(height: 11),
              itemBuilder: (_, index) => cards[index],
            );
    }

    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            PushedScreenBar(
              title: _deletedLabel(sessions.value?.isNotEmpty ?? false),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
              child: Text(
                'These were in an exported logbook, so a record of them is '
                'kept. They count towards nothing.',
                style: Theme.of(
                  context,
                ).textTheme.bodyMedium?.copyWith(color: context.inkTiers.muted),
              ),
            ),
            Expanded(child: body),
          ],
        ),
      ),
    );
  }
}

/// Sessions are only mentioned to a pilot who has deleted one.
String _deletedLabel(bool anySessions) =>
    anySessions ? 'Deleted flights and sessions' : 'Deleted flights';

class _DeletedCard extends StatelessWidget {
  const _DeletedCard({
    required this.title,
    required this.details,
    required this.onTap,
    required this.onRestore,
  });

  final String title;
  final String details;
  final VoidCallback onTap;
  final VoidCallback onRestore;

  @override
  Widget build(BuildContext context) => NeuCard(
    radius: 18,
    padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
    onTap: onTap,
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: AppMonoText.value(
                  Theme.of(context).colorScheme.onSurface,
                  size: 14.5,
                  weight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                details,
                style: AppMonoText.value(context.inkTiers.muted, size: 11.5),
              ),
            ],
          ),
        ),
        TextButton(onPressed: onRestore, child: const Text('Restore')),
      ],
    ),
  );
}

/// Opens [DeletedFlightsScreen]. Absent while there is nothing deleted.
class DeletedFlightsLink extends ConsumerWidget {
  const DeletedFlightsLink({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final flights = ref.watch(deletedFlightsProvider).value?.length ?? 0;
    final sessions = ref.watch(deletedSessionsProvider).value?.length ?? 0;
    if (flights + sessions == 0) return const SizedBox.shrink();
    return Center(
      child: TextButton.icon(
        onPressed: () => Navigator.of(context).push<void>(
          AppPageRoute(builder: (_) => const DeletedFlightsScreen()),
        ),
        icon: const Icon(Icons.delete_outline, size: 18),
        label: Text('${_deletedLabel(sessions > 0)} (${flights + sessions})'),
      ),
    );
  }
}
