/// The reverse of `flight_draft_mapper.dart`: given a stored [Flight], works
/// out what the entry wizard's own crew questions (`entry_form_types.dart`,
/// `CrewSelection`) must have been answered to produce it, so editing can
/// reopen the same wizard rather than a second, parallel form (#59).
///
/// **This is necessarily partial.** The wizard's crew model doesn't cover
/// every [PilotCapacity] shape the domain can represent — there is no
/// "refused" countersignature choice — and its one date, that of off blocks,
/// cannot place a flight of 24 hours or more. [resolveEditFormState] returns
/// [EditFormUnsupported] rather than guessing for any of these, since a
/// wrong guess here would silently rewrite a stored raw fact the next time
/// the flight is saved — CLAUDE.md's "never guess a missing discriminator"
/// rule applies exactly as hard in reverse as it does going forward.
library;

import 'dart:math' show min;

import 'package:flutter/foundation.dart' show setEquals;

import '../../domain/model/aircraft.dart';
import '../../domain/model/calendar_date.dart';
import '../../domain/model/countersignature.dart';
import '../../domain/model/flight.dart';
import '../../domain/model/flight_duration.dart';
import '../../domain/model/incomplete_flight.dart';
import '../../domain/model/instructor_presence.dart';
import '../../domain/model/pilot_capacity.dart';
import '../../domain/model/special_operations.dart';
import '../../domain/model/utc_instant.dart';
import 'entry_form_types.dart';
import 'widgets/crew/crew_selection.dart';

/// The wizard's own answers, reconstructed from a stored [Flight] — one
/// field per piece of state `NewFlightScreen` needs to prefill. The date,
/// block times and crew are null only for an [IncompleteFlight].
class EditFormState {
  const EditFormState({
    this.date,
    required this.route,
    this.offBlocks,
    this.onBlocks,
    this.takeoff,
    this.landing,
    this.crew,
    required this.arrangement,
    required this.instructorName,
    required this.instructorLicence,
    this.instructorCredentialExpiry,
    required this.purpose,
    this.assessmentResult,
    this.assessedRating = '',
    this.studentPilot,
    this.soloEndorsementHeld,
    this.endorsingInstructorName = '',
    this.instructingRole = InstructingRole.instructor,
    this.examinerInPilotSeat,
    this.prePlannedNavigation,
    required this.instructorSoleManipulator,
    this.instructorManipulationTime,
    required this.instructorPassengers,
    required this.command,
    required this.flying,
    required this.otherPilotName,
    required this.otherPilotLicence,
    required this.multiPilotOperation,
    this.otherPilotRole,
    required this.picusClaimed,
    required this.picInterventionNotRequired,
    this.otherManipulationTime,
    required this.otherPilotPassengers,
    required this.sign,
    this.signedAt,
    required this.ifrFlightPlanFiled,
    this.recordedNight,
    this.ifrTime,
    required this.actualInstrumentTime,
    required this.simulatedInstrumentTime,
    required this.approaches,
    required this.holdingProceduresCount,
    required this.trackingPerformed,
    required this.takeoffsDay,
    required this.takeoffsNight,
    required this.landingsDay,
    required this.landingsNight,
    required this.touchAndGoDay,
    required this.touchAndGoNight,
    required this.landingTypesRecorded,
    this.nightCurrencyTakeoffs,
    this.nightCurrencyLandings,
    this.routeSectors,
    this.special = const SpecialOperations(),
    this.ownPowerMovement,
    this.overflownPoints = const [],
    this.givenByFaaExaminer = false,
    this.ratedForAircraft,
    this.safetyPilotTime,
    this.airworthinessBasis,
    required this.remarks,
  });

  final CalendarDate? date;
  final List<String> route;
  final DateTimeComponents? offBlocks;
  final DateTimeComponents? onBlocks;
  final DateTimeComponents? takeoff;
  final DateTimeComponents? landing;

  final CrewSelection? crew;

  final InstructorArrangement arrangement;
  final String instructorName;
  final String instructorLicence;
  final CalendarDate? instructorCredentialExpiry;
  final String? purpose;
  final AssessmentResult? assessmentResult;
  final String assessedRating;
  final bool? studentPilot;
  final bool? soloEndorsementHeld;
  final String endorsingInstructorName;
  final InstructingRole instructingRole;
  final bool? examinerInPilotSeat;

  /// Null for an [IncompleteFlight] whose source did not say.
  final bool? prePlannedNavigation;
  final bool instructorSoleManipulator;
  final FlightDuration? instructorManipulationTime;
  final bool instructorPassengers;

  final CommandChoice command;
  final FlyingChoice flying;
  final String otherPilotName;
  final String otherPilotLicence;
  final bool multiPilotOperation;
  final OtherPilotRole? otherPilotRole;
  final bool picusClaimed;
  final bool picInterventionNotRequired;
  final FlightDuration? otherManipulationTime;
  final bool otherPilotPassengers;

  final SignChoice sign;

  /// With its date, which is rarely that of the flight.
  final UtcInstant? signedAt;

  final bool ifrFlightPlanFiled;
  final FlightDuration? recordedNight;
  final FlightDuration? ifrTime;
  final FlightDuration actualInstrumentTime;
  final FlightDuration simulatedInstrumentTime;
  final List<Approach> approaches;
  final int holdingProceduresCount;
  final bool trackingPerformed;

  final int takeoffsDay;
  final int takeoffsNight;
  final int landingsDay;
  final int landingsNight;

  /// How many of the landings were touch-and-goes.
  final int touchAndGoDay;
  final int touchAndGoNight;

  /// False while nobody has said which landings were full stops.
  final bool landingTypesRecorded;
  final int? nightCurrencyTakeoffs;
  final int? nightCurrencyLandings;
  final int? routeSectors;
  final SpecialOperations special;
  final DateTimeComponents? ownPowerMovement;
  final List<String> overflownPoints;
  final bool givenByFaaExaminer;
  final bool? ratedForAircraft;
  final FlightDuration? safetyPilotTime;
  final AirworthinessBasis? airworthinessBasis;

  final String remarks;
}

/// An hour/minute-of-day pair — all the wizard's `TimeOfDay` fields need,
/// kept free of `flutter/material.dart` so this file stays plain Dart.
typedef DateTimeComponents = (int hour, int minute);

/// Why [resolveEditFormState] declined to produce an [EditFormState] — shown
/// to the pilot verbatim rather than as a raw enum name.
enum EditUnsupportedReason {
  countersignatureRefused(
    'This flight\'s countersignature was refused — the edit form can only '
    'represent pending or signed.',
  ),
  timesBeyondOneDay(
    'This flight lasts 24 hours or more, or one of its times falls outside '
    'the block times, so it can\'t be edited here.',
  ),
  unrecognisedCapacityShape(
    "This flight's crew arrangement doesn't match any of the edit form's "
    "questions.",
  );

  const EditUnsupportedReason(this.message);

  /// A complete sentence, ready to show in a dialog or snackbar.
  final String message;
}

sealed class EditFormResolution {}

class EditFormSupported extends EditFormResolution {
  EditFormSupported(this.state);
  final EditFormState state;
}

class EditFormUnsupported extends EditFormResolution {
  EditFormUnsupported(this.reason);
  final EditUnsupportedReason reason;
}

/// Fields the wizard has no question for at all, carried forward untouched
/// from [original] onto whatever the wizard's own forward mapper
/// (`buildDraftFlight`) produces when a committed or draft entry is
/// re-saved — never silently defaulted away. See this file's own dartdoc.
///
/// [untouched] is what the form made of [original] before the pilot changed
/// anything. A fact missing from it is one the form could not show for this
/// flight, so its absence from [mapped] is not the pilot clearing it.
Flight preserveWizardBlindSpots(
  Flight mapped,
  Flight original, {
  Flight? untouched,
}) {
  T? keep<T>(T? Function(Flight) fact) =>
      fact(mapped) ??
      (untouched != null && fact(untouched) == null ? fact(original) : null);

  // Who was aboard goes with the crew it was recorded for: a pilot who changes
  // the flight to a solo one is not keeping its second pilot.
  final sameCrew = _sameCrew(mapped.capacity, original.capacity);
  T? keepCrew<T>(T? Function(Flight) fact) =>
      sameCrew ? keep(fact) : fact(mapped);
  final countersignature = keepCrew((f) => f.capacity.countersignature);
  final originalSignature = original.capacity.countersignature;

  // The form shows one purpose. Any other event on the flight stays, and so
  // does who was aboard while the purpose is the one that was shown: an
  // imported entry can have an examiner aboard and no test recorded.
  final shown = original.capacity.instructor == null
      ? const <AlternativeComplianceEvent>{}
      : flightPurposes[purposeOfEvents(original.alternativeComplianceEvents)] ??
            const <AlternativeComplianceEvent>{};
  final chosen = mapped.alternativeComplianceEvents;
  final instructor = mapped.capacity.instructor;
  final originalInstructor = original.capacity.instructor;

  // The form shows no seconds, so times the pilot left alone are put back whole.
  final sameTimes =
      untouched != null &&
      mapped.offBlocks == untouched.offBlocks &&
      mapped.onBlocks == untouched.onBlocks &&
      mapped.takeoff == untouched.takeoff &&
      mapped.landing == untouched.landing;
  final times = sameTimes ? original : mapped;

  return mapped.copyWith(
    offBlocks: times.offBlocks,
    onBlocks: times.onBlocks,
    takeoff: times.takeoff,
    landing: times.landing,
    otherPilotName: keepCrew((f) => f.otherPilotName),
    otherPilotCredentialNumber: keepCrew((f) => f.otherPilotCredentialNumber),
    takeoffs: _keepTouchAndGoes(mapped.takeoffs, original.takeoffs),
    seriesGroupId: original.seriesGroupId,
    ownPowerMovement: keep((f) => f.ownPowerMovement),
    assessmentResult: keep((f) => f.assessmentResult),
    assessedRating: keep((f) => f.assessedRating),
    alternativeComplianceEvents: {
      ...mapped.alternativeComplianceEvents,
      for (final event in original.alternativeComplianceEvents)
        if (!shown.contains(event)) event,
    },
    capacity: mapped.capacity.copyWith(
      instructor:
          instructor != null &&
              originalInstructor != null &&
              setEquals(chosen, shown)
          ? instructor.copyWith(
              capacity: originalInstructor.capacity,
              influencedFlight:
                  originalInstructor.capacity ==
                          InstructorCapacity.flightExaminer &&
                      !originalInstructor.influencedFlight
                  ? false
                  : instructor.influencedFlight,
            )
          : instructor,
      // Asked with another pilot only, and never with an instructor aboard.
      multiPilotOperation:
          mapped.capacity.multiPilotOperation ||
          (sameCrew &&
              instructor != null &&
              original.capacity.multiPilotOperation),
      // No question asks it, and only some imports say it.
      additionalCrewRequiredByRule:
          sameCrew &&
          original.capacity.additionalCrewRequiredByRule &&
          mapped.capacity.otherPilotRole != OtherPilotRole.notRequiredCrew,
      manipulationTime: keepCrew((f) => f.capacity.manipulationTime),
      safetyPilotTime: keepCrew((f) => f.capacity.safetyPilotTime),
      studentPilot: keepCrew((f) => f.capacity.studentPilot),
      examinerInPilotSeat: keepCrew((f) => f.capacity.examinerInPilotSeat),
      otherPilotRole: keepCrew((f) => f.capacity.otherPilotRole),
      // Never asked for, so it stays for as long as the signatory does.
      countersignature:
          countersignature?.signatoryName == originalSignature?.signatoryName
          ? countersignature?.copyWith(
              signatoryCredentialExpiry:
                  originalSignature?.signatoryCredentialExpiry,
            )
          : countersignature,
      soloEndorsementHeld: keepCrew((f) => f.capacity.soloEndorsementHeld),
      endorsingInstructorName: keepCrew(
        (f) => f.capacity.endorsingInstructorName,
      ),
    ),
  );
}

/// Whether the same kinds of people were aboard.
bool _sameCrew(PilotCapacity a, PilotCapacity b) =>
    a.soleOccupant == b.soleOccupant &&
    (a.instructor == null) == (b.instructor == null) &&
    (a.actingAsInstructor || a.actingAsExaminer) ==
        (b.actingAsInstructor || b.actingAsExaminer);

/// The form asks for take-offs by day and night only, so [mapped] has them all
/// as full stops. Keeps as many of [original]'s touch-and-goes as still fit.
CircuitCounts _keepTouchAndGoes(CircuitCounts mapped, CircuitCounts original) {
  final day = min(original.dayTouchAndGo, mapped.dayFullStop);
  final night = min(original.nightTouchAndGo, mapped.nightFullStop);
  return CircuitCounts(
    dayFullStop: mapped.dayFullStop - day,
    dayTouchAndGo: day,
    nightFullStop: mapped.nightFullStop - night,
    nightTouchAndGo: night,
  );
}

EditFormResolution resolveEditFormState(Flight flight, Aircraft aircraft) {
  final capacity = flight.capacity;

  if (capacity.countersignature?.status == CountersignatureStatus.refused) {
    return EditFormUnsupported(EditUnsupportedReason.countersignatureRefused);
  }

  final offDate = CalendarDate.fromUtcInstant(flight.offBlocks);
  if (!_fitsOneDate(flight, offDate)) {
    return EditFormUnsupported(EditUnsupportedReason.timesBeyondOneDay);
  }

  final resolution = _resolveCrew(
    capacity,
    otherPilotName: flight.otherPilotName,
    carryingPassengers: flight.carryingPassengers,
    events: flight.alternativeComplianceEvents,
  );
  if (resolution == null) {
    return EditFormUnsupported(EditUnsupportedReason.unrecognisedCapacityShape);
  }

  final (
    crew,
    arrangement,
    command,
    flying,
    multiPilotOperation,
    otherPilotRole,
    picusClaimed,
    picInterventionNotRequired,
    otherManipulationTime,
    otherPilotPassengers,
    instructorSoleManipulator,
    instructorManipulationTime,
    instructorPassengers,
    purpose,
  ) = resolution;

  return EditFormSupported(
    EditFormState(
      date: offDate,
      route: flight.route,
      offBlocks: _components(flight.offBlocks),
      onBlocks: _components(flight.onBlocks),
      takeoff: flight.takeoff == null ? null : _components(flight.takeoff!),
      landing: flight.landing == null ? null : _components(flight.landing!),
      crew: crew,
      arrangement: arrangement,
      instructorName: capacity.instructor?.name ?? '',
      instructorLicence: capacity.instructor?.credentialNumber ?? '',
      instructorCredentialExpiry: capacity.instructor?.credentialExpiry,
      purpose: purpose,
      assessmentResult: flight.assessmentResult,
      assessedRating: flight.assessedRating ?? '',
      studentPilot: capacity.studentPilot,
      soloEndorsementHeld: capacity.soloEndorsementHeld,
      endorsingInstructorName: capacity.endorsingInstructorName ?? '',
      instructingRole: _instructingRole(capacity),
      examinerInPilotSeat: capacity.examinerInPilotSeat,
      prePlannedNavigation: flight.prePlannedNavigation,
      instructorSoleManipulator: instructorSoleManipulator,
      instructorManipulationTime: instructorManipulationTime,
      instructorPassengers: instructorPassengers,
      command: command,
      flying: flying,
      otherPilotName: flight.otherPilotName ?? '',
      otherPilotLicence: flight.otherPilotCredentialNumber ?? '',
      multiPilotOperation: multiPilotOperation,
      otherPilotRole: otherPilotRole,
      picusClaimed: picusClaimed,
      picInterventionNotRequired: picInterventionNotRequired,
      otherManipulationTime: otherManipulationTime,
      otherPilotPassengers: otherPilotPassengers,
      sign: capacity.countersignature?.status == CountersignatureStatus.signed
          ? SignChoice.now
          : SignChoice.defer,
      signedAt: capacity.countersignature?.signedAt,
      ifrFlightPlanFiled: flight.ifrFlightPlanFiled,
      recordedNight: flight.recordedNight,
      ifrTime: flight.ifrTime,
      actualInstrumentTime: flight.actualInstrumentTime,
      simulatedInstrumentTime: flight.simulatedInstrumentTime,
      approaches: List.of(flight.approaches),
      holdingProceduresCount: flight.holdingProceduresCount,
      trackingPerformed: flight.trackingPerformed,
      takeoffsDay: flight.takeoffs.dayFullStop + flight.takeoffs.dayTouchAndGo,
      takeoffsNight:
          flight.takeoffs.nightFullStop + flight.takeoffs.nightTouchAndGo,
      landingsDay: flight.landings.dayFullStop + flight.landings.dayTouchAndGo,
      landingsNight:
          flight.landings.nightFullStop + flight.landings.nightTouchAndGo,
      touchAndGoDay: flight.landings.dayTouchAndGo,
      touchAndGoNight: flight.landings.nightTouchAndGo,
      landingTypesRecorded: flight.landingTypesRecorded,
      nightCurrencyTakeoffs: flight.nightCurrencyTakeoffs,
      nightCurrencyLandings: flight.nightCurrencyLandings,
      routeSectors: flight.routeSectors,
      special: flight.special,
      ownPowerMovement: flight.ownPowerMovement == null
          ? null
          : _components(flight.ownPowerMovement!),
      overflownPoints: flight.overflownPoints,
      givenByFaaExaminer: _givenByExaminer(capacity),
      ratedForAircraft: capacity.ratedForAircraft,
      safetyPilotTime: capacity.safetyPilotTime,
      airworthinessBasis: flight.airworthinessBasis,
      remarks: flight.remarks,
    ),
  );
}

/// [resolveEditFormState] for an entry that is still missing facts: whatever
/// it has, with the rest left null for the pilot. Always possible, unlike for
/// a stored flight, because a crew arrangement the wizard has no question for
/// just leaves [EditFormState.crew] unanswered — `NewFlightScreen` then keeps
/// the imported capacity unless the pilot answers it.
EditFormState incompleteFormState(IncompleteFlight flight) {
  final capacity = flight.capacity;
  final crew = capacity == null
      ? null
      : _resolveCrew(
          capacity,
          otherPilotName: flight.otherPilotName,
          carryingPassengers: false,
          events: const {},
        );
  DateTimeComponents? time(UtcInstant? instant) =>
      instant == null ? null : _components(instant);

  return EditFormState(
    date: flight.date,
    route: flight.route,
    overflownPoints: flight.overflownPoints,
    offBlocks: time(flight.offBlocks),
    onBlocks: time(flight.onBlocks),
    takeoff: time(flight.takeoff),
    landing: time(flight.landing),
    prePlannedNavigation: flight.prePlannedNavigation,
    crew: crew?.$1,
    arrangement: crew?.$2 ?? InstructorArrangement.receivingInstruction,
    instructorName: capacity?.instructor?.name ?? '',
    instructorLicence: capacity?.instructor?.credentialNumber ?? '',
    instructorCredentialExpiry: capacity?.instructor?.credentialExpiry,
    command: crew?.$3 ?? CommandChoice.me,
    flying: crew?.$4 ?? FlyingChoice.me,
    multiPilotOperation: crew?.$5 ?? false,
    otherPilotRole: crew?.$6,
    picusClaimed: crew?.$7 ?? false,
    picInterventionNotRequired: crew?.$8 ?? false,
    otherManipulationTime: crew?.$9,
    otherPilotPassengers: crew?.$10 ?? false,
    instructorSoleManipulator: crew?.$11 ?? true,
    instructorManipulationTime: crew?.$12,
    instructorPassengers: crew?.$13 ?? false,
    purpose: crew?.$14,
    studentPilot: capacity?.studentPilot,
    soloEndorsementHeld: capacity?.soloEndorsementHeld,
    endorsingInstructorName: capacity?.endorsingInstructorName ?? '',
    instructingRole: capacity == null
        ? InstructingRole.instructor
        : _instructingRole(capacity),
    examinerInPilotSeat: capacity?.examinerInPilotSeat,
    otherPilotName: flight.otherPilotName ?? '',
    otherPilotLicence: '',
    sign: SignChoice.defer,
    ifrFlightPlanFiled: flight.ifrFlightPlanFiled,
    ifrTime: flight.ifrTime,
    recordedNight: flight.recordedNight,
    actualInstrumentTime: flight.actualInstrumentTime,
    simulatedInstrumentTime: flight.simulatedInstrumentTime,
    approaches: List.of(flight.approaches),
    holdingProceduresCount: flight.holdingProceduresCount,
    trackingPerformed: flight.trackingPerformed,
    takeoffsDay: flight.takeoffs.dayFullStop + flight.takeoffs.dayTouchAndGo,
    takeoffsNight:
        flight.takeoffs.nightFullStop + flight.takeoffs.nightTouchAndGo,
    landingsDay: flight.landings.dayFullStop + flight.landings.dayTouchAndGo,
    landingsNight:
        flight.landings.nightFullStop + flight.landings.nightTouchAndGo,
    touchAndGoDay: flight.landings.dayTouchAndGo,
    touchAndGoNight: flight.landings.nightTouchAndGo,
    landingTypesRecorded: flight.landingTypesRecorded,
    givenByFaaExaminer: capacity != null && _givenByExaminer(capacity),
    ratedForAircraft: capacity?.ratedForAircraft,
    safetyPilotTime: capacity?.safetyPilotTime,
    remarks: flight.remarks,
  );
}

bool _givenByExaminer(PilotCapacity capacity) =>
    capacity.instructor?.capacity == InstructorCapacity.flightExaminer;

typedef _CrewResolution = (
  CrewSelection,
  InstructorArrangement,
  CommandChoice,
  FlyingChoice,
  bool, // multiPilotOperation
  OtherPilotRole?,
  bool, // picusClaimed
  bool, // picInterventionNotRequired
  FlightDuration?, // otherManipulationTime
  bool, // otherPilotPassengers
  bool, // instructorSoleManipulator
  FlightDuration?, // instructorManipulationTime
  bool, // instructorPassengers
  String?, // purpose
);

InstructingRole _instructingRole(PilotCapacity capacity) =>
    capacity.actingAsExaminer
    ? InstructingRole.examiner
    : InstructingRole.instructor;

/// Works out which of the wizard's [CrewSelection] branches produced
/// [capacity] — see this file's own dartdoc for the one genuine ambiguity
/// (a passenger-carrying flight and a "with another pilot, no role picked,
/// not counted as passengers" flight can collapse to near-identical stored
/// facts) and how it's resolved.
_CrewResolution? _resolveCrew(
  PilotCapacity capacity, {
  required String? otherPilotName,
  required bool carryingPassengers,
  required Set<AlternativeComplianceEvent> events,
}) {
  const defaultArrangement = InstructorArrangement.receivingInstruction;
  const defaultCommand = CommandChoice.me;
  const defaultFlying = FlyingChoice.me;

  if (capacity.actingAsInstructor || capacity.actingAsExaminer) {
    // The form asks for one role, and has no question for the rest of these
    // while instructing. Declining keeps them.
    if ((capacity.actingAsInstructor && capacity.actingAsExaminer) ||
        capacity.instructor != null ||
        capacity.otherPilotRole != null ||
        capacity.picusClaimed ||
        capacity.countersignature != null) {
      return null;
    }
    return (
      CrewSelection.asInstructor,
      defaultArrangement,
      capacity.commandAuthority ? CommandChoice.me : CommandChoice.otherPilot,
      capacity.manipulationTime != null
          ? FlyingChoice.bothSplit
          : (capacity.soleManipulator
                ? FlyingChoice.me
                : FlyingChoice.otherPilot),
      capacity.multiPilotOperation,
      null,
      false,
      false,
      capacity.manipulationTime,
      carryingPassengers,
      true,
      null,
      false,
      null,
    );
  }

  if (capacity.instructor != null) {
    final instructor = capacity.instructor!;
    // An examiner never instructs, so there the question is who commanded.
    final receiving = instructor.capacity == InstructorCapacity.flightExaminer
        ? !capacity.commandAuthority
        : instructor.influencedFlight;
    final purpose = purposeOfEvents(events);
    return (
      CrewSelection.withInstructor,
      receiving
          ? InstructorArrangement.receivingInstruction
          : InstructorArrangement.inCommandObserving,
      defaultCommand,
      defaultFlying,
      false,
      null,
      false,
      false,
      null,
      false,
      receiving ? capacity.soleManipulator : true,
      receiving ? capacity.manipulationTime : null,
      carryingPassengers,
      purpose,
    );
  }

  final looksLikeOtherPilot =
      capacity.otherPilotRole != null ||
      capacity.picusClaimed ||
      (otherPilotName?.isNotEmpty ?? false) ||
      (!capacity.soleOccupant && !carryingPassengers);
  if (looksLikeOtherPilot) {
    return (
      CrewSelection.withOtherPilot,
      defaultArrangement,
      capacity.commandAuthority ? CommandChoice.me : CommandChoice.otherPilot,
      capacity.manipulationTime != null
          ? FlyingChoice.bothSplit
          : (capacity.soleManipulator
                ? FlyingChoice.me
                : FlyingChoice.otherPilot),
      capacity.multiPilotOperation,
      capacity.otherPilotRole,
      capacity.picusClaimed,
      capacity.picInterventionNotRequired,
      capacity.manipulationTime,
      carryingPassengers,
      true,
      null,
      false,
      null,
    );
  }

  if (capacity.multiPilotOperation) {
    // Reachable only via withInstructor/withOtherPilot in the forward
    // mapper -- if neither matched above, this shape didn't come from this
    // wizard at all.
    return null;
  }

  if (!capacity.soleOccupant) {
    // withPassengers: sole occupant false, nothing else set, and (per the
    // branch above) actually counted as passengers.
    if (!capacity.commandAuthority || !capacity.soleManipulator) return null;
    return (
      CrewSelection.withPassengers,
      defaultArrangement,
      defaultCommand,
      defaultFlying,
      false,
      null,
      false,
      false,
      null,
      false,
      true,
      null,
      false,
      null,
    );
  }

  // justMe.
  if (!capacity.commandAuthority || !capacity.soleManipulator) return null;
  return (
    CrewSelection.justMe,
    defaultArrangement,
    defaultCommand,
    defaultFlying,
    false,
    null,
    false,
    false,
    null,
    false,
    true,
    null,
    false,
    null,
  );
}

/// Whether the form would give every time of [flight] back on the date it has.
/// It holds one date, that of off blocks, and reads an earlier time of day as
/// the next day's when on blocks is past midnight.
bool _fitsOneDate(Flight flight, CalendarDate offDate) {
  UtcInstant shown(UtcInstant instant) {
    final (hour, minute) = _components(instant);
    return UtcInstant.utc(
      offDate.year,
      offDate.month,
      offDate.day,
      hour,
      minute,
    );
  }

  final off = shown(flight.offBlocks);
  final pastMidnight = shown(flight.onBlocks) < off;
  bool fits(UtcInstant? instant) {
    if (instant == null) return true;
    var read = shown(instant);
    if (pastMidnight && read < off) read = read.add(const Duration(days: 1));
    return CalendarDate.fromUtcInstant(read) ==
        CalendarDate.fromUtcInstant(instant);
  }

  return fits(flight.onBlocks) && fits(flight.takeoff) && fits(flight.landing);
}

DateTimeComponents _components(UtcInstant instant) {
  final dt = instant.asUtcDateTime;
  return (dt.hour, dt.minute);
}
