import 'package:flutter/material.dart';

import '../entry_section_label.dart';
import '../entry_segmented_choice.dart';
import 'crew_as_instructor.dart';
import 'crew_form_data.dart';
import 'crew_just_me.dart';
import 'crew_selection.dart';
import 'crew_with_instructor.dart';
import 'crew_with_other_pilot.dart';
import 'crew_with_passengers.dart';

/// §4: one question — "who else was on board?" — with the answer expanding
/// inline into one field set per answer. Fully controlled from
/// `NewFlightScreen` via [data], so the derivation strip and the remarks
/// section's countersignature block can read what the pilot has entered
/// here.
class CrewSection extends StatelessWidget {
  const CrewSection({super.key, required this.data});

  final CrewFormData data;

  static const _options = [
    (CrewSelection.justMe, 'Just me'),
    (CrewSelection.withInstructor, 'With an instructor'),
    (CrewSelection.withOtherPilot, 'With another pilot'),
    (CrewSelection.withPassengers, 'With passengers'),
    (CrewSelection.asInstructor, 'I was instructing or examining'),
  ];

  @override
  Widget build(BuildContext context) => EntrySection(
    label: 'Crew',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        EntrySegmentedChoice<CrewSelection>(
          question: 'Who else was on board?',
          options: _options,
          selected: data.crew,
          onChanged: data.onSelectCrew,
        ),
        if (data.crew case final crew?) ...[
          const SizedBox(height: 16),
          switch (crew) {
            CrewSelection.justMe => CrewJustMe(data: data),
            CrewSelection.withInstructor => CrewWithInstructor(data: data),
            CrewSelection.withOtherPilot => CrewWithOtherPilot(data: data),
            CrewSelection.withPassengers => const CrewWithPassengers(),
            CrewSelection.asInstructor => CrewAsInstructor(data: data),
          },
        ],
      ],
    ),
  );
}
