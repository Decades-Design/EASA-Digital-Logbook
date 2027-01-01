import 'package:flutter/material.dart';

import '../../../domain/model/flight.dart';
import '../../widgets/neu.dart';
import '../entry_form_types.dart';
import 'entry_segmented_choice.dart';

/// Asks how the test, check or review a [purpose] stands for ended, in the
/// words that fit it. Only for a [purposeAsksResult].
class AssessmentResultChoice extends StatelessWidget {
  const AssessmentResultChoice({
    super.key,
    required this.purpose,
    required this.selected,
    required this.onChanged,
  });

  final String? purpose;
  final AssessmentResult? selected;
  final ValueChanged<AssessmentResult> onChanged;

  @override
  Widget build(BuildContext context) {
    if (purposeHasExaminer(purpose)) {
      return EntrySegmentedChoice<AssessmentResult>(
        question: 'Result',
        options: const [
          (AssessmentResult.passed, 'Pass'),
          (AssessmentResult.partiallyPassed, 'Partial'),
          (AssessmentResult.failed, 'Fail'),
        ],
        selected: selected,
        onChanged: onChanged,
      );
    }
    final review = purposeIsFlightReview(purpose);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        EntrySegmentedChoice<AssessmentResult>(
          // §61.56(c)(2): the endorsement certifies that the review was
          // satisfactorily completed.
          question: review
              ? 'Did the instructor endorse your logbook for it?'
              : 'Did you pass the check?',
          options: const [
            (AssessmentResult.passed, 'Yes'),
            (AssessmentResult.failed, 'No'),
          ],
          selected: selected,
          onChanged: onChanged,
        ),
        const SizedBox(height: 10),
        NeuNote(
          'The time counts either way. The '
          '${review ? 'review' : 'check'} counts toward FAA currency only '
          'with a Yes.',
        ),
      ],
    );
  }
}
