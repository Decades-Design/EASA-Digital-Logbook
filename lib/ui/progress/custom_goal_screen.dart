import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/repositories/custom_goal_repository.dart';
import '../../domain/experience/custom_goal.dart';
import '../../domain/model/calendar_date.dart';
import '../../domain/model/flight_duration.dart';
import '../../domain/repository/flight_read_repository.dart';
import '../../domain/totals/totals_summary.dart';
import '../entry/widgets/entry_section_label.dart';
import '../jurisdiction_display.dart';
import '../providers/flight_records_providers.dart';
import '../providers/jurisdiction_projection_providers.dart';
import '../providers/repository_providers.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/date_field.dart';
import '../widgets/duration_text.dart';
import '../widgets/neu.dart';
import '../widgets/neu_field.dart';
import 'custom_goal_figure.dart';

/// Makes or changes a goal of the pilot's own.
class CustomGoalScreen extends ConsumerStatefulWidget {
  const CustomGoalScreen({super.key, this.record});

  final CustomGoalRecord? record;

  @override
  ConsumerState<CustomGoalScreen> createState() => _CustomGoalScreenState();
}

/// What is counted, and under whose rules.
typedef _Choice = (String measure, String? jurisdictionId);

class _CustomGoalScreenState extends ConsumerState<CustomGoalScreen> {
  late final _old = widget.record?.goal;
  late final _title = TextEditingController(text: _old?.title);
  late final _target = TextEditingController(
    text: switch (_old) {
      null => '',
      CustomGoal(:final measure, :final target) when measuresTime(measure) =>
        target % 60 == 0 ? '${target ~/ 60}' : FlightDuration(target).text,
      CustomGoal(:final target) => '$target',
    },
  );
  late _Choice _choice = (_old?.measure ?? 'total', _old?.jurisdictionId);
  late String? _aircraftType = _old?.aircraftType;
  late CalendarDate? _from = _old?.from;
  late CalendarDate? _by = _old?.by;
  bool _fromUnfinished = false;
  bool _byUnfinished = false;

  /// Problems are only pointed out once the pilot tries to save.
  bool _tried = false;
  bool _saving = false;

  @override
  void dispose() {
    _title.dispose();
    _target.dispose();
    super.dispose();
  }

  bool get _inHours => measuresTime(_choice.$1);

  /// Hours as "100", "12.5" or "12:30", and otherwise a whole number.
  int? get _targetValue {
    final text = _target.text.trim().replaceAll(',', '.');
    if (!_inHours) {
      final number = int.tryParse(text);
      return number == null || number == 0 ? null : number;
    }
    try {
      final duration = text.contains(':')
          ? FlightDuration.parseHoursMinutes(text)
          : FlightDuration.parseDecimalHours(text);
      return duration == FlightDuration.zero ? null : duration.inMinutes;
    } on FormatException {
      return null;
    }
  }

  String? get _byError {
    if (_byUnfinished) return 'Not a valid date';
    if ((_from, _by) case (final from?, final by?) when by < from) {
      return 'This is before the first day';
    }
    return null;
  }

  Future<void> _save() async {
    final target = _targetValue;
    if (target == null || _fromUnfinished || _byError != null) {
      setState(() => _tried = true);
      return;
    }
    final (measure, jurisdictionId) = _choice;
    final goal = CustomGoal(
      title: '',
      measure: measure,
      jurisdictionId: jurisdictionId,
      target: target,
      aircraftType: _aircraftType,
      from: _from,
      by: _by,
    );
    final title = _title.text.trim();
    await _leave(
      () => ref
          .read(customGoalRepositoryProvider)
          .save(
            goal.copyWith(title: title.isEmpty ? goal.measureLabel : title),
            id: widget.record?.id,
          ),
    );
  }

  Future<void> _delete(String id) async {
    final confirmed = await confirmAction(
      context,
      title: 'Delete this goal?',
      message: 'Your flights stay as they are.',
      action: 'Delete',
    );
    if (!confirmed || !mounted) return;
    await _leave(() => ref.read(customGoalRepositoryProvider).delete(id));
  }

  Future<void> _leave(Future<void> Function() write) async {
    final navigator = Navigator.of(context);
    setState(() => _saving = true);
    try {
      await write();
      navigator.pop();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final record = widget.record;
    final held = ref.watch(heldJurisdictionIdsProvider).value ?? const [];
    final flown = {
      ?_aircraftType,
      for (final flight
          in ref.watch(allFlightRecordsProvider).value ??
              const <FlightRecord>[])
        aircraftTypeLabel(flight.aircraft),
    }.toList()..sort();
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            PushedScreenBar(
              title: record == null ? 'New goal' : 'Edit goal',
              actions: [
                if (record != null)
                  NeuIconButton(
                    icon: Icons.delete_outline,
                    tooltip: 'Delete goal',
                    onPressed: _saving ? null : () => _delete(record.id),
                  ),
              ],
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    NeuMenuField<_Choice>(
                      label: 'What to count',
                      value: _choice,
                      options: {
                        for (final MapEntry(:key, :value)
                            in customGoalMeasures.entries)
                          (key, null): value,
                        // One that is being edited may be under a licence that
                        // was removed since.
                        for (final id in {...held, ?_choice.$2})
                          for (final MapEntry(:key, :value)
                              in customGoalQuantities(id).entries)
                            (key, id):
                                '${jurisdictionShortLabels[id] ?? id} $value',
                      },
                      onChanged: (choice) =>
                          setState(() => _choice = choice ?? _choice),
                    ),
                    const SizedBox(height: 14),
                    NeuTextField(
                      label: _inHours ? 'Hours to reach' : 'How many',
                      controller: _target,
                      hint: _inHours ? '100' : '50',
                      mono: true,
                      keyboardType: _inHours
                          ? TextInputType.datetime
                          : TextInputType.number,
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(
                          RegExp(_inHours ? '[0-9.,:]' : '[0-9]'),
                        ),
                        LengthLimitingTextInputFormatter(8),
                      ],
                      onChanged: (_) => setState(() {}),
                      below: _tried && _targetValue == null
                          ? _Problem(
                              _inHours
                                  ? 'Enter hours, such as 100 or 12:30'
                                  : 'Enter a number',
                            )
                          : null,
                    ),
                    const SizedBox(height: 14),
                    NeuMenuField<String?>(
                      label: 'Aircraft type',
                      value: _aircraftType,
                      options: {
                        null: 'Any',
                        for (final type in flown) type: type,
                      },
                      onChanged: (type) => setState(() => _aircraftType = type),
                    ),
                    const SizedBox(height: 14),
                    DateField(
                      label: 'Count from (optional)',
                      value: _from,
                      error: _tried && _fromUnfinished
                          ? 'Not a valid date'
                          : null,
                      onUnfinished: (unfinished) =>
                          _fromUnfinished = unfinished,
                      onChanged: (date) => setState(() => _from = date),
                    ),
                    const SizedBox(height: 14),
                    DateField(
                      label: 'Reach it by (optional)',
                      value: _by,
                      error: _tried ? _byError : null,
                      onUnfinished: (unfinished) => _byUnfinished = unfinished,
                      onChanged: (date) => setState(() => _by = date),
                    ),
                    const SizedBox(height: 14),
                    NeuTextField(
                      label: 'Name (optional)',
                      controller: _title,
                      hint: 'Insurance minimum',
                      maxLength: 60,
                      textCapitalization: TextCapitalization.sentences,
                    ),
                    const SizedBox(height: 14),
                    EntryHint(
                      _aircraftType != null
                          ? 'Your starting totals are not split by type, so '
                                'this counts only flights in the app.'
                          : 'With no first day, your starting totals count '
                                'too.',
                    ),
                  ],
                ),
              ),
            ),
            PinnedActions(
              children: [
                NeuButton(
                  label: 'Save goal',
                  style: NeuButtonStyle.accent,
                  onPressed: _saving ? null : _save,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Problem extends StatelessWidget {
  const _Problem(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: Theme.of(
      context,
    ).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.error),
  );
}
