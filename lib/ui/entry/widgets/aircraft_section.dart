import 'package:flutter/material.dart';

import '../../../domain/model/aircraft.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_typography.dart';
import '../../widgets/neu.dart';
import '../../widgets/neu_field.dart';
import '../../../domain/model/fstd.dart';
import '../../simulator/session_display.dart';
import '../fleet.dart';
import 'entry_section_label.dart';

/// The most fleet rows the picker ever renders at once, so a career's worth
/// of registrations never becomes an unbounded list. Search narrows it.
const int _maxFleetResults = 20;

/// §1 of docs/entry-form.md: aircraft first, registration only — it
/// determines the shape of everything below. A registration matching one of
/// the pilot's own aircraft resolves type, chips and the pushback note; one
/// that doesn't match resolves nothing, rather than guessing (CLAUDE.md:
/// "never guess a missing discriminator").
class AircraftSection extends StatelessWidget {
  const AircraftSection({
    super.key,
    required this.controller,
    required this.fleet,
    required this.resolved,
    required this.onAddAircraft,
    required this.fleetOpen,
    required this.onToggleFleet,
    required this.onFocusRegistration,
    required this.onPickAircraft,
    this.simulators = const [],
    this.onPickSimulator,
    required this.searchController,
    required this.dateField,
  });

  final TextEditingController controller;

  /// Sits beside the registration.
  final Widget dateField;

  /// The pilot's own active aircraft, in the order they should be offered.
  final List<Aircraft> fleet;

  /// Opens the add-aircraft screen, for a registration not stored yet.
  final VoidCallback onAddAircraft;

  /// Null until the typed registration matches a fleet entry.
  final Aircraft? resolved;

  final bool fleetOpen;
  final VoidCallback onToggleFleet;
  final VoidCallback onFocusRegistration;
  final ValueChanged<Aircraft> onPickAircraft;

  /// The pilot's own active simulators. Empty where the entry has to be a
  /// flight, and for a pilot who saved none, who then sees nothing of them.
  final List<Fstd> simulators;
  final ValueChanged<Fstd>? onPickSimulator;

  /// Filters the fleet list by registration or type — docs/entry-form.md
  /// §10: recent/matching aircraft should be quick to find, not a long
  /// scroll. Owned by the parent screen like every other text field here,
  /// so its listener-driven rebuild (see `NewFlightScreen.initState`)
  /// re-filters as the pilot types.
  final TextEditingController searchController;

  List<Aircraft> get _fleetMatches {
    final query = searchController.text.trim().toLowerCase();
    final queryKey = registrationKey(query);
    final matches = query.isEmpty
        ? fleet
        : fleet.where(
            (entry) =>
                entry.registration.toLowerCase().contains(query) ||
                queryKey.isNotEmpty &&
                    registrationKey(entry.registration).contains(queryKey) ||
                aircraftTypeLabel(entry).toLowerCase().contains(query),
          );
    return matches.toList();
  }

  List<Fstd> get _simulatorMatches {
    final query = searchController.text.trim().toLowerCase();
    return [
      for (final device in simulators)
        if (simulatorLabel(device).toLowerCase().contains(query)) device,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = context.inkTiers.muted;
    final resolved = this.resolved;
    final matches = _fleetMatches;
    final shown = matches.take(_maxFleetResults).toList();
    final simulatorMatches = _simulatorMatches;

    return EntrySection(
      label: 'Aircraft',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          EntryGrid(
            children: [
              NeuTextField(
                label: 'Registration',
                controller: controller,
                mono: true,
                autocorrect: false,
                textCapitalization: TextCapitalization.characters,
                hint: 'e.g. G-EZTK',
                onTap: onFocusRegistration,
                trailing: NeuFieldAction(
                  icon: fleetOpen ? Icons.expand_less : Icons.expand_more,
                  tooltip: fleetOpen ? 'Close the list' : 'Change aircraft',
                  onPressed: onToggleFleet,
                ),
              ),
              dateField,
            ],
          ),
          if (resolved != null) ...[
            const SizedBox(height: 11),
            AircraftLine(resolved),
          ],
          if (fleetOpen) ...[
            const SizedBox(height: 14),
            NeuWell(
              radius: 20,
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 0),
              child: Row(
                children: [
                  Icon(Icons.search, size: 18, color: muted),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: searchController,
                      textCapitalization: TextCapitalization.characters,
                      style: theme.textTheme.bodyMedium,
                      decoration:
                          bareInputDecoration(
                            hint: 'Search registration or type',
                          ).copyWith(
                            contentPadding: const EdgeInsets.symmetric(
                              vertical: 12,
                            ),
                          ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            if (matches.isEmpty && simulatorMatches.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: EntryHint(
                  fleet.isEmpty
                      ? 'No aircraft saved yet. Import a logbook, or add one '
                            'here.'
                      : 'No aircraft match "${searchController.text.trim()}"',
                ),
              )
            else
              for (final entry in shown) ...[
                _FleetRow(
                  entry: entry,
                  selected: entry.registration == resolved?.registration,
                  onTap: () => onPickAircraft(entry),
                ),
                if (entry != shown.last)
                  Divider(height: 1, color: context.surfaces.hairline),
              ],
            if (matches.length > shown.length)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: EntryHint(
                  '${matches.length - shown.length} more aircraft. Search '
                  'above to find them.',
                ),
              ),
            for (final device in simulatorMatches) ...[
              if (matches.isNotEmpty || device != simulatorMatches.first)
                Divider(height: 1, color: context.surfaces.hairline),
              _SimulatorRow(
                device: device,
                onTap: () => onPickSimulator?.call(device),
              ),
            ],
            const SizedBox(height: 8),
            NeuButton(label: '+ Add an aircraft', onPressed: onAddAircraft),
          ],
          if (resolved != null && usesPushback(resolved)) ...[
            const SizedBox(height: 11),
            const EntryHint(
              'Pushback operations: EASA counts from first movement, the FAA '
              'from movement under own power. Block start is recorded per '
              'profile.',
            ),
          ],
        ],
      ),
    );
  }
}

/// What a registration resolves to: type, category, class and crew.
class AircraftLine extends StatelessWidget {
  const AircraftLine(this.aircraft, {super.key});

  final Aircraft aircraft;

  @override
  Widget build(BuildContext context) => EntryHint(
    [aircraftTypeLabel(aircraft), ...aircraftChips(aircraft)].join(' · '),
  );
}

class _FleetRow extends StatelessWidget {
  const _FleetRow({
    required this.entry,
    required this.selected,
    required this.onTap,
  });

  final Aircraft entry;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 13),
        child: Row(
          children: [
            Text(
              entry.registration,
              style: AppMonoText.value(
                selected
                    ? theme.colorScheme.primary
                    : theme.colorScheme.onSurface,
                size: 13.5,
                weight: FontWeight.w600,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                aircraftTypeLabel(entry),
                textAlign: TextAlign.right,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: context.inkTiers.muted,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Tagged, because choosing one makes the entry a session and not a flight.
class _SimulatorRow extends StatelessWidget {
  const _SimulatorRow({required this.device, required this.onTap});

  final Fstd device;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(10),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 13),
      child: Row(
        children: [
          Expanded(
            child: Text(
              simulatorLabel(device),
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
          const SizedBox(width: 10),
          const NeuTag('SIMULATOR'),
        ],
      ),
    ),
  );
}
