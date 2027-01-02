import '../model/aircraft.dart';
import '../model/calendar_date.dart';
import '../model/flight_duration.dart';
import '../model/fstd.dart';
import '../pilot_record/held_rating.dart';
import '../pilot_record/licence.dart';

/// The flight experience one licence, rating or certificate asks for (#86),
/// read from `assets/goals/`. What each part means is in that folder's README;
/// `experience_progress.dart` measures a logbook against it.
class ExperienceGoal {
  const ExperienceGoal({
    required this.id,
    required this.jurisdictionId,
    required this.title,
    required this.citation,
    required this.effectiveFrom,
    required this.requirements,
    this.subtitle,
    this.heldWhen = const HeldWhen(),
    this.checkYourself = const [],
  });

  final String id;
  final String jurisdictionId;
  final String title;
  final String? subtitle;
  final String citation;
  final CalendarDate effectiveFrom;
  final HeldWhen heldWhen;
  final List<ExperienceRequirement> requirements;

  /// What the regulation also asks and no logbook can show.
  final List<String> checkYourself;

  /// Whether the pilot already has what this goal leads to.
  bool isHeldWith(Iterable<Licence> licences, Iterable<HeldRating> ratings) =>
      licenceLevels(
        licences,
        jurisdictionId,
      ).any(heldWhen.licenceLevels.contains) ||
      ratings.any(
        (rating) =>
            rating.jurisdictionId == jurisdictionId &&
            (heldWhen.ratings.contains(rating.kind) ||
                heldWhen.designators.contains(rating.designator)),
      );
}

/// [goals] with the one for the licence in training first, [level], and then the
/// lesser ones it includes. In their own order without one.
List<ExperienceGoal> goalsTowards(
  LicenceLevel? level,
  List<ExperienceGoal> goals,
) {
  final towards =
      [
        for (final goal in goals)
          if (goal.heldWhen.licenceLevels.contains(level)) goal,
        // A lesser goal is reached by more levels.
      ]..sort(
        (a, b) => a.heldWhen.licenceLevels.length.compareTo(
          b.heldWhen.licenceLevels.length,
        ),
      );
  return [
    ...towards,
    for (final goal in goals)
      if (!towards.contains(goal)) goal,
  ];
}

/// The licence levels held under [jurisdictionId], not those in training. A
/// certificate issued on the
/// basis of another authority's licence is a private one, `§61.75(a)`.
Set<LicenceLevel> licenceLevels(
  Iterable<Licence> licences,
  String jurisdictionId,
) => {
  for (final licence in licences)
    if (licence.held && licence.jurisdictionId == jurisdictionId)
      ?licence.level ??
          (licence.basedOnJurisdictionId == null ? null : LicenceLevel.ppl),
};

class HeldWhen {
  const HeldWhen({
    this.licenceLevels = const {},
    this.ratings = const {},
    this.designators = const {},
  });

  final Set<LicenceLevel> licenceLevels;
  final Set<HeldRatingKind> ratings;
  final Set<String> designators;
}

class ExperienceRequirement {
  const ExperienceRequirement({
    required this.title,
    required this.citation,
    required this.measure,
    this.time = const [],
    this.aircraft = const AircraftFilter(),
    this.inOne,
    this.credits = const [],
    this.simulators = const [],
    this.starting,
    this.withinMonths,
    this.onlyIf,
    this.unlessLevels = const {},
    this.ofWhich = const [],
    this.note,
  });

  final String title;
  final String citation;
  final Measure measure;

  /// What has to be true of the time, all at once.
  final List<TimeFactor> time;
  final AircraftFilter aircraft;

  /// A key of `aircraftGroupings`: all of it in one class or type.
  final String? inOne;
  final List<TimeCredit> credits;

  /// Alternatives. Whichever gives the most is used.
  final List<SimulatorAllowance> simulators;

  /// The starting-totals figure that adds to this.
  final String? starting;
  final int? withinMonths;

  /// When this is asked at all. Shown, but never counted as missing.
  final String? onlyIf;
  final Set<LicenceLevel> unlessLevels;
  final List<ExperienceRequirement> ofWhich;
  final String? note;
}

/// What a requirement asks for.
sealed class Measure {
  const Measure();
}

class HoursMeasure extends Measure {
  const HoursMeasure(this.target);

  final FlightDuration target;
}

/// Take-offs or landings.
class StopsMeasure extends Measure {
  const StopsMeasure(
    this.target, {
    required this.landings,
    this.night = false,
    this.fullStop = false,
  });

  final int target;
  final bool landings;
  final bool night;
  final bool fullStop;
}

/// One flight that meets every condition at once.
class SingleFlightMeasure extends Measure {
  const SingleFlightMeasure({
    this.hours,
    this.route,
    this.furthest,
    this.leg,
    this.otherAerodromes,
    this.landingPoints,
    this.fullStops = false,
    this.vfr = false,
    this.ifrPlan = false,
    this.approachKinds,
    this.approachAtEachLanding = false,
  });

  final FlightDuration? hours;

  /// Over the whole route.
  final DistanceTest? route;

  /// From the departure to a landing, in a straight line.
  final DistanceTest? furthest;

  /// Between two landings in a row.
  final DistanceTest? leg;

  /// Full-stop landings at this many aerodromes other than the departure.
  final int? otherAerodromes;

  /// Landings at this many places, the departure included if landed at again.
  final int? landingPoints;

  /// Whether those landings have to be full stops.
  final bool fullStops;
  final bool vfr;
  final bool ifrPlan;
  final int? approachKinds;
  final bool approachAtEachLanding;
}

class EitherMeasure extends Measure {
  const EitherMeasure(this.options);

  final List<ExperienceRequirement> options;
}

/// A least distance, kept in the unit the regulation uses.
class DistanceTest {
  const DistanceTest(this.least, {required this.km, this.orEqual = true});

  final double least;
  final bool km;

  /// False for "more than", as opposed to "at least".
  final bool orEqual;

  static const _kmPerNm = 1.852;

  bool passes(double nm) {
    final value = km ? nm * _kmPerNm : nm;
    return orEqual ? value >= least : value > least;
  }

  String get unit => km ? 'km' : 'NM';

  /// To one decimal place near the limit, where a rounded figure would look as
  /// if it passed.
  String describe(double nm) {
    final value = km ? nm * _kmPerNm : nm;
    return '${value.toStringAsFixed((value - least).abs() < 1 ? 1 : 0)} $unit';
  }

  String get target =>
      '${orEqual ? '' : 'more than '}${least.toStringAsFixed(0)} $unit';
}

/// Something that is true of all, part or none of a flight.
sealed class TimeFactor {
  const TimeFactor();
}

/// A quantity of the jurisdiction's own projection.
class QuantityFactor extends TimeFactor {
  const QuantityFactor(this.name, {this.except = const []});

  final String name;

  /// Quantities that, on the same flight, make this one not count.
  final List<String> except;
}

class AnyOfFactor extends TimeFactor {
  const AnyOfFactor(this.factors);

  final List<TimeFactor> factors;
}

/// The part of the flight that is not [name].
class OutsideFactor extends TimeFactor {
  const OutsideFactor(this.name);

  final String name;
}

class SoleOccupantFactor extends TimeFactor {
  const SoleOccupantFactor();
}

enum Engines { single, multi }

class AircraftFilter {
  const AircraftFilter({
    this.categories = const {},
    this.engines,
    this.requires = const {},
    this.orEngineTypes = const {},
  });

  /// Empty for any.
  final Set<AircraftCategory> categories;
  final Engines? engines;
  final Set<AircraftQualification> requires;

  /// Engine types that do instead of [requires].
  final Set<EngineType> orEngineTypes;

  bool get acceptsAnything =>
      categories.isEmpty && engines == null && requires.isEmpty;
}

/// Time that counts only up to a limit.
class TimeCredit {
  const TimeCredit({
    required this.title,
    required this.upTo,
    required this.time,
    required this.aircraft,
  });

  final String title;
  final FlightDuration upTo;
  final List<TimeFactor> time;
  final AircraftFilter aircraft;
}

class SimulatorAllowance {
  const SimulatorAllowance({
    required this.instrumentTime,
    this.upTo,
    this.approvedCourseUpTo,
    this.instruction = false,
    this.aircraft,
    this.devices = const [],
  });

  /// Null where only an approved course counts.
  final FlightDuration? upTo;
  final FlightDuration? approvedCourseUpTo;

  /// Counts the instrument time of a session, not all of it.
  final bool instrumentTime;

  /// Only sessions with an instructor.
  final bool instruction;

  /// What the device stands for. Null for the requirement's own aircraft.
  final AircraftFilter? aircraft;

  /// Empty for any qualified device.
  final List<DeviceAllowance> devices;

  FlightDuration get limit => approvedCourseUpTo ?? upTo!;
}

class DeviceAllowance {
  const DeviceAllowance(this.levels, {this.upTo});

  final Set<FstdQualificationLevel> levels;
  final FlightDuration? upTo;
}
