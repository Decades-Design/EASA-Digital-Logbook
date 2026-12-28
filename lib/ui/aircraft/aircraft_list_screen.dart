import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/repositories/aircraft_repository.dart';
import '../../domain/pilot_record/licence.dart';
import '../jurisdiction_display.dart';
import '../providers/aircraft_providers.dart';
import '../../data/repositories/simulator_repository.dart';
import '../providers/simulator_session_providers.dart';
import '../simulator/session_display.dart';
import '../simulator/simulator_edit_screen.dart';
import '../providers/pilot_profile_providers.dart';
import '../site/site_page_body.dart';
import '../theme/app_colors.dart';
import '../theme/app_typography.dart';
import 'aircraft_edit_screen.dart';
import '../widgets/neu.dart';
import '../widgets/adaptive.dart';

/// #61: add, edit and archive the aircraft the pilot flies. Reached from
/// Settings; the entry form's picker offers the active ones.
class AircraftListScreen extends ConsumerWidget {
  const AircraftListScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final recordsAsync = ref.watch(aircraftRecordsProvider);
    void add() => Navigator.of(
      context,
    ).push<void>(AppPageRoute(builder: (_) => const AircraftEditScreen()));

    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            PushedScreenBar(
              title: 'Aircraft',
              actions: [
                if (context.isSitePage)
                  NeuButton(
                    label: 'Add aircraft',
                    compact: true,
                    onPressed: add,
                  )
                else
                  NeuIconButton(
                    icon: Icons.add,
                    tooltip: 'Add aircraft',
                    onPressed: add,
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

                  final simulators =
                      ref.watch(simulatorsProvider).value ??
                      const <SimulatorRecord>[];
                  final archivedSimulators = [
                    for (final r in simulators)
                      if (r.archived) r,
                  ];

                  return ListView(
                    padding: const EdgeInsets.only(top: 4, bottom: 32),
                    children: [
                      if (active.isEmpty && archived.isEmpty)
                        Padding(
                          padding: const EdgeInsets.all(20),
                          child: Text(
                            'No aircraft yet. Tap + to add one.',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: context.inkTiers.muted,
                            ),
                          ),
                        ),
                      for (final record in active) _AircraftRow(record: record),
                      const SectionCaps('SIMULATORS'),
                      for (final record in simulators)
                        if (!record.archived) _SimulatorRow(record: record),
                      Center(
                        child: TextButton(
                          onPressed: () => Navigator.of(context).push<void>(
                            AppPageRoute(
                              builder: (_) => const SimulatorEditScreen(),
                            ),
                          ),
                          child: const Text('Add a simulator'),
                        ),
                      ),
                      if (archived.isNotEmpty ||
                          archivedSimulators.isNotEmpty) ...[
                        const SectionCaps('ARCHIVED'),
                        for (final record in archived)
                          _AircraftRow(record: record),
                        for (final record in archivedSimulators)
                          _SimulatorRow(record: record),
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

class _AircraftRow extends ConsumerWidget {
  const _AircraftRow({required this.record});

  final AircraftRecord record;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final ink = context.inkTiers;
    final aircraft = record.aircraft;
    final qualificationCount = [
      for (final set in aircraft.requiredQualifications.values) ...set,
    ].length;
    // Imported aircraft, and those added before a licence was, have never been
    // looked at for it.
    final unconfirmed = [
      if (!aircraft.archived)
        for (final licence
            in ref.watch(licencesProvider).value ?? const <Licence>[])
          if (!aircraft.requiredQualifications.containsKey(
            licence.jurisdictionId,
          ))
            jurisdictionShortLabels[licence.jurisdictionId] ??
                licence.jurisdictionId,
    ];

    return NeuCard(
      radius: 18,
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      onTap: () => Navigator.of(context).push<void>(
        AppPageRoute(builder: (_) => AircraftEditScreen(existing: record)),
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
                if (unconfirmed.isNotEmpty)
                  Text(
                    '${unconfirmed.join(' and ')} requirements not confirmed',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: ink.muted,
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

class _SimulatorRow extends ConsumerWidget {
  const _SimulatorRow({required this.record});

  final SimulatorRecord record;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final ink = context.inkTiers;
    final held = [
      for (final licence
          in ref.watch(licencesProvider).value ?? const <Licence>[])
        licence.jurisdictionId,
    ];
    return NeuCard(
      radius: 18,
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      onTap: () => Navigator.of(context).push<void>(
        AppPageRoute(builder: (_) => SimulatorEditScreen(existing: record)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  simulatorLabel(record.device),
                  style: theme.textTheme.bodyLarge?.copyWith(
                    color: record.archived ? ink.faint : null,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (held.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    simulatorLevels(record.device, held),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: record.archived ? ink.faint : ink.muted,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 4),
          Icon(Icons.chevron_right, size: 20, color: ink.muted),
        ],
      ),
    );
  }
}
