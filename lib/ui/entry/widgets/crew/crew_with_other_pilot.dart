import 'package:flutter/material.dart';

import '../../../../domain/model/pilot_capacity.dart';
import '../../../widgets/licence_number_field.dart';
import '../../../widgets/neu.dart';
import '../../../widgets/neu_field.dart';
import '../../entry_form_types.dart';
import '../duration_field.dart';
import '../entry_segmented_choice.dart';
import '../entry_toggle_row.dart';
import 'crew_form_data.dart';
import 'rated_question.dart';

const _roleLabels = {
  OtherPilotRole.requiredCrew: 'Required crew',
  OtherPilotRole.notRequiredCrew: 'Not required crew',
  OtherPilotRole.safetyPilot: 'Safety pilot',
};

/// §4C — the richest path, and the one that carries the FAA/EASA
/// divergence most sharply. "Who was in command" and "who was flying" are
/// deliberately two separate questions, not one.
class CrewWithOtherPilot extends StatelessWidget {
  const CrewWithOtherPilot({super.key, required this.data});

  final CrewFormData data;

  @override
  Widget build(BuildContext context) {
    final multiPilot =
        data.multiPilotOperation || data.aircraftRequiresMultiCrew;
    final canClaimPicus =
        multiPilot && data.command == CommandChoice.otherPilot;
    final picus = canClaimPicus && data.picusClaimed;
    const gap = SizedBox(height: 14);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        EntrySegmentedChoice<CommandChoice>(
          question: 'Who was in command?',
          options: [for (final c in CommandChoice.values) (c, c.label)],
          selected: data.command,
          onChanged: data.onCommandChanged,
        ),
        gap,
        EntrySegmentedChoice<FlyingChoice>(
          question: 'Who was flying?',
          options: [for (final f in FlyingChoice.values) (f, f.label)],
          selected: data.flying,
          onChanged: data.onFlyingChanged,
        ),
        if (!multiPilot &&
            data.command == CommandChoice.otherPilot &&
            data.flying == FlyingChoice.otherPilot) ...[
          gap,
          const NeuNote(
            'Single-pilot aircraft, another pilot in command, you not '
            'flying: EASA records no time for this flight. Your FAA licence '
            'may permit logging it.',
          ),
        ],
        if (data.flying == FlyingChoice.bothSplit) ...[
          gap,
          DurationField(
            label: 'My manipulation time',
            hoursController: data.otherManipHoursController,
            minutesController: data.otherManipMinutesController,
          ),
        ],
        if (data.hasFaaLicence && data.flying != FlyingChoice.me) ...[
          gap,
          DurationField(
            label: 'My time as safety pilot',
            hoursController: data.safetyPilotHoursController,
            minutesController: data.safetyPilotMinutesController,
          ),
        ],
        RatedQuestion(data: data),
        gap,
        NeuTextField(
          label: 'Other pilot name',
          controller: data.otherPilotNameController,
          textCapitalization: TextCapitalization.words,
        ),
        gap,
        LicenceNumberField(
          controller: data.otherPilotLicenceController,
          label: 'Other pilot licence number',
        ),
        gap,
        NeuMenuField<OtherPilotRole>(
          label: "Other pilot's role",
          value: data.otherPilotRole,
          options: _roleLabels,
          onChanged: data.onOtherPilotRoleChanged,
        ),
        const SizedBox(height: 8),
        EntryToggleRow(
          label: 'Multi-pilot operation',
          subtitle: data.aircraftRequiresMultiCrew
              ? 'Pre-filled from the aircraft record'
              : null,
          value: multiPilot,
          onChanged: (_) => data.onToggleMultiPilot(),
        ),
        if (canClaimPicus)
          EntryToggleRow(
            label: 'Claim PICUS',
            value: picus,
            onChanged: (_) => data.onTogglePicus(),
          ),
        if (picus)
          EntryToggleRow(
            label:
                'PIC intervention was not required at any point in the flight',
            value: data.picInterventionNotRequired,
            onChanged: (_) => data.onTogglePicInterventionNotRequired(),
          ),
        if (data.simulatedInstrumentPresent)
          EntryToggleRow(
            label: 'Safety pilot for my simulated instrument',
            subtitle: 'Records the name per §61.51(b)(1)(v)',
            value: data.otherPilotRole == OtherPilotRole.safetyPilot,
            onChanged: (v) => data.onOtherPilotRoleChanged(
              v ? OtherPilotRole.safetyPilot : null,
            ),
          ),
        EntryToggleRow(
          label: 'Passengers on board',
          subtitle: 'Required crew are not passengers',
          value: data.otherPilotPassengers,
          onChanged: (_) => data.onToggleOtherPilotPassengers(),
        ),
      ],
    );
  }
}
