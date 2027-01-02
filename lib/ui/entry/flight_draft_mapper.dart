/// Builds a draft [Flight] from the entry form's raw UI state, so the
/// derivation strip (docs/entry-form.md §7) can run it through the real
/// [JurisdictionProjection]s instead of re-deriving PIC/dual/SPIC/PICUS
/// logic in the UI layer — CLAUDE.md's whole point about
/// `domain/projection/` existing in the first place.
///
/// This mapping only ever *reads* form state; it never writes it. Whether
/// the result is fit to persist (required fields present, block time
/// non-negative, ...) is a separate, later concern — #56 wires up an actual
/// save.
library;

import '../../domain/model/aircraft.dart';
import '../../domain/model/calendar_date.dart';
import '../../domain/model/countersignature.dart';
import '../../domain/model/flight.dart';
import '../../domain/model/flight_duration.dart';
import '../../domain/model/instructor_presence.dart';
import '../../domain/model/pilot_capacity.dart';
import '../../domain/model/second_pilot.dart';
import '../../domain/model/special_operations.dart';
import '../../domain/model/utc_instant.dart';
import 'entry_form_types.dart';
import 'widgets/crew/crew_selection.dart' show CrewSelection;

/// Everything the mapper needs, gathered from `NewFlightScreen`'s state.
/// A plain data holder, not a form-state manager — the screen still owns
/// every field independently; this is just the snapshot passed to
/// [buildDraftFlight] on each rebuild.
class DraftFlightInputs {
  const DraftFlightInputs({
    required this.aircraft,
    required this.route,
    this.offBlocks,
    this.onBlocks,
    this.recordedDate,
    this.recordedTotal,
    this.takeoff,
    this.landing,
    required this.crew,
    this.soloEndorsementHeld,
    this.endorsingInstructorName = '',
    required this.arrangement,
    required this.instructorName,
    required this.instructorLicence,
    this.instructorCredentialExpiry,
    required this.purpose,
    this.assessmentResult,
    this.assessedRating = '',
    this.studentPilot,
    this.instructingRole = InstructingRole.instructor,
    this.examinerInPilotSeat,
    required this.prePlannedNavigation,
    required this.instructorSoleManipulator,
    this.instructorManipulationTime,
    required this.instructorPassengers,
    required this.command,
    required this.flying,
    required this.otherPilotName,
    required this.otherPilotLicence,
    required this.secondPilot,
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
    required this.takeoffs,
    required this.landings,
    this.landingTypesRecorded = true,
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

  final Aircraft aircraft;
  final List<String> route;
  final UtcInstant? offBlocks;
  final UtcInstant? onBlocks;

  /// Instead of the block times, see [Flight.recordedTotal].
  final CalendarDate? recordedDate;
  final FlightDuration? recordedTotal;
  final UtcInstant? takeoff;
  final UtcInstant? landing;

  final CrewSelection crew;

  /// Both asked only of a student flying alone. See [studentPilot].
  final bool? soloEndorsementHeld;
  final String endorsingInstructorName;

  final InstructorArrangement arrangement;
  final String instructorName;
  final String instructorLicence;
  final CalendarDateInput? instructorCredentialExpiry;
  final String? purpose;
  final AssessmentResult? assessmentResult;
  final String assessedRating;

  /// Asked when an instructor observed this pilot in command, and of a pilot
  /// with a licence in training who was alone.
  final bool? studentPilot;

  final InstructingRole instructingRole;
  final bool? examinerInPilotSeat;

  final bool prePlannedNavigation;
  final bool instructorSoleManipulator;
  final FlightDuration? instructorManipulationTime;
  final bool instructorPassengers;

  final CommandChoice command;
  final FlyingChoice flying;
  final String otherPilotName;
  final String otherPilotLicence;
  final SecondPilotFacts secondPilot;
  final bool picusClaimed;
  final bool picInterventionNotRequired;
  final FlightDuration? otherManipulationTime;
  final bool otherPilotPassengers;

  final SignChoice sign;
  final UtcInstant? signedAt;

  final bool ifrFlightPlanFiled;

  /// Null when the pilot left it blank, which is not zero.
  final FlightDuration? recordedNight;
  final FlightDuration? ifrTime;
  final FlightDuration actualInstrumentTime;
  final FlightDuration simulatedInstrumentTime;
  final List<Approach> approaches;
  final int holdingProceduresCount;
  final bool trackingPerformed;

  final CircuitCounts takeoffs;
  final CircuitCounts landings;

  // What only Part 61 asks. Null means nobody has said.
  final bool landingTypesRecorded;
  final int? nightCurrencyTakeoffs;
  final int? nightCurrencyLandings;
  final int? routeSectors;
  final SpecialOperations special;
  final UtcInstant? ownPowerMovement;
  final List<String> overflownPoints;
  final bool givenByFaaExaminer;
  final bool? ratedForAircraft;
  final FlightDuration? safetyPilotTime;
  final AirworthinessBasis? airworthinessBasis;

  final String remarks;
}

/// A calendar-date-shaped input the UI collects as a plain `DateTime` (from
/// `showDatePicker`) — kept separate from [CalendarDate] itself so this file
/// doesn't need to import `flutter/material.dart`.
typedef CalendarDateInput = (int year, int month, int day);

/// Builds the [PilotCapacity] + [Flight] the entry form's answers describe so
/// far. Returns `null` when there isn't enough to project yet — the
/// derivation strip then falls back to showing block time alone, exactly as
/// it did before any crew answer was given.
Flight? buildDraftFlight(DraftFlightInputs input) {
  final capacity = _buildCapacity(input);
  if (capacity == null) return null;

  final purpose = input.crew == CrewSelection.withInstructor
      ? input.purpose
      : null;
  final events = flightPurposes[purpose] ?? const {};
  final assessed = purposeHasExaminer(purpose);

  // Typed before the pilot chose another crew, a name stays in the form. Kept
  // on a solo flight, it would bring the other pilot back when it is reopened.
  final withAnother =
      input.crew == CrewSelection.withOtherPilot ||
      input.crew == CrewSelection.asInstructor;

  return Flight(
    aircraftRegistration: input.aircraft.registration,
    route: input.route,
    prePlannedNavigation: input.prePlannedNavigation,
    offBlocks: input.offBlocks,
    onBlocks: input.onBlocks,
    recordedDate: input.recordedDate,
    recordedTotal: input.recordedTotal,
    takeoff: input.takeoff,
    landing: input.landing,
    capacity: capacity.copyWith(
      ratedForAircraft: input.ratedForAircraft,
      // The other pilot has to have been flying for this one to be the lookout.
      safetyPilotTime:
          input.crew == CrewSelection.withOtherPilot &&
              input.flying != FlyingChoice.me &&
              (input.safetyPilotTime?.inMinutes ?? 0) > 0
          ? input.safetyPilotTime
          : null,
    ),
    otherPilotName: withAnother ? _orNull(input.otherPilotName) : null,
    otherPilotCredentialNumber: withAnother
        ? _orNull(input.otherPilotLicence)
        : null,
    carryingPassengers: switch (input.crew) {
      CrewSelection.justMe => false,
      CrewSelection.withInstructor => input.instructorPassengers,
      CrewSelection.withOtherPilot ||
      CrewSelection.asInstructor => input.otherPilotPassengers,
      CrewSelection.withPassengers => true,
    },
    takeoffs: input.takeoffs,
    landings: input.landings,
    landingTypesRecorded: input.landingTypesRecorded,
    nightCurrencyTakeoffs: input.nightCurrencyTakeoffs,
    nightCurrencyLandings: input.nightCurrencyLandings,
    routeSectors: input.routeSectors,
    special: input.special,
    ownPowerMovement: input.ownPowerMovement,
    overflownPoints: input.overflownPoints,
    airworthinessBasis: input.airworthinessBasis,
    ifrFlightPlanFiled: input.ifrFlightPlanFiled,
    recordedNight: input.recordedNight,
    ifrTime: input.ifrTime,
    actualInstrumentTime: input.actualInstrumentTime,
    simulatedInstrumentTime: input.simulatedInstrumentTime,
    approaches: input.approaches,
    holdingProceduresCount: input.holdingProceduresCount,
    trackingPerformed: input.trackingPerformed,
    alternativeComplianceEvents: events,
    assessmentResult: purposeAsksResult(purpose)
        ? input.assessmentResult
        : null,
    assessedRating: assessed ? _orNull(input.assessedRating.trim()) : null,
    remarks: input.remarks,
  );
}

PilotCapacity? _buildCapacity(DraftFlightInputs input) {
  switch (input.crew) {
    case CrewSelection.justMe:
      return PilotCapacity(
        commandAuthority: true,
        soleManipulator: true,
        soleOccupant: true,
        multiPilotOperation: false,
        additionalCrewRequiredByRule: false,
        actingAsInstructor: false,
        actingAsExaminer: false,
        picusClaimed: false,
        picInterventionNotRequired: false,
        studentPilot: input.studentPilot,
        soloEndorsementHeld: input.studentPilot ?? false
            ? input.soloEndorsementHeld
            : null,
        endorsingInstructorName: input.studentPilot ?? false
            ? _orNull(input.endorsingInstructorName)
            : null,
      );

    case CrewSelection.withInstructor:
      final receiving =
          input.arrangement == InstructorArrangement.receivingInstruction;
      final examined =
          purposeHasExaminer(input.purpose) ||
          (purposeAsksForFaaExaminer(input.purpose) &&
              input.givenByFaaExaminer);
      final studentPilot = receiving || examined ? null : input.studentPilot;
      final instructor = InstructorPresence(
        capacity: examined
            ? InstructorCapacity.flightExaminer
            : InstructorCapacity.flightInstructor,
        // An examiner assesses; they do not instruct.
        influencedFlight: receiving && !examined,
        name: _orNull(input.instructorName),
        credentialNumber: _orNull(input.instructorLicence),
        credentialExpiry: _calendarDate(input.instructorCredentialExpiry),
      );
      return PilotCapacity(
        commandAuthority: !receiving,
        soleManipulator: receiving ? input.instructorSoleManipulator : true,
        soleOccupant: false,
        multiPilotOperation: input.aircraft.requiresMultiCrew,
        additionalCrewRequiredByRule: false,
        actingAsInstructor: false,
        actingAsExaminer: false,
        picusClaimed: false,
        picInterventionNotRequired: false,
        manipulationTime: receiving && !input.instructorSoleManipulator
            ? input.instructorManipulationTime
            : null,
        instructor: instructor,
        studentPilot: studentPilot,
        // A licensed pilot in command has nothing to be signed for.
        countersignature: studentPilot == false
            ? null
            : _countersignature(
                input.sign,
                input.signedAt,
                signatoryName: input.instructorName,
                signatoryCredentialNumber: input.instructorLicence,
              ),
      );

    case CrewSelection.withOtherPilot:
      final commandMe = input.command == CommandChoice.me;
      final flyingMe = input.flying == FlyingChoice.me;
      final canClaimPicus = input.secondPilot.multiPilot && !commandMe;
      final picus = canClaimPicus && input.picusClaimed;
      return PilotCapacity(
        commandAuthority: commandMe,
        soleManipulator: flyingMe,
        soleOccupant: false,
        multiPilotOperation: input.secondPilot.multiPilot,
        additionalCrewRequiredByRule: input.secondPilot.requiredByRule,
        actingAsInstructor: false,
        actingAsExaminer: false,
        picusClaimed: picus,
        picInterventionNotRequired: picus && input.picInterventionNotRequired,
        manipulationTime: input.flying == FlyingChoice.bothSplit
            ? input.otherManipulationTime
            : null,
        otherPilotRole: input.secondPilot.role,
        countersignature: picus
            ? _countersignature(
                input.sign,
                input.signedAt,
                signatoryName: input.otherPilotName,
                signatoryCredentialNumber: input.otherPilotLicence,
              )
            : null,
      );

    case CrewSelection.asInstructor:
      final examining = input.instructingRole == InstructingRole.examiner;
      return PilotCapacity(
        commandAuthority: input.command == CommandChoice.me,
        soleManipulator: input.flying == FlyingChoice.me,
        soleOccupant: false,
        multiPilotOperation:
            input.secondPilot.multiPilot || input.aircraft.requiresMultiCrew,
        additionalCrewRequiredByRule: false,
        actingAsInstructor: !examining,
        actingAsExaminer: examining,
        examinerInPilotSeat: examining ? input.examinerInPilotSeat : null,
        picusClaimed: false,
        picInterventionNotRequired: false,
        manipulationTime: input.flying == FlyingChoice.bothSplit
            ? input.otherManipulationTime
            : null,
      );

    case CrewSelection.withPassengers:
      return const PilotCapacity(
        commandAuthority: true,
        soleManipulator: true,
        soleOccupant: false,
        multiPilotOperation: false,
        additionalCrewRequiredByRule: false,
        actingAsInstructor: false,
        actingAsExaminer: false,
        picusClaimed: false,
        picInterventionNotRequired: false,
      );
  }
}

Countersignature _countersignature(
  SignChoice sign,
  UtcInstant? signedAt, {
  required String signatoryName,
  required String signatoryCredentialNumber,
}) {
  return Countersignature(
    status: sign == SignChoice.now
        ? CountersignatureStatus.signed
        : CountersignatureStatus.pending,
    signatoryName: _orNull(signatoryName),
    signatoryCredentialNumber: _orNull(signatoryCredentialNumber),
    signedAt: sign == SignChoice.now ? signedAt : null,
  );
}

String? _orNull(String value) => value.isEmpty ? null : value;

CalendarDate? _calendarDate(CalendarDateInput? input) {
  if (input == null) return null;
  return CalendarDate(input.$1, input.$2, input.$3);
}
