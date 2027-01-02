import 'package:flutter/material.dart';

import '../../../../domain/model/flight_question.dart';
import '../../../../domain/model/second_pilot.dart';
import '../../../widgets/licence_number_field.dart';
import '../../../widgets/neu.dart';
import '../../../widgets/neu_field.dart';
import '../../entry_form_types.dart';
import '../duration_field.dart';
import '../entry_section_label.dart';
import '../entry_segmented_choice.dart';
import '../entry_toggle_row.dart';
import 'crew_form_data.dart';
import 'rated_question.dart';

const secondPilotLabels = {
  SecondPilot.byAircraft: 'Yes, by the aircraft',
  SecondPilot.byRules: 'Yes, by the operator or the rules',
  SecondPilot.notRequired: 'No',
};

/// §4C — the richest path, and the one that carries the FAA/EASA
/// divergence most sharply. "Who was in command" and "who was flying" are
/// deliberately two separate questions, not one.
///
/// The answers are never checked against each other or against the aircraft:
/// a flight that broke a rule is still a flight flown.
class CrewWithOtherPilot extends StatelessWidget {
  const CrewWithOtherPilot({super.key, required this.data});

  final CrewFormData data;

  @override
  Widget build(BuildContext context) {
    final onlyAboard =
        data.command == CommandChoice.otherPilot &&
        data.flying == FlyingChoice.otherPilot;
    final canClaimPicus =
        data.multiPilot && data.command == CommandChoice.otherPilot;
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
        if (data.flying == FlyingChoice.bothSplit) ...[
          gap,
          DurationField(
            label: 'My manipulation time',
            hoursController: data.otherManipHoursController,
            minutesController: data.otherManipMinutesController,
          ),
        ],
        if (data.questions.contains(FlightQuestion.safetyPilotTime) &&
            data.flying != FlyingChoice.me) ...[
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
        // The FAA has the rules require a safety pilot; EASA knows none.
        if (data.multiPilot || !data.otherWasSafetyPilot) ...[
          gap,
          NeuMenuField<SecondPilot>(
            label: 'Was a second pilot required?',
            value: data.secondPilot,
            options: secondPilotLabels,
            onChanged: data.onSecondPilotChanged,
          ),
          ...switch (data.secondPilot) {
            null when data.secondPilotHalfRecorded => const [
              SizedBox(height: 8),
              EntryHint(
                'This flight says that two pilots flew it, but not what required '
                'the second one. It stays as it is until you answer.',
              ),
            ],
            null when onlyAboard => const [
              SizedBox(height: 8),
              NeuNote(
                'You were not in command and not flying, so the time you can log '
                'depends on this answer.',
              ),
            ],
            SecondPilot.notRequired when onlyAboard => [
              const SizedBox(height: 8),
              NeuNote(
                'You were not in command, not flying and not required: EASA '
                'records no time for this flight.'
                '${data.hasFaaLicence ? ' The FAA counts only time as a safety '
                          'pilot.' : ''}',
              ),
            ],
            SecondPilot.byRules when data.hasFaaLicence => const [
              SizedBox(height: 8),
              EntryHint(
                'For the FAA it has to be its rules for the flight. An operator '
                'or insurer asking for a second pilot is not enough '
                '(§61.51(f)(2)).',
              ),
            ],
            _ => const <Widget>[],
          },
        ],
        const SizedBox(height: 8),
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
        if (data.simulatedInstrumentPresent || data.otherWasSafetyPilot)
          EntryToggleRow(
            label: 'Safety pilot for my simulated instrument',
            subtitle: 'Records the name per §61.51(b)(1)(v)',
            value: data.otherWasSafetyPilot,
            onChanged: data.onOtherWasSafetyPilotChanged,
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
