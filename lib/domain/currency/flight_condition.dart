import 'package:freezed_annotation/freezed_annotation.dart';

import '../model/aircraft.dart';
import '../primitives/faa_aircraft_class.dart';

part 'flight_condition.freezed.dart';

/// A filter on which flights contribute toward a [Requirement] — #40's
/// "conditions on the flights that count: aircraft class, day/night,
/// full-stop landings, aircraft type match", grown by #47 with two more:
/// [capacity] (FCL.740.A's "6 hours as PIC") and [instructorAboard]
/// (its training-flight requirement). A new kind is still a schema change,
/// not something a rule author should be able to invent inline.
///
/// One flat class with a [kind] discriminator, matching this codebase's
/// existing union style (see `Countersignature`, `CapacityFilter`) rather
/// than a sealed class — there is no precedent for sealed unions here and
/// introducing the first one for a growing-but-still-small variant count
/// is not worth the inconsistency.
@freezed
abstract class FlightCondition with _$FlightCondition {
  const factory FlightCondition({
    required ConditionKind kind,
    DayNight? dayNight,
    LandingType? landingType,
    AircraftMatch? aircraftMatch,
    CapacityRequirement? capacity,
    AircraftQualification? aircraftQualification,
    AircraftTrait? aircraftTrait,
    @Default(<String>{}) Set<String> aircraftClasses,
    @Default(<AircraftCategory>{}) Set<AircraftCategory> aircraftCategories,
    String? ratingKind,
    int? minimumMinutes,
  }) = _FlightCondition;

  factory FlightCondition.dayNight(DayNight value) =>
      FlightCondition(kind: ConditionKind.dayNight, dayNight: value);

  factory FlightCondition.landingType(LandingType value) =>
      FlightCondition(kind: ConditionKind.landingType, landingType: value);

  factory FlightCondition.aircraftMatch(AircraftMatch value) =>
      FlightCondition(kind: ConditionKind.aircraftMatch, aircraftMatch: value);

  /// Flown in the form of operation asked about, single-pilot or multi-pilot.
  /// `FCL.060(b)(1)` wants the take-offs and landings "in either multi-pilot or
  /// single-pilot operations, depending on the privileges held", and
  /// `FCL.725(d)` makes each form a privilege of its own.
  factory FlightCondition.sameFormOfOperation() =>
      const FlightCondition(kind: ConditionKind.sameFormOfOperation);

  factory FlightCondition.capacity(CapacityRequirement value) =>
      FlightCondition(kind: ConditionKind.capacity, capacity: value);

  /// Whether an instructor was aboard — `PilotCapacity.instructor != null`,
  /// regardless of [InstructorCapacity]. No extra value: unlike [capacity],
  /// this condition is a pure presence gate.
  factory FlightCondition.instructorAboard() =>
      const FlightCondition(kind: ConditionKind.instructorAboard);

  /// Whether the instructor or examiner aboard was an examiner. `§61.56(d)(1)`
  /// accepts an instrument proficiency check in place of a flight review only
  /// from one.
  factory FlightCondition.examinerAboard() =>
      const FlightCondition(kind: ConditionKind.examinerAboard);

  /// The flown aircraft itself required [value] — `§61.57(a)(1)(ii)`'s "in an
  /// airplane with a tailwheel", which a matching class does not establish.
  factory FlightCondition.aircraftQualification(AircraftQualification value) =>
      FlightCondition(
        kind: ConditionKind.aircraftQualification,
        aircraftQualification: value,
      );

  /// Counts only what was done between 1 hour after sunset and 1 hour before
  /// sunrise, and landings only to a full stop — `§61.57(b)(1)`. Not
  /// `dayNight(night)`, which is civil-twilight night.
  factory FlightCondition.faaNightCurrencyWindow() =>
      const FlightCondition(kind: ConditionKind.faaNightCurrencyWindow);

  /// Counts only tasks flown in actual or simulated instrument conditions —
  /// `§61.57(c)(1)`.
  factory FlightCondition.instrumentConditions() =>
      const FlightCondition(kind: ConditionKind.instrumentConditions);

  /// The flown aircraft is of the kind [value] describes, whatever the
  /// reference aircraft is.
  factory FlightCondition.aircraftIs(AircraftTrait value) =>
      FlightCondition(kind: ConditionKind.aircraftIs, aircraftTrait: value);

  /// Flown in one of these Part-FCL classes, e.g. `SEP(land)` — named
  /// outright rather than compared with a reference aircraft, because
  /// `FCL.740.A(b)(2)` and (b)(4) combine two specific classes.
  factory FlightCondition.aircraftClass(Set<String> values) => FlightCondition(
    kind: ConditionKind.aircraftClass,
    aircraftClasses: values,
  );

  factory FlightCondition.aircraftCategory(Set<AircraftCategory> values) =>
      FlightCondition(
        kind: ConditionKind.aircraftCategory,
        aircraftCategories: values,
      );

  /// The aircraft is flown on this rating, by its full `HeldRecord.kind`.
  factory FlightCondition.aircraftRating(String kind) =>
      FlightCondition(kind: ConditionKind.aircraftRating, ratingKind: kind);

  /// Under IFR or by reference to instruments for any part of it.
  factory FlightCondition.instrumentFlight() =>
      const FlightCondition(kind: ConditionKind.instrumentFlight);

  /// The check was one for a class or type rating as well, which
  /// `FCL.625.A(a)` treats differently from an instrument check of its own.
  factory FlightCondition.combinedWithRatingCheck() =>
      const FlightCondition(kind: ConditionKind.combinedWithRatingCheck);

  /// One flight at least this long, where `FCL.835(g)(2)(ii)` asks for "a
  /// training flight of at least 1 hour" and two short ones will not do.
  factory FlightCondition.minimumLength(int minutes) => FlightCondition(
    kind: ConditionKind.minimumLength,
    minimumMinutes: minutes,
  );

  /// Instruction from a flight or class rating instructor, signed for.
  /// Narrower than [FlightCondition.instructorAboard]: an instructor riding
  /// along gives no training.
  factory FlightCondition.signedInstruction() =>
      const FlightCondition(kind: ConditionKind.signedInstruction);

  /// The flight's skill test, check or assessment was passed.
  factory FlightCondition.assessmentPassed() =>
      const FlightCondition(kind: ConditionKind.assessmentPassed);
}

enum ConditionKind {
  dayNight,
  landingType,
  aircraftMatch,
  sameFormOfOperation,
  capacity,
  instructorAboard,
  examinerAboard,
  aircraftQualification,
  faaNightCurrencyWindow,
  instrumentConditions,
  aircraftClass,
  aircraftCategory,
  aircraftRating,
  instrumentFlight,
  combinedWithRatingCheck,
  minimumLength,
  signedInstruction,
  assessmentPassed,
  aircraftIs,
}

/// A raw fact on `PilotCapacity` a [FlightCondition.capacity] condition can
/// gate a flight on, grown when a rule needs another one.
enum CapacityRequirement {
  /// `FCL.740.A`'s "6 hours as PIC".
  commandAuthority,

  /// `FCL.140.A(a)(1)`'s "as PIC or flying dual or solo under the supervision
  /// of an instructor". A supervised solo is flown in command, so this is
  /// [commandAuthority] or receiving instruction.
  picOrUnderInstruction,
}

/// A kind of aircraft a rule is about that is not a class, type or category.
enum AircraftTrait {
  /// Its certification requires more than one pilot.
  multiCrew,

  /// `§61.58(a)`'s: requires more than one pilot, or is turbojet-powered.
  faaMultiCrewOrTurbojet;

  bool describes(Aircraft aircraft) => switch (this) {
    AircraftTrait.multiCrew => aircraft.requiresMultiCrew,
    AircraftTrait.faaMultiCrewOrTurbojet => faaNeedsPicProficiencyCheck(
      aircraft,
    ),
  };
}

enum DayNight { day, night }

enum LandingType { fullStop, touchAndGo }

/// How closely the flown aircraft must match the aircraft the recency
/// question is being asked about (`EvaluationSubject.referenceAircraft`).
///
/// `sameType` compares [Aircraft.typeRatingDesignator] when the reference
/// aircraft has one, else [Aircraft.icaoTypeDesignator]; `sameClass`
/// compares Part-FCL class ratings (`easaClassRatings`: SEP(land),
/// MEP(sea), ...). `sameTypeOrClass` uses the class where the reference
/// aircraft has one and the type where it does not -- never either: a C172
/// on floats shares its ICAO designator with a landplane but not its class.
///
/// `sameCategory` is `§61.57(c)(1)`'s "an airplane, powered-lift, helicopter,
/// or airship, as appropriate, for the instrument rating privileges to be
/// maintained".
///
/// [classOrTypeIfRequired] is `§61.57(a)`'s own wording: "the same category
/// and class of aircraft (if a class rating is required) and, if the
/// aircraft is type-rated, ... the same type of aircraft" — same class
/// ordinarily, but same *type* when [Aircraft.typeRatingDesignator] is set,
/// since a type is always a subset of its class. Class here means the FAA's
/// (`§61.5(b)`): single- or multiengine, land or sea, with no split by engine
/// type — not the EASA tuple [sameClass] compares. A distinct value rather
/// than reusing [sameType]/[sameClass]: which one applies depends on the
/// *reference* aircraft, not on a rule author's static choice, and only
/// `§61.57(a)` needs that.
enum AircraftMatch {
  sameType,
  sameClass,
  sameTypeOrClass,
  sameCategory,
  classOrTypeIfRequired,
}
