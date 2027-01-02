import 'package:flutter/material.dart';

import '../../../../domain/model/flight_question.dart';
import '../entry_segmented_choice.dart';
import 'crew_form_data.dart';

/// `§61.51(e)(1)(i)` lets the pilot flying log PIC only in an aircraft they
/// are rated for. EASA asks nothing of the kind, so this shows only to a pilot
/// whose licences need it.
class RatedQuestion extends StatelessWidget {
  const RatedQuestion({super.key, required this.data});

  final CrewFormData data;

  @override
  Widget build(BuildContext context) =>
      !data.questions.contains(FlightQuestion.ratedForAircraft)
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(top: 14),
          child: EntrySegmentedChoice<bool>(
            question: 'Were you rated for this aircraft?',
            options: const [(true, 'Yes'), (false, 'No')],
            selected: data.ratedForAircraft,
            onChanged: data.onRatedForAircraftChanged,
          ),
        );
}
