import 'dart:async';
import 'dart:math' show max, min;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/repositories/aircraft_repository.dart';
import '../../domain/jurisdiction/jurisdiction_profile.dart';
import '../../domain/jurisdiction/jurisdiction_registry.dart';
import '../../domain/model/aerodrome_directory.dart';
import '../../domain/model/aircraft.dart';
import '../../domain/model/calendar_date.dart';
import '../../domain/model/flight.dart';
import '../../domain/model/flight_duration.dart';
import '../../domain/model/flight_question.dart';
import '../../domain/model/incomplete_flight.dart';
import '../../domain/model/pilot_capacity.dart';
import '../../domain/model/second_pilot.dart';
import '../../domain/model/special_operations.dart';
import '../../domain/model/utc_instant.dart';
import '../../domain/pilot_record/held_rating.dart';
import '../../domain/pilot_record/licence.dart';
import '../../domain/primitives/easa_aircraft_class.dart';
import '../../domain/primitives/default_primitives.dart';
import '../../domain/primitives/night_time_support.dart';
import '../../domain/projection/jurisdiction_projection.dart';
import '../../domain/projection/projection_result.dart';
import '../../domain/repository/flight_read_repository.dart';
import '../aerodromes/aerodrome_picker_screen.dart';
import '../aircraft/aircraft_edit_screen.dart';
import '../preferences/app_preferences.dart';
import '../providers/aerodrome_providers.dart';
import '../providers/aircraft_providers.dart';
import '../providers/flight_question_providers.dart';
import '../providers/flight_records_providers.dart';
import '../providers/jurisdiction_projection_providers.dart';
import '../providers/pilot_profile_providers.dart';
import '../providers/repository_providers.dart';
import '../simulator/simulator_session_screen.dart';
import '../theme/app_colors.dart';
import '../theme/app_typography.dart';
import '../widgets/neu_field.dart';
import '../widgets/save_once.dart';
import '../widgets/date_field.dart';
import '../widgets/date_format.dart';
import '../widgets/duration_text.dart';
import '../widgets/neu.dart';
import 'entry_form_types.dart';
import '../../data/repositories/simulator_repository.dart';
import '../../domain/model/fstd.dart';
import '../providers/simulator_session_providers.dart';
import 'fleet.dart';
import 'flight_diff.dart';
import 'flight_draft_mapper.dart';
import 'flight_edit_state_mapper.dart';
import 'missing_facts_label.dart';
import 'widgets/aircraft_section.dart';
import 'widgets/committed_edit_dialog.dart';
import 'widgets/conditions_section.dart';
import 'widgets/counters_section.dart';
import 'widgets/crew/crew_form_data.dart';
import 'widgets/crew/crew_section.dart';
import 'widgets/crew/crew_selection.dart';
import 'widgets/duration_field.dart';
import 'widgets/route_fields.dart';
import 'widgets/entry_footer.dart';
import 'widgets/entry_section_label.dart';
import 'widgets/entry_toggle_row.dart';
import 'widgets/entry_top_bar.dart';
import 'widgets/qualification_gap_banner.dart';
import 'widgets/remarks_section.dart';
import 'widgets/special_operations_fields.dart';
import 'widgets/times_section.dart';
import '../widgets/adaptive.dart';
import '../widgets/app_sheet.dart';
import '../site/site_page_body.dart';

/// The exit-confirmation dialog's three choices — see
/// `_NewFlightScreenState._confirmExit`.
enum _ExitAction { cancel, discard, save }

const _easa = 'eu.easa.part-fcl';
const _faa = 'us.faa.part61';

/// What a flight that was there before says about its second pilot, and what
/// that has to be read with. The aircraft is null where it was not a stored one.
typedef _RecordedSecondPilot = ({
  SecondPilotFacts facts,
  bool otherInCommand,
  bool? aircraftNeedsTwo,
});

/// #58/#129, direction 2a from the mockups (Flight Entry Form.dc.html): one
/// literal scroll, sections in the exact order docs/entry-form.md §1 lists
/// them, derivation strip pinned above the save controls. Every UI section
/// through §7 is built, and §9 (FSTD) is a different form entirely,
/// `SimulatorSessionScreen`; §8 (overrides) is not built — see the dartdoc on `flight_draft_mapper.dart` and
/// `conditions_section.dart` for exactly which pieces are stubbed and why.
///
/// #59: also the editor for an existing draft or committed flight, via
/// [NewFlightScreen.edit] — reopens this same wizard rather than a second,
/// parallel form. `flight_edit_state_mapper.dart` reconstructs the wizard's
/// own answers from the stored [Flight]; a flight whose crew arrangement
/// the wizard has no question for (a refused
/// countersignature, times spanning midnight) is refused before
/// this screen ever opens — see [FlightDetailScreen]'s Edit action.
class NewFlightScreen extends ConsumerStatefulWidget implements UsesFullWidth {
  const NewFlightScreen({super.key})
    : editingRecord = null,
      editingIsDraft = false,
      completing = null,
      duplicatingFrom = null,
      reverseRouteOnDuplicate = false;

  const NewFlightScreen.edit({
    super.key,
    required FlightRecord record,
    required bool isDraft,
  }) : editingRecord = record,
       editingIsDraft = isDraft,
       completing = null,
       duplicatingFrom = null,
       reverseRouteOnDuplicate = false;

  /// #65: a fresh, unremarkable new entry (same save flow as the plain
  /// constructor — [editingRecord] stays null) pre-filled with what a repeat
  /// of [record] would have in common with it — see
  /// [_prefillForDuplicating].
  const NewFlightScreen.duplicate({
    super.key,
    required FlightRecord record,
    this.reverseRouteOnDuplicate = false,
  }) : editingRecord = null,
       editingIsDraft = false,
       completing = null,
       duplicatingFrom = record;

  /// Fills in what an imported entry is missing. Saving turns it into an
  /// ordinary draft.
  const NewFlightScreen.complete({
    super.key,
    required IncompleteFlightRecord record,
  }) : editingRecord = null,
       editingIsDraft = false,
       completing = record,
       duplicatingFrom = null,
       reverseRouteOnDuplicate = false;

  /// Null when creating a fresh entry.
  final FlightRecord? editingRecord;
  final bool editingIsDraft;

  /// Null unless opened via [NewFlightScreen.complete].
  final IncompleteFlightRecord? completing;

  /// Null unless opened via [NewFlightScreen.duplicate].
  final FlightRecord? duplicatingFrom;
  final bool reverseRouteOnDuplicate;

  @override
  ConsumerState<NewFlightScreen> createState() => _NewFlightScreenState();
}

class _NewFlightScreenState extends ConsumerState<NewFlightScreen>
    with WidgetsBindingObserver, SaveOnce {
  /// See [_formBody].
  final _flightColumnKey = GlobalKey();
  final _conditionsColumnKey = GlobalKey();

  // ---- §1 Aircraft.
  final _registrationController = TextEditingController();
  final _fleetSearchController = TextEditingController();
  bool _fleetOpen = false;

  // ---- §1.2 Date & route.
  /// UTC, like the times below it, so a pilot west of Greenwich gets the right
  /// day in the evening.
  DateTime _date = _utcMidnight(utcToday());

  static DateTime _utcMidnight(CalendarDate date) =>
      DateTime.utc(date.year, date.month, date.day);

  CalendarDate get _calendarDate =>
      CalendarDate(_date.year, _date.month, _date.day);

  bool get _dateInFuture => _dateKnown && _calendarDate > utcToday();

  /// Runs [save], unless a date is unfinished or the flight's has not come yet.
  Future<void> _ifDateValid(Future<void> Function() save) async {
    // Completing an import names every fact still missing, the date included.
    final unfinished = !_dateKnown && widget.completing == null;
    final message = unfinished
        ? 'Enter the date of the flight to save.'
        : _dateInFuture
        ? '$futureDateMessage. Change it to save.'
        : _instructorCertExpiryUnfinished
        ? 'Finish or clear the certificate expiry date to save.'
        : null;
    if (message != null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
      return;
    }
    await saveOnce(save);
  }

  /// False while the date field does not hold a whole date, as in an entry
  /// imported without one: neither [_date]'s "today" nor the date being
  /// corrected may pass for the date of that flight.
  bool _dateKnown = true;

  /// The pilot's own answer. Null until they give one, when the toggle shows
  /// what is usual for the route: on when it lands somewhere else.
  bool? _prePlannedAnswer;
  final List<TextEditingController> _legControllers = [
    TextEditingController(),
    TextEditingController(),
  ];
  final List<FocusNode> _legFocusNodes = [FocusNode(), FocusNode()];

  final _overflownController = TextEditingController();

  // ---- §2 Times.
  TimeOfDay? _offBlocks;
  TimeOfDay? _onBlocks;
  TimeOfDay? _takeoff;
  TimeOfDay? _landing;
  TimeOfDay? _ownPower;

  /// For a flight logged without its block times.
  final _totalHoursController = TextEditingController();
  final _totalMinutesController = TextEditingController();

  /// Whether the pilot has said that this flight has no times, whatever their
  /// licences ask for.
  bool _totalAccepted = false;

  // ---- §4 Crew.
  CrewSelection? _crew;

  // 4A.
  bool? _soloEndorsementHeld;
  final _endorsingInstructorController = TextEditingController();

  // 4B.
  InstructorArrangement _arrangement =
      InstructorArrangement.receivingInstruction;
  final _instructorNameController = TextEditingController();
  final _instructorLicenceController = TextEditingController();
  CalendarDate? _instructorCertExpiry;
  bool _instructorCertExpiryUnfinished = false;
  String? _purpose;
  AssessmentResult? _result;

  /// Null until answered, for both: neither has a safe default.
  bool? _studentPilot;
  bool? _examinerInPilotSeat;
  InstructingRole _instructingRole = InstructingRole.instructor;
  final _ratingAffectedController = TextEditingController();
  bool _instructorSoleManipulator = true;
  final _instructorManipHoursController = TextEditingController();
  final _instructorManipMinutesController = TextEditingController();
  bool _instructorPassengers = false;

  // 4C.
  CommandChoice _command = CommandChoice.me;
  FlyingChoice _flying = FlyingChoice.me;
  final _otherPilotNameController = TextEditingController();
  final _otherPilotLicenceController = TextEditingController();
  final _otherManipHoursController = TextEditingController();
  final _otherManipMinutesController = TextEditingController();

  /// Null until the pilot answers. See [_secondPilotAnswer].
  SecondPilot? _secondPilot;

  /// See [_recordedSecondPilot].
  _RecordedSecondPilot? _secondPilotAsRecorded;
  bool _otherWasSafetyPilot = false;
  bool _picusClaimed = false;
  bool _picInterventionNotRequired = false;
  bool _otherPilotPassengers = false;

  // FAA only. Null until answered.
  bool? _ratedForAircraft;
  bool _givenByFaaExaminer = false;
  final _safetyPilotHoursController = TextEditingController();
  final _safetyPilotMinutesController = TextEditingController();

  // Countersignature (§4B/§4C, shown from the remarks section).
  SignChoice _sign = SignChoice.defer;
  DateTime? _signedAt;

  // ---- §5 Take-offs and landings.
  int _takeoffsDay = 0;
  int _takeoffsNight = 0;
  int _landingsDay = 0;
  int _landingsNight = 0;
  int _touchAndGoDay = 0;
  int _touchAndGoNight = 0;

  /// False for an entry that never said which landings were full stops, until
  /// the pilot confirms them. [_asksLandingTypes] keeps the question on screen
  /// once answered.
  bool _landingTypesConfirmed = true;
  bool _asksLandingTypes = false;
  NightWindowAnswer? _nightWindow;
  int? _routeSectors;

  /// Water take-offs and landings are only read from here for
  /// [SurfaceAnswer.both]; otherwise they follow the counts above.
  SpecialOperations _special = const SpecialOperations();
  SurfaceAnswer? _surface;

  /// What the entry had when it was opened, see [SpecialOperationsQuestions].
  SpecialOperations _recordedSpecial = const SpecialOperations();
  int _windowTakeoffs = 0;
  int _windowLandings = 0;

  /// `§61.51(j)`, carried over from a flight saved when the form still asked.
  /// It is now asked once, on the aircraft.
  AirworthinessBasis? _airworthinessBasis;
  String? _airworthinessRegistration;

  // ---- §6 Conditions.
  final _nightHoursController = TextEditingController();
  final _nightMinutesController = TextEditingController();
  bool _ifrFlightPlanFiled = false;
  final _ifrHoursController = TextEditingController();
  final _ifrMinutesController = TextEditingController();
  final _actualInstHoursController = TextEditingController();
  final _actualInstMinutesController = TextEditingController();
  final _simInstHoursController = TextEditingController();
  final _simInstMinutesController = TextEditingController();
  final List<Approach> _approaches = [];
  final List<TextEditingController> _approachIcaoControllers = [];
  final List<TextEditingController> _approachRunwayControllers = [];
  int _holdingProceduresCount = 0;
  bool _trackingPerformed = false;

  // ---- §7 Remarks.
  final _remarksController = TextEditingController();

  /// What this entry answered before it was opened, whatever the pilot's
  /// licences ask for: what a flight says is never hidden.
  late final Set<FlightQuestion> _answeredBefore;

  /// The questions to ask about this flight.
  Set<FlightQuestion> get _questions => {
    ...ref.read(flightQuestionsProvider).value ?? FlightQuestion.values,
    ..._answeredBefore,
    // Instrument time is likely here, and nobody can say afterwards how much.
    if (_ifrFlightPlanFiled ||
        (_ifrTime?.inMinutes ?? 0) > 0 ||
        purposeIsInstrument(_purpose))
      FlightQuestion.instrumentTime,
  };

  /// Whether to explain the FAA's side of things.
  bool get _flysUnderFaa =>
      _licences.isEmpty || _licences.any((l) => l.jurisdictionId == _faa);

  List<Licence> get _licences =>
      ref.read(licencesProvider).value ?? const <Licence>[];

  /// Whether the pilot holds no licence yet, only one in training. Never for an
  /// entry already saved: that was flown before today's answer.
  bool get _onlyInTraining =>
      widget.editingRecord == null &&
      _licences.isNotEmpty &&
      _licences.every((licence) => !licence.held);

  /// A pilot without a licence flies as a student and is rated for nothing,
  /// unless they say otherwise.
  bool? get _asStudent => _studentPilot ?? (_onlyInTraining ? true : null);
  bool? get _rated => _ratedForAircraft ?? (_onlyInTraining ? false : null);

  // ---- Jurisdiction projections, loaded once from assets/jurisdictions/.
  Map<String, JurisdictionProjection> _projections = const {};

  /// The form's field values right after prefill (or, for a fresh entry,
  /// right at open) — what [_changedFieldCount] diffs the live form
  /// against to decide whether leaving needs confirming. See
  /// [_formSnapshot]'s own dartdoc for exactly what's tracked.
  late final List<Object?> _initialSnapshot;
  late final Map<String, List<Object?>> _initialFlightOnlyFields;

  /// What the form made of [NewFlightScreen.editingRecord] when it opened. See
  /// [preserveWizardBlindSpots].
  Flight? _untouchedFlight;

  /// #58: id of the draft this session's own [_autosaveIfPossible] has
  /// written, for a *new* entry only (`widget.editingRecord == null`) — set
  /// on the first background-triggered autosave, then reused so a second
  /// backgrounding updates the same row rather than creating a duplicate
  /// draft. An explicit "Save" tap also reuses it for the same
  /// reason; an explicit discard deletes it, since the pilot asked for
  /// none of this to be kept.
  String? _autosaveDraftId;

  /// The crew answers as prefilled, so [_keptImport] can tell whether the
  /// pilot changed any.
  late final List<Object?> _initialCrewSnapshot;

  @override
  void initState() {
    super.initState();
    // #58: "draft state preserved if the app is backgrounded mid-entry" —
    // `didChangeAppLifecycleState` below autosaves on `paused`, the
    // documented Flutter hook for "the OS might kill this process next."
    WidgetsBinding.instance.addObserver(this);
    // Every text field below feeds either the draft `Flight` (the
    // derivation strip, `flight_draft_mapper.dart`) or a conditionally-
    // rendered field elsewhere on the screen (aircraft resolution, the
    // safety-pilot toggle gated on simulated instrument time, the remarks-
    // required note). All of those are read via getters at *build* time —
    // a `TextEditingController` changing does not, on its own, rebuild the
    // ancestor `State` that reads it, so every one of these needs a
    // listener that requests a rebuild. Leg and approach-field controllers
    // are the exception: their callers already `setState` explicitly
    // (`_addStop`/`_removeStop`, the `onApproach*Changed` callbacks), so
    // adding a listener there would only double the rebuild, not fix
    // anything.
    for (final c in [
      _registrationController,
      _fleetSearchController,
      _endorsingInstructorController,
      _instructorNameController,
      _instructorLicenceController,
      _ratingAffectedController,
      _instructorManipHoursController,
      _instructorManipMinutesController,
      _otherPilotNameController,
      _otherPilotLicenceController,
      _otherManipHoursController,
      _otherManipMinutesController,
      _overflownController,
      _totalHoursController,
      _totalMinutesController,
      _safetyPilotHoursController,
      _safetyPilotMinutesController,
      _nightHoursController,
      _nightMinutesController,
      _ifrHoursController,
      _ifrMinutesController,
      _actualInstHoursController,
      _actualInstMinutesController,
      _simInstHoursController,
      _simInstMinutesController,
      _remarksController,
    ]) {
      c.addListener(_rebuild);
    }
    _prefillForEditing();
    _prefillForDuplicating();
    final completing = widget.completing;
    if (completing != null) {
      _registrationController.text = completing.flight.aircraftRegistration;
      _applyFormState(incompleteFormState(completing.flight));
    }
    _initialCrewSnapshot = _crewSnapshot();
    _answeredBefore = _answeredNow();
    _loadJurisdictions();
    // Captured last — after prefill, so pre-filled edit/duplicate data is
    // the "starting point" the exit-confirmation diffs against, never
    // itself counted as a change the pilot made.
    _initialSnapshot = _formSnapshot();
    _initialFlightOnlyFields = _flightOnlyFields();
    if (widget.editingRecord != null) _untouchedFlight = _draftFlight;
  }

  /// The questions that have an answer other than "no" or "none".
  Set<FlightQuestion> _answeredNow() => {
    if (_prePlannedAnswer ?? false) FlightQuestion.prePlannedRoute,
    if (_ifrFlightPlanFiled || _ifrTime != null) FlightQuestion.ifr,
    if (_ratedForAircraft != null) FlightQuestion.ratedForAircraft,
    if (_durationOf(
          _safetyPilotHoursController,
          _safetyPilotMinutesController,
        ).inMinutes >
        0)
      FlightQuestion.safetyPilotTime,
    if (_overflownController.text.isNotEmpty) FlightQuestion.overflownPoints,
    if (_ownPower != null) FlightQuestion.ownPower,
    if (_nightWindow != null) FlightQuestion.nightCurrencyWindow,
    if (_durationOf(
              _actualInstHoursController,
              _actualInstMinutesController,
            ).inMinutes >
            0 ||
        _simulatedInstrumentPresent)
      FlightQuestion.instrumentTime,
    if (_approaches.isNotEmpty ||
        _holdingProceduresCount > 0 ||
        _trackingPerformed)
      FlightQuestion.instrumentProcedures,
  };

  /// What to store as never asked: the questions the form does not show.
  ///
  /// Of an entry that was there before, only those nobody answered back then
  /// either. An imported one was asked what its file has a column for.
  Set<FlightQuestion> _notAsked(CrewSelection crew) {
    final shown = _questions;
    final edited = widget.editingRecord?.flight;
    final imported = widget.completing?.flight;
    return {
      for (final question in FlightQuestion.values)
        if (!shown.contains(question) &&
            switch (question) {
              FlightQuestion.blockTimes => _recordedTotal != null,
              // Worked out instead while no licence is held.
              FlightQuestion.ratedForAircraft =>
                _rated == null &&
                    crew != CrewSelection.justMe &&
                    crew != CrewSelection.withPassengers,
              FlightQuestion.safetyPilotTime =>
                crew == CrewSelection.withOtherPilot &&
                    _flying != FlyingChoice.me,
              _ => true,
            } &&
            (edited == null || edited.notAsked.contains(question)) &&
            (imported == null ||
                switch (question) {
                  FlightQuestion.prePlannedRoute =>
                    imported.prePlannedNavigation == null,
                  FlightQuestion.instrumentTime ||
                  FlightQuestion.instrumentProcedures => false,
                  _ => true,
                }))
          question,
    };
  }

  /// #59: reconstructs the wizard's own answers from [NewFlightScreen
  /// .editingRecord] — see `flight_edit_state_mapper.dart`'s dartdoc for
  /// why this can't cover every stored [Flight]. [FlightDetailScreen]'s
  /// Edit action already refuses to open this screen for a shape this
  /// can't represent; the post-frame pop here is only a defensive second
  /// check, not the primary guard.
  void _prefillForEditing() {
    final record = widget.editingRecord;
    if (record == null) return;

    final resolution = resolveEditFormState(record.flight, record.aircraft);
    if (resolution is! EditFormSupported) {
      final reason = (resolution as EditFormUnsupported).reason;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        Navigator.of(context).pop();
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(reason.message)));
      });
      return;
    }

    _registrationController.text = record.aircraft.registration;
    _applyFormState(resolution.state);
    _airworthinessRegistration = record.aircraft.registration;
  }

  void _applyFormState(EditFormState state) {
    final date = state.date;
    _dateKnown = date != null;
    if (date != null) {
      _date = DateTime.utc(date.year, date.month, date.day);
    }

    for (var i = 0; i < state.route.length; i++) {
      if (i < _legControllers.length) {
        _legControllers[i].text = state.route[i];
      } else {
        _legControllers.add(TextEditingController(text: state.route[i]));
        _legFocusNodes.add(FocusNode());
      }
    }

    _offBlocks = _timeOfDay(state.offBlocks);
    _onBlocks = _timeOfDay(state.onBlocks);
    _takeoff = _timeOfDay(state.takeoff);
    _landing = _timeOfDay(state.landing);
    _ownPower = _timeOfDay(state.ownPowerMovement);
    _totalAccepted = state.recordedTotal != null;
    _fillDuration(
      state.recordedTotal,
      _totalHoursController,
      _totalMinutesController,
    );
    _overflownController.text = state.overflownPoints.join(' ');

    _crew = state.crew;
    _arrangement = state.arrangement;
    _instructorNameController.text = state.instructorName;
    _instructorLicenceController.text = state.instructorLicence;
    final expiry = state.instructorCredentialExpiry;
    _instructorCertExpiry = expiry == null
        ? null
        : CalendarDate(expiry.year, expiry.month, expiry.day);
    _purpose = state.purpose;
    _result = state.assessmentResult;
    _ratingAffectedController.text = state.assessedRating;
    _studentPilot = state.studentPilot;
    _soloEndorsementHeld = state.soloEndorsementHeld;
    _endorsingInstructorController.text = state.endorsingInstructorName;
    _instructingRole = state.instructingRole;
    _examinerInPilotSeat = state.examinerInPilotSeat;
    _prePlannedAnswer = state.prePlannedNavigation;
    _instructorSoleManipulator = state.instructorSoleManipulator;
    _fillDuration(
      state.instructorManipulationTime,
      _instructorManipHoursController,
      _instructorManipMinutesController,
    );
    _instructorPassengers = state.instructorPassengers;

    _command = state.command;
    _flying = state.flying;
    _otherPilotNameController.text = state.otherPilotName;
    _otherPilotLicenceController.text = state.otherPilotLicence;
    _applySecondPilot(state);
    _picusClaimed = state.picusClaimed;
    _picInterventionNotRequired = state.picInterventionNotRequired;
    _fillDuration(
      state.otherManipulationTime,
      _otherManipHoursController,
      _otherManipMinutesController,
    );
    _otherPilotPassengers = state.otherPilotPassengers;
    _ratedForAircraft = state.ratedForAircraft;
    _givenByFaaExaminer = state.givenByFaaExaminer;
    _fillDuration(
      state.safetyPilotTime,
      _safetyPilotHoursController,
      _safetyPilotMinutesController,
    );

    _sign = state.sign;
    _signedAt = state.signedAt?.asUtcDateTime;

    _ifrFlightPlanFiled = state.ifrFlightPlanFiled;
    // Not [_fillDuration], which leaves a recorded zero looking unanswered.
    _fillOptionalDuration(
      state.recordedNight,
      _nightHoursController,
      _nightMinutesController,
    );
    _fillOptionalDuration(
      state.ifrTime,
      _ifrHoursController,
      _ifrMinutesController,
    );
    _fillDuration(
      state.actualInstrumentTime,
      _actualInstHoursController,
      _actualInstMinutesController,
    );
    _fillDuration(
      state.simulatedInstrumentTime,
      _simInstHoursController,
      _simInstMinutesController,
    );
    _approaches.addAll(state.approaches);
    for (final approach in state.approaches) {
      _approachIcaoControllers.add(
        TextEditingController(text: approach.aerodromeIcao),
      );
      _approachRunwayControllers.add(
        TextEditingController(text: approach.runway),
      );
    }
    _holdingProceduresCount = state.holdingProceduresCount;
    _trackingPerformed = state.trackingPerformed;

    _takeoffsDay = state.takeoffsDay;
    _takeoffsNight = state.takeoffsNight;
    _landingsDay = state.landingsDay;
    _landingsNight = state.landingsNight;
    _touchAndGoDay = state.touchAndGoDay;
    _touchAndGoNight = state.touchAndGoNight;
    _applyLandingTypes(state);
    _applyNightWindow(state);
    _routeSectors = state.routeSectors;
    _special = _recordedSpecial = state.special;
    _surface = _surfaceOf(state.special);
    _airworthinessBasis = state.airworthinessBasis;

    _remarksController.text = state.remarks;
  }

  /// #65: "quick entry" — carries aircraft, route, crew arrangement
  /// (capacity), take-off and landing counts and the IFR flight plan answer
  /// over from [NewFlightScreen.duplicatingFrom], all of which a regular trip
  /// repeats and all of which are on screen to correct. Date, times,
  /// instrument time, approaches and remarks stay at this screen's normal
  /// new-entry defaults rather than being copied, since those describe the
  /// *specific occurrence* being duplicated away from, not the repeat
  /// flight about to be logged. Refuses the same way [_prefillForEditing]
  /// does for a crew arrangement the wizard has no question for — the same
  /// underlying limitation applies either direction.
  void _prefillForDuplicating() {
    final record = widget.duplicatingFrom;
    if (record == null) return;

    final resolution = resolveEditFormState(record.flight, record.aircraft);
    if (resolution is! EditFormSupported) {
      final reason = (resolution as EditFormUnsupported).reason;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        Navigator.of(context).pop();
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(reason.message)));
      });
      return;
    }

    final state = resolution.state;
    _registrationController.text = record.aircraft.registration;

    final route = widget.reverseRouteOnDuplicate
        ? state.route.reversed.toList()
        : state.route;
    for (var i = 0; i < route.length; i++) {
      if (i < _legControllers.length) {
        _legControllers[i].text = route[i];
      } else {
        _legControllers.add(TextEditingController(text: route[i]));
        _legFocusNodes.add(FocusNode());
      }
    }

    _crew = state.crew;
    _arrangement = state.arrangement;
    _instructorNameController.text = state.instructorName;
    _instructorLicenceController.text = state.instructorLicence;
    _instructorCertExpiry = state.instructorCredentialExpiry == null
        ? null
        : CalendarDate(
            state.instructorCredentialExpiry!.year,
            state.instructorCredentialExpiry!.month,
            state.instructorCredentialExpiry!.day,
          );
    // Not the purpose, result or rating: a test or check happened once.
    _studentPilot = state.studentPilot;
    // The endorsement has an end date, so each flight is asked about.
    _endorsingInstructorController.text = state.endorsingInstructorName;
    _instructingRole = state.instructingRole;
    _examinerInPilotSeat = state.examinerInPilotSeat;
    _instructorSoleManipulator = state.instructorSoleManipulator;
    _instructorPassengers = state.instructorPassengers;

    _command = state.command;
    _flying = state.flying;
    _otherPilotNameController.text = state.otherPilotName;
    _otherPilotLicenceController.text = state.otherPilotLicence;
    _applySecondPilot(state);
    _picusClaimed = state.picusClaimed;
    _picInterventionNotRequired = state.picInterventionNotRequired;
    _otherPilotPassengers = state.otherPilotPassengers;

    _ifrFlightPlanFiled = state.ifrFlightPlanFiled;
    _takeoffsDay = state.takeoffsDay;
    _takeoffsNight = state.takeoffsNight;
    _landingsDay = state.landingsDay;
    _landingsNight = state.landingsNight;
    _touchAndGoDay = state.touchAndGoDay;
    _touchAndGoNight = state.touchAndGoNight;
    // Copied counts nobody confirmed stay that way. The night window is asked
    // again, because the repeat is flown at another time.
    _applyLandingTypes(state);
    // As the counts they are part of. Tows and mountain landings are not
    // copied: those would be claimed for a flight not yet made.
    _special = SpecialOperations(
      launchMethod: state.special.launchMethod,
      waterTakeoffs: state.special.waterTakeoffs,
      waterLandings: state.special.waterLandings,
    );
    _surface = _surfaceOf(_special);
    _overflownController.text = state.overflownPoints.join(' ');
    _ratedForAircraft = state.ratedForAircraft;
    _copyAirworthiness(record);
  }

  void _applyLandingTypes(EditFormState state) {
    _landingTypesConfirmed = state.landingTypesRecorded;
    _asksLandingTypes = !state.landingTypesRecorded;
  }

  void _applyNightWindow(EditFormState state) {
    final takeoffs = state.nightCurrencyTakeoffs;
    final landings = state.nightCurrencyLandings;
    if (takeoffs == null || landings == null) return;
    _windowTakeoffs = takeoffs;
    _windowLandings = landings;
    _nightWindow = takeoffs == 0 && landings == 0
        ? NightWindowAnswer.none
        : takeoffs == _takeoffsNight &&
              landings == _landingsNight - _touchAndGoNight
        ? NightWindowAnswer.all
        : NightWindowAnswer.some;
  }

  /// The two counts [_nightWindow] stands for, or null until it is answered.
  (int takeoffs, int landings)? get _nightCurrencyCounts {
    final fullStops = _landingsNight - _touchAndGoNight;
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

  int get _takeoffs => _takeoffsDay + _takeoffsNight;
  int get _landings => _landingsDay + _landingsNight;

  SurfaceAnswer? _surfaceOf(SpecialOperations special) {
    final (takeoffs, landings) = (special.waterTakeoffs, special.waterLandings);
    if (takeoffs == null || landings == null) return null;
    if (takeoffs + landings == 0) return SurfaceAnswer.land;
    return takeoffs == _takeoffs && landings == _landings
        ? SurfaceAnswer.water
        : SurfaceAnswer.both;
  }

  SpecialOperationsQuestions get _specialQuestions =>
      SpecialOperationsQuestions(
        aircraft: _knownAircraft,
        ratings: ref.read(heldRatingsProvider).value ?? const [],
        recorded: _recordedSpecial,
      );

  /// [_special] as it is saved: without what the chosen aircraft rules out,
  /// and with counts no higher than the ones they are part of.
  SpecialOperations get _savedSpecial {
    final asks = _specialQuestions;
    final surface = _takeoffs + _landings > 0 ? _surface : null;
    int? onWater(int? recorded, int? counted, int total) => !asks.water
        // Water landings recorded for one aircraft say nothing of another.
        ? (_aircraftChanged ? null : recorded)
        : switch (surface) {
            null => null,
            SurfaceAnswer.land => 0,
            SurfaceAnswer.water => total,
            SurfaceAnswer.both => min(counted ?? 0, total),
          };
    final mountain = asks.mountainLandings ? _special.mountainLandings : null;
    return SpecialOperations(
      sailplaneTows: asks.sailplaneTows ? _special.sailplaneTows : null,
      bannerTows: asks.bannerTows ? _special.bannerTows : null,
      simulatedTows: asks.faaTows ? _special.simulatedTows : null,
      qualifiedTowPilotAboard: asks.faaTows
          ? _special.qualifiedTowPilotAboard
          : null,
      launchMethod: asks.launchMethod ? _special.launchMethod : null,
      mountainLandings: mountain == null ? null : min(mountain, _landings),
      waterTakeoffs: onWater(
        _recordedSpecial.waterTakeoffs,
        _special.waterTakeoffs,
        _takeoffs,
      ),
      waterLandings: onWater(
        _recordedSpecial.waterLandings,
        _special.waterLandings,
        _landings,
      ),
    );
  }

  /// How many route sectors the entry could hold, or null when they do not
  /// matter: [held] has no EASA licence, or the aircraft's rating is not
  /// revalidated by them.
  int? _maxRouteSectors(List<String> held) {
    final aircraft = _knownAircraft;
    if (!held.contains(_easa) ||
        aircraft == null ||
        !easaCountsRouteSectors(aircraft)) {
      return null;
    }
    return max(max(1, _route.length - 1), _routeSectors ?? 0);
  }

  /// [_ownPower] as an instant, or null when it is blank or cannot be right.
  UtcInstant? _ownPowerWithin(UtcInstant off, UtcInstant on) {
    var own = _utcOf(_ownPower);
    if (own == null) return null;
    if (own < off) own = own.add(const Duration(days: 1));
    return own > off && own < on ? own : null;
  }

  bool get _ownPowerOutsideBlocks {
    final off = _utcOf(_offBlocks);
    var on = _utcOf(_onBlocks);
    if (_ownPower == null || off == null || on == null) return false;
    if (on < off) on = on.add(const Duration(days: 1));
    return _ownPower != _offBlocks && _ownPowerWithin(off, on) == null;
  }

  TimeOfDay? _timeOfDay(DateTimeComponents? components) => components == null
      ? null
      : TimeOfDay(hour: components.$1, minute: components.$2);

  /// Leaves both controllers blank (matching `_durationOf`'s own
  /// `int.tryParse(...) ?? 0` convention for "not entered") when [duration]
  /// is null or zero, rather than writing a literal "0".
  void _fillDuration(
    FlightDuration? duration,
    TextEditingController hours,
    TextEditingController minutes,
  ) {
    if (duration == null || duration.inMinutes == 0) return;
    hours.text = '${duration.inMinutes ~/ 60}';
    minutes.text = '${duration.inMinutes % 60}';
  }

  /// Like [_fillDuration], for a figure where a recorded zero differs from a
  /// blank.
  void _fillOptionalDuration(
    FlightDuration? duration,
    TextEditingController hours,
    TextEditingController minutes,
  ) {
    if (duration == null) return;
    hours.text = '${duration.inMinutes ~/ 60}';
    minutes.text = '${duration.inMinutes % 60}';
  }

  void _rebuild() {
    if (mounted) setState(() {});
  }

  /// Every field the pilot can actually edit on this screen, in a fixed
  /// order — compared position-by-position against [_initialSnapshot] to
  /// decide how many have changed. Deliberately flat rather than nested
  /// per-section: "2 or more changes" reads naturally as "2 or more edited
  /// fields," not "2 or more sections touched" (typing a registration and
  /// picking a date already counts, without needing a third).
  List<Object?> _formSnapshot() => [
    _registrationController.text,
    _date,
    _dateKnown,
    [for (final c in _legControllers) c.text],
    _offBlocks,
    _onBlocks,
    _takeoff,
    _landing,
    _ownPower,
    _totalHoursController.text,
    _totalMinutesController.text,
    _overflownController.text,
    ..._crewSnapshot(),
    _sign,
    _signedAt,
    _takeoffsDay,
    _takeoffsNight,
    _landingsDay,
    _landingsNight,
    _touchAndGoDay,
    _touchAndGoNight,
    _landingTypesConfirmed,
    _nightWindow,
    _windowTakeoffs,
    _windowLandings,
    _routeSectors,
    _special,
    _surface,
    _prePlannedAnswer,
    _nightHoursController.text,
    _nightMinutesController.text,
    _ifrFlightPlanFiled,
    _ifrHoursController.text,
    _ifrMinutesController.text,
    _actualInstHoursController.text,
    _actualInstMinutesController.text,
    _simInstHoursController.text,
    _simInstMinutesController.text,
    [for (final a in _approaches) (a.type, a.count, a.flownOnInstruments)],
    [for (final c in _approachIcaoControllers) c.text],
    [for (final c in _approachRunwayControllers) c.text],
    _holdingProceduresCount,
    _trackingPerformed,
    _remarksController.text,
  ];

  /// The part of [_formSnapshot] that decides the pilot's capacity.
  List<Object?> _crewSnapshot() => [
    _crew,
    _soloEndorsementHeld,
    _endorsingInstructorController.text,
    _arrangement,
    _instructorNameController.text,
    _instructorLicenceController.text,
    _instructorCertExpiry,
    _purpose,
    _result,
    _ratingAffectedController.text,
    _studentPilot,
    _instructingRole,
    _examinerInPilotSeat,
    _instructorSoleManipulator,
    _instructorManipHoursController.text,
    _instructorManipMinutesController.text,
    _instructorPassengers,
    _command,
    _flying,
    _otherPilotNameController.text,
    _otherPilotLicenceController.text,
    _otherManipHoursController.text,
    _otherManipMinutesController.text,
    _secondPilot,
    _otherWasSafetyPilot,
    _picusClaimed,
    _picInterventionNotRequired,
    _otherPilotPassengers,
    _ratedForAircraft,
    _givenByFaaExaminer,
    _safetyPilotHoursController.text,
    _safetyPilotMinutesController.text,
  ];

  /// Structural equality for [_formSnapshot]'s entries — plain `==` alone
  /// would fail for every list in there (`_legControllers.map(...).toList()`
  /// is a fresh `List` instance each call, and Dart's `List` doesn't
  /// override `==`), even when its actual contents are unchanged.
  bool _snapshotValueEquals(Object? a, Object? b) {
    if (a is List && b is List) {
      if (a.length != b.length) return false;
      for (var i = 0; i < a.length; i++) {
        if (!_snapshotValueEquals(a[i], b[i])) return false;
      }
      return true;
    }
    return a == b;
  }

  /// How many of [_formSnapshot]'s fields differ from [_initialSnapshot] —
  /// the exit-confirmation's own "2 or more changes" threshold.
  int _changedFieldCount() {
    final current = _formSnapshot();
    var changed = 0;
    for (var i = 0; i < current.length; i++) {
      if (!_snapshotValueEquals(current[i], _initialSnapshot[i])) changed++;
    }
    return changed;
  }

  /// What the saved, copied or imported flight says, unless it was flown in an
  /// aircraft that differs from the one chosen now in how many pilots it needs.
  _RecordedSecondPilot? get _recordedSecondPilot {
    final recorded = _secondPilotAsRecorded;
    final needsTwo = recorded?.aircraftNeedsTwo;
    final chosen = _knownAircraft?.requiresMultiCrew;
    return needsTwo == null || chosen == null || needsTwo == chosen
        ? recorded
        : null;
  }

  /// The pilot's answer, or the one the aircraft gives. Worked out rather than
  /// filled in, so that it follows the aircraft however that was chosen.
  SecondPilot? get _secondPilotAnswer {
    if (_secondPilot != null) return _secondPilot;
    final aircraft = _effectiveAircraft;
    if (_recordedSecondPilot case final recorded?) {
      // What the aircraft usually is says nothing about a saved flight.
      return secondPilotIn(
        recorded.facts,
        otherInCommand: recorded.otherInCommand,
        aircraftNeedsTwo: aircraft.requiresMultiCrew,
      );
    }
    return aircraft.requiresMultiCrew
        ? SecondPilot.byAircraft
        : aircraft.usuallyTwoPilots
        ? SecondPilot.byRules
        : null;
  }

  SecondPilotFacts get _secondPilotFacts {
    final recorded =
        _recordedSecondPilot?.facts ??
        (multiPilot: false, requiredByRule: false, role: null);
    // Asked about another pilot only.
    if (_crew != CrewSelection.withOtherPilot) return recorded;
    final answer = _secondPilotAnswer;
    final facts = answer == null
        ? recorded
        : secondPilotFacts(
            answer,
            otherInCommand: _command == CommandChoice.otherPilot,
          );
    return (
      multiPilot: facts.multiPilot,
      requiredByRule: facts.requiredByRule,
      role: _otherWasSafetyPilot ? OtherPilotRole.safetyPilot : facts.role,
    );
  }

  void _applySecondPilot(EditFormState state) {
    final facts = state.secondPilot;
    _otherWasSafetyPilot = facts.role == OtherPilotRole.safetyPilot;
    final saysSomething =
        facts.multiPilot || facts.requiredByRule || facts.role != null;
    // A flight that says nothing and is not saved yet leaves it to the aircraft.
    if (!saysSomething && widget.editingRecord == null) return;
    _secondPilotAsRecorded = (
      facts: (
        multiPilot: facts.multiPilot,
        requiredByRule: facts.requiredByRule,
        role: _otherWasSafetyPilot ? null : facts.role,
      ),
      otherInCommand: state.command == CommandChoice.otherPilot,
      aircraftNeedsTwo: (widget.editingRecord ?? widget.duplicatingFrom)
          ?.aircraft
          .requiresMultiCrew,
    );
  }

  /// What only a flight records, by the name the pilot would give it. Anything
  /// else typed here goes with them into a simulator session.
  Map<String, List<Object?>> _flightOnlyFields() => {
    'route': [
      [for (final c in _legControllers) c.text],
      _overflownController.text,
      _prePlannedAnswer,
    ],
    'times': [
      _offBlocks,
      _onBlocks,
      _takeoff,
      _landing,
      _ownPower,
      _totalHoursController.text,
      _totalMinutesController.text,
      _nightHoursController.text,
      _nightMinutesController.text,
      _ifrFlightPlanFiled,
      _ifrHoursController.text,
      _ifrMinutesController.text,
      _actualInstHoursController.text,
      _actualInstMinutesController.text,
      _simInstHoursController.text,
      _simInstMinutesController.text,
    ],
    'crew details': [
      _soloEndorsementHeld,
      _endorsingInstructorController.text,
      _arrangement,
      _studentPilot,
      _instructingRole,
      _examinerInPilotSeat,
      _instructorSoleManipulator,
      _instructorManipHoursController.text,
      _instructorManipMinutesController.text,
      _instructorPassengers,
      _command,
      _flying,
      _otherPilotLicenceController.text,
      _otherManipHoursController.text,
      _otherManipMinutesController.text,
      _secondPilot,
      _otherWasSafetyPilot,
      _picusClaimed,
      _picInterventionNotRequired,
      _otherPilotPassengers,
      _ratedForAircraft,
      _givenByFaaExaminer,
      _safetyPilotHoursController.text,
      _safetyPilotMinutesController.text,
      _sign,
    ],
    'landing currency answers': [
      _nightWindow,
      _windowTakeoffs,
      _windowLandings,
      _routeSectors,
      _surface,
    ],
    'tows and mountain landings': [_special],
  };

  /// A simulator cannot fly, so choosing one turns the entry into a session.
  /// Opened over this form rather than in its place: closing the session
  /// brings the flight back as it was.
  Future<void> _pickSimulator(Fstd device) async {
    setState(() {
      _fleetOpen = false;
      _fleetSearchController.clear();
    });
    final lost = [
      for (final MapEntry(key: name, value: now) in _flightOnlyFields().entries)
        if (!_snapshotValueEquals(now, _initialFlightOnlyFields[name])) name,
    ];
    if (lost.isNotEmpty) {
      final go = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Switch to a simulator session?'),
          content: Text(
            'A session does not record these, so what you entered will be '
            'lost once you save it: ${lost.join(', ')}. The rest carries over.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Keep the flight'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Switch'),
            ),
          ],
        ),
      );
      if (go != true || !mounted) return;
    }
    final supervised = _crew == CrewSelection.withInstructor;
    final saved = await Navigator.of(context).push<bool>(
      AppPageRoute(
        builder: (_) => SimulatorSessionScreen(
          start: SimulatorSessionStart(
            device: device,
            date: _dateKnown ? _calendarDate : null,
            takeoffsDay: _takeoffsDay,
            takeoffsNight: _takeoffsNight,
            landingsDay: _landingsDay,
            landingsNight: _landingsNight,
            touchAndGoDay: _touchAndGoDay,
            touchAndGoNight: _touchAndGoNight,
            approaches: [
              for (final (i, approach) in _approaches.indexed)
                approach.copyWith(
                  aerodromeIcao: _approachIcaoControllers[i].text,
                  runway: _approachRunwayControllers[i].text,
                ),
            ],
            holds: _holdingProceduresCount,
            tracking: _trackingPerformed,
            supervised: supervised,
            supervisorName: _instructorNameController.text,
            supervisorNumber: _instructorLicenceController.text,
            supervisorExpiry: _instructorCertExpiry,
            purpose: _purpose,
            result: _result,
            ratingTested: _ratingAffectedController.text,
            otherPilotName: _otherPilotNameController.text,
            remarks: _remarksController.text,
          ),
        ),
      ),
    );
    if (saved != true || !mounted) return;
    // Or the flight this no longer is would stay behind as a draft.
    if (_autosaveDraftId case final id?) {
      _autosaveDraftId = null;
      await ref.read(flightRepositoryProvider).deleteDraft(id);
      if (!mounted) return;
    }
    Navigator.of(context).pop();
  }

  bool get _isEditingCommitted =>
      widget.editingRecord != null && !widget.editingIsDraft;

  /// Whatever this screen's own primary "save without the full committed-
  /// edit diff dialog" action is — reused as-is for the exit-confirmation's
  /// middle button rather than inventing a second save path. There is no
  /// draft-shaped save for a committed edit (CLAUDE.md rule 4: committed
  /// entries are never silently rewritten), so that one case falls through
  /// to the same diff/reason flow the footer's own "Save" already uses.
  Future<void> _saveFromExitConfirmation() {
    if (widget.completing != null) return _ifDateValid(_saveCompleted);
    if (widget.editingRecord == null) return _ifDateValid(_saveNewFlight);
    if (_isEditingCommitted) return _ifDateValid(_saveEditedCommitted);
    return _ifDateValid(_saveEditedDraft);
  }

  String get _exitConfirmationSaveLabel =>
      _isEditingCommitted ? 'Save changes' : 'Save flight';

  /// #back-confirmation: 2 or more edited fields and the pilot tries to
  /// leave (system back, the gesture, or the top bar's own Cancel button —
  /// all funnel through the same `Navigator.pop`, which is exactly what
  /// `PopScope` intercepts) — asks rather than silently discarding.
  Future<void> _confirmExit() async {
    final canSave = widget.completing == null || _stillMissing.isEmpty;
    final action = await showDialog<_ExitAction>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Leave without finishing?'),
        content: Text(
          canSave
              ? 'You have unsaved changes. You can save the flight or discard '
                    'them.'
              : 'Some details are still missing, so this cannot be saved as a '
                    'flight yet. If you leave now, the entry stays as it was '
                    'imported.',
        ),
        actions: [
          TextButton(
            onPressed: () =>
                Navigator.of(dialogContext).pop(_ExitAction.cancel),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () =>
                Navigator.of(dialogContext).pop(_ExitAction.discard),
            child: const Text("Don't save"),
          ),
          if (canSave)
            FilledButton(
              onPressed: () =>
                  Navigator.of(dialogContext).pop(_ExitAction.save),
              child: Text(_exitConfirmationSaveLabel),
            ),
        ],
      ),
    );
    if (!mounted) return;

    switch (action) {
      case null:
      case _ExitAction.cancel:
        return;
      case _ExitAction.discard:
        // #58: an explicit "don't save" must not leave a background-
        // triggered autosave draft behind — the pilot asked for none of
        // this to be kept, not just for the confirmation dialog to close.
        final autosaveId = _autosaveDraftId;
        if (autosaveId != null) {
          await ref.read(flightRepositoryProvider).deleteDraft(autosaveId);
        }
        if (mounted) Navigator.of(context).pop();
      case _ExitAction.save:
        await _saveFromExitConfirmation();
    }
  }

  Future<void> _loadJurisdictions() async {
    // `cache: false` — `rootBundle` is a process-wide singleton whose
    // default cache keys a `Future<String>` by asset path. In a widget-test
    // run that opens this screen more than once, a `Future` first created
    // in one test's zone never resolves once that test tears down its
    // message channel, and every later test that asks for the same asset
    // gets hits that permanently-pending cached `Future` back instead of a
    // fresh load. Loading is cheap and happens once per screen open either
    // way, so skipping the cache costs nothing in the real app.
    final easaYaml = await rootBundle.loadString(
      'assets/jurisdictions/eu.easa.part-fcl.yaml',
      cache: false,
    );
    final faaYaml = await rootBundle.loadString(
      'assets/jurisdictions/us.faa.part61.yaml',
      cache: false,
    );
    final registry = JurisdictionRegistry([
      parseJurisdictionProfileYaml(easaYaml),
      parseJurisdictionProfileYaml(faaYaml),
    ]);
    // No aerodrome data source wired into this screen yet — night/cross-
    // country quantities will read back as "could not be resolved" rather
    // than a real figure, which is fine: the derivation strip only shows
    // pilot-function-time quantities (pic/dual/spic/... and
    // actingPic/loggedPic/...), none of which touch aerodromes.
    final aerodromes = AerodromeDirectory(const []);
    if (!mounted) return;
    setState(() {
      _projections = {
        for (final id in const ['eu.easa.part-fcl', 'us.faa.part61'])
          id: JurisdictionProjection(
            registry: registry,
            primitives: defaultPrimitives,
            aerodromes: aerodromes,
            jurisdictionId: id,
          ),
      };
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _registrationController.dispose();
    _fleetSearchController.dispose();
    for (final c in _legControllers) {
      c.dispose();
    }
    for (final f in _legFocusNodes) {
      f.dispose();
    }
    _endorsingInstructorController.dispose();
    _instructorNameController.dispose();
    _instructorLicenceController.dispose();
    _ratingAffectedController.dispose();
    _instructorManipHoursController.dispose();
    _instructorManipMinutesController.dispose();
    _otherPilotNameController.dispose();
    _otherPilotLicenceController.dispose();
    _otherManipHoursController.dispose();
    _otherManipMinutesController.dispose();
    _overflownController.dispose();
    _totalHoursController.dispose();
    _totalMinutesController.dispose();
    _safetyPilotHoursController.dispose();
    _safetyPilotMinutesController.dispose();
    _nightHoursController.dispose();
    _nightMinutesController.dispose();
    _ifrHoursController.dispose();
    _ifrMinutesController.dispose();
    _actualInstHoursController.dispose();
    _actualInstMinutesController.dispose();
    _simInstHoursController.dispose();
    _simInstMinutesController.dispose();
    for (final c in _approachIcaoControllers) {
      c.dispose();
    }
    for (final c in _approachRunwayControllers) {
      c.dispose();
    }
    _remarksController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      // Fire-and-forget: there's no user-facing action to await this
      // against, and the whole point is best-effort — if the OS kills the
      // process before this completes, that's the same loss autosave can
      // never fully close, only shrink.
      unawaited(_autosaveIfPossible());
    }
  }

  // ---- Derived helpers.

  /// The pilot's stored aircraft. Read, not watched: this is also called
  /// from callbacks. [build] does the watching.
  List<AircraftRecord> get _storedAircraft =>
      ref.read(aircraftRecordsProvider).value ?? const [];

  /// A repeat of a flight with its own `§61.51(j)` answer keeps it only while
  /// the aircraft has none, so that time ruled out before is not counted now.
  void _copyAirworthiness(FlightRecord record) {
    if (record.aircraft.airworthinessBasis != null) return;
    _airworthinessBasis = record.flight.airworthinessBasis;
    _airworthinessRegistration = record.aircraft.registration;
  }

  /// The answer belongs to the aircraft it was given for, not to another one
  /// picked since.
  AirworthinessBasis? _airworthinessFor(Aircraft aircraft) =>
      _airworthinessRegistration == null ||
          _airworthinessRegistration == aircraft.registration
      ? _airworthinessBasis
      : null;

  /// Archived aircraft still resolve when typed or duplicated from an old
  /// flight; they are only left out of the list the picker offers.
  Aircraft? get _resolvedAircraft =>
      findFleetAircraft(_storedAircraft, _registrationController.text);

  List<Aircraft> get _pickableFleet => [
    for (final record in _storedAircraft)
      if (!record.aircraft.archived) record.aircraft,
  ]..sort((a, b) => a.registration.compareTo(b.registration));

  /// Used for the derivation strip when no registration has resolved yet.
  /// A generic single-pilot, non-multi-crew aeroplane — the common case,
  /// and safe because [DraftFlightInputs] only reads
  /// `Aircraft.requiresMultiCrew` (the 4B/4C multi-pilot pre-fill), which
  /// this deliberately leaves off rather than on. Requiring a resolved
  /// registration before showing *any* breakdown was too strict: crew and
  /// times alone are enough to project PIC/dual/SPIC for the "Just me" and
  /// "With passengers" paths, which never read the aircraft at all (see
  /// `flight_draft_mapper.dart`'s `_buildCapacity`).
  static const _fallbackAircraft = Aircraft(
    registration: '',
    manufacturer: '',
    model: '',
    category: AircraftCategory.aeroplane,
    engineType: EngineType.piston,
    engineCount: 1,
    operatingSurface: OperatingSurface.land,
    requiresMultiCrew: false,
  );

  /// The aircraft the entry is about, or null while none is chosen. A flight
  /// printed in a logbook keeps the one it was printed with. Any other flight
  /// can be given another, because picking the wrong one is an easy mistake.
  Aircraft? get _knownAircraft =>
      _aircraftChanged || widget.editingRecord == null
      ? _resolvedAircraft
      : widget.editingRecord!.aircraft;

  bool get _aircraftChanged {
    final edited = widget.editingRecord;
    return edited != null &&
        !_isEditingCommitted &&
        registrationKey(_registrationController.text) !=
            registrationKey(edited.aircraft.registration);
  }

  Aircraft get _effectiveAircraft => _knownAircraft ?? _fallbackAircraft;

  /// Whether this flight can be logged by its total, without block times.
  bool get _takesTotal => _totalAccepted || !_licencesAskTimes;

  bool get _licencesAskTimes => _questions.contains(FlightQuestion.blockTimes);

  /// Whether the field for that total is shown.
  bool get _asksTotal => _takesTotal && _offBlocks == null && _onBlocks == null;

  /// Null once a block time is given: the two times then say how long it was.
  FlightDuration? get _recordedTotal {
    if (!_asksTotal) return null;
    final total = _durationOf(_totalHoursController, _totalMinutesController);
    return total == FlightDuration.zero ? null : total;
  }

  Duration? get _blockTime {
    final off = _offBlocks;
    final on = _onBlocks;
    if (off == null || on == null) {
      final total = _recordedTotal;
      return total == null ? null : Duration(minutes: total.inMinutes);
    }
    final offMinutes = off.hour * 60 + off.minute;
    var onMinutes = on.hour * 60 + on.minute;
    if (onMinutes < offMinutes) onMinutes += 24 * 60; // past midnight
    return Duration(minutes: onMinutes - offMinutes);
  }

  String get _startLabel => switch (_knownAircraft?.category) {
    AircraftCategory.helicopter => 'Rotors start',
    AircraftCategory.airship => 'Released from mast',
    _ => 'Off blocks',
  };

  String get _endLabel => switch (_knownAircraft?.category) {
    AircraftCategory.helicopter => 'Rotors stop',
    AircraftCategory.airship => 'Secured on mast',
    _ => 'On blocks',
  };

  List<String> get _route => [
    for (final c in _legControllers) c.text.trim().toUpperCase(),
  ].where((s) => s.isNotEmpty).toList();

  UtcInstant? _utcOf(TimeOfDay? t) {
    if (t == null) return null;
    return UtcInstant.utc(_date.year, _date.month, _date.day, t.hour, t.minute);
  }

  FlightDuration _durationOf(
    TextEditingController hours,
    TextEditingController minutes,
  ) {
    final h = int.tryParse(hours.text) ?? 0;
    final m = int.tryParse(minutes.text) ?? 0;
    return FlightDuration(h * 60 + m);
  }

  /// Whether the route lands anywhere but where it started, which is when a
  /// flight has usually been planned as a navigation.
  bool get _prePlannedNavigation {
    final route = _route;
    return _prePlannedAnswer ??
        (route.isNotEmpty && route.any((leg) => leg != route.first));
  }

  /// Null when both boxes are blank, which is not the same as zero.
  FlightDuration? _optionalDurationOf(
    TextEditingController hours,
    TextEditingController minutes,
  ) => hours.text.isEmpty && minutes.text.isEmpty
      ? null
      : _durationOf(hours, minutes);

  FlightDuration? get _recordedNight =>
      _optionalDurationOf(_nightHoursController, _nightMinutesController);

  FlightDuration? get _ifrTime =>
      _optionalDurationOf(_ifrHoursController, _ifrMinutesController);

  /// The entry being completed, while its imported crew facts still stand: the
  /// pilot has not touched a crew answer. The form cannot express all of them,
  /// so re-deriving them from its answers would lose something the pilot never chose to change.
  IncompleteFlight? get _keptImport {
    final flight = widget.completing?.flight;
    if (flight?.capacity == null) return null;
    return _snapshotValueEquals(_crewSnapshot(), _initialCrewSnapshot)
        ? flight
        : null;
  }

  bool get _canUseWheelTimes =>
      _offBlocks == null &&
      _onBlocks == null &&
      _takeoff != null &&
      _landing != null;

  /// For an entry whose block times were logged under the wrong heading, see
  /// [IncompleteFlight.wheelTimesAsBlockTimes].
  void _useWheelTimes() {
    // The form's one date is that of off blocks, which the source may have
    // filed under the day before.
    final imported = widget.completing?.flight.takeoff;
    if (imported != null &&
        TimeOfDay.fromDateTime(imported.asUtcDateTime) == _takeoff) {
      _date = _utcMidnight(CalendarDate.fromUtcInstant(imported));
      _dateKnown = true;
    }
    _offBlocks = _takeoff;
    _onBlocks = _landing;
    _takeoff = null;
    _landing = null;
  }

  /// The total the imported entry came with, while nothing else says how long
  /// the flight was.
  FlightDuration? get _importedTotal =>
      _offBlocks != null || _onBlocks != null || _recordedTotal != null
      ? null
      : widget.completing?.flight.withSourceTotal?.recordedTotal;

  /// What still has to be filled in before an imported entry can be saved.
  List<RequiredFact> get _stillMissing => [
    if (_resolvedAircraft == null) RequiredFact.aircraft,
    if (!_dateKnown) RequiredFact.date,
    if (_route.length < 2) RequiredFact.route,
    if (_recordedTotal == null) ...[
      if (_offBlocks == null) RequiredFact.offBlocks,
      if (_onBlocks == null) RequiredFact.onBlocks,
    ],
    if (_crew == null && _keptImport == null) RequiredFact.crew,
  ];

  Flight? get _draftFlight {
    final kept = _keptImport;
    final off = _utcOf(_offBlocks);
    final on = _utcOf(_onBlocks);
    final total = _recordedTotal;
    final crew = _crew ?? (kept == null ? null : CrewSelection.justMe);
    if (((off == null || on == null) && total == null) || crew == null) {
      return null;
    }
    // The form has one date, that of departure. On blocks earlier in the day
    // than off blocks means the flight ran past midnight Zulu, which is how
    // [_blockTime] already reads it. Without them, the wheel times say so.
    final start = off ?? _utcOf(_takeoff);
    final end = on ?? _utcOf(_landing);
    final pastMidnight = start != null && end != null && end < start;
    UtcInstant? afterStart(UtcInstant? time) =>
        pastMidnight && time != null && time < start
        ? time.add(const Duration(days: 1))
        : time;
    final onBlocks = afterStart(on);
    final built = buildDraftFlight(
      DraftFlightInputs(
        aircraft: _effectiveAircraft,
        route: _route,
        offBlocks: off,
        onBlocks: onBlocks,
        recordedDate: total == null
            ? null
            : CalendarDate(_date.year, _date.month, _date.day),
        recordedTotal: total,
        takeoff: afterStart(_utcOf(_takeoff)),
        landing: afterStart(_utcOf(_landing)),
        crew: crew,
        soloEndorsementHeld: _soloEndorsementHeld,
        endorsingInstructorName: _endorsingInstructorController.text,
        arrangement: _arrangement,
        instructorName: _instructorNameController.text,
        instructorLicence: _instructorLicenceController.text,
        instructorCredentialExpiry: _instructorCertExpiry == null
            ? null
            : (
                _instructorCertExpiry!.year,
                _instructorCertExpiry!.month,
                _instructorCertExpiry!.day,
              ),
        purpose: _purpose,
        assessmentResult: _result,
        assessedRating: _ratingAffectedController.text,
        studentPilot: _asStudent,
        instructingRole: _instructingRole,
        examinerInPilotSeat: _examinerInPilotSeat,
        prePlannedNavigation:
            _questions.contains(FlightQuestion.prePlannedRoute)
            ? _prePlannedNavigation
            : _prePlannedAnswer ?? false,
        instructorSoleManipulator: _instructorSoleManipulator,
        instructorManipulationTime: _durationOf(
          _instructorManipHoursController,
          _instructorManipMinutesController,
        ),
        instructorPassengers: _instructorPassengers,
        command: _command,
        flying: _flying,
        otherPilotName: _otherPilotNameController.text,
        otherPilotLicence: _otherPilotLicenceController.text,
        secondPilot: _secondPilotFacts,
        picusClaimed: _picusClaimed,
        picInterventionNotRequired: _picInterventionNotRequired,
        otherManipulationTime: _durationOf(
          _otherManipHoursController,
          _otherManipMinutesController,
        ),
        otherPilotPassengers: _otherPilotPassengers,
        sign: _sign,
        signedAt: _signedAt == null
            ? null
            : UtcInstant.fromDateTime(_signedAt!.toUtc()),
        ifrFlightPlanFiled: _ifrFlightPlanFiled,
        recordedNight: _recordedNight,
        ifrTime: _ifrTime,
        actualInstrumentTime: _durationOf(
          _actualInstHoursController,
          _actualInstMinutesController,
        ),
        simulatedInstrumentTime: _durationOf(
          _simInstHoursController,
          _simInstMinutesController,
        ),
        approaches: List.of(_approaches),
        holdingProceduresCount: _holdingProceduresCount,
        trackingPerformed: _trackingPerformed,
        takeoffs: CircuitCounts(
          dayFullStop: _takeoffsDay,
          nightFullStop: _takeoffsNight,
        ),
        landings: CircuitCounts(
          dayFullStop: _landingsDay - _touchAndGoDay,
          dayTouchAndGo: _touchAndGoDay,
          nightFullStop: _landingsNight - _touchAndGoNight,
          nightTouchAndGo: _touchAndGoNight,
        ),
        landingTypesRecorded: _landingTypesConfirmed,
        nightCurrencyTakeoffs: _nightCurrencyCounts?.$1,
        nightCurrencyLandings: _nightCurrencyCounts?.$2,
        routeSectors: _routeSectors,
        special: _savedSpecial,
        ownPowerMovement: off == null || onBlocks == null
            ? null
            : _ownPowerWithin(off, onBlocks),
        overflownPoints: [
          for (final point in _overflownController.text.split(
            RegExp(r'[\s,]+'),
          ))
            if (point.isNotEmpty) point.toUpperCase(),
        ],
        givenByFaaExaminer: _givenByFaaExaminer,
        ratedForAircraft:
            crew == CrewSelection.justMe || crew == CrewSelection.withPassengers
            // Not asked there.
            ? _ratedForAircraft
            : _rated,
        safetyPilotTime: _durationOf(
          _safetyPilotHoursController,
          _safetyPilotMinutesController,
        ),
        airworthinessBasis: _airworthinessFor(_effectiveAircraft),
        remarks: _remarksController.text,
      ),
    );
    final flight = built?.copyWith(notAsked: _notAsked(crew));
    if (flight == null || kept == null) return flight;
    final capacity = kept.capacity!;
    return flight.copyWith(
      capacity: capacity.copyWith(
        multiPilotOperation:
            capacity.multiPilotOperation ||
            _effectiveAircraft.requiresMultiCrew,
      ),
      otherPilotName: kept.otherPilotName,
      alternativeComplianceEvents: {
        ...flight.alternativeComplianceEvents,
        ...kept.alternativeComplianceEvents,
      },
    );
  }

  /// What the entry so far logs under each licence held, in the pilot's order.
  /// With no licence on file yet, both authorities the app knows are shown
  /// rather than nothing.
  List<ProjectionResult> _results(List<String> held) {
    final flight = _draftFlight;
    if (flight == null) return const [];
    return [
      for (final id in held.isEmpty ? _projections.keys : held)
        ?_projections[id]?.project(flight, _effectiveAircraft),
    ];
  }

  bool get _simulatedInstrumentPresent =>
      _durationOf(
        _simInstHoursController,
        _simInstMinutesController,
      ).inMinutes >
      0;

  // ---- Callbacks.

  Future<void> _pickTime(
    ValueChanged<TimeOfDay> onPicked,
    TimeOfDay? initial, {
    required String helpText,
  }) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: initial ?? TimeOfDay.now(),
      // A clock face is for a finger. At a keyboard the time is typed.
      initialEntryMode: context.isWebsite
          ? TimePickerEntryMode.input
          : TimePickerEntryMode.dial,
      helpText: helpText,
      // Entry is Zulu, not local (see times_section.dart's dartdoc) — a
      // 12-hour AM/PM picker would invite exactly the local/UTC confusion
      // this screen exists to avoid, and aviation time is conventionally
      // written 24-hour regardless.
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          alwaysUse24HourFormat: true,
          // Flutter's dial does not fit a phone at the largest text sizes: its
          // buttons fall off the bottom.
          textScaler: MediaQuery.textScalerOf(
            context,
          ).clamp(maxScaleFactor: 1.3),
        ),
        child: child!,
      ),
    );
    if (picked != null) setState(() => onPicked(picked));
  }

  /// Instructing starts from the other person flying, every other path from
  /// this pilot flying. Only the switch resets it, never a later answer.
  void _selectCrew(CrewSelection crew) {
    setState(() {
      final instructing = crew == CrewSelection.asInstructor;
      if (instructing != (_crew == CrewSelection.asInstructor)) {
        _command = CommandChoice.me;
        _flying = instructing ? FlyingChoice.otherPilot : FlyingChoice.me;
      }
      // Asked again: a hidden answer about one arrangement says nothing about
      // the next.
      if (crew != _crew) {
        _ratedForAircraft = null;
        _instructorCertExpiryUnfinished = false;
      }
      _crew = crew;
    });
  }

  void _addStop() {
    setState(() {
      _legControllers.add(TextEditingController());
      _legFocusNodes.add(FocusNode());
    });
  }

  void _removeStop(int index) {
    setState(() {
      _legControllers.removeAt(index).dispose();
      _legFocusNodes.removeAt(index).dispose();
    });
  }

  /// #63: the aerodrome picker's supplementary way in for a route leg —
  /// the text field itself stays the fast path for a pilot who already
  /// knows the code.
  Future<void> _pickAerodromeForLeg(int index) async {
    final identifier = await openPicker<String>(
      context,
      const AerodromePickerScreen(),
    );
    if (identifier == null) return;
    setState(() => _legControllers[index].text = identifier);
    final next = index + 1 < _legFocusNodes.length
        ? _legFocusNodes[index + 1]
        : null;
    if (next != null && mounted) {
      FocusScope.of(context).requestFocus(next);
    }
  }

  void _pickAircraft(Aircraft entry) {
    setState(() {
      _registrationController.text = entry.registration;
      _fleetOpen = false;
      _fleetSearchController.clear();
    });
  }

  /// Opens the page for a new aircraft with the registration typed here, and
  /// picks what was saved there.
  Future<void> _addAircraft() async {
    final added = await Navigator.of(context).push<Aircraft>(
      AppPageRoute(
        builder: (_) => AircraftEditScreen(
          // One that is saved already would only be refused there.
          registration: _knownAircraft == null
              ? _registrationController.text
              : '',
        ),
      ),
    );
    if (added != null && mounted) _pickAircraft(added);
  }

  /// Whether this pilot flew the aircraft, so that it would be odd for the
  /// entry to have no take-off and no landing.
  bool get _wasFlying => switch (_crew) {
    null => false,
    CrewSelection.justMe ||
    CrewSelection.withPassengers ||
    CrewSelection.withInstructor => true,
    CrewSelection.withOtherPilot ||
    CrewSelection.asInstructor => _flying == FlyingChoice.me,
  };

  /// Counts one take-off and one landing, by day or night as worked out from
  /// the route and times. Null where that leaves any doubt.
  VoidCallback? get _addOneOfEach {
    final flight = _draftFlight;
    final aerodromes = ref.watch(aerodromeDirectoryProvider).value;
    if (flight == null || aerodromes == null) return null;
    final night = nightAtTakeoffAndLanding(flight, aerodromes);
    if (night == null) return null;
    return () => setState(() {
      night.takeoff ? _takeoffsNight = 1 : _takeoffsDay = 1;
      night.landing ? _landingsNight = 1 : _landingsDay = 1;
    });
  }

  void _addApproach() {
    setState(() {
      final prefillIcao = _route.isNotEmpty ? _route.last : '';
      _approaches.add(
        Approach(
          type: ApproachType.rnav,
          aerodromeIcao: prefillIcao,
          runway: '',
          count: 1,
        ),
      );
      _approachIcaoControllers.add(TextEditingController(text: prefillIcao));
      _approachRunwayControllers.add(TextEditingController());
    });
  }

  void _removeApproach(int index) {
    setState(() {
      _approaches.removeAt(index);
      _approachIcaoControllers.removeAt(index).dispose();
      _approachRunwayControllers.removeAt(index).dispose();
    });
  }

  /// The stored id of the picked aircraft. A flight being duplicated can name
  /// an aircraft deleted since, so this falls back to storing it again.
  Future<String> _resolveAircraftId(Aircraft aircraft) async {
    final repository = ref.read(aircraftRepositoryProvider);
    final existingId = await repository.findIdByRegistration(
      aircraft.registration,
    );
    if (existingId != null) return existingId;
    return repository.upsert(aircraft);
  }

  /// Writes [flight] as [_autosaveDraftId] if #58's background autosave
  /// already created one this session, otherwise creates a fresh draft and
  /// remembers its id — shared by [_saveNewFlight] and
  /// [_autosaveIfPossible] so neither ever leaves a duplicate
  /// draft row behind for the same in-progress entry.
  Future<String> _upsertAutosaveDraft(Flight flight) async {
    final existingId = _autosaveDraftId;
    final repository = ref.read(flightRepositoryProvider);
    if (existingId != null) {
      await repository.updateDraft(existingId, flight);
      return existingId;
    }
    final aircraftId = await _resolveAircraftId(_effectiveAircraft);
    final newId = await repository.createDraft(flight, aircraftId: aircraftId);
    _autosaveDraftId = newId;
    return newId;
  }

  /// #58: "draft state preserved if the app is backgrounded mid-entry" —
  /// called from [didChangeAppLifecycleState] on `paused`. Scoped to a
  /// brand-new entry only (`widget.editingRecord == null`): silently
  /// overwriting an *existing* draft/committed flight the pilot is mid-edit
  /// on, with no easy way to undo it if they then discard, is a bigger risk
  /// than the loss this guards against — #59 already promises editing an
  /// existing draft stays unremarkable, without this kind of background
  /// side effect. Silent and best-effort: no snackbar, no navigation, and
  /// nothing happens at all until there's a real aircraft and a valid
  /// [Flight] to save — a form with only a few characters typed in has nothing
  /// worth persisting. Less than [_saveNewFlight] asks for: here a missing
  /// route would cost the pilot everything else.
  Future<void> _autosaveIfPossible() async {
    if (widget.editingRecord != null || widget.completing != null) return;
    final flight = _draftFlight;
    if (flight == null || _resolvedAircraft == null) return;
    if (!_dateKnown || _dateInFuture || _instructorCertExpiryUnfinished) {
      return;
    }
    await _upsertAutosaveDraft(flight);
  }

  /// #58: saves a fresh entry, uncommitted: only an export may commit a
  /// flight (CLAUDE.md rule 4). Requires an aircraft actually resolved from the fleet
  /// list; the empty-registration `_fallbackAircraft` used for the
  /// derivation-strip preview is never a real aircraft to save against.
  Future<void> _saveNewFlight() async {
    final flight = _draftFlight;
    final missing = _stillMissing;
    if (missing.isNotEmpty || flight == null) return _showMissing(missing);
    await _upsertAutosaveDraft(flight);
    if (mounted) Navigator.of(context).pop();
  }

  void _showMissing(List<RequiredFact> missing) =>
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${missingFactsLabel(missing, orTotal: _takesTotal)}.'),
        ),
      );

  /// True once the pilot has been told that an edit took the route away. An
  /// older entry saved without one can still be changed.
  bool _routeRemoved(FlightRecord record) {
    if (_route.length >= 2 || record.flight.route.length < 2) return false;
    _showMissing(const [RequiredFact.route]);
    return true;
  }

  /// Turns the imported entry into a draft, or says what it still lacks.
  Future<void> _saveCompleted() async {
    final record = widget.completing!;
    final missing = _stillMissing;
    final flight = _draftFlight;
    if (missing.isNotEmpty || flight == null) return _showMissing(missing);
    await ref
        .read(flightRepositoryProvider)
        .completeIncomplete(
          record.id,
          flight,
          aircraftId: await _resolveAircraftId(_effectiveAircraft),
        );
    if (mounted) Navigator.of(context).pop();
  }

  /// #59: editing a draft is unremarkable — open, change, save, no prompt.
  /// Writes an in-place `updateDraft`, exactly the delta-revision-free path
  /// CLAUDE.md rule 4 reserves for drafts.
  Future<void> _saveEditedDraft() async {
    final flight = _draftFlight;
    final record = widget.editingRecord;
    if (record == null) return;
    if (flight == null) return _showMissing(_stillMissing);
    if (_routeRemoved(record)) return;
    final aircraft = _knownAircraft;
    if (aircraft == null) return _showMissing(const [RequiredFact.aircraft]);
    final finalFlight = preserveWizardBlindSpots(
      flight,
      record.flight,
      untouched: _untouchedFlight,
    );
    await ref
        .read(flightRepositoryProvider)
        .updateDraft(
          record.id,
          finalFlight,
          aircraftId: _aircraftChanged
              ? await _resolveAircraftId(aircraft)
              : null,
        );
    if (mounted) Navigator.of(context).pop();
  }

  /// #59: editing a committed entry shows a diff of what will change and
  /// states that the previous version is retained, offers an optional
  /// free-text reason, and — the first time only — a one-line explanation
  /// of why this differs from editing a draft. Writes a real delta
  /// revision via `updateCommitted`.
  Future<void> _saveEditedCommitted() async {
    final flight = _draftFlight;
    final record = widget.editingRecord;
    if (record == null) return;
    if (flight == null) return _showMissing(_stillMissing);
    if (_routeRemoved(record)) return;
    final finalFlight = preserveWizardBlindSpots(
      flight,
      record.flight,
      untouched: _untouchedFlight,
    );
    final changes = diffFlightsForDisplay(
      record.flight,
      finalFlight,
      dateFormat: context.dateFormat,
    );
    final hasExplained = ref.read(hasEditedCommittedEntryProvider);

    final reason = await showCommittedEditDialog(
      context,
      changes: changes,
      showFirstTimeExplanation: !hasExplained,
    );
    if (reason == null) return; // Cancelled -- nothing written.

    ref.read(hasEditedCommittedEntryProvider.notifier).markSeen();
    await ref
        .read(flightRepositoryProvider)
        .updateCommitted(
          record.id,
          finalFlight,
          reason: reason.isEmpty ? null : reason,
        );
    ref.invalidate(flightHistoryProvider(record.id));
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(aircraftRecordsProvider);
    final ratings = ref.watch(heldRatingsProvider).value ?? const [];
    final licences = ref.watch(licencesProvider).value ?? const [];
    ref.watch(flightQuestionsProvider);
    final questions = _questions;
    // It means nothing without the block times it lies between.
    final asksOwnPower =
        questions.contains(FlightQuestion.ownPower) && _recordedTotal == null;
    final crewData = CrewFormData(
      crew: _crew,
      onSelectCrew: _selectCrew,
      asksStudentSolo:
          _studentPilot != null || licences.any((licence) => !licence.held),
      asksSoloEndorsement:
          _soloEndorsementHeld != null ||
          licences.any((l) => l.jurisdictionId == _faa && !l.held),
      soloEndorsementHeld: _soloEndorsementHeld,
      onSoloEndorsementChanged: (v) => setState(() => _soloEndorsementHeld = v),
      endorsingInstructorController: _endorsingInstructorController,
      arrangement: _arrangement,
      onArrangementChanged: (v) => setState(() => _arrangement = v),
      spicOffered: true,
      instructorNameController: _instructorNameController,
      instructorLicenceController: _instructorLicenceController,
      questions: questions,
      hasFaaLicence: _flysUnderFaa,
      purposes: purposeChoices(
        holdsLapl: licences.any((l) => l.level == LicenceLevel.lapl),
        holdsMountainRating: ratings.any(
          (r) => r.kind == HeldRatingKind.mountainRating,
        ),
        current: _purpose,
      ),
      instructorCertExpiry: _instructorCertExpiry,
      onInstructorCertExpiryChanged: (date) =>
          setState(() => _instructorCertExpiry = date),
      onInstructorCertExpiryUnfinished: (unfinished) =>
          _instructorCertExpiryUnfinished = unfinished,
      purpose: _purpose,
      onPurposeChanged: (v) => setState(() {
        _result = resultAfterPurposeChange(_result, from: _purpose, to: v);
        _purpose = v;
      }),
      result: _result,
      onResultChanged: (v) => setState(() => _result = v),
      ratingAffectedController: _ratingAffectedController,
      studentPilot: _asStudent,
      onStudentPilotChanged: (v) => setState(() => _studentPilot = v),
      instructingRole: _instructingRole,
      onInstructingRoleChanged: (v) => setState(() => _instructingRole = v),
      examinerInPilotSeat: _examinerInPilotSeat,
      onExaminerInPilotSeatChanged: (v) =>
          setState(() => _examinerInPilotSeat = v),
      instructorSoleManipulator: _instructorSoleManipulator,
      onToggleInstructorSoleManipulator: () => setState(
        () => _instructorSoleManipulator = !_instructorSoleManipulator,
      ),
      instructorManipHoursController: _instructorManipHoursController,
      instructorManipMinutesController: _instructorManipMinutesController,
      instructorPassengers: _instructorPassengers,
      onToggleInstructorPassengers: () =>
          setState(() => _instructorPassengers = !_instructorPassengers),
      command: _command,
      onCommandChanged: (v) => setState(() => _command = v),
      flying: _flying,
      onFlyingChanged: (v) => setState(() => _flying = v),
      otherPilotNameController: _otherPilotNameController,
      otherPilotLicenceController: _otherPilotLicenceController,
      otherManipHoursController: _otherManipHoursController,
      otherManipMinutesController: _otherManipMinutesController,
      secondPilot: _secondPilotAnswer,
      onSecondPilotChanged: (v) => setState(() => _secondPilot = v),
      secondPilotHalfRecorded: switch (_recordedSecondPilot?.facts) {
        null => false,
        final facts =>
          facts.multiPilot || facts.requiredByRule || facts.role != null,
      },
      multiPilot: _secondPilotFacts.multiPilot,
      otherWasSafetyPilot: _otherWasSafetyPilot,
      onOtherWasSafetyPilotChanged: (v) =>
          setState(() => _otherWasSafetyPilot = v),
      picusClaimed: _picusClaimed,
      onTogglePicus: () => setState(() => _picusClaimed = !_picusClaimed),
      picInterventionNotRequired: _picInterventionNotRequired,
      onTogglePicInterventionNotRequired: () => setState(
        () => _picInterventionNotRequired = !_picInterventionNotRequired,
      ),
      simulatedInstrumentPresent: _simulatedInstrumentPresent,
      otherPilotPassengers: _otherPilotPassengers,
      onToggleOtherPilotPassengers: () =>
          setState(() => _otherPilotPassengers = !_otherPilotPassengers),
      ratedForAircraft: _rated,
      onRatedForAircraftChanged: (v) => setState(() => _ratedForAircraft = v),
      givenByFaaExaminer: _givenByFaaExaminer,
      onToggleGivenByFaaExaminer: () =>
          setState(() => _givenByFaaExaminer = !_givenByFaaExaminer),
      safetyPilotHoursController: _safetyPilotHoursController,
      safetyPilotMinutesController: _safetyPilotMinutesController,
    );

    final showCountersignature =
        (_crew == CrewSelection.withInstructor &&
            // A licensed pilot in command needs nobody's signature.
            !(_arrangement == InstructorArrangement.inCommandObserving &&
                !purposeHasExaminer(_purpose) &&
                _asStudent == false)) ||
        (_crew == CrewSelection.withOtherPilot &&
            _command == CommandChoice.otherPilot &&
            _secondPilotFacts.multiPilot &&
            _picusClaimed);
    final needsRemarks =
        _crew == CrewSelection.withInstructor &&
        (flightPurposeNotes[_purpose] != null);

    final editingRecord = widget.editingRecord;
    final isEditingCommitted = editingRecord != null && !widget.editingIsDraft;
    final completing = widget.completing;
    final held = ref.watch(heldJurisdictionIdsProvider).value ?? const [];
    final dateField = DateField(
      label: 'Date',
      value: _dateKnown ? _calendarDate : null,
      latest: utcToday(),
      onChanged: (date) => setState(() {
        _dateKnown = date != null;
        if (date != null) _date = _utcMidnight(date);
      }),
    );

    final flightSections = <Widget>[
      if (completing != null)
        _MissingFactsCard(
          missing: _stillMissing,
          takesTotal: _takesTotal,
          notes: [
            ?_importedAirTime(completing.flight),
            ...completing.flight.notes,
          ],
          keepsImportedCrew: _crew == null && _keptImport != null,
          onUseWheelTimes: _canUseWheelTimes
              ? () => setState(_useWheelTimes)
              : null,
          importedTotal: _importedTotal,
          onUseTotal: (total) => setState(() {
            _totalAccepted = true;
            _fillDuration(
              total,
              _totalHoursController,
              _totalMinutesController,
            );
          }),
        ),
      if (!isEditingCommitted)
        AircraftSection(
          controller: _registrationController,
          fleet: _pickableFleet,
          resolved: _knownAircraft,
          onAddAircraft: _addAircraft,
          fleetOpen: _fleetOpen,
          onToggleFleet: () => setState(() {
            _fleetOpen = !_fleetOpen;
            if (!_fleetOpen) _fleetSearchController.clear();
          }),
          onFocusRegistration: () => setState(() => _fleetOpen = true),
          onPickAircraft: _pickAircraft,
          simulators: [
            // An import, a repeat or a saved entry is already a flight.
            if (completing == null &&
                editingRecord == null &&
                widget.duplicatingFrom == null)
              for (final simulator
                  in ref.watch(simulatorsProvider).value ??
                      const <SimulatorRecord>[])
                if (!simulator.archived) simulator.device,
          ],
          onPickSimulator: _pickSimulator,
          searchController: _fleetSearchController,
          dateField: dateField,
        )
      else
        _LockedAircraftSection(
          aircraft: editingRecord.aircraft,
          dateField: dateField,
        ),
      QualificationGapBanner(aircraft: _knownAircraft),
      EntrySection(
        label: 'Route and time',
        trailing: Text(
          'ALL TIMES ZULU',
          style: AppMonoText.tag(context.inkTiers.muted),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            RouteFields(
              legControllers: _legControllers,
              legFocusNodes: _legFocusNodes,
              onAddStop: _addStop,
              onRemoveStop: _removeStop,
              onPickLeg: _pickAerodromeForLeg,
            ),
            if (questions.contains(FlightQuestion.overflownPoints)) ...[
              const SizedBox(height: 14),
              NeuTextField(
                label: 'Flown over without landing',
                controller: _overflownController,
                mono: true,
                textCapitalization: TextCapitalization.characters,
                hint: 'ICAO codes, for FAA cross-country',
              ),
            ],
            if (questions.contains(FlightQuestion.prePlannedRoute)) ...[
              const SizedBox(height: 6),
              EntryToggleRow(
                label: 'Navigated a pre-planned route',
                subtitle: 'EASA cross-country',
                value: _prePlannedNavigation,
                onChanged: (v) => setState(() => _prePlannedAnswer = v),
              ),
            ],
            const SizedBox(height: 14),
            TimesSection(
              offBlocks: _offBlocks,
              onBlocks: _onBlocks,
              onTapOffBlocks: () => _pickTime(
                (t) => _offBlocks = t,
                _offBlocks,
                helpText: '${_startLabel.toUpperCase()} (ZULU)',
              ),
              onTapOnBlocks: () => _pickTime(
                (t) => _onBlocks = t,
                _onBlocks,
                helpText: '${_endLabel.toUpperCase()} (ZULU)',
              ),
              onClearOffBlocks: _takesTotal
                  ? () => setState(() => _offBlocks = null)
                  : null,
              onClearOnBlocks: _takesTotal
                  ? () => setState(() => _onBlocks = null)
                  : null,
              blockTime: _blockTime,
              totalField: _asksTotal
                  ? DurationField(
                      label: 'Total time',
                      hoursController: _totalHoursController,
                      minutesController: _totalMinutesController,
                    )
                  : null,
              startLabel: _startLabel,
              endLabel: _endLabel,
              takeoff: _takeoff,
              landing: _landing,
              onTapTakeoff: () => _pickTime(
                (t) => _takeoff = t,
                _takeoff,
                helpText: 'TAKE-OFF (ZULU)',
              ),
              onTapLanding: () => _pickTime(
                (t) => _landing = t,
                _landing,
                helpText: 'LANDING (ZULU)',
              ),
              onClearTakeoff: () => setState(() => _takeoff = null),
              onClearLanding: () => setState(() => _landing = null),
              onClearOwnPower: () => setState(() => _ownPower = null),
              ownPower: _ownPower,
              ownPowerOutsideBlocks: _ownPowerOutsideBlocks,
              onTapOwnPower: !asksOwnPower
                  ? null
                  : () => _pickTime(
                      (t) => _ownPower = t,
                      _ownPower ?? _offBlocks,
                      helpText: 'MOVED UNDER OWN POWER (ZULU)',
                    ),
            ),
            const SizedBox(height: 6),
            EntryHint(
              !_asksTotal
                  ? 'Block time is what you log. Take-off and landing '
                        'times are optional.'
                  : _licencesAskTimes
                  ? 'One of your licences asks for the block times. Add them '
                        'if you find them.'
                  : 'If you do not have the block times, enter the total '
                        'instead.',
            ),
            if (asksOwnPower) ...[
              const SizedBox(height: 6),
              const EntryHint(
                'After a pushback or tow, own power is when the '
                'aircraft first moved by itself. FAA time starts '
                'then.',
              ),
            ],
          ],
        ),
      ),
      CrewSection(data: crewData),
    ];
    final conditionSections = <Widget>[
      CountersSection(
        takeoffsDay: _takeoffsDay,
        takeoffsNight: _takeoffsNight,
        landingsDay: _landingsDay,
        landingsNight: _landingsNight,
        onChangeTakeoffsDay: (v) => setState(() => _takeoffsDay = v),
        onChangeTakeoffsNight: (v) => setState(() => _takeoffsNight = v),
        onChangeLandingsDay: (v) => setState(() {
          _landingsDay = v;
          _touchAndGoDay = min(_touchAndGoDay, v);
        }),
        onChangeLandingsNight: (v) => setState(() {
          _landingsNight = v;
          _touchAndGoNight = min(_touchAndGoNight, v);
        }),
        touchAndGoDay: _touchAndGoDay,
        touchAndGoNight: _touchAndGoNight,
        onChangeTouchAndGoDay: (v) => setState(() {
          _touchAndGoDay = v;
          _landingTypesConfirmed = true;
        }),
        onChangeTouchAndGoNight: (v) => setState(() {
          _touchAndGoNight = v;
          _landingTypesConfirmed = true;
        }),
        asksLandingTypes: _asksLandingTypes,
        landingTypesConfirmed: _landingTypesConfirmed,
        onLandingTypesConfirmed: (v) =>
            setState(() => _landingTypesConfirmed = v),
        questions: questions,
        nightWindow: _nightWindow,
        onNightWindowChanged: (v) => setState(() => _nightWindow = v),
        windowTakeoffs: min(_windowTakeoffs, _takeoffsNight),
        windowLandings: min(_windowLandings, _landingsNight - _touchAndGoNight),
        onChangeWindowTakeoffs: (v) => setState(() => _windowTakeoffs = v),
        onChangeWindowLandings: (v) => setState(() => _windowLandings = v),
        maxRouteSectors: _maxRouteSectors(held),
        routeSectors: _routeSectors,
        onRouteSectorsChanged: (v) => setState(() => _routeSectors = v),
        holdingProceduresCount: _holdingProceduresCount,
        onChangeHoldingProcedures: (v) =>
            setState(() => _holdingProceduresCount = v),
        asksWhetherFlown: _wasFlying && _takeoffs + _landings == 0,
        onAddOneOfEach: _addOneOfEach,
        special: SpecialOperationsFields(
          questions: _specialQuestions,
          // A total can have come down since these were counted.
          value: _special.copyWith(
            mountainLandings: _special.mountainLandings == null
                ? null
                : min(_special.mountainLandings!, _landings),
            waterTakeoffs: min(_special.waterTakeoffs ?? 0, _takeoffs),
            waterLandings: min(_special.waterLandings ?? 0, _landings),
          ),
          onChanged: (v) => setState(() => _special = v),
          takeoffs: _takeoffs,
          landings: _landings,
          surface: _surface,
          onSurfaceChanged: (v) => setState(() => _surface = v),
        ),
      ),
      ConditionsSection(
        blockTime: _blockTime,
        nightWorkedOut: _recordedTotal == null,
        nightLongerThanFlight:
            _blockTime != null &&
            (_recordedNight?.inMinutes ?? 0) > _blockTime!.inMinutes,
        nightHoursController: _nightHoursController,
        nightMinutesController: _nightMinutesController,
        questions: questions,
        ifrFlightPlanFiled: _ifrFlightPlanFiled,
        onToggleIfrFlightPlanFiled: () =>
            setState(() => _ifrFlightPlanFiled = !_ifrFlightPlanFiled),
        ifrHoursController: _ifrHoursController,
        ifrMinutesController: _ifrMinutesController,
        actualInstHoursController: _actualInstHoursController,
        actualInstMinutesController: _actualInstMinutesController,
        simInstHoursController: _simInstHoursController,
        simInstMinutesController: _simInstMinutesController,
        approaches: _approaches,
        approachIcaoControllers: _approachIcaoControllers,
        approachRunwayControllers: _approachRunwayControllers,
        onApproachTypeChanged: (i, t) =>
            setState(() => _approaches[i] = _approaches[i].copyWith(type: t)),
        onApproachIcaoChanged: (i, v) => setState(
          () => _approaches[i] = _approaches[i].copyWith(aerodromeIcao: v),
        ),
        onApproachRunwayChanged: (i, v) =>
            setState(() => _approaches[i] = _approaches[i].copyWith(runway: v)),
        onApproachCountChanged: (i, c) =>
            setState(() => _approaches[i] = _approaches[i].copyWith(count: c)),
        onApproachFlownOnInstrumentsChanged: (i, v) => setState(
          () => _approaches[i] = _approaches[i].copyWith(flownOnInstruments: v),
        ),
        onApproachRemoved: _removeApproach,
        onApproachAdded: _addApproach,
        trackingPerformed: _trackingPerformed,
        onToggleTracking: () =>
            setState(() => _trackingPerformed = !_trackingPerformed),
      ),
      RemarksSection(
        controller: _remarksController,
        remarksRequired: needsRemarks,
        showCountersignature: showCountersignature,
        sign: _sign,
        onSignChanged: (v) => setState(() {
          _sign = v;
          if (v == SignChoice.now) _signedAt = DateTime.now().toUtc();
        }),
        signedAt: _signedAt,
      ),
    ];

    return PopScope(
      canPop: _changedFieldCount() < 2,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        _confirmExit();
      },
      child: Scaffold(
        // Here rather than at the end of the body, so that a message saying
        // what is still missing appears above the save button and not over it.
        // The padding keeps it above the keyboard.
        bottomNavigationBar: Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: EntryFooter(
            results: _results(held),
            onSave: completing != null
                ? () => _ifDateValid(_saveCompleted)
                : editingRecord == null
                ? () => _ifDateValid(_saveNewFlight)
                : (isEditingCommitted
                      ? () => _ifDateValid(_saveEditedCommitted)
                      : () => _ifDateValid(_saveEditedDraft)),
            saveLabel: completing != null
                ? 'Save'
                : editingRecord == null
                ? 'Save flight'
                : (isEditingCommitted ? 'Save changes' : 'Save'),
          ),
        ),
        body: Column(
          children: [
            EntryTopBar(
              title: completing != null
                  ? 'Complete flight'
                  : (editingRecord == null ? 'New flight' : 'Edit flight'),
              // A committed edit goes through the footer's diff/reason flow
              // only — no quick shortcut that would skip it. A draft edit
              // gets a single unified "Save", same as the footer's own.
              // A web page has its save button at the foot of the form only.
              onSaveDraft: context.isSitePage
                  ? null
                  : completing != null
                  ? () => _ifDateValid(_saveCompleted)
                  : editingRecord == null
                  ? () => _ifDateValid(_saveNewFlight)
                  : (isEditingCommitted
                        ? null
                        : () => _ifDateValid(_saveEditedDraft)),
            ),
            Expanded(
              child: _formBody(
                context,
                flight: flightSections,
                conditions: conditionSections,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// One scroll, in the order of docs/entry-form.md §1. A tablet on its side
  /// shows the same order in two columns: who flew, where and when on the left,
  /// then what happened on the right.
  Widget _formBody(
    BuildContext context, {
    required List<Widget> flight,
    required List<Widget> conditions,
  }) {
    if (!context.isTablet) {
      // `padding: zero` — a primary vertical `ListView` otherwise
      // insets itself by the ambient `MediaQuery.padding` (status bar
      // height) automatically, on top of what `EntryTopBar`'s own
      // `SafeArea` already consumed above it. The two together
      // produced the large blank gap between the top bar and
      // "Aircraft" reported after the first real-device run.
      return ListView(
        padding: const EdgeInsets.only(top: 4),
        children: [...flight, ...conditions, const SizedBox(height: 14)],
      );
    }
    // Keyed, so that a half-typed field survives the tablet being turned. The
    // group keeps the keyboard's Next within a column until it ends.
    final columns = [
      for (final (key, sections) in [
        (_flightColumnKey, flight),
        (_conditionsColumnKey, conditions),
      ])
        FocusTraversalGroup(
          key: key,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: sections,
          ),
        ),
    ];
    final twoColumns = context.hasTwoPanes;
    return SingleChildScrollView(
      padding: const EdgeInsets.only(top: 4, bottom: 14),
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: twoColumns ? 2 * readableWidth : readableWidth,
          ),
          child: twoColumns
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final column in columns) Expanded(child: column),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: columns,
                ),
        ),
      ),
    );
  }
}

/// The recorded wheels-off and wheels-on times: the pilot's best clue to the
/// missing block times, and otherwise folded away under "Air time".
String? _importedAirTime(IncompleteFlight flight) {
  String text(UtcInstant? instant) {
    if (instant == null) return 'not recorded';
    final time = instant.asUtcDateTime;
    return '${time.hour.toString().padLeft(2, '0')}:'
        '${time.minute.toString().padLeft(2, '0')}Z';
  }

  if (flight.takeoff == null && flight.landing == null) return null;
  return 'Take-off ${text(flight.takeoff)}, landing ${text(flight.landing)}.';
}

/// What an imported entry still lacks, and what its source said that may help.
class _MissingFactsCard extends StatelessWidget {
  const _MissingFactsCard({
    required this.missing,
    required this.notes,
    required this.keepsImportedCrew,
    required this.onUseWheelTimes,
    required this.takesTotal,
    required this.importedTotal,
    required this.onUseTotal,
  });

  final List<RequiredFact> missing;

  /// Whether the total would do in place of the block times.
  final bool takesTotal;

  /// Null when the import gave none, or the flight needs none.
  final FlightDuration? importedTotal;
  final ValueChanged<FlightDuration> onUseTotal;
  final List<String> notes;

  /// The imported crew arrangement is one the crew section has no answer for.
  final bool keepsImportedCrew;

  /// Null when there are no wheel times to use, or block times already.
  final VoidCallback? onUseWheelTimes;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final semantic = context.semanticColors;
    final small = theme.textTheme.bodySmall?.copyWith(
      color: semantic.currencyWarning,
    );
    return Container(
      margin: const EdgeInsets.fromLTRB(18, 6, 18, 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: semantic.currencyWarningSurface,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            missing.isEmpty
                ? 'Nothing missing. Check the details, then save.'
                : missingFactsLabel(missing, orTotal: takesTotal),
            style: theme.textTheme.labelLarge?.copyWith(
              color: semantic.currencyWarning,
            ),
          ),
          if (keepsImportedCrew)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Your role is kept as imported. '
                'Answer the crew question only to change it.',
                style: small,
              ),
            ),
          for (final note in notes)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(note, style: small),
            ),
          if (onUseWheelTimes != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: NeuButton(
                label: 'Use wheel times as block times',
                compact: true,
                onPressed: onUseWheelTimes,
              ),
            ),
          if (importedTotal case final total?)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: NeuButton(
                label: 'No times, use the total of ${total.text}',
                compact: true,
                onPressed: () => onUseTotal(total),
              ),
            ),
        ],
      ),
    );
  }
}

/// The aircraft of a flight that has been printed in a logbook, which cannot be
/// changed.
class _LockedAircraftSection extends StatelessWidget {
  const _LockedAircraftSection({
    required this.aircraft,
    required this.dateField,
  });

  final Aircraft aircraft;
  final Widget dateField;

  @override
  Widget build(BuildContext context) {
    return EntrySection(
      label: 'Aircraft',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          EntryGrid(
            children: [
              NeuField(
                label: 'Registration',
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        aircraft.registration,
                        style: AppMonoText.value(
                          Theme.of(context).colorScheme.onSurface,
                          size: 14.5,
                          weight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Icon(
                      Icons.lock_outline,
                      size: 16,
                      color: context.inkTiers.muted,
                    ),
                  ],
                ),
              ),
              dateField,
            ],
          ),
          const SizedBox(height: 11),
          AircraftLine(aircraft),
        ],
      ),
    );
  }
}
