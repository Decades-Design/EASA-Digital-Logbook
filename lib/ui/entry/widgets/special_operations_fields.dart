import 'package:flutter/material.dart';

import '../../../domain/model/aircraft.dart';
import '../../../domain/model/special_operations.dart';
import '../../../domain/pilot_record/held_rating.dart';
import '../../widgets/neu_field.dart';
import '../entry_form_types.dart';
import 'counter_stepper.dart';
import 'entry_section_label.dart';
import 'entry_segmented_choice.dart';

const _faa = 'us.faa.part61';

/// Which facts of [SpecialOperations] to ask about, so that a pilot without
/// the rating or the aircraft for them never sees them.
///
/// A fact the entry already has is always asked, or it could not be corrected
/// once the rating behind it was removed.
class SpecialOperationsQuestions {
  SpecialOperationsQuestions({
    required Aircraft? aircraft,
    required List<HeldRating> ratings,
    required SpecialOperations recorded,
  }) : sailplaneTows =
           recorded.sailplaneTows != null ||
           (_powered(aircraft) &&
               (_holds(ratings, HeldRatingKind.towingRating, 'Sailplane') ||
                   _holds(ratings, HeldRatingKind.towingRating, 'Glider'))),
       bannerTows =
           recorded.bannerTows != null ||
           (_powered(aircraft) &&
               _holds(ratings, HeldRatingKind.towingRating, 'Banner')),
       faaTows =
           recorded.simulatedTows != null ||
           recorded.qualifiedTowPilotAboard != null ||
           (_powered(aircraft) && _holdsFaaTowing(ratings)),
       launchMethod =
           recorded.launchMethod != null ||
           (aircraft?.category == AircraftCategory.glider &&
               _holdsFaaTowing(ratings)),
       mountainLandings =
           recorded.mountainLandings != null ||
           (_powered(aircraft) &&
               ratings.any((r) => r.kind == HeldRatingKind.mountainRating)),
       water =
           aircraft?.operatingSurface == OperatingSurface.amphibian &&
           aircraft?.typeRatingDesignator == null;

  final bool sailplaneTows;
  final bool bannerTows;

  /// Simulated tows, and who was aboard. `§61.69(a)(6)(i)`.
  final bool faaTows;
  final bool launchMethod;
  final bool mountainLandings;

  /// Decided by the aircraft alone: only an amphibian leaves it open.
  final bool water;

  bool get anyTows => sailplaneTows || bannerTows || faaTows;

  /// The aircraft the ratings of `FCL.805` and `FCL.815` are for.
  static bool _powered(Aircraft? aircraft) =>
      aircraft?.category == AircraftCategory.aeroplane ||
      aircraft?.category == AircraftCategory.touringMotorGlider;

  static bool _holds(
    List<HeldRating> ratings,
    HeldRatingKind kind,
    String designator,
  ) => ratings.any((r) => r.kind == kind && r.designator == designator);

  static bool _holdsFaaTowing(List<HeldRating> ratings) => ratings.any(
    (r) => r.kind == HeldRatingKind.towingRating && r.jurisdictionId == _faa,
  );
}

const _launchLabels = {
  LaunchMethod.aerotow: 'Aerotow',
  LaunchMethod.winch: 'Winch',
  LaunchMethod.carTow: 'Car tow',
  LaunchMethod.bungee: 'Bungee',
  LaunchMethod.selfLaunch: 'Self-launch',
};

String launchMethodLabel(LaunchMethod method) => _launchLabels[method]!;

/// The questions of [SpecialOperationsQuestions], under the take-offs and
/// landings. A counter nobody has touched stays unrecorded and shows 0.
class SpecialOperationsFields extends StatelessWidget {
  const SpecialOperationsFields({
    super.key,
    required this.questions,
    required this.value,
    required this.onChanged,
    required this.takeoffs,
    required this.landings,
    required this.surface,
    required this.onSurfaceChanged,
  });

  final SpecialOperationsQuestions questions;
  final SpecialOperations value;
  final ValueChanged<SpecialOperations> onChanged;

  /// All of this entry's, day and night.
  final int takeoffs;
  final int landings;

  /// Null until answered.
  final SurfaceAnswer? surface;
  final ValueChanged<SurfaceAnswer> onSurfaceChanged;

  @override
  Widget build(BuildContext context) {
    final asksWater = questions.water && takeoffs + landings > 0;
    final glidersTowed =
        (value.sailplaneTows ?? 0) + (value.simulatedTows ?? 0);
    final counters = [
      if (questions.sailplaneTows)
        CounterStepper(
          title: 'Glider tows',
          label: 'glider tows',
          value: value.sailplaneTows ?? 0,
          onChanged: (n) => onChanged(value.copyWith(sailplaneTows: n)),
        ),
      if (questions.faaTows)
        CounterStepper(
          title: 'Simulated tows',
          label: 'simulated tows',
          value: value.simulatedTows ?? 0,
          onChanged: (n) => onChanged(value.copyWith(simulatedTows: n)),
        ),
      if (questions.bannerTows)
        CounterStepper(
          title: 'Banner tows',
          label: 'banner tows',
          value: value.bannerTows ?? 0,
          onChanged: (n) => onChanged(value.copyWith(bannerTows: n)),
        ),
      if (questions.mountainLandings)
        CounterStepper(
          title: 'Mountain landings',
          label: 'mountain landings',
          value: value.mountainLandings ?? 0,
          maximum: landings,
          onChanged: (n) => onChanged(value.copyWith(mountainLandings: n)),
        ),
    ];
    const gap = SizedBox(height: 14);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (asksWater) ...[
          gap,
          EntrySegmentedChoice<SurfaceAnswer>(
            question: 'Where did you take off and land?',
            options: [for (final a in SurfaceAnswer.values) (a, a.label)],
            selected: surface,
            onChanged: onSurfaceChanged,
          ),
          if (surface == SurfaceAnswer.both) ...[
            const SizedBox(height: 12),
            EntryGrid(
              children: [
                CounterStepper(
                  title: 'Take-offs on water',
                  label: 'take-offs on water',
                  value: value.waterTakeoffs ?? 0,
                  maximum: takeoffs,
                  onChanged: (n) => onChanged(value.copyWith(waterTakeoffs: n)),
                ),
                CounterStepper(
                  title: 'Landings on water',
                  label: 'landings on water',
                  value: value.waterLandings ?? 0,
                  maximum: landings,
                  onChanged: (n) => onChanged(value.copyWith(waterLandings: n)),
                ),
              ],
            ),
          ],
          const SizedBox(height: 10),
          const EntryHint(
            'Land and water are separate classes, so this decides which one '
            'the flight counts for.',
          ),
        ],
        if (counters.isNotEmpty) ...[gap, EntryGrid(children: counters)],
        if (questions.mountainLandings) ...[
          const SizedBox(height: 10),
          const EntryHint(
            'Mountain landings are those of the landings above made on a '
            'surface that requires a mountain rating.',
          ),
        ],
        if (questions.faaTows && glidersTowed > 0) ...[
          gap,
          EntrySegmentedChoice<bool>(
            question: 'Was a qualified tow pilot aboard with you?',
            options: const [(true, 'Yes'), (false, 'No')],
            selected: value.qualifiedTowPilotAboard,
            onChanged: (v) =>
                onChanged(value.copyWith(qualifiedTowPilotAboard: v)),
          ),
          const SizedBox(height: 10),
          const EntryHint(
            'The FAA counts only tows made with another pilot aboard who is '
            'qualified to tow (§61.69).',
          ),
        ],
        if (questions.launchMethod) ...[
          gap,
          NeuMenuField<LaunchMethod>(
            label: 'How was the glider launched?',
            value: value.launchMethod,
            options: _launchLabels,
            onChanged: (v) => onChanged(value.copyWith(launchMethod: v)),
          ),
        ],
      ],
    );
  }
}
