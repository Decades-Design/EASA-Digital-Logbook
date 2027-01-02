import 'aircraft.dart';
import 'pilot_capacity.dart';

/// Why a second pilot had to be aboard, or that none did.
///
/// Both authorities turn co-pilot time on the same two causes: "the type
/// certification of the aircraft, or the regulations under which the flight is
/// conducted" (`AMC1 FCL.050(b)(2)`, `§61.51(f)(2)`).
enum SecondPilot { byAircraft, byRules, notRequired }

/// What a [SecondPilot] is stored as: the three facts that a file can carry one
/// without the other, rather than the answer itself. They are
/// [PilotCapacity.multiPilotOperation],
/// [PilotCapacity.additionalCrewRequiredByRule] and
/// [PilotCapacity.otherPilotRole].
typedef SecondPilotFacts = ({
  bool multiPilot,
  bool requiredByRule,
  OtherPilotRole? role,
});

SecondPilotFacts secondPilotFactsOf(PilotCapacity capacity) => (
  multiPilot: capacity.multiPilotOperation,
  requiredByRule: capacity.additionalCrewRequiredByRule,
  role: capacity.otherPilotRole,
);

/// What [facts] say about the second pilot of a flight with another pilot
/// aboard who was not instructing, or null when they do not settle it.
/// [aircraftNeedsTwo] is [Aircraft.requiresMultiCrew].
SecondPilot? secondPilotIn(
  SecondPilotFacts facts, {
  required bool otherInCommand,
  required bool aircraftNeedsTwo,
}) {
  final (:multiPilot, :requiredByRule, :role) = facts;
  // The role is the other pilot's. Required while no second one was means that
  // this pilot was the spare one.
  final onlyTheOther =
      role == OtherPilotRole.requiredCrew && !multiPilot && otherInCommand;
  if (!requiredByRule &&
      (role == OtherPilotRole.notRequiredCrew || onlyTheOther)) {
    return SecondPilot.notRequired;
  }
  if (aircraftNeedsTwo) return SecondPilot.byAircraft;
  if (multiPilot && requiredByRule) return SecondPilot.byRules;
  // Said of an aircraft nobody has marked as needing two.
  if (multiPilot && role == OtherPilotRole.requiredCrew) {
    return SecondPilot.byAircraft;
  }
  return null;
}

/// [secondPilotIn] for a stored flight.
SecondPilot? secondPilotOf(PilotCapacity capacity, Aircraft aircraft) =>
    secondPilotIn(
      secondPilotFactsOf(capacity),
      otherInCommand: !capacity.commandAuthority,
      aircraftNeedsTwo: aircraft.requiresMultiCrew,
    );

/// What [answer] is stored as, the reverse of [secondPilotIn].
SecondPilotFacts secondPilotFacts(
  SecondPilot answer, {
  required bool otherInCommand,
}) => switch (answer) {
  SecondPilot.byAircraft => (
    multiPilot: true,
    requiredByRule: false,
    role: OtherPilotRole.requiredCrew,
  ),
  SecondPilot.byRules => (
    multiPilot: true,
    requiredByRule: true,
    role: OtherPilotRole.requiredCrew,
  ),
  SecondPilot.notRequired => (
    multiPilot: false,
    requiredByRule: false,
    role: otherInCommand
        ? OtherPilotRole.requiredCrew
        : OtherPilotRole.notRequiredCrew,
  ),
};

/// Whether this pilot was the second of two pilots who were both required.
///
/// Not an examiner's or an instructor's seat: those are other functions.
bool flewAsCoPilot(PilotCapacity capacity, Aircraft aircraft) =>
    !capacity.commandAuthority &&
    !capacity.soleOccupant &&
    capacity.instructor == null &&
    !capacity.actingAsInstructor &&
    !capacity.actingAsExaminer &&
    switch (secondPilotOf(capacity, aircraft)) {
      SecondPilot.byAircraft || SecondPilot.byRules => true,
      SecondPilot.notRequired || null => false,
    };
