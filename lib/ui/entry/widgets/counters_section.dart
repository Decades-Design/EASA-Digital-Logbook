import 'package:flutter/material.dart';

import '../../../domain/model/flight_question.dart';
import '../../widgets/neu.dart';
import '../entry_form_types.dart';
import 'counter_stepper.dart';
import 'entry_section_label.dart';
import 'entry_segmented_choice.dart';
import 'entry_toggle_row.dart';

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
    required this.touchAndGoDay,
    required this.touchAndGoNight,
    required this.onChangeTouchAndGoDay,
    required this.onChangeTouchAndGoNight,
    required this.asksLandingTypes,
    required this.landingTypesConfirmed,
    required this.onLandingTypesConfirmed,
    required this.questions,
    required this.nightWindow,
    required this.onNightWindowChanged,
    required this.windowTakeoffs,
    required this.windowLandings,
    required this.onChangeWindowTakeoffs,
    required this.onChangeWindowLandings,
    required this.maxRouteSectors,
    required this.routeSectors,
    required this.onRouteSectorsChanged,
    required this.holdingProceduresCount,
    required this.onChangeHoldingProcedures,
    this.asksWhetherFlown = false,
    this.onAddOneOfEach,
    this.special = const SizedBox.shrink(),
  });

  final int takeoffsDay;
  final int takeoffsNight;
  final int landingsDay;
  final int landingsNight;
  final ValueChanged<int> onChangeTakeoffsDay;
  final ValueChanged<int> onChangeTakeoffsNight;
  final ValueChanged<int> onChangeLandingsDay;
  final ValueChanged<int> onChangeLandingsNight;

  /// How many of the landings were touch-and-goes. Asked because some
  /// currency rules count only full stops, and nobody can say afterwards.
  final int touchAndGoDay;
  final int touchAndGoNight;
  final ValueChanged<int> onChangeTouchAndGoDay;
  final ValueChanged<int> onChangeTouchAndGoNight;

  /// Whether this entry arrived without saying which landings were full stops,
  /// so that leaving the touch-and-goes at zero is not taken as an answer.
  final bool asksLandingTypes;
  final bool landingTypesConfirmed;
  final ValueChanged<bool> onLandingTypesConfirmed;

  /// What the pilot's licences need answered.
  final Set<FlightQuestion> questions;

  /// Null until answered.
  final NightWindowAnswer? nightWindow;
  final ValueChanged<NightWindowAnswer> onNightWindowChanged;
  final int windowTakeoffs;
  final int windowLandings;
  final ValueChanged<int> onChangeWindowTakeoffs;
  final ValueChanged<int> onChangeWindowLandings;

  int get _fullStopsNight => landingsNight - touchAndGoNight;

  /// Waits for the full stops to be confirmed, because it asks about them.
  bool get _asksNightWindow =>
      questions.contains(FlightQuestion.nightCurrencyWindow) &&
      takeoffsNight + _fullStopsNight > 0 &&
      (landingTypesConfirmed || landingsNight == 0);

  /// The most sectors the route can hold, or null where the question does not
  /// arise for this aircraft or pilot.
  final int? maxRouteSectors;

  /// Null until answered.
  final int? routeSectors;
  final ValueChanged<int> onRouteSectorsChanged;

  final int holdingProceduresCount;
  final ValueChanged<int> onChangeHoldingProcedures;

  /// Nothing is counted although this pilot was flying. Passenger currency
  /// then misses the flight, so a line says so. It never stops the save:
  /// another pilot may have flown both.
  final bool asksWhetherFlown;

  /// Counts one take-off and one landing. Null where day or night is unknown.
  final VoidCallback? onAddOneOfEach;

  /// What only some pilots and aircraft are asked, last.
  final Widget special;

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
            // Both together, so each stays under its own landing counter.
            if (landingsDay + landingsNight > 0) ...[
              CounterStepper(
                title: 'Day touch-and-goes',
                label: 'day touch-and-goes',
                value: touchAndGoDay,
                maximum: landingsDay,
                onChanged: onChangeTouchAndGoDay,
              ),
              CounterStepper(
                title: 'Night touch-and-goes',
                label: 'night touch-and-goes',
                value: touchAndGoNight,
                maximum: landingsNight,
                onChanged: onChangeTouchAndGoNight,
              ),
            ],
            if (questions.contains(FlightQuestion.instrumentProcedures))
              CounterStepper(
                title: 'Holds',
                label: 'holding procedures',
                value: holdingProceduresCount,
                onChanged: onChangeHoldingProcedures,
              ),
          ],
        ),
        const SizedBox(height: 12),
        if (asksWhetherFlown) ...[
          const EntryHint(
            'No take-offs or landings entered. Leave it like this if someone '
            'else flew them.',
          ),
          if (onAddOneOfEach case final add?) ...[
            const SizedBox(height: 10),
            NeuButton(label: 'Add 1 take-off and 1 landing', onPressed: add),
          ],
        ] else
          const EntryHint(
            'Count every landing you flew, then how many of them were '
            'touch-and-goes.',
          ),
        if (asksLandingTypes && landingsDay + landingsNight > 0)
          EntryToggleRow(
            label: 'Touch-and-goes are right',
            subtitle:
                'This entry never said which landings were full stops, so '
                'they do not count for FAA night or tailwheel currency yet',
            value: landingTypesConfirmed,
            onChanged: onLandingTypesConfirmed,
          ),
        if (_asksNightWindow) ...[
          const SizedBox(height: 14),
          EntrySegmentedChoice<NightWindowAnswer>(
            question:
                'How many night take-offs and full-stop landings were between '
                '1 hour after sunset and 1 hour before sunrise?',
            options: [for (final a in NightWindowAnswer.values) (a, a.label)],
            selected: nightWindow,
            onChanged: onNightWindowChanged,
          ),
          if (nightWindow == NightWindowAnswer.some) ...[
            const SizedBox(height: 12),
            EntryGrid(
              children: [
                CounterStepper(
                  title: 'Take-offs in that time',
                  label: 'take-offs in that time',
                  value: windowTakeoffs,
                  maximum: takeoffsNight,
                  onChanged: onChangeWindowTakeoffs,
                ),
                CounterStepper(
                  title: 'Full stops in that time',
                  label: 'full stops in that time',
                  value: windowLandings,
                  maximum: _fullStopsNight,
                  onChanged: onChangeWindowLandings,
                ),
              ],
            ),
          ],
          const SizedBox(height: 10),
          const EntryHint(
            'Only these count for FAA night currency. That window starts '
            'later than night does.',
          ),
        ],
        if (maxRouteSectors case final most?) ...[
          const SizedBox(height: 14),
          EntrySegmentedChoice<int>(
            question: most == 1
                ? 'Was the cruise 15 minutes or longer?'
                : 'How many legs had a cruise of 15 minutes or longer?',
            options: [
              if (most == 1) ...[
                (1, 'Yes'),
                (0, 'No'),
              ] else
                for (var n = 0; n <= most; n++) (n, '$n'),
            ],
            selected: routeSectors,
            onChanged: onRouteSectorsChanged,
          ),
          const SizedBox(height: 10),
          const EntryHint(
            'EASA counts these route sectors towards revalidating a '
            'multi-engine or type rating.',
          ),
        ],
        special,
      ],
    ),
  );
}
