import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/repositories/starting_totals_repository.dart';
import '../../domain/model/calendar_date.dart';
import '../../domain/model/flight_duration.dart';
import '../../domain/totals/starting_totals.dart';
import '../../domain/totals/totals_summary.dart';
import '../entry/widgets/duration_field.dart';
import '../entry/widgets/entry_section_label.dart';
import '../jurisdiction_display.dart';
import '../providers/flight_records_providers.dart';
import '../providers/pilot_profile_providers.dart';
import '../providers/repository_providers.dart';
import '../theme/app_colors.dart';
import '../widgets/date_field.dart';
import '../widgets/date_format.dart';
import '../widgets/duration_text.dart';
import '../widgets/neu.dart';
import '../widgets/neu_field.dart';

/// Where a pilot enters what their paper logbook added up to (#81), so that
/// Totals and the printed logbook carry on from it.
///
/// Only the date and the total time are required. Everything else may stay
/// blank, and is then reported as not entered wherever it would have counted.
class StartingTotalsScreen extends ConsumerWidget {
  const StartingTotalsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = ref.watch(startingTotalsHistoryProvider);
    final licences = ref.watch(licencesProvider);
    if (history.hasValue && licences.hasValue) {
      return _Form(
        history: history.requireValue,
        jurisdictions: [
          for (final licence in licences.requireValue) licence.jurisdictionId,
        ],
      );
    }
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            const PushedScreenBar(title: 'Starting totals'),
            Expanded(
              child: Center(
                child: history.hasError || licences.hasError
                    ? const Text('Your starting totals could not be loaded.')
                    : const CircularProgressIndicator(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The text of one duration: hours and minutes, or decimal hours typed whole
/// into the hours box, which is how many logbooks add up.
class _TypedDuration {
  final hours = TextEditingController();
  final minutes = TextEditingController();

  bool get isEmpty => hours.text.isEmpty && minutes.text.isEmpty;

  String get _hoursText => hours.text.replaceAll(',', '.');

  /// Null when empty, and also when what is typed is not a duration.
  FlightDuration? get value {
    if (isEmpty) return null;
    if (_hoursText.contains('.')) {
      if (minutes.text.isNotEmpty) return null;
      try {
        return FlightDuration.parseDecimalHours(_hoursText);
      } on FormatException {
        return null;
      }
    }
    final h = int.tryParse(hours.text.isEmpty ? '0' : hours.text);
    final m = int.tryParse(minutes.text.isEmpty ? '0' : minutes.text);
    if (h == null || m == null || m > 59) return null;
    return FlightDuration(h * 60 + m);
  }

  set value(FlightDuration? duration) {
    hours.text = duration == null ? '' : '${duration.inMinutes ~/ 60}';
    minutes.text = duration == null
        ? ''
        : '${duration.inMinutes % 60}'.padLeft(2, '0');
  }

  /// Shows decimal hours as the hours and minutes they were read as, once the
  /// pilot has finished typing them.
  void settle() {
    if (_hoursText.contains('.') && value != null) value = value;
  }

  void dispose() {
    hours.dispose();
    minutes.dispose();
  }
}

class _Form extends ConsumerStatefulWidget {
  const _Form({required this.history, required this.jurisdictions});

  final List<StartingTotalsVersion> history;

  /// The authorities the pilot holds a licence from, primary first.
  final List<String> jurisdictions;

  @override
  ConsumerState<_Form> createState() => _FormState();
}

class _FormState extends ConsumerState<_Form> {
  CalendarDate? _upTo;
  final _source = TextEditingController();
  final _total = _TypedDuration();
  final _solo = _TypedDuration();
  final _simulator = _TypedDuration();
  final _landingsDay = TextEditingController();
  final _landingsNight = TextEditingController();
  final _approaches = TextEditingController();
  late final _figures = {
    for (final jurisdiction in widget.jurisdictions)
      jurisdiction: {
        for (final (quantity, _) in startingTotalRows(jurisdiction))
          quantity: _TypedDuration(),
      },
  };
  bool _saving = false;

  /// The version the form was filled from. Figures it holds that this form has
  /// no box for, such as those of a licence since removed, are kept on saving.
  StartingTotals? _loaded;

  StartingTotals? get _current => widget.history.firstOrNull?.totals;

  @override
  void initState() {
    super.initState();
    _fill(_current);
  }

  void _fill(StartingTotals? totals) {
    _loaded = totals;
    _upTo = totals?.upTo;
    _source.text = totals?.source ?? '';
    _total.value = totals?.totalTime;
    _solo.value = totals?.solo;
    _simulator.value = totals?.simulatorTime;
    _landingsDay.text = '${totals?.landingsDay ?? ''}';
    _landingsNight.text = '${totals?.landingsNight ?? ''}';
    _approaches.text = '${totals?.approaches ?? ''}';
    for (final MapEntry(key: jurisdiction, value: fields) in _figures.entries) {
      for (final MapEntry(key: quantity, value: field) in fields.entries) {
        field.value = totals?.figure(jurisdiction, quantity);
      }
    }
  }

  Iterable<_TypedDuration> get _durations => [
    _total,
    _solo,
    _simulator,
    for (final fields in _figures.values) ...fields.values,
  ];

  @override
  void dispose() {
    _source.dispose();
    for (final duration in _durations) {
      duration.dispose();
    }
    _landingsDay.dispose();
    _landingsNight.dispose();
    _approaches.dispose();
    super.dispose();
  }

  /// What Save would store, or null while something is missing or unreadable.
  StartingTotals? get _result {
    final (upTo, total) = (_upTo, _total.value);
    if (upTo == null || upTo > utcToday() || total == null) return null;
    if (_durations.any((d) => !d.isEmpty && d.value == null)) return null;
    final source = _source.text.trim();
    final figures = {
      for (final MapEntry(:key, :value)
          in (_loaded?.byJurisdiction ??
                  const <String, Map<String, FlightDuration>>{})
              .entries)
        if (!_figures.containsKey(key)) key: value,
      for (final MapEntry(key: jurisdiction, value: fields) in _figures.entries)
        jurisdiction: {
          for (final MapEntry(key: quantity, value: field) in fields.entries)
            quantity: ?field.value,
        },
    }..removeWhere((_, figures) => figures.isEmpty);
    return StartingTotals(
      upTo: upTo,
      source: source.isEmpty ? null : source,
      totalTime: total,
      solo: _solo.value,
      simulatorTime: _simulator.value,
      landingsDay: int.tryParse(_landingsDay.text),
      landingsNight: int.tryParse(_landingsNight.text),
      approaches: int.tryParse(_approaches.text),
      byJurisdiction: figures,
    );
  }

  Future<void> _save(StartingTotals? totals, String message) async {
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    setState(() => _saving = true);
    try {
      await ref.read(startingTotalsRepositoryProvider).save(totals);
      ref.invalidate(startingTotalsHistoryProvider);
      navigator.pop();
      messenger.showSnackBar(SnackBar(content: Text(message)));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _remove() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove starting totals?'),
        content: const Text(
          'Totals and the printed logbook will count only the flights in the '
          'app. The figures stay here under earlier versions.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed == true) await _save(null, 'Starting totals removed.');
  }

  void _changed([Object? _]) => setState(() {});

  Widget _duration(
    String label,
    _TypedDuration typed, {
    bool partOfTotal = true,
  }) {
    final (value, total) = (typed.value, _total.value);
    final problem = !typed.isEmpty && value == null
        ? 'Not a valid time'
        // A warning only: it is the pilot's paper record, right or wrong.
        : partOfTotal && value != null && total != null && value > total
        ? 'More than your total time'
        : null;
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (focused) {
        if (!focused) setState(typed.settle);
      },
      child: DurationField(
        label: label,
        hoursController: typed.hours,
        minutesController: typed.minutes,
        career: true,
        onChanged: _changed,
        below: problem == null ? null : _Problem(problem),
      ),
    );
  }

  Widget _count(String label, TextEditingController controller) => NeuTextField(
    label: label,
    controller: controller,
    mono: true,
    hint: '–',
    keyboardType: TextInputType.number,
    inputFormatters: [
      FilteringTextInputFormatter.digitsOnly,
      LengthLimitingTextInputFormatter(6),
    ],
    onChanged: _changed,
  );

  /// The sheet's split of flight time covers all of it, so figures that do not
  /// add up to the total were probably misread.
  String? _splitProblem(String jurisdiction) {
    final total = _total.value;
    final parts = [
      for (final (quantity, _)
          in aircraftRowsByJurisdiction[jurisdiction] ??
              const <(String, String)>[])
        ?_figures[jurisdiction]![quantity]!.value,
    ];
    if (total == null || parts.isEmpty) return null;
    final sum = FlightDuration.sum(parts);
    return sum == total
        ? null
        : '${jurisdiction == 'eu.easa.part-fcl' ? 'Single-pilot and multi-pilot time' : 'The times by kind of aircraft'} add up to ${sum.text}, not to '
              'your total of ${total.text}.';
  }

  List<Widget> _licenceSection(String jurisdiction) => [
    SectionCaps(
      (jurisdictionLabels[jurisdiction] ?? jurisdiction).toUpperCase(),
      padding: const EdgeInsets.fromLTRB(4, 26, 4, 8),
    ),
    if (startingTotalNotes[jurisdiction] case final note?) ...[
      EntryHint(note),
      const SizedBox(height: 12),
    ],
    EntryGrid(
      children: [
        for (final (quantity, label) in startingTotalRows(jurisdiction))
          _duration(label, _figures[jurisdiction]![quantity]!),
      ],
    ),
    if (_splitProblem(jurisdiction) case final problem?) ...[
      const SizedBox(height: 12),
      NeuNote(problem),
    ],
  ];

  @override
  Widget build(BuildContext context) {
    final format = context.dateFormat;
    final result = _result;
    final upTo = _upTo;
    final flights = ref.watch(allFlightRecordsProvider).value ?? const [];
    final covered = upTo == null
        ? 0
        : flights.length -
              flightsToAdd(
                flights,
                StartingTotals(upTo: upTo, totalTime: FlightDuration.zero),
              ).length;
    // The one in force is what the form shows, so it is not an earlier one.
    final earlier = [
      for (final version in widget.history.skip(1))
        if (version.totals case final totals?)
          (savedAt: version.savedAt, totals: totals),
    ];

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            const PushedScreenBar(title: 'Starting totals'),
            Expanded(
              // Not a lazy list: scrolling a field away would drop its focus.
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const EntryHint(
                      'Copy the last totals line of your paper logbook, and '
                      'the app carries on from there. Leave blank anything it '
                      'does not record, and enter 0 for none. These figures count in Totals and the '
                      'printed logbook, but not in Currency, which needs dated '
                      'flights.',
                    ),
                    const SizedBox(height: 18),
                    DateField(
                      label: 'Totals up to and including',
                      latest: utcToday(),
                      value: upTo,
                      onChanged: (date) => setState(() => _upTo = date),
                    ),
                    const SizedBox(height: 6),
                    EntryHint(
                      covered == 0
                          ? 'The date of the last flight in these totals. '
                                'Flights you add up to that date are not '
                                'counted twice.'
                          : '$covered '
                                'flight${covered == 1 ? '' : 's'} in the app up '
                                'to this date will not be added again.',
                    ),
                    const SizedBox(height: 14),
                    NeuTextField(
                      label: 'Which logbook (optional)',
                      controller: _source,
                      hint: 'Paper logbooks 1 to 3',
                      maxLength: 80,
                      textCapitalization: TextCapitalization.sentences,
                      onChanged: _changed,
                    ),
                    const SizedBox(height: 14),
                    EntryGrid(
                      children: [
                        _duration('Total time of flight', _total),
                        _duration('Solo', _solo),
                        _count('Landings by day', _landingsDay),
                        _count('Landings by night', _landingsNight),
                        _count('Instrument approaches', _approaches),
                        _duration(
                          'Simulator time',
                          _simulator,
                          partOfTotal: false,
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    const EntryHint(
                      'Decimal hours work too: type 1234.5 in the hours box.',
                    ),
                    if (widget.jurisdictions.isEmpty) ...[
                      const SizedBox(height: 18),
                      const EntryHint(
                        'PIC, night and the like depend on whose rules they '
                        'are counted under. Add a licence to enter them.',
                      ),
                    ],
                    for (final jurisdiction in widget.jurisdictions)
                      ..._licenceSection(jurisdiction),
                    if (_current != null) ...[
                      const SizedBox(height: 28),
                      NeuButton(
                        label: 'Remove starting totals',
                        onPressed: _saving ? null : _remove,
                      ),
                    ],
                    if (earlier.isNotEmpty) ...[
                      const SectionCaps(
                        'EARLIER VERSIONS',
                        padding: EdgeInsets.fromLTRB(4, 26, 4, 8),
                      ),
                      const EntryHint(
                        'Tap one to fill in its figures again. Nothing changes '
                        'until you save.',
                      ),
                      const SizedBox(height: 12),
                      for (final version in earlier)
                        NeuCard(
                          radius: 16,
                          depth: NeuDepth.small,
                          margin: const EdgeInsets.only(bottom: 12),
                          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                          onTap: () => setState(() => _fill(version.totals)),
                          child: NeuRowContent(
                            title:
                                '${version.totals.totalTime.text} up to '
                                '${format.format(version.totals.upTo)}',
                            subtitle:
                                'Saved ${format.format(CalendarDate.fromUtcInstant(version.savedAt))}',
                          ),
                        ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (result == null)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
              child: EntryHint(
                upTo == null || _total.isEmpty
                    ? 'Enter the date and your total time to save.'
                    : 'Correct the figures marked above to save.',
              ),
            ),
          PinnedActions(
            children: [
              NeuButton(
                label: 'Save',
                style: NeuButtonStyle.accent,
                busy: _saving,
                onPressed: result == null || _saving
                    ? null
                    : () => _save(result, 'Starting totals saved.'),
              ),
            ],
          ),
        ],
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
    ).textTheme.bodySmall?.copyWith(color: context.surfaces.warn),
  );
}
