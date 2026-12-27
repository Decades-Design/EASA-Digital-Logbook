import 'package:flutter/material.dart';

import '../../../widgets/licence_number_field.dart';
import '../../../widgets/neu_field.dart';
import '../../entry_form_types.dart';
import '../duration_field.dart';
import '../entry_segmented_choice.dart';
import '../entry_toggle_row.dart';
import 'crew_form_data.dart';
import 'rated_question.dart';

/// This pilot was the instructor or examiner. Shares the command, flying and
/// other-pilot answers with [CrewFormData]'s "with another pilot" path: they
/// are the same questions about the person in the other seat.
class CrewAsInstructor extends StatelessWidget {
  const CrewAsInstructor({super.key, required this.data});

  final CrewFormData data;

  @override
  Widget build(BuildContext context) {
    final examining = data.instructingRole == InstructingRole.examiner;
    final other = examining ? 'Candidate' : 'Student';

    const gap = SizedBox(height: 14);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        EntrySegmentedChoice<InstructingRole>(
          question: 'What were you doing?',
          options: [for (final r in InstructingRole.values) (r, r.label)],
          selected: data.instructingRole,
          onChanged: data.onInstructingRoleChanged,
        ),
        if (examining) ...[
          gap,
          EntrySegmentedChoice<bool>(
            question: "Did you occupy a pilot's seat?",
            options: const [(true, 'Yes'), (false, 'No')],
            selected: data.examinerInPilotSeat,
            onChanged: data.onExaminerInPilotSeatChanged,
          ),
        ],
        gap,
        EntrySegmentedChoice<CommandChoice>(
          question: 'Who was in command?',
          options: [
            (CommandChoice.me, 'Me'),
            (CommandChoice.otherPilot, other),
          ],
          selected: data.command,
          onChanged: data.onCommandChanged,
        ),
        gap,
        EntrySegmentedChoice<FlyingChoice>(
          question: 'Who was flying?',
          options: [
            (FlyingChoice.me, 'Me'),
            (FlyingChoice.otherPilot, other),
            (FlyingChoice.bothSplit, FlyingChoice.bothSplit.label),
          ],
          selected: data.flying,
          onChanged: data.onFlyingChanged,
        ),
        if (data.flying == FlyingChoice.bothSplit) ...[
          gap,
          DurationField(
            label: 'My manipulation time',
            hoursController: data.otherManipHoursController,
            minutesController: data.otherManipMinutesController,
          ),
        ],
        RatedQuestion(data: data),
        gap,
        NeuTextField(
          label: '$other name',
          controller: data.otherPilotNameController,
          textCapitalization: TextCapitalization.words,
        ),
        gap,
        LicenceNumberField(
          controller: data.otherPilotLicenceController,
          label: '$other licence number',
        ),
        EntryToggleRow(
          label: 'Passengers on board',
          value: data.otherPilotPassengers,
          onChanged: (_) => data.onToggleOtherPilotPassengers(),
        ),
      ],
    );
  }
}
