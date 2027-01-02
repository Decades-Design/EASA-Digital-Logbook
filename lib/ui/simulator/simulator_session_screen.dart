import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/repositories/simulator_repository.dart';
import '../../domain/model/calendar_date.dart';
import '../../domain/model/countersignature.dart';
import '../../domain/model/flight.dart';
import '../../domain/model/flight_duration.dart';
import '../../domain/model/flight_question.dart';
import '../../domain/model/fstd.dart';
import '../../domain/model/instructor_presence.dart';
import '../../domain/model/simulator_session.dart';
import '../../domain/model/utc_instant.dart';
import '../../domain/pilot_record/licence.dart';
import '../../domain/primitives/easa_aircraft_class.dart';
import '../../domain/repository/simulator_session_repository.dart';
import '../entry/entry_form_types.dart';
import '../entry/widgets/approach_row.dart';
import '../entry/widgets/assessment_result_choice.dart';
import '../entry/widgets/committed_edit_dialog.dart';
import '../entry/widgets/counters_section.dart';
import '../entry/widgets/duration_field.dart';
import '../entry/widgets/entry_section_label.dart';
import '../entry/widgets/entry_segmented_choice.dart';
import '../entry/widgets/entry_toggle_row.dart';
import '../entry/widgets/entry_top_bar.dart';
import '../preferences/app_preferences.dart';
import '../providers/pilot_profile_providers.dart';
import '../providers/repository_providers.dart';
import '../providers/simulator_session_providers.dart';
import '../widgets/date_field.dart';
import '../widgets/date_format.dart';
import '../widgets/licence_number_field.dart';
import '../widgets/neu.dart';
import '../widgets/neu_field.dart';
import 'session_display.dart';
import 'simulator_edit_screen.dart';
import '../widgets/adaptive.dart';

const _easa = 'eu.easa.part-fcl';
const _faa = 'us.faa.part61';

/// Who ran the session, when the pilot was flying it.
enum _RunBy { instructor, examiner, nobody }

class _ApproachFields {
  _ApproachFields(this.approach)
    : aerodrome = TextEditingController(text: approach.aerodromeIcao),
      runway = TextEditingController(text: approach.runway);

  Approach approach;
  final TextEditingController aerodrome;
  final TextEditingController runway;

  void dispose() {
    aerodrome.dispose();
    runway.dispose();
  }
}

String? _text(TextEditingController controller) {
  final text = controller.text.trim();
  return text.isEmpty ? null : text;
}

/// What a new session begins with: the simulator chosen as the aircraft of a
/// new flight, and what that form had already been told that a session records
/// too.
class SimulatorSessionStart {
  const SimulatorSessionStart({
    required this.device,
    this.date,
    this.takeoffsDay = 0,
    this.takeoffsNight = 0,
    this.landingsDay = 0,
    this.landingsNight = 0,
    this.touchAndGoDay = 0,
    this.touchAndGoNight = 0,
    this.approaches = const [],
    this.holds = 0,
    this.tracking = false,
    this.supervised = false,
    this.supervisorName = '',
    this.supervisorNumber = '',
    this.supervisorExpiry,
    this.purpose,
    this.result,
    this.ratingTested = '',
    this.otherPilotName = '',
    this.remarks = '',
  });

  final Fstd device;
  final CalendarDate? date;

  /// Landings include the touch-and-goes, as both forms count them.
  final int takeoffsDay;
  final int takeoffsNight;
  final int landingsDay;
  final int landingsNight;
  final int touchAndGoDay;
  final int touchAndGoNight;
  final List<Approach> approaches;
  final int holds;
  final bool tracking;

  /// Whether an instructor or examiner was there.
  final bool supervised;
  final String supervisorName;
  final String supervisorNumber;
  final CalendarDate? supervisorExpiry;
  final String? purpose;
  final AssessmentResult? result;
  final String ratingTested;
  final String otherPilotName;
  final String remarks;
}

/// Entering or editing a simulator session (docs/entry-form.md §9).
///
/// A form of its own rather than the flight form with parts switched off: a
/// session has no route, block times or command to ask about, and its device
/// has facts no aircraft does. Pops with true once saved.
class SimulatorSessionScreen extends ConsumerStatefulWidget {
  const SimulatorSessionScreen({super.key, this.existing, this.start})
    : assert((existing == null) != (start == null));

  final SimulatorSessionRecord? existing;
  final SimulatorSessionStart? start;

  @override
  ConsumerState<SimulatorSessionScreen> createState() =>
      _SimulatorSessionScreenState();
}

class _SimulatorSessionScreenState
    extends ConsumerState<SimulatorSessionScreen> {
  CalendarDate? _date = utcToday();
  final _hours = TextEditingController();
  final _minutes = TextEditingController();
  SessionRole _role = SessionRole.pilot;
  bool? _multiPilot;
  final _otherPilot = TextEditingController();

  /// The copy this session keeps.
  late Fstd _device = widget.existing?.session.device ?? widget.start!.device;

  _RunBy? _runBy;
  final _supervisorName = TextEditingController();
  final _supervisorNumber = TextEditingController();
  CalendarDate? _supervisorExpiry;
  bool _supervisorExpiryUnfinished = false;
  String? _purpose;
  AssessmentResult? _result;
  final _ratingTested = TextEditingController();
  bool _signed = false;

  int _takeoffsDay = 0;
  int _takeoffsNight = 0;
  int _landingsDay = 0;
  int _landingsNight = 0;
  int _touchAndGoDay = 0;
  int _touchAndGoNight = 0;
  NightWindowAnswer? _nightWindow;
  int _windowTakeoffs = 0;
  int _windowLandings = 0;
  bool? _soleManipulator;
  bool? _approvedCourse;
  int? _routeSectors;

  final _instrumentHours = TextEditingController();
  final _instrumentMinutes = TextEditingController();
  int _holds = 0;
  bool _tracking = false;
  final _approaches = <_ApproachFields>[];
  final _remarks = TextEditingController();

  bool _changed = false;
  bool _saving = false;

  /// So that a text field, which changes no other state, still updates what is
  /// missing and what leaving would lose.
  late final _controllers = [
    _hours,
    _minutes,
    _otherPilot,
    _supervisorName,
    _supervisorNumber,
    _ratingTested,
    _instrumentHours,
    _instrumentMinutes,
    _remarks,
  ];

  final _lastText = <TextEditingController, String>{};

  SimulatorSession? get _original => widget.existing?.session;

  @override
  void initState() {
    super.initState();
    if (_original case final session?) _fill(session);
    if (widget.start case final start?) _begin(start);
    for (final controller in _controllers) {
      controller.addListener(_textChanged);
    }
  }

  @override
  void dispose() {
    for (final controller in _controllers) {
      controller.dispose();
    }
    for (final fields in _approaches) {
      fields.dispose();
    }
    super.dispose();
  }

  /// A controller also reports a tap that only moves the cursor.
  void _textChanged() {
    var changed = false;
    for (final controller in _controllers) {
      final before = _lastText[controller] ?? '';
      if (before == controller.text) continue;
      _lastText[controller] = controller.text;
      changed = true;
    }
    if (changed) _set(() {});
  }

  void _set(VoidCallback change) => setState(() {
    change();
    _changed = true;
  });

  void _begin(SimulatorSessionStart start) {
    _date = start.date ?? utcToday();
    _takeoffsDay = start.takeoffsDay;
    _takeoffsNight = start.takeoffsNight;
    _landingsDay = start.landingsDay;
    _landingsNight = start.landingsNight;
    _touchAndGoDay = start.touchAndGoDay;
    _touchAndGoNight = start.touchAndGoNight;
    _approaches.addAll(start.approaches.map(_ApproachFields.new));
    _holds = start.holds;
    _tracking = start.tracking;
    if (start.supervised) {
      _runBy = purposeHasExaminer(start.purpose)
          ? _RunBy.examiner
          : _RunBy.instructor;
      _supervisorName.text = start.supervisorName;
      _supervisorNumber.text = start.supervisorNumber;
      _supervisorExpiry = start.supervisorExpiry;
      if (_isSessionPurpose(start.purpose)) _purpose = start.purpose;
      _result = start.result;
      _ratingTested.text = start.ratingTested;
    }
    _otherPilot.text = start.otherPilotName;
    _remarks.text = start.remarks;
    for (final controller in _controllers) {
      _lastText[controller] = controller.text;
    }
  }

  /// FCL.740.A(b)(1)(ii)(C) asks for flight time.
  /// FCL.815(c), (d)(2) wants landings on real mountain surfaces.
  static bool _isSessionPurpose(String? purpose) =>
      (flightPurposes[purpose] ?? const {}).intersection(const {
        AlternativeComplianceEvent.easaRefresherTraining,
        AlternativeComplianceEvent.easaMountainRatingProficiencyCheck,
      }).isEmpty;

  void _fill(SimulatorSession session) {
    void duration(
      FlightDuration? value,
      TextEditingController hours,
      TextEditingController minutes,
    ) {
      if (value == null) return;
      hours.text = '${value.inMinutes ~/ 60}';
      minutes.text = '${value.inMinutes % 60}'.padLeft(2, '0');
    }

    _date = session.date;
    duration(session.totalTime, _hours, _minutes);
    duration(session.instrumentTime, _instrumentHours, _instrumentMinutes);
    _role = session.role;
    _multiPilot = session.multiPilotOperation;
    _otherPilot.text = session.otherPilotName ?? '';

    final supervisor = session.supervisor;
    _runBy = switch (supervisor?.capacity) {
      null => _RunBy.nobody,
      InstructorCapacity.flightExaminer => _RunBy.examiner,
      _ => _RunBy.instructor,
    };
    _supervisorName.text = supervisor?.name ?? '';
    _supervisorNumber.text = supervisor?.credentialNumber ?? '';
    _supervisorExpiry = supervisor?.credentialExpiry;
    _purpose = purposeOfEvents(session.alternativeComplianceEvents);
    _result = session.assessmentResult;
    _ratingTested.text = session.assessedRating ?? '';
    _signed = session.countersignature?.status == CountersignatureStatus.signed;

    final SimulatorSession(:takeoffs, :landings) = session;
    _takeoffsDay = takeoffs.dayFullStop + takeoffs.dayTouchAndGo;
    _takeoffsNight = takeoffs.nightFullStop + takeoffs.nightTouchAndGo;
    _touchAndGoDay = landings.dayTouchAndGo;
    _touchAndGoNight = landings.nightTouchAndGo;
    _landingsDay = landings.dayFullStop + landings.dayTouchAndGo;
    _landingsNight = landings.nightFullStop + landings.nightTouchAndGo;
    if ((session.nightCurrencyTakeoffs, session.nightCurrencyLandings) case (
      final windowTakeoffs?,
      final windowLandings?,
    )) {
      _windowTakeoffs = windowTakeoffs;
      _windowLandings = windowLandings;
      _nightWindow = windowTakeoffs == 0 && windowLandings == 0
          ? NightWindowAnswer.none
          : windowTakeoffs == _takeoffsNight &&
                windowLandings == landings.nightFullStop
          ? NightWindowAnswer.all
          : NightWindowAnswer.some;
    }
    _soleManipulator = session.soleManipulator;
    _approvedCourse = session.approvedCourse;
    _routeSectors = session.routeSectors;
    _holds = session.holdingProceduresCount;
    _tracking = session.trackingPerformed;
    _approaches.addAll(session.approaches.map(_ApproachFields.new));
    _remarks.text = session.remarks;
    for (final controller in _controllers) {
      _lastText[controller] = controller.text;
    }
  }

  /// The authorities the pilot holds a licence from, primary first.
  List<String> _held = const [];

  /// The simulators a session can choose from.
  List<SimulatorRecord> _saved = const [];

  /// Null when empty or not a time.
  static FlightDuration? _duration(
    TextEditingController hours,
    TextEditingController minutes,
  ) {
    if (hours.text.isEmpty && minutes.text.isEmpty) return null;
    final h = int.tryParse(hours.text.isEmpty ? '0' : hours.text);
    final m = int.tryParse(minutes.text.isEmpty ? '0' : minutes.text);
    return h == null || m == null || m > 59 ? null : FlightDuration(h * 60 + m);
  }

  FlightDuration? get _total => _duration(_hours, _minutes);

  FlightDuration? get _instrument =>
      _duration(_instrumentHours, _instrumentMinutes);

  bool get _flying => _role == SessionRole.pilot;

  bool get _supervised =>
      _flying && (_runBy == _RunBy.instructor || _runBy == _RunBy.examiner);

  bool get _examined => _supervised && _runBy == _RunBy.examiner;

  bool get _hasCircuits =>
      _takeoffsDay + _takeoffsNight + _landingsDay + _landingsNight > 0;

  /// `FCL.740.A(a)(2)(ii)`: only with an examiner, and only for a rating that
  /// route sectors revalidate.
  bool get _asksRouteSector {
    final aircraft = _device.represents;
    return _examined &&
        _held.contains(_easa) &&
        easaCountsRouteSectors(aircraft.toAircraft());
  }

  /// What still stops the session from being saved, in the order of the form.
  List<String> get _missing {
    final date = _date;
    final total = _total;
    final instrument = _instrument;
    return [
      if (date == null || date > utcToday()) 'a valid date',
      if (total == null || total == FlightDuration.zero) 'the total time',
      if (_multiPilot == null) 'the crew',
      if (_flying && _runBy == null) 'who ran the session',
      if (_supervised && _supervisorExpiryUnfinished) 'a valid expiry date',
      if (_flying &&
          (_instrumentHours.text.isNotEmpty ||
              _instrumentMinutes.text.isNotEmpty) &&
          (instrument == null || (total != null && instrument > total)))
        'an instrument time within the total',
    ];
  }

  Set<AlternativeComplianceEvent> get _events {
    if (!_supervised) return const {};
    final original = _original?.alternativeComplianceEvents ?? const {};
    return {
      ...?flightPurposes[_purpose],
      // Any the form has no question for, unless the purpose was changed.
      if (purposeOfEvents(original) == _purpose) ...original,
    };
  }

  Countersignature? _countersignature(SessionSupervisor? supervisor) {
    if (supervisor == null) return null;
    final before = _original?.countersignature;
    if (!_signed) {
      return before?.status == CountersignatureStatus.refused
          ? before
          : const Countersignature(status: CountersignatureStatus.pending);
    }
    return Countersignature(
      status: CountersignatureStatus.signed,
      signatoryName: supervisor.name,
      signatoryCredentialNumber: supervisor.credentialNumber,
      signatoryCredentialExpiry: supervisor.credentialExpiry,
      signedAt: before?.status == CountersignatureStatus.signed
          ? before!.signedAt
          : UtcInstant.fromDateTime(DateTime.now().toUtc()),
    );
  }

  (int, int)? get _windowCounts {
    final fullStops = _landingsNight - _touchAndGoNight;
    if (_takeoffsNight + fullStops == 0) return null;
    return switch (_nightWindow) {
      null => null,
      NightWindowAnswer.all => (_takeoffsNight, fullStops),
      NightWindowAnswer.none => (0, 0),
      NightWindowAnswer.some => (
        min(_windowTakeoffs, _takeoffsNight),
        min(_windowLandings, fullStops),
      ),
    };
  }

  /// Call only when nothing is [_missing].
  SimulatorSession _build() {
    final supervisor = !_supervised
        ? null
        : SessionSupervisor(
            capacity: _examined
                ? InstructorCapacity.flightExaminer
                : InstructorCapacity.flightInstructor,
            name: _text(_supervisorName),
            credentialNumber: _text(_supervisorNumber),
            credentialExpiry: _supervisorExpiry,
          );
    final window = _flying ? _windowCounts : null;
    final assessed = _supervised && purposeHasExaminer(_purpose);
    return SimulatorSession(
      date: _date!,
      device: _device,
      totalTime: _total!,
      instrumentTime: _flying ? _instrument : null,
      role: _role,
      multiPilotOperation: _multiPilot!,
      otherPilotName: _multiPilot! ? _text(_otherPilot) : null,
      soleManipulator: _flying && _hasCircuits ? _soleManipulator : null,
      takeoffs: _flying
          ? CircuitCounts(
              dayFullStop: _takeoffsDay,
              nightFullStop: _takeoffsNight,
            )
          : const CircuitCounts(),
      landings: _flying
          ? CircuitCounts(
              dayFullStop: _landingsDay - _touchAndGoDay,
              dayTouchAndGo: _touchAndGoDay,
              nightFullStop: _landingsNight - _touchAndGoNight,
              nightTouchAndGo: _touchAndGoNight,
            )
          : const CircuitCounts(),
      nightCurrencyTakeoffs: window?.$1,
      nightCurrencyLandings: window?.$2,
      approaches: [
        if (_flying)
          for (final fields in _approaches) fields.approach,
      ],
      holdingProceduresCount: _flying ? _holds : 0,
      trackingPerformed: _flying && _tracking,
      routeSectors: _asksRouteSector ? _routeSectors : null,
      approvedCourse: _flying && _hasCircuits ? _approvedCourse : null,
      supervisor: supervisor,
      alternativeComplianceEvents: _events,
      assessmentResult: _supervised && purposeAsksResult(_purpose)
          ? _result
          : null,
      assessedRating: assessed ? _text(_ratingTested) : null,
      countersignature: _countersignature(supervisor),
      remarks: _remarks.text.trim(),
    );
  }

  Future<void> _save() async {
    if (_missing.isNotEmpty || _saving) return;
    final session = _build();
    final repository = ref.read(simulatorSessionRepositoryProvider);
    final navigator = Navigator.of(context);
    setState(() => _saving = true);
    try {
      final id = widget.existing?.id;
      if (id == null) {
        await repository.create(session);
      } else {
        // Looked up now: an export may have sealed it since it was opened.
        final stored = await repository.find(id);
        if (!mounted) return;
        String? reason;
        if (stored != null && !stored.isDraft) {
          reason = await showCommittedEditDialog(
            context,
            entry: 'session',
            changes: diffSessionsForDisplay(
              stored.session,
              session,
              context.dateFormat,
            ),
            showFirstTimeExplanation: !ref.read(
              hasEditedCommittedEntryProvider,
            ),
          );
          if (reason == null || !mounted) return;
          ref.read(hasEditedCommittedEntryProvider.notifier).markSeen();
        }
        await repository.update(
          id,
          session,
          reason: reason == null || reason.isEmpty ? null : reason,
        );
        if (mounted) ref.invalidate(sessionRevisionsProvider(id));
      }
      if (mounted) navigator.pop(true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _confirmExit() async {
    final leave = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Leave without saving?'),
        content: const Text('What you changed in this session will be lost.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Keep editing'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text("Don't save"),
          ),
        ],
      ),
    );
    if (leave == true && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    _held = [
      for (final licence
          in ref.watch(licencesProvider).value ?? const <Licence>[])
        licence.jurisdictionId,
    ];
    _saved = [
      for (final simulator
          in ref.watch(simulatorsProvider).value ?? const <SimulatorRecord>[])
        if (!simulator.archived) simulator,
    ];
    final missing = _missing;
    return PopScope(
      canPop: !_changed,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmExit();
      },
      child: Scaffold(
        body: Column(
          children: [
            EntryTopBar(
              title: widget.existing == null
                  ? 'Simulator session'
                  : 'Edit session',
            ),
            Expanded(
              // Not a lazy list: scrolling a field away would drop its focus.
              child: SingleChildScrollView(
                padding: const EdgeInsets.only(top: 4, bottom: 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _sessionSection(),
                    _simulatorSection(),
                    if (_flying) ...[
                      _supervisorSection(),
                      _countersSection(),
                      if (_hasCircuits && _held.contains(_faa)) _faaSection(),
                      _instrumentSection(),
                    ],
                    EntrySection(
                      label: 'Remarks',
                      child: NeuTextField(
                        label: 'Remarks and endorsements',
                        controller: _remarks,
                        maxLines: 3,
                        textCapitalization: TextCapitalization.sentences,
                        hint: 'What the session covered',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        bottomNavigationBar: Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (missing.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                  child: EntryHint('Still needed: ${missing.join(', ')}.'),
                ),
              PinnedActions(
                children: [
                  NeuButton(
                    label: widget.existing == null
                        ? 'Save session'
                        : 'Save changes',
                    style: NeuButtonStyle.accent,
                    busy: _saving,
                    onPressed: missing.isEmpty && !_saving ? _save : null,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  static const _gap = SizedBox(height: 14);

  Widget _yesNo(String question, bool? value, ValueChanged<bool> onChanged) =>
      EntrySegmentedChoice<bool>(
        question: question,
        options: const [(true, 'Yes'), (false, 'No')],
        selected: value,
        onChanged: onChanged,
      );

  Widget _sessionSection() => EntrySection(
    label: 'Session',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        EntryGrid(
          children: [
            DateField(
              label: 'Date',
              value: _date,
              latest: utcToday(),
              onChanged: (date) => _set(() => _date = date),
            ),
            DurationField(
              label: 'Total time',
              hoursController: _hours,
              minutesController: _minutes,
            ),
          ],
        ),
        const SizedBox(height: 10),
        const EntryHint(
          'Include the checks before and after. Simulator time has its own '
          'total and is never added to flight time.',
        ),
        _gap,
        EntrySegmentedChoice<SessionRole>(
          question: 'What were you doing?',
          options: const [
            (SessionRole.pilot, 'Flying'),
            (SessionRole.instructor, 'Instructing'),
            (SessionRole.examiner, 'Examining'),
          ],
          selected: _role,
          onChanged: (v) => _set(() => _role = v),
        ),
        _gap,
        EntrySegmentedChoice<bool>(
          question: 'How was it crewed?',
          options: const [(false, 'Single-pilot'), (true, 'Multi-pilot')],
          selected: _multiPilot,
          onChanged: (v) => _set(() => _multiPilot = v),
        ),
        if (_multiPilot == true) ...[
          _gap,
          NeuTextField(
            label: 'Other pilot (optional)',
            controller: _otherPilot,
            textCapitalization: TextCapitalization.words,
          ),
        ],
      ],
    ),
  );

  Widget _simulatorSection() {
    final saved = _saved.where((r) => r.device == _device).firstOrNull;
    return EntrySection(
      label: 'Simulator',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          NeuMenuField<String>(
            label: 'Simulator',
            value: saved?.id ?? '',
            options: {
              // One that was changed or archived since.
              if (saved == null) '': '${simulatorLabel(_device)} (as recorded)',
              for (final record in _saved)
                record.id: simulatorLabel(record.device),
            },
            onChanged: (id) => _set(() {
              if (_saved.where((r) => r.id == id).firstOrNull case final r?) {
                _device = r.device;
              }
            }),
          ),
          const SizedBox(height: 10),
          EntryHint(simulatorLevels(_device, _held)),
          if (saved != null)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () => _openSimulator(saved),
                child: const Text('Edit simulator details'),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _openSimulator(SimulatorRecord existing) async {
    final device = await Navigator.of(context).push<Fstd>(
      AppPageRoute(builder: (_) => SimulatorEditScreen(existing: existing)),
    );
    if (device != null && mounted) _set(() => _device = device);
  }

  Widget _supervisorSection() {
    final person = _examined ? 'Examiner' : 'Instructor';
    return EntrySection(
      label: 'Instructor or examiner',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          EntrySegmentedChoice<_RunBy>(
            question: 'Who ran the session?',
            options: const [
              (_RunBy.instructor, 'Instructor'),
              (_RunBy.examiner, 'Examiner'),
              (_RunBy.nobody, 'Nobody'),
            ],
            selected: _runBy,
            onChanged: (v) => _set(() => _runBy = v),
          ),
          if (_supervised) ...[
            _gap,
            NeuTextField(
              label: '$person name',
              controller: _supervisorName,
              textCapitalization: TextCapitalization.words,
            ),
            _gap,
            LicenceNumberField(
              controller: _supervisorNumber,
              label: '$person licence or certificate number',
            ),
            if (_held.contains(_faa)) ...[
              _gap,
              DateField(
                label: 'Certificate expiry or recency end date',
                value: _supervisorExpiry,
                onChanged: (date) => _set(() => _supervisorExpiry = date),
                onUnfinished: (unfinished) =>
                    _supervisorExpiryUnfinished = unfinished,
              ),
            ],
            _gap,
            NeuMenuField<String>(
              label: 'Purpose',
              value: _purpose,
              options: {
                for (final purpose in flightPurposes.keys)
                  if (_isSessionPurpose(purpose)) purpose: purpose,
              },
              onChanged: (v) => _set(() {
                _result = resultAfterPurposeChange(
                  _result,
                  from: _purpose,
                  to: v,
                );
                _purpose = v;
              }),
            ),
            if (purposeAsksResult(_purpose)) ...[
              _gap,
              AssessmentResultChoice(
                purpose: _purpose,
                selected: _result,
                onChanged: (v) => _set(() => _result = v),
              ),
            ],
            if (purposeHasExaminer(_purpose)) ...[
              _gap,
              NeuTextField(
                label: 'Rating tested',
                hint: 'e.g. A320/IR',
                controller: _ratingTested,
              ),
            ],
            if (_asksRouteSector) ...[
              _gap,
              EntrySegmentedChoice<int>(
                question:
                    'Did you fly a route sector with a cruise of 15 minutes or '
                    'longer?',
                options: const [(1, 'Yes'), (0, 'No')],
                selected: _routeSectors,
                onChanged: (v) => _set(() => _routeSectors = v),
              ),
            ],
            const SizedBox(height: 8),
            EntryToggleRow(
              label: 'I have the ${person.toLowerCase()}\'s signature',
              subtitle:
                  'Never required to save. This is your own note, which the '
                  'app doesn\'t check.',
              value: _signed,
              onChanged: (v) => _set(() => _signed = v),
            ),
          ],
        ],
      ),
    );
  }

  Widget _countersSection() => CountersSection(
    takeoffsDay: _takeoffsDay,
    takeoffsNight: _takeoffsNight,
    landingsDay: _landingsDay,
    landingsNight: _landingsNight,
    onChangeTakeoffsDay: (v) => _set(() => _takeoffsDay = v),
    onChangeTakeoffsNight: (v) => _set(() => _takeoffsNight = v),
    onChangeLandingsDay: (v) => _set(() {
      _landingsDay = v;
      _touchAndGoDay = min(_touchAndGoDay, v);
    }),
    onChangeLandingsNight: (v) => _set(() {
      _landingsNight = v;
      _touchAndGoNight = min(_touchAndGoNight, v);
    }),
    touchAndGoDay: _touchAndGoDay,
    touchAndGoNight: _touchAndGoNight,
    onChangeTouchAndGoDay: (v) => _set(() => _touchAndGoDay = v),
    onChangeTouchAndGoNight: (v) => _set(() => _touchAndGoNight = v),
    asksLandingTypes: false,
    landingTypesConfirmed: true,
    onLandingTypesConfirmed: (_) {},
    // A session has nowhere to remember what it was not asked, so holds stay.
    questions: {
      FlightQuestion.instrumentProcedures,
      if (_held.contains(_faa)) FlightQuestion.nightCurrencyWindow,
    },
    nightWindow: _nightWindow,
    onNightWindowChanged: (v) => _set(() => _nightWindow = v),
    windowTakeoffs: _windowTakeoffs,
    windowLandings: _windowLandings,
    onChangeWindowTakeoffs: (v) => _set(() => _windowTakeoffs = v),
    onChangeWindowLandings: (v) => _set(() => _windowLandings = v),
    maxRouteSectors: null,
    routeSectors: null,
    onRouteSectorsChanged: (_) {},
    holdingProceduresCount: _holds,
    onChangeHoldingProcedures: (v) => _set(() => _holds = v),
  );

  Widget _faaSection() => EntrySection(
    label: 'For FAA landing currency',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _yesNo(
          'Were you alone on the controls for these?',
          _soleManipulator,
          (v) => _set(() => _soleManipulator = v),
        ),
        _gap,
        _yesNo(
          'Was it part of an approved course at a Part 142 training centre?',
          _approvedCourse,
          (v) => _set(() => _approvedCourse = v),
        ),
      ],
    ),
  );

  Widget _instrumentSection() => EntrySection(
    label: 'Instrument flying',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DurationField(
          label: 'Instrument time (optional)',
          hoursController: _instrumentHours,
          minutesController: _instrumentMinutes,
        ),
        _gap,
        for (final fields in _approaches) ...[
          ApproachRow(
            approach: fields.approach,
            icaoController: fields.aerodrome,
            runwayController: fields.runway,
            onTypeChanged: (v) =>
                _set(() => fields.approach = fields.approach.copyWith(type: v)),
            onIcaoChanged: (v) => _set(
              () =>
                  fields.approach = fields.approach.copyWith(aerodromeIcao: v),
            ),
            onRunwayChanged: (v) => _set(
              () => fields.approach = fields.approach.copyWith(runway: v),
            ),
            onCountChanged: (v) => _set(
              () => fields.approach = fields.approach.copyWith(count: v),
            ),
            onFlownOnInstrumentsChanged: (v) => _set(
              () => fields.approach = fields.approach.copyWith(
                flownOnInstruments: v,
              ),
            ),
            onRemove: () => _set(() {
              _approaches.remove(fields);
              // After this frame, which still draws its fields.
              WidgetsBinding.instance.addPostFrameCallback(
                (_) => fields.dispose(),
              );
            }),
          ),
          const SizedBox(height: 18),
        ],
        NeuButton(
          label: '+ Add approach',
          onPressed: () => _set(
            () => _approaches.add(
              _ApproachFields(
                const Approach(
                  type: ApproachType.rnav,
                  aerodromeIcao: '',
                  runway: '',
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        EntryToggleRow(
          label: 'Intercepted and tracked a course',
          value: _tracking,
          onChanged: (v) => _set(() => _tracking = v),
        ),
      ],
    ),
  );
}
