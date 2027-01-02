import 'package:flutter/material.dart';

import '../../../domain/model/flight.dart';
import '../../../domain/model/flight_question.dart';
import '../../theme/app_colors.dart';
import '../../widgets/neu.dart';
import 'approach_row.dart';
import 'duration_field.dart';
import 'entry_section_label.dart';
import 'entry_toggle_row.dart';
import '../../widgets/duration_text.dart';

/// §6 of docs/entry-form.md.
///
/// Filing an IFR plan and operating under IFR are two questions: `FCL.010`
/// counts only the time actually operated under IFR, and a flight can file and
/// fly part of the way VFR. "IFR time" left blank stays unknown.
///
/// "Night time" left blank is worked out from the route and times whenever the
/// flight is read. A typed figure is saved as `Flight.recordedNight` and is
/// used instead.
class ConditionsSection extends StatelessWidget {
  const ConditionsSection({
    super.key,
    required this.blockTime,
    this.nightWorkedOut = true,
    this.nightLongerThanFlight = false,
    required this.nightHoursController,
    required this.nightMinutesController,
    required this.questions,
    required this.ifrFlightPlanFiled,
    required this.onToggleIfrFlightPlanFiled,
    required this.ifrHoursController,
    required this.ifrMinutesController,
    required this.actualInstHoursController,
    required this.actualInstMinutesController,
    required this.simInstHoursController,
    required this.simInstMinutesController,
    required this.approaches,
    required this.approachIcaoControllers,
    required this.approachRunwayControllers,
    required this.onApproachTypeChanged,
    required this.onApproachIcaoChanged,
    required this.onApproachRunwayChanged,
    required this.onApproachCountChanged,
    required this.onApproachFlownOnInstrumentsChanged,
    required this.onApproachRemoved,
    required this.onApproachAdded,
    required this.trackingPerformed,
    required this.onToggleTracking,
  });

  /// Feeds each field's "fill from block time" shortcut — see
  /// `duration_field.dart`. Null (times not yet entered) simply hides the
  /// shortcut everywhere in this section.
  final Duration? blockTime;

  /// False without block times: nothing says then when the flight was.
  final bool nightWorkedOut;
  final bool nightLongerThanFlight;
  final TextEditingController nightHoursController;
  final TextEditingController nightMinutesController;

  /// What the pilot's licences need answered.
  final Set<FlightQuestion> questions;
  final bool ifrFlightPlanFiled;
  final VoidCallback onToggleIfrFlightPlanFiled;
  final TextEditingController ifrHoursController;
  final TextEditingController ifrMinutesController;

  final TextEditingController actualInstHoursController;
  final TextEditingController actualInstMinutesController;
  final TextEditingController simInstHoursController;
  final TextEditingController simInstMinutesController;

  final List<Approach> approaches;
  final List<TextEditingController> approachIcaoControllers;
  final List<TextEditingController> approachRunwayControllers;
  final void Function(int index, ApproachType type) onApproachTypeChanged;
  final void Function(int index, String icao) onApproachIcaoChanged;
  final void Function(int index, String runway) onApproachRunwayChanged;
  final void Function(int index, int count) onApproachCountChanged;
  final void Function(int index, bool value)
  onApproachFlownOnInstrumentsChanged;
  final ValueChanged<int> onApproachRemoved;
  final VoidCallback onApproachAdded;

  final bool trackingPerformed;
  final VoidCallback onToggleTracking;

  String? get _blockTimeText {
    final block = blockTime;
    if (block == null) return null;
    return formatHoursMinutes(block);
  }

  /// Sets both controllers directly rather than routing through a
  /// parent-owned callback — `NewFlightScreen` already attaches a rebuild
  /// listener to every duration controller in this section (see its
  /// `initState`), so writing `.text` here is enough to keep the
  /// derivation strip in sync, the same way a pilot typing into the field
  /// by hand would.
  void _fillFromBlock(
    TextEditingController hours,
    TextEditingController minutes,
  ) {
    final block = blockTime;
    if (block == null) return;
    hours.text = block.inHours.toString();
    minutes.text = block.inMinutes
        .remainder(60)
        .abs()
        .toString()
        .padLeft(2, '0');
  }

  DurationField _duration(
    String label,
    TextEditingController hours,
    TextEditingController minutes,
  ) => DurationField(
    label: label,
    hoursController: hours,
    minutesController: minutes,
    blockTimeText: _blockTimeText,
    onFillFromBlock: blockTime == null
        ? null
        : () => _fillFromBlock(hours, minutes),
  );

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        EntrySection(
          label: 'Conditions',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              EntryGrid(
                children: [
                  _duration(
                    'Night time',
                    nightHoursController,
                    nightMinutesController,
                  ),
                  if (questions.contains(FlightQuestion.ifr))
                    _duration(
                      'IFR time',
                      ifrHoursController,
                      ifrMinutesController,
                    ),
                  if (questions.contains(FlightQuestion.instrumentTime)) ...[
                    _duration(
                      'Actual instrument',
                      actualInstHoursController,
                      actualInstMinutesController,
                    ),
                    _duration(
                      'Simulated instrument',
                      simInstHoursController,
                      simInstMinutesController,
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 10),
              if (nightLongerThanFlight)
                Text(
                  'Night time is longer than the flight, so it will not '
                  'count.',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: context.semanticColors.currencyWarning,
                  ),
                )
              else
                EntryHint(
                  nightWorkedOut
                      ? 'Leave night time blank to have it worked out from '
                            'the route and times. A figure typed here is used '
                            'instead.'
                      : 'Without the block times, night time cannot be worked '
                            'out. Enter it if any of the flight was at night.',
                ),
              if (questions.contains(FlightQuestion.ifr)) ...[
                const SizedBox(height: 6),
                const EntryHint(
                  'IFR time is the part you operated under IFR. Leave it '
                  'blank if you do not know it.',
                ),
                const SizedBox(height: 6),
                EntryToggleRow(
                  label: 'IFR flight plan filed',
                  subtitle: 'Whatever the weather was',
                  value: ifrFlightPlanFiled,
                  onChanged: (_) => onToggleIfrFlightPlanFiled(),
                ),
              ],
            ],
          ),
        ),
        if (questions.contains(FlightQuestion.instrumentProcedures))
          EntrySection(
            label: 'Instrument (FAA)',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < approaches.length; i++) ...[
                  ApproachRow(
                    approach: approaches[i],
                    icaoController: approachIcaoControllers[i],
                    runwayController: approachRunwayControllers[i],
                    onTypeChanged: (t) => onApproachTypeChanged(i, t),
                    onIcaoChanged: (v) => onApproachIcaoChanged(i, v),
                    onRunwayChanged: (v) => onApproachRunwayChanged(i, v),
                    onCountChanged: (c) => onApproachCountChanged(i, c),
                    onFlownOnInstrumentsChanged: (v) =>
                        onApproachFlownOnInstrumentsChanged(i, v),
                    onRemove: () => onApproachRemoved(i),
                  ),
                  const SizedBox(height: 18),
                ],
                NeuButton(label: '+ Add approach', onPressed: onApproachAdded),
                const SizedBox(height: 10),
                EntryToggleRow(
                  label: 'Intercepted and tracked a course',
                  value: trackingPerformed,
                  onChanged: (_) => onToggleTracking(),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
