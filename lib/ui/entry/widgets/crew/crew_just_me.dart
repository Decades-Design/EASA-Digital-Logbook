import 'package:flutter/material.dart';

import '../../../widgets/neu_field.dart';
import '../entry_section_label.dart';
import '../entry_toggle_row.dart';
import 'crew_form_data.dart';

/// §4A. The simplest path — resolves sole occupancy, sole manipulator and
/// command in one tap. When the pilot's licence profile indicates student
/// status, §61.51(e)(4) needs a §61.87 solo endorsement before PIC can be
/// logged, so those two fields appear; [CrewFormData.isStudent] is a stub
/// (always `false`) until a real pilot-profile source exists.
class CrewJustMe extends StatelessWidget {
  const CrewJustMe({super.key, required this.data});

  final CrewFormData data;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const EntryHint(
        'Sole occupant, sole manipulator and command all follow from this '
        'answer. Nothing further to enter.',
      ),
      if (data.isStudent) ...[
        const SizedBox(height: 8),
        EntryToggleRow(
          label: 'Solo endorsement held',
          value: data.soloEndorsementHeld,
          onChanged: (_) => data.onToggleSoloEndorsement(),
        ),
        const SizedBox(height: 8),
        NeuTextField(
          label: 'Endorsing instructor',
          controller: data.endorsingInstructorController,
          textCapitalization: TextCapitalization.words,
        ),
      ],
    ],
  );
}
