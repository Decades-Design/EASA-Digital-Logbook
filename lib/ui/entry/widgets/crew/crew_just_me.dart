import 'package:flutter/material.dart';

import '../../../widgets/neu_field.dart';
import '../entry_section_label.dart';
import '../entry_segmented_choice.dart';
import '../entry_toggle_row.dart';
import 'crew_form_data.dart';

/// §4A. The simplest path — resolves sole occupancy, sole manipulator and
/// command in one tap. A student flying alone is asked for the `§61.87`
/// endorsement too, without which `§61.51(e)(4)` gives no PIC time.
class CrewJustMe extends StatelessWidget {
  const CrewJustMe({super.key, required this.data});

  final CrewFormData data;

  @override
  Widget build(BuildContext context) {
    final student = data.asksStudentSolo && (data.studentPilot ?? false);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const EntryHint(
          'Sole occupant, sole manipulator and command all follow from this '
          'answer. Nothing further to enter.',
        ),
        if (data.asksStudentSolo) ...[
          const SizedBox(height: 8),
          EntryToggleRow(
            label: 'Flying as a student',
            subtitle: 'A solo flight in your training',
            value: student,
            onChanged: data.onStudentPilotChanged,
          ),
        ],
        if (student && data.asksSoloEndorsement) ...[
          const SizedBox(height: 8),
          EntrySegmentedChoice<bool>(
            question: 'Did you hold a solo endorsement (§61.87)?',
            options: const [(true, 'Yes'), (false, 'No')],
            selected: data.soloEndorsementHeld,
            onChanged: data.onSoloEndorsementChanged,
          ),
          const SizedBox(height: 14),
          NeuTextField(
            label: 'Endorsing instructor',
            controller: data.endorsingInstructorController,
            textCapitalization: TextCapitalization.words,
          ),
        ],
      ],
    );
  }
}
