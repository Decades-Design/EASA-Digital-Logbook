import 'package:flutter/material.dart';

import '../../../domain/model/flight.dart';
import '../../widgets/neu.dart';
import '../../widgets/neu_field.dart';
import 'counter_stepper.dart';
import 'entry_section_label.dart';
import 'entry_segmented_choice.dart';

const _approachTypeLabels = {
  ApproachType.ils: 'ILS',
  ApproachType.rnav: 'RNAV',
  ApproachType.gps: 'GPS',
  ApproachType.vor: 'VOR',
  ApproachType.loc: 'LOC',
  ApproachType.ndb: 'NDB',
  ApproachType.backCourse: 'Back course',
  ApproachType.lda: 'LDA',
  ApproachType.sdf: 'SDF',
  ApproachType.tacan: 'TACAN',
  ApproachType.par: 'PAR',
  ApproachType.asr: 'ASR',
  ApproachType.mls: 'MLS',
};

/// One row of the IR Currency and Proficiency group (§6): a distinct
/// instrument approach procedure, and how many times it was flown. One
/// [Approach] per distinct procedure, not per approach flown —
/// `Flight.approaches`'s own dartdoc.
class ApproachRow extends StatelessWidget {
  const ApproachRow({
    super.key,
    required this.approach,
    required this.icaoController,
    required this.runwayController,
    required this.onTypeChanged,
    required this.onIcaoChanged,
    required this.onRunwayChanged,
    required this.onCountChanged,
    required this.onFlownOnInstrumentsChanged,
    required this.onRemove,
  });

  final Approach approach;

  /// Owned and disposed by the parent screen, alongside `_approaches` itself
  /// — mirrors `RouteFields`'s leg-controller list, since both are a
  /// dynamic list of rows each carrying its own free-text field.
  final TextEditingController icaoController;
  final TextEditingController runwayController;
  final ValueChanged<ApproachType> onTypeChanged;
  final ValueChanged<String> onIcaoChanged;
  final ValueChanged<String> onRunwayChanged;
  final ValueChanged<int> onCountChanged;
  final ValueChanged<bool> onFlownOnInstrumentsChanged;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      EntryGrid(
        columns: 3,
        children: [
          NeuMenuField<ApproachType>(
            label: 'Approach',
            mono: true,
            value: approach.type,
            options: _approachTypeLabels,
            onChanged: (type) {
              if (type != null) onTypeChanged(type);
            },
          ),
          NeuTextField(
            label: 'Aerodrome',
            controller: icaoController,
            mono: true,
            textCapitalization: TextCapitalization.characters,
            maxLength: 4,
            hint: 'ICAO',
            onChanged: (v) => onIcaoChanged(v.toUpperCase()),
          ),
          NeuTextField(
            label: 'Runway',
            controller: runwayController,
            mono: true,
            textCapitalization: TextCapitalization.characters,
            maxLength: 3,
            hint: 'RWY',
            onChanged: (v) => onRunwayChanged(v.toUpperCase()),
          ),
        ],
      ),
      const SizedBox(height: 14),
      EntrySegmentedChoice<bool>(
        question: 'Flown on instruments, in cloud or under a hood?',
        options: const [(true, 'Yes'), (false, 'No, visually')],
        selected: approach.flownOnInstruments,
        onChanged: onFlownOnInstrumentsChanged,
      ),
      const SizedBox(height: 14),
      Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: CounterStepper(
              title: 'Times flown',
              label: 'times flown',
              value: approach.count,
              minimum: 1,
              onChanged: onCountChanged,
            ),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: NeuButton(label: 'Remove approach', onPressed: onRemove),
          ),
        ],
      ),
    ],
  );
}
