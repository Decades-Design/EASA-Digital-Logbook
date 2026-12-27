import 'package:flutter/material.dart';

import 'counter_stepper.dart';
import 'entry_section_label.dart';

/// §5 of docs/entry-form.md: take-offs and landings are four independent
/// counts (day/night × take-off/landing), never one derived from another —
/// a pilot who took over in flight has zero take-offs and one landing.
/// Values start at zero for a new entry; the docs' "pre-filled from the
/// twilight computation" behaviour needs a route/time-driven twilight
/// engine this screen doesn't have yet, so for now the pilot enters them
/// directly — still immediately editable with no confirmation gate, which
/// is the requirement that actually matters here.
class CountersSection extends StatelessWidget {
  const CountersSection({
    super.key,
    required this.takeoffsDay,
    required this.takeoffsNight,
    required this.landingsDay,
    required this.landingsNight,
    required this.onChangeTakeoffsDay,
    required this.onChangeTakeoffsNight,
    required this.onChangeLandingsDay,
    required this.onChangeLandingsNight,
    required this.showFullStop,
    required this.fullStop,
    required this.onChangeFullStop,
    required this.holdingProceduresCount,
    required this.onChangeHoldingProcedures,
  });

  final int takeoffsDay;
  final int takeoffsNight;
  final int landingsDay;
  final int landingsNight;
  final ValueChanged<int> onChangeTakeoffsDay;
  final ValueChanged<int> onChangeTakeoffsNight;
  final ValueChanged<int> onChangeLandingsDay;
  final ValueChanged<int> onChangeLandingsNight;

  /// FAA night currency (§61.57(b)) requires full-stop landings
  /// specifically — shown when an FAA licence is held and night landings
  /// are greater than zero.
  final bool showFullStop;
  final int fullStop;
  final ValueChanged<int> onChangeFullStop;

  final int holdingProceduresCount;
  final ValueChanged<int> onChangeHoldingProcedures;

  @override
  Widget build(BuildContext context) => EntrySection(
    label: 'Take-offs and landings',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        EntryGrid(
          children: [
            CounterStepper(
              title: 'Day take-offs',
              label: 'day take-offs',
              value: takeoffsDay,
              onChanged: onChangeTakeoffsDay,
            ),
            CounterStepper(
              title: 'Night take-offs',
              label: 'night take-offs',
              value: takeoffsNight,
              onChanged: onChangeTakeoffsNight,
            ),
            CounterStepper(
              title: 'Day landings',
              label: 'day landings',
              value: landingsDay,
              onChanged: onChangeLandingsDay,
            ),
            CounterStepper(
              title: 'Night landings',
              label: 'night landings',
              value: landingsNight,
              onChanged: onChangeLandingsNight,
            ),
            if (showFullStop)
              CounterStepper(
                title: 'Full-stop (FAA night)',
                label: 'full-stop landings',
                value: fullStop,
                onChanged: onChangeFullStop,
              ),
            CounterStepper(
              title: 'Holds',
              label: 'holding procedures',
              value: holdingProceduresCount,
              onChanged: onChangeHoldingProcedures,
            ),
          ],
        ),
        const SizedBox(height: 12),
        const EntryHint('Count the landings you flew.'),
      ],
    ),
  );
}
