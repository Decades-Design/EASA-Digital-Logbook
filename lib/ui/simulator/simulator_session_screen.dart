import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/model/aircraft.dart';
import '../../domain/model/calendar_date.dart';
import '../../domain/model/countersignature.dart';
import '../../domain/model/flight.dart';
import '../../domain/model/flight_duration.dart';
import '../../domain/model/fstd.dart';
import '../../domain/model/instructor_presence.dart';
import '../../domain/model/simulator_session.dart';
import '../../domain/model/utc_instant.dart';
import '../../domain/pilot_record/licence.dart';
import '../../domain/primitives/easa_aircraft_class.dart';
import '../../domain/repository/simulator_session_repository.dart';
import '../aircraft/aircraft_labels.dart';
import '../entry/entry_form_types.dart';
import '../entry/widgets/approach_row.dart';
import '../entry/widgets/committed_edit_dialog.dart';
import '../entry/widgets/counters_section.dart';
import '../entry/widgets/duration_field.dart';
import '../entry/widgets/entry_section_label.dart';
import '../entry/widgets/entry_segmented_choice.dart';
import '../entry/widgets/entry_toggle_row.dart';
import '../entry/widgets/entry_top_bar.dart';
import '../jurisdiction_display.dart';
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

const _easa = 'eu.easa.part-fcl';
const _faa = 'us.faa.part61';

/// Who ran the session, when the pilot was flying it.
enum _RunBy { instructor, examiner, nobody }

/// One authority's part of the qualification section.
class _QualificationFields {
  _QualificationFields(FstdQualification? held)
    : answer = switch (held) {
        null => _notSure,
        FstdQualification(qualified: false) => _notQualified,
        FstdQualification(:final level) => level ?? _notSure,
      },
      approvedForLandings = held?.approvedForLandings {
    number.text = held?.identifier ?? '';
    capabilitySignature.text = held?.capabilitySignature ?? '';
  }

  static const _notSure = 'Not sure';
  static const _notQualified = 'Not qualified';

  /// A [FstdQualificationLevel], or one of the two answers above.
  Object answer;
  bool? approvedForLandings;
  final number = TextEditingController();
  final capabilitySignature = TextEditingController();

  bool get qualified => answer != _notQualified;

  FstdQualificationLevel? get level => answer is FstdQualificationLevel
      ? answer as FstdQualificationLevel
      : null;

  /// `§61.57(a)(3)` counts landings only in a simulator or training device.
  bool get canBeApprovedForLandings =>
      level != null &&
      level != FstdQualificationLevel.basicAviationTrainingDevice &&
      level != FstdQualificationLevel.advancedAviationTrainingDevice;

  FstdQualification get value => qualified
      ? FstdQualification(
          level: level,
          identifier: _text(number),
          capabilitySignature: _text(capabilitySignature),
          approvedForLandings: canBeApprovedForLandings
              ? approvedForLandings
              : null,
        )
      : const FstdQualification(qualified: false);

  void dispose() {
    number.dispose();
    capabilitySignature.dispose();
  }
}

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

/// Entering or editing a simulator session (docs/entry-form.md §9).
///
/// A form of its own rather than the flight form with parts switched off: a
/// session has no route, block times or command to ask about, and its device
/// has facts no aircraft does. Pops with true once saved.
class SimulatorSessionScreen extends ConsumerStatefulWidget {
  const SimulatorSessionScreen({super.key, this.existing});

  final SimulatorSessionRecord? existing;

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

  final _deviceName = TextEditingController();
  final _operator = TextEditingController();
  final _location = TextEditingController();
  final _aircraftName = TextEditingController();
  final _icaoType = TextEditingController();
  final _typeRating = TextEditingController();
  AircraftCategory _category = AircraftCategory.aeroplane;
  OperatingSurface _surface = OperatingSurface.land;

  /// Not defaulted: they decide which rating a session counts for.
  EngineType? _engineType;
  int? _engineCount;
  bool? _needsTwoPilots;

  /// A device already described is one line, since most sessions are flown in
  /// the same few.
  late bool _deviceOpen = widget.existing == null;
  bool _deviceDetailsOpen = false;

  /// By jurisdiction. Holds those of a licence since removed too, which the
  /// form does not show but has to keep.
  final _qualifications = <String, _QualificationFields>{};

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
    _deviceName,
    _operator,
    _location,
    _aircraftName,
    _icaoType,
    _typeRating,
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
    for (final controller in _controllers) {
      controller.addListener(_textChanged);
    }
  }

  @override
  void dispose() {
    for (final controller in _controllers) {
      controller.dispose();
    }
    for (final fields in _qualifications.values) {
      fields.dispose();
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
    _fillDevice(session.device);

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

  void _fillDevice(Fstd device) {
    final aircraft = device.represents;
    _deviceName.text = device.name;
    _operator.text = device.operator ?? '';
    _location.text = device.location ?? '';
    _aircraftName.text = aircraft.name;
    _icaoType.text = aircraft.icaoTypeDesignator ?? '';
    _typeRating.text = aircraft.typeRatingDesignator ?? '';
    _category = aircraft.category;
    _surface = aircraft.operatingSurface;
    _engineType = aircraft.engineType;
    _engineCount = aircraft.engineCount;
    _needsTwoPilots = aircraft.requiresMultiCrew;
    for (final fields in _qualifications.values) {
      fields.dispose();
    }
    _qualifications
      ..clear()
      ..addAll({
        for (final MapEntry(:key, :value) in device.qualifications.entries)
          key: _QualificationFields(value),
      });
  }

  /// The authorities the pilot holds a licence from, primary first.
  List<String> _held = const [];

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

  RepresentedAircraft? get _represents {
    final (engineType, engineCount, needsTwoPilots) = (
      _engineType,
      _engineType == EngineType.none ? 0 : _engineCount,
      _needsTwoPilots,
    );
    if (engineType == null || engineCount == null || needsTwoPilots == null) {
      return null;
    }
    return RepresentedAircraft(
      category: _category,
      engineType: engineType,
      engineCount: engineCount,
      operatingSurface: _surface,
      requiresMultiCrew: needsTwoPilots,
      name: _aircraftName.text.trim(),
      icaoTypeDesignator: _text(_icaoType)?.toUpperCase(),
      typeRatingDesignator: _text(_typeRating)?.toUpperCase(),
    );
  }

  /// `FCL.740.A(a)(2)(ii)`: only with an examiner, and only for a rating that
  /// route sectors revalidate.
  bool get _asksRouteSector {
    final aircraft = _represents;
    return _examined &&
        _held.contains(_easa) &&
        aircraft != null &&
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
      if (_deviceName.text.trim().isEmpty) 'the device',
      if (_engineType == null ||
          (_engineCount == null && _engineType != EngineType.none))
        'the engines',
      if (_needsTwoPilots == null) 'how many pilots the aircraft needs',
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
      device: Fstd(
        name: _deviceName.text.trim(),
        operator: _text(_operator),
        location: _text(_location),
        represents: _represents!,
        qualifications: {
          for (final MapEntry(:key, :value) in _qualifications.entries)
            key: value.value,
        },
      ),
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
      assessmentResult: assessed ? _result : null,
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
                    _deviceSection(),
                    if (_deviceOpen)
                      for (final id in _held) _qualificationSection(id),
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

  Widget _deviceSection() {
    // The latest version of each device, as a requalified one keeps its name.
    final earlier = <String, Fstd>{};
    for (final record
        in ref.watch(simulatorSessionsProvider).value ??
            const <SimulatorSessionRecord>[]) {
      earlier.putIfAbsent(
        record.session.device.name,
        () => record.session.device,
      );
    }
    return EntrySection(
      label: 'Device',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.existing == null && earlier.isNotEmpty) ...[
            NeuMenuField<String>(
              label: 'Fill in from an earlier session',
              value: null,
              options: {for (final name in earlier.keys) name: name},
              onChanged: (name) => _set(() {
                _fillDevice(earlier[name]!);
                // Stays open for a licence added since, whose level nobody
                // has been asked for.
                _deviceOpen = _held.any(
                  (id) => !_qualifications.containsKey(id),
                );
              }),
            ),
            _gap,
          ],
          if (!_deviceOpen) ...[
            EntryHint(_deviceSummary),
            const SizedBox(height: 10),
            NeuButton(
              label: 'Change device details',
              onPressed: () => setState(() => _deviceOpen = true),
            ),
          ] else
            ..._deviceFields(),
        ],
      ),
    );
  }

  String get _deviceSummary => [
    _deviceName.text.trim(),
    ?_text(_aircraftName),
    for (final id in _held)
      '${jurisdictionShortLabels[id] ?? id}: '
          '${switch (_qualifications[id]) {
            null => _QualificationFields._notSure,
            final fields when fields.level != null => fstdLevelLabel(fields.level!),
            final fields => _text(fields.capabilitySignature) ?? '${fields.answer}',
          }}',
  ].join(' · ');

  List<Widget> _deviceFields() => [
    NeuTextField(
      label: 'Device',
      controller: _deviceName,
      hint: 'ALSIM AL250',
      autocorrect: false,
    ),
    _gap,
    // §61.51(b)(1)(iii) wants the place, and only the pilot knows it.
    NeuTextField(
      label: 'Location (optional)',
      controller: _location,
      textCapitalization: TextCapitalization.words,
    ),
    _gap,
    NeuTextField(
      label: 'Aircraft it represents (blank if generic)',
      controller: _aircraftName,
      hint: 'Airbus A320',
      autocorrect: false,
    ),
    _gap,
    EntryGrid(
      children: [
        NeuTextField(
          label: 'Type rating (optional)',
          controller: _typeRating,
          hint: 'A320',
          mono: true,
          autocorrect: false,
          textCapitalization: TextCapitalization.characters,
        ),
        NeuMenuField<EngineType>(
          label: 'Engine type',
          value: _engineType,
          options: {for (final e in EngineType.values) e: engineTypeLabel(e)},
          onChanged: (v) => _set(() => _engineType = v),
        ),
        if (_engineType != EngineType.none)
          NeuMenuField<int>(
            label: 'Engines',
            value: _engineCount,
            options: {
              for (var n = 1; n <= max(8, _engineCount ?? 0); n++) n: '$n',
            },
            onChanged: (v) => _set(() => _engineCount = v),
          ),
      ],
    ),
    _gap,
    _yesNo(
      'Does that aircraft need two pilots?',
      _needsTwoPilots,
      (v) => _set(() => _needsTwoPilots = v),
    ),
    _gap,
    if (!_deviceDetailsOpen) ...[
      EntryHint(
        'Recorded as: ${aircraftCategoryLabel(_category)}, '
        '${operatingSurfaceLabel(_surface)}.',
      ),
      const SizedBox(height: 10),
      NeuButton(
        label: 'Change that, or add the operator',
        onPressed: () => setState(() => _deviceDetailsOpen = true),
      ),
    ] else
      EntryGrid(
        children: [
          NeuMenuField<AircraftCategory>(
            label: 'Category',
            value: _category,
            options: {
              for (final c in AircraftCategory.values)
                c: aircraftCategoryLabel(c),
            },
            onChanged: (v) => _set(() => _category = v!),
          ),
          NeuMenuField<OperatingSurface>(
            label: 'Operating surface',
            value: _surface,
            options: {
              for (final s in OperatingSurface.values)
                s: operatingSurfaceLabel(s),
            },
            onChanged: (v) => _set(() => _surface = v!),
          ),
          NeuTextField(
            label: 'Operator (optional)',
            controller: _operator,
            textCapitalization: TextCapitalization.words,
          ),
          NeuTextField(
            label: 'ICAO type (optional)',
            controller: _icaoType,
            hint: 'A320',
            mono: true,
            autocorrect: false,
            textCapitalization: TextCapitalization.characters,
          ),
        ],
      ),
  ];

  Widget _qualificationSection(String id) {
    final fields = _qualifications.putIfAbsent(
      id,
      () => _QualificationFields(null),
    );
    final authority = jurisdictionShortLabels[id] ?? id;
    final levels =
        fstdLevelsByJurisdiction[id] ??
        {for (final l in FstdQualificationLevel.values) l: fstdLevelLabel(l)};
    return EntrySection(
      label: '$authority qualification',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          EntryGrid(
            children: [
              NeuMenuField<Object>(
                label: 'Level',
                value: fields.answer,
                options: {
                  _QualificationFields._notSure: _QualificationFields._notSure,
                  ...levels,
                  _QualificationFields._notQualified:
                      _QualificationFields._notQualified,
                },
                onChanged: (v) => _set(() => fields.answer = v!),
              ),
              if (fields.qualified)
                NeuTextField(
                  label: 'Number on certificate',
                  controller: fields.number,
                  mono: true,
                  autocorrect: false,
                  enableSuggestions: false,
                  textCapitalization: TextCapitalization.characters,
                  onChanged: (_) => _set(() {}),
                ),
            ],
          ),
          // Newer certificates carry a signature and no level (CS-FSTD).
          if (id == _easa && fields.qualified && fields.level == null) ...[
            _gap,
            NeuTextField(
              label: 'Capability signature, if it has no level',
              controller: fields.capabilitySignature,
              mono: true,
              autocorrect: false,
              enableSuggestions: false,
              textCapitalization: TextCapitalization.characters,
              onChanged: (_) => _set(() {}),
            ),
          ],
          if (fields.answer == _QualificationFields._notSure) ...[
            const SizedBox(height: 10),
            EntryHint(
              'The session is saved, but cannot count for $authority currency '
              'until the level is known.',
            ),
          ],
        ],
      ),
    );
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
                for (final MapEntry(key: purpose, value: events)
                    in flightPurposes.entries)
                  // FCL.740.A(b)(1)(ii)(C) asks for flight time.
                  if (!events.contains(
                    AlternativeComplianceEvent.easaRefresherTraining,
                  ))
                    purpose: purpose,
              },
              onChanged: (v) => _set(() => _purpose = v),
            ),
            if (purposeHasExaminer(_purpose)) ...[
              _gap,
              EntrySegmentedChoice<AssessmentResult>(
                question: 'Result',
                options: const [
                  (AssessmentResult.passed, 'Pass'),
                  (AssessmentResult.partiallyPassed, 'Partial'),
                  (AssessmentResult.failed, 'Fail'),
                ],
                selected: _result,
                onChanged: (v) => _set(() => _result = v),
              ),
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
              label: 'Signed by the ${person.toLowerCase()}',
              subtitle: 'Never required to save',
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
    hasFaaLicence: _held.contains(_faa),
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
        if (_qualifications[_faa] case final device?
            when device.canBeApprovedForLandings) ...[
          _yesNo(
            'Has the FAA approved the device for take-offs and landings?',
            device.approvedForLandings,
            (v) => _set(() => device.approvedForLandings = v),
          ),
          _gap,
        ],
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
