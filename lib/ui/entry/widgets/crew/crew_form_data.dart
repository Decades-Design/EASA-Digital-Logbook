import 'package:flutter/material.dart';

import '../../../../domain/model/calendar_date.dart';
import '../../../../domain/model/flight.dart';
import '../../../../domain/model/pilot_capacity.dart';
import '../../entry_form_types.dart';
import 'crew_selection.dart';

/// The mutable pieces of entry-form state the four crew paths (§4A-§4D)
/// read and write, gathered into one bag rather than threaded through as
/// thirty-odd individual constructor parameters on every crew widget. Owned
/// and mutated by `NewFlightScreen` via [onSelectCrew] and friends; every
/// other field here is read-only from a crew widget's point of view.
///
/// Mirrors the shape of the flat `state` object in the Flight Entry Form
/// mockup's own logic class — one state, every section reads the slice it
/// needs.
class CrewFormData {
  const CrewFormData({
    required this.crew,
    required this.onSelectCrew,
    // §4A — just me.
    required this.asksStudentSolo,
    required this.asksSoloEndorsement,
    required this.soloEndorsementHeld,
    required this.onSoloEndorsementChanged,
    required this.endorsingInstructorController,
    // §4B — with an instructor.
    required this.arrangement,
    required this.onArrangementChanged,
    required this.spicOffered,
    required this.instructorNameController,
    required this.instructorLicenceController,
    required this.hasFaaLicence,
    required this.purposes,
    required this.instructorCertExpiry,
    required this.onInstructorCertExpiryChanged,
    required this.onInstructorCertExpiryUnfinished,
    required this.purpose,
    required this.onPurposeChanged,
    required this.result,
    required this.onResultChanged,
    required this.ratingAffectedController,
    required this.studentPilot,
    required this.onStudentPilotChanged,
    // Instructing or examining.
    required this.instructingRole,
    required this.onInstructingRoleChanged,
    required this.examinerInPilotSeat,
    required this.onExaminerInPilotSeatChanged,
    required this.instructorSoleManipulator,
    required this.onToggleInstructorSoleManipulator,
    required this.instructorManipHoursController,
    required this.instructorManipMinutesController,
    required this.instructorPassengers,
    required this.onToggleInstructorPassengers,
    // §4C — with another pilot.
    required this.command,
    required this.onCommandChanged,
    required this.flying,
    required this.onFlyingChanged,
    required this.otherPilotNameController,
    required this.otherPilotLicenceController,
    required this.multiPilotOperation,
    required this.aircraftRequiresMultiCrew,
    required this.onToggleMultiPilot,
    required this.otherManipHoursController,
    required this.otherManipMinutesController,
    required this.otherPilotRole,
    required this.onOtherPilotRoleChanged,
    required this.picusClaimed,
    required this.onTogglePicus,
    required this.picInterventionNotRequired,
    required this.onTogglePicInterventionNotRequired,
    required this.simulatedInstrumentPresent,
    required this.otherPilotPassengers,
    required this.onToggleOtherPilotPassengers,
    // FAA only.
    required this.ratedForAircraft,
    required this.onRatedForAircraftChanged,
    required this.givenByFaaExaminer,
    required this.onToggleGivenByFaaExaminer,
    required this.safetyPilotHoursController,
    required this.safetyPilotMinutesController,
  });

  final CrewSelection? crew;
  final ValueChanged<CrewSelection> onSelectCrew;

  /// Whether a pilot who was alone is asked if they flew as a student: only
  /// somebody with a licence in training can have.
  final bool asksStudentSolo;

  /// Whether a student who was alone is asked about the FAA's endorsement.
  final bool asksSoloEndorsement;

  /// Null until answered.
  final bool? soloEndorsementHeld;
  final ValueChanged<bool> onSoloEndorsementChanged;
  final TextEditingController endorsingInstructorController;

  final InstructorArrangement arrangement;
  final ValueChanged<InstructorArrangement> onArrangementChanged;

  /// Whether "I was in command, instructor observing only" is offered.
  final bool spicOffered;
  final TextEditingController instructorNameController;
  final TextEditingController instructorLicenceController;
  final bool hasFaaLicence;

  /// What each purpose of flight is called, for those this pilot can need.
  final Map<String, String> purposes;
  final CalendarDate? instructorCertExpiry;
  final ValueChanged<CalendarDate?> onInstructorCertExpiryChanged;
  final ValueChanged<bool> onInstructorCertExpiryUnfinished;
  final String? purpose;
  final ValueChanged<String?> onPurposeChanged;
  final AssessmentResult? result;
  final ValueChanged<AssessmentResult> onResultChanged;
  final TextEditingController ratingAffectedController;

  /// Null until answered. Asked when an instructor only observed, because
  /// `FCL.010` calls that SPIC for a student and plain PIC for anyone else, and
  /// under [asksStudentSolo].
  final bool? studentPilot;
  final ValueChanged<bool> onStudentPilotChanged;

  final InstructingRole instructingRole;
  final ValueChanged<InstructingRole> onInstructingRoleChanged;

  /// Null until answered.
  final bool? examinerInPilotSeat;
  final ValueChanged<bool> onExaminerInPilotSeatChanged;
  final bool instructorSoleManipulator;
  final VoidCallback onToggleInstructorSoleManipulator;
  final TextEditingController instructorManipHoursController;
  final TextEditingController instructorManipMinutesController;
  final bool instructorPassengers;
  final VoidCallback onToggleInstructorPassengers;

  final CommandChoice command;
  final ValueChanged<CommandChoice> onCommandChanged;
  final FlyingChoice flying;
  final ValueChanged<FlyingChoice> onFlyingChanged;
  final TextEditingController otherPilotNameController;
  final TextEditingController otherPilotLicenceController;
  final bool multiPilotOperation;

  /// Pre-fill hint from the resolved aircraft record — display only; the
  /// toggle itself is [multiPilotOperation], independently overridable
  /// (docs/entry-form.md §4C: "overridable for ops that require two pilots
  /// by regulation rather than by type certificate").
  final bool aircraftRequiresMultiCrew;
  final VoidCallback onToggleMultiPilot;
  final TextEditingController otherManipHoursController;
  final TextEditingController otherManipMinutesController;
  final OtherPilotRole? otherPilotRole;
  final ValueChanged<OtherPilotRole?> onOtherPilotRoleChanged;
  final bool picusClaimed;
  final VoidCallback onTogglePicus;
  final bool picInterventionNotRequired;
  final VoidCallback onTogglePicInterventionNotRequired;

  /// Whether §6 Conditions' simulated-instrument field is greater than
  /// zero — gates the safety-pilot toggle (§4C).
  final bool simulatedInstrumentPresent;
  final bool otherPilotPassengers;
  final VoidCallback onToggleOtherPilotPassengers;

  /// Null until answered. `§61.51(e)(1)(i)` turns on it whenever somebody else
  /// was aboard to be in command.
  final bool? ratedForAircraft;
  final ValueChanged<bool> onRatedForAircraftChanged;
  final bool givenByFaaExaminer;
  final VoidCallback onToggleGivenByFaaExaminer;
  final TextEditingController safetyPilotHoursController;
  final TextEditingController safetyPilotMinutesController;
}
