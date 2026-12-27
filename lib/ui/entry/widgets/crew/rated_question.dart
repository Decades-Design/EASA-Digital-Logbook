import 'package:flutter/material.dart';

import '../entry_segmented_choice.dart';
import 'crew_form_data.dart';

/// `§61.51(e)(1)(i)` lets the pilot flying log PIC only in an aircraft they
/// are rated for. EASA asks nothing of the kind, so this shows only with an
/// FAA licence.
class RatedQuestion extends StatelessWidget {
  const RatedQuestion({super.key, required this.data});

  final CrewFormData data;

  @override
  Widget build(BuildContext context) => !data.hasFaaLicence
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
