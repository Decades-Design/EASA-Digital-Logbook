import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/repositories/aircraft_repository.dart';
import '../providers/aircraft_providers.dart';
import '../theme/app_colors.dart';
import '../theme/app_typography.dart';
import 'aircraft_edit_screen.dart';
import '../widgets/neu.dart';

/// #61: add, edit and archive the aircraft the pilot flies. Reached from
/// Settings; the entry form's picker offers the active ones.
class AircraftListScreen extends ConsumerWidget {
  const AircraftListScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final recordsAsync = ref.watch(aircraftRecordsProvider);

    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            PushedScreenBar(
              title: 'Aircraft',
              actions: [
                NeuIconButton(
                  icon: Icons.add,
                  tooltip: 'Add aircraft',
                  onPressed: () => Navigator.of(context).push<void>(
                    MaterialPageRoute(
                      builder: (_) => const AircraftEditScreen(),
                    ),
                  ),
                ),
              ],
            ),
            Expanded(
              child: recordsAsync.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (error, stackTrace) => const Padding(
                  padding: EdgeInsets.all(20),
                  child: Text('Aircraft could not be loaded.'),
                ),
                data: (records) {
                  final active =
                      [
                        for (final r in records)
                          if (!r.aircraft.archived) r,
                      ]..sort(
                        (a, b) => a.aircraft.registration.compareTo(
                          b.aircraft.registration,
                        ),
                      );
                  final archived =
                      [
                        for (final r in records)
                          if (r.aircraft.archived) r,
                      ]..sort(
                        (a, b) => a.aircraft.registration.compareTo(
                          b.aircraft.registration,
                        ),
                      );

                  if (active.isEmpty && archived.isEmpty) {
                    return Padding(
                      padding: const EdgeInsets.all(20),
                      child: Text(
                        'No aircraft yet. Tap + to add one.',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: context.inkTiers.muted,
                        ),
                      ),
                    );
                  }

                  return ListView(
                    padding: const EdgeInsets.only(top: 4, bottom: 32),
                    children: [
                      for (final record in active) _AircraftRow(record: record),
                      if (archived.isNotEmpty) ...[
                        const SectionCaps('ARCHIVED'),
                        for (final record in archived)
                          _AircraftRow(record: record),
                      ],
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AircraftRow extends StatelessWidget {
  const _AircraftRow({required this.record});

  final AircraftRecord record;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ink = context.inkTiers;
    final aircraft = record.aircraft;
    final qualificationCount = [
      for (final set in aircraft.requiredQualifications.values) ...set,
    ].length;

    return NeuCard(
      radius: 18,
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      onTap: () => Navigator.of(context).push<void>(
        MaterialPageRoute(builder: (_) => AircraftEditScreen(existing: record)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  aircraft.registration,
                  style: AppMonoText.value(
                    aircraft.archived ? ink.faint : theme.colorScheme.onSurface,
                    size: 15,
                    weight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${aircraft.manufacturer} ${aircraft.model}'.trim(),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: aircraft.archived ? ink.faint : ink.muted,
                  ),
                ),
              ],
            ),
          ),
          if (qualificationCount > 0)
            Text(
              '$qualificationCount qual${qualificationCount == 1 ? '' : 's'}',
              style: theme.textTheme.labelSmall?.copyWith(color: ink.muted),
            ),
          const SizedBox(width: 4),
          Icon(Icons.chevron_right, size: 20, color: ink.muted),
        ],
      ),
    );
  }
}
