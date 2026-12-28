import '../model/aerodrome_directory.dart';
import '../model/aircraft.dart';
import '../model/calendar_date.dart';
import '../model/countersignature.dart';
import '../model/flight.dart';
import '../model/flight_duration.dart';
import '../model/flight_times.dart';
import '../model/fstd.dart';
import '../model/instructor_presence.dart';
import '../model/simulator_session.dart';
import '../pilot_record/licence.dart';
import '../primitives/cross_country_support.dart';
import '../projection/projection_result.dart';
import '../repository/flight_read_repository.dart';
import '../totals/flight_shares.dart';
import '../totals/starting_totals.dart';
import '../totals/totals_summary.dart';
import 'aircraft_grouping.dart';
import 'experience_goal.dart';

/// How far a logbook has got towards an [ExperienceGoal].
class GoalProgress {
  const GoalProgress(this.goal, this.requirements);

  final ExperienceGoal goal;
  final List<RequirementProgress> requirements;

  /// Every requirement the goal cannot do without, those inside others too.
  Iterable<RequirementProgress> get needed =>
      requirements.expand((r) => r.withNested).where((r) => !r.optional);

  int get metCount => needed.where((r) => r.met).length;
  int get neededCount => needed.length;
  bool get met => metCount == neededCount;
}

/// How far a logbook has got towards one requirement.
class RequirementProgress {
  const RequirementProgress({
    required this.requirement,
    required this.amount,
    this.ofWhich = const [],
    this.group,
    this.assumptions = const {},
  });

  final ExperienceRequirement requirement;
  final Amount amount;
  final List<RequirementProgress> ofWhich;

  /// The class or type it is measured in, for [ExperienceRequirement.inOne] and
  /// what is inside one: the one with the most time.
  final AircraftGroup? group;
  final Set<Assumption> assumptions;

  /// Its own figure only. A requirement can be met while one inside it is not.
  bool get met => amount.met;
  bool get optional => requirement.onlyIf != null;

  Iterable<RequirementProgress> get withNested sync* {
    yield this;
    // What is inside one the pilot may not need is no more needed than it.
    if (!optional) yield* ofWhich.expand((r) => r.withNested);
  }
}

/// Something taken for granted, which the pilot has to be told.
enum Assumption {
  /// Carried-over hours were all in the right kind of aircraft.
  startingAircraft,

  /// Carried-over PIC hours have no PICUS or SPIC in them, or whatever else the
  /// requirement leaves out.
  startingExceptions,

  /// There are starting totals, but none for this, so they are not in it.
  startingMissing,

  /// Two conditions each hold for part of a flight, and only the part where
  /// they certainly overlap counts.
  overlap,
}

sealed class Amount {
  const Amount();

  bool get met;

  /// From 0 to 1.
  double get fraction;
}

class TimeAmount extends Amount {
  const TimeAmount({
    required this.target,
    required this.shares,
    required this.usesStarting,
    this.carried,
    this.capped = const [],
  });

  final FlightDuration target;
  final List<FlightShare<FlightDuration>> shares;

  /// Whether [shares] leaves out the flights the starting totals include.
  final bool usesStarting;
  final FlightDuration? carried;
  final List<CappedTime> capped;

  FlightDuration get total => FlightDuration.sum([
    for (final share in shares)
      if (share.counted) share.value,
    ?carried,
    for (final part in capped) part.credited,
  ]);

  FlightDuration get missing =>
      total >= target ? FlightDuration.zero : target - total;

  /// The part of [total] that counts without the instructor's signature.
  FlightDuration get unsigned => FlightDuration.sum([
    for (final share in shares)
      if (share.counted && share.unsigned) share.value,
    for (final part in capped) _least(part.unsigned, part.credited),
  ]);

  /// Flown, but waiting for a signature or a fact.
  FlightDuration get pending => FlightDuration.sum([
    for (final share in shares)
      if (!share.counted) share.value,
    for (final part in capped) part.pending,
  ]);

  @override
  bool get met => total >= target;

  @override
  double get fraction => target.inMinutes == 0
      ? 1
      : (total.inMinutes / target.inMinutes).clamp(0, 1);
}

/// Time in other aircraft or in simulators, which counts up to a limit.
class CappedTime {
  const CappedTime({
    required this.title,
    required this.limit,
    required this.logged,
    required this.credited,
    required this.pending,
    required this.simulator,
    this.unsigned = FlightDuration.zero,
  });

  final String? title;
  final FlightDuration limit;
  final FlightDuration logged;
  final FlightDuration credited;

  /// Not in [logged]: a signature or a fact is missing.
  final FlightDuration pending;

  /// The part of [logged] without the instructor's signature.
  final FlightDuration unsigned;
  final bool simulator;
}

class CountAmount extends Amount {
  const CountAmount({required this.target, required this.shares});

  final int target;
  final List<FlightShare<int>> shares;

  int get total => _sum((share) => share.counted);
  int get pending => _sum((share) => !share.counted);
  int get unsigned => _sum((share) => share.counted && share.unsigned);
  int get missing => total >= target ? 0 : target - total;

  int _sum(bool Function(FlightShare<int> share) test) =>
      shares.where(test).fold(0, (sum, share) => sum + share.value);

  @override
  bool get met => total >= target;

  @override
  double get fraction => target == 0 ? 1 : (total / target).clamp(0, 1);
}

class SingleFlightAmount extends Amount {
  const SingleFlightAmount({
    this.flight,
    this.problems = const [],
    this.unsigned = false,
  });

  /// The flight that does it or, if none does, the one that comes closest. Null
  /// when no flight is even of the right kind.
  final FlightRecord? flight;

  /// What [flight] lacks.
  final List<String> problems;

  /// Whether [flight] was instruction that the instructor has not signed.
  final bool unsigned;

  @override
  bool get met => flight != null && problems.isEmpty;

  @override
  double get fraction => met ? 1 : 0;
}

class EitherAmount extends Amount {
  const EitherAmount(this.options);

  final List<RequirementProgress> options;

  /// Those with every requirement inside them met as well.
  static bool _whole(RequirementProgress option) =>
      option.withNested.every((r) => r.met || r.optional);

  @override
  bool get met => options.any(_whole);

  @override
  double get fraction => met
      ? 1
      : options.map((o) => o.amount.fraction).fold(0, (a, b) => a > b ? a : b);
}

/// The versions of [goals] in force on [date], one per id, in their own order.
List<ExperienceGoal> goalsInForce(
  Iterable<ExperienceGoal> goals,
  CalendarDate date,
) {
  final byId = <String, ExperienceGoal>{};
  for (final goal in goals) {
    if (goal.effectiveFrom > date) continue;
    final known = byId[goal.id];
    if (known == null || goal.effectiveFrom > known.effectiveFrom) {
      byId[goal.id] = goal;
    }
  }
  return byId.values.toList();
}

/// Measures a logbook against goals of one jurisdiction.
///
/// It never counts what the records do not settle: time that needs a signature
/// or a missing fact is listed as not counted, with the reason. EASA dual
/// counts without a signature, and is marked as unsigned. The one exception is what the pilot carried over from a paper logbook, which has no
/// flights to look into; see [Assumption].
class ExperienceEvaluator {
  const ExperienceEvaluator({
    required this.flights,
    required this.aerodromes,
    required this.today,
    this.sessions = const [],
    this.starting,
    this.licenceLevels = const {},
  });

  /// Read under the jurisdiction of the goals, see [projectRecords].
  final List<ProjectedRecord> flights;
  final List<SimulatorSession> sessions;
  final StartingTotals? starting;
  final AerodromeDirectory aerodromes;
  final CalendarDate today;
  final Set<LicenceLevel> licenceLevels;

  GoalProgress evaluate(ExperienceGoal goal) =>
      GoalProgress(goal, _all(goal.requirements, goal.jurisdictionId, null));

  List<RequirementProgress> _all(
    List<ExperienceRequirement> requirements,
    String jurisdictionId,
    AircraftGroup? group,
  ) => [
    for (final requirement in requirements)
      if (!requirement.unlessLevels.any(licenceLevels.contains))
        measure(requirement, jurisdictionId, within: group),
  ];

  /// One requirement and those inside it, all of it [within] one class or type
  /// where that is already settled.
  RequirementProgress measure(
    ExperienceRequirement requirement,
    String jurisdictionId, {
    AircraftGroup? within,
  }) {
    final assumptions = <Assumption>{};
    final matcher = _Matcher(
      requirement,
      jurisdictionId,
      from: requirement.withinMonths == null
          ? null
          : today.addMonths(-requirement.withinMonths!),
      group: within,
      assumptions: assumptions,
    );
    // Take-offs, landings and single flights are not in starting totals, so
    // those in the old logbook alone are missing.
    if (starting case final starting?
        when requirement.measure is StopsMeasure ||
            requirement.measure is SingleFlightMeasure) {
      if (matcher.from == null || matcher.from! <= starting.upTo) {
        assumptions.add(Assumption.startingMissing);
      }
    }
    final amount = switch (requirement.measure) {
      HoursMeasure(:final target) => _time(target, matcher),
      final StopsMeasure stops => CountAmount(
        target: stops.target,
        shares: matcher.stops(flights, stops),
      ),
      final SingleFlightMeasure test => _bestFlight(matcher, test),
      EitherMeasure(:final options) => EitherAmount(
        _all(options, jurisdictionId, within),
      ),
    };
    return RequirementProgress(
      requirement: requirement,
      amount: amount,
      group: matcher.group,
      assumptions: assumptions,
      ofWhich: _all(requirement.ofWhich, jurisdictionId, matcher.group),
    );
  }

  TimeAmount _time(FlightDuration target, _Matcher matcher) {
    final requirement = matcher.requirement;
    final carried = _carried(matcher);
    final added = carried == null
        ? flights
        : [
            for (final flight in flights)
              if (!starting!.covers(flight.$1.flight)) flight,
          ];
    return TimeAmount(
      target: target,
      shares: matcher.time(added),
      usesStarting: carried != null,
      carried: carried,
      capped: [
        for (final credit in requirement.credits)
          ?_credit(credit, matcher, added),
        ?_simulator(matcher),
      ],
    );
  }

  /// The starting figure this requirement can add. Without one it counts every
  /// flight in the app, those the starting totals include as well.
  FlightDuration? _carried(_Matcher matcher) {
    final starting = this.starting;
    if (starting == null) return null;
    if (matcher.from case final from?) {
      // Undated, so there is no telling how much of it is recent enough.
      if (from <= starting.upTo) {
        matcher.assumptions.add(Assumption.startingMissing);
      }
      return null;
    }
    final requirement = matcher.requirement;
    final figure = switch (requirement.starting) {
      null => null,
      'total' => starting.totalTime,
      'solo' => starting.solo,
      final name => starting.figure(matcher.jurisdictionId, name),
    };
    if (figure == null) {
      matcher.assumptions.add(Assumption.startingMissing);
      return null;
    }
    if (!requirement.aircraft.acceptsAnything) {
      matcher.assumptions.add(Assumption.startingAircraft);
    }
    var carried = figure;
    for (final factor in requirement.time.whereType<QuantityFactor>()) {
      for (final name in factor.except) {
        // Only the figure for the quantity itself can have them taken off it.
        final part = factor.name == requirement.starting
            ? starting.figure(matcher.jurisdictionId, name)
            : null;
        if (part == null) {
          matcher.assumptions.add(Assumption.startingExceptions);
        } else {
          carried = carried - part;
        }
      }
    }
    return carried.isNegative ? FlightDuration.zero : carried;
  }

  CappedTime? _credit(
    TimeCredit credit,
    _Matcher matcher,
    List<ProjectedRecord> flights,
  ) {
    final shares = matcher.forCredit(credit).time(flights);
    if (shares.isEmpty) return null;
    final logged = FlightDuration.sum([
      for (final share in shares)
        if (share.counted) share.value,
    ]);
    return CappedTime(
      title: credit.title,
      limit: credit.upTo,
      logged: logged,
      credited: _least(logged, credit.upTo),
      pending: FlightDuration.sum([
        for (final share in shares)
          if (!share.counted) share.value,
      ]),
      unsigned: FlightDuration.sum([
        for (final share in shares)
          if (share.counted && share.unsigned) share.value,
      ]),
      simulator: false,
    );
  }

  /// The alternative that gives the most.
  CappedTime? _simulator(_Matcher matcher) {
    CappedTime? best;
    for (final allowance in matcher.requirement.simulators) {
      final credit = _allowed(allowance, matcher);
      if (credit != null && (best == null || credit.credited > best.credited)) {
        best = credit;
      }
    }
    return best;
  }

  CappedTime? _allowed(SimulatorAllowance allowance, _Matcher matcher) {
    final aircraft = allowance.aircraft ?? matcher.requirement.aircraft;
    final devices = allowance.devices.isEmpty
        ? [DeviceAllowance(FstdQualificationLevel.values.toSet())]
        : allowance.devices;
    // Per kind of device, in an approved course and not.
    final approved = List.filled(devices.length, FlightDuration.zero);
    final other = List.filled(devices.length, FlightDuration.zero);
    var logged = FlightDuration.zero;
    var pending = FlightDuration.zero;

    for (final session in sessions) {
      if (session.role != SessionRole.pilot) continue;
      if (matcher.from case final from? when session.date < from) continue;
      final instructed =
          session.supervisor?.capacity == InstructorCapacity.flightInstructor;
      if (allowance.instruction && !instructed) continue;
      final fits = _fits(
        aircraft,
        session.device.represents.toAircraft(),
        matcher.jurisdictionId,
      );
      if (fits != null && fits != _unknown) continue;
      final qualification =
          session.device.qualifications[matcher.jurisdictionId];
      if (qualification?.qualified == false) continue;
      final level = qualification?.level;
      final device = level == null
          ? (qualification != null && allowance.devices.isEmpty ? 0 : null)
          : devices.indexWhere((d) => d.levels.contains(level));
      if (device == -1) continue;

      final time = allowance.instrumentTime
          ? session.instrumentTime
          : session.totalTime;
      if (time == FlightDuration.zero) continue;
      final signed =
          !allowance.instruction ||
          session.countersignature?.status == CountersignatureStatus.signed;
      if (time == null || device == null || !signed || fits == _unknown) {
        pending += time ?? session.totalTime;
        continue;
      }
      logged += time;
      final into = session.approvedCourse == true ? approved : other;
      into[device] += time;
    }
    if (logged == FlightDuration.zero && pending == FlightDuration.zero) {
      return null;
    }

    var approvedTotal = FlightDuration.zero;
    var otherTotal = FlightDuration.zero;
    for (final (i, device) in devices.indexed) {
      final limit = device.upTo;
      final fromApproved = _least(approved[i], limit);
      approvedTotal += fromApproved;
      otherTotal += _least(
        other[i],
        limit == null ? null : limit - fromApproved,
      );
    }
    // The higher limit is for the approved course, so other time cannot use it.
    final credited = _least(
      approvedTotal + _least(otherTotal, allowance.upTo ?? FlightDuration.zero),
      allowance.approvedCourseUpTo ?? allowance.upTo,
    );
    return CappedTime(
      title: null,
      limit:
          allowance.approvedCourseUpTo == null ||
              approvedTotal > FlightDuration.zero
          ? allowance.limit
          : allowance.upTo ?? FlightDuration.zero,
      logged: logged,
      credited: credited,
      pending: pending,
      simulator: true,
    );
  }

  SingleFlightAmount _bestFlight(_Matcher matcher, SingleFlightMeasure test) {
    FlightRecord? best;
    List<String>? problems;
    double furthest = 0;
    var unsigned = false;
    for (final (record, result) in flights) {
      final match = matcher.match(record, result);
      if (match == null || match.most == 0) continue;
      final distance = totalRouteDistanceNm(record.flight, aerodromes) ?? 0;
      final lacks = [
        if (match.least == 0) ?match.reason,
        ..._problems(record.flight, test, match, distance),
      ];
      final better =
          problems == null ||
          lacks.length < problems.length ||
          lacks.length == problems.length && distance > furthest;
      if (better) {
        best = record;
        problems = lacks;
        furthest = distance;
        unsigned = match.unsigned;
      }
    }
    return SingleFlightAmount(
      flight: best,
      problems: problems ?? const [],
      unsigned: unsigned,
    );
  }

  List<String> _problems(
    Flight flight,
    SingleFlightMeasure test,
    _Match match,
    double routeNm,
  ) {
    // A point with no position makes every distance too short.
    final incomplete = flight.route.any(
      (identifier) => aerodromes.byIcao(identifier) == null,
    );
    String? distance(String what, DistanceTest? test, double? nm) =>
        test == null || (nm != null && test.passes(nm))
        ? null
        : nm == null || incomplete
        ? 'the position of an aerodrome is not known'
        : '$what ${test.describe(nm)}, needs ${test.target}';

    final landedAt = {
      for (final identifier in flight.route.skip(1)) identifier.toUpperCase(),
    };
    final fullStops =
        flight.landings.dayFullStop + flight.landings.nightFullStop;
    String? stops(String what, int found, int? needed, int fullStopsNeeded) {
      if (needed == null) return null;
      if (found < needed) return '$found of $needed $what';
      if (fullStopsNeeded == 0 || fullStops >= fullStopsNeeded) return null;
      return flight.landingTypesRecorded
          ? 'too few of the landings were full stops'
          : 'not recorded which landings were full stops';
    }

    final hours = test.hours;
    final kinds = {for (final a in flight.approaches) a.type}.length;
    return [
      if (hours != null && match.least > 0 && match.least < hours.inMinutes)
        'too short: ${FlightDuration(match.least).toHoursMinutes()} of '
            '${hours.toHoursMinutes()}',
      ?distance('route of', test.route, routeNm),
      if (test.furthest != null)
        ?distance(
          'furthest landing at',
          test.furthest,
          furthestLandingDistanceFromDepartureNm(flight, aerodromes),
        ),
      if (test.leg != null)
        ?distance('longest leg of', test.leg, longestLegNm(flight, aerodromes)),
      // The route says where the aircraft landed, but not which landings were
      // full stops. The last one always is, so a flight that ends where it began
      // spends one there. The same reasoning as in easaCrossCountryTime.
      ?stops(
        'landings at other aerodromes',
        aerodromesVisitedOtherThanDeparture(flight).length,
        test.otherAerodromes,
        (test.otherAerodromes ?? 0) +
            (flight.route.firstOrNull == flight.route.lastOrNull ? 1 : 0),
      ),
      ?stops(
        'landing points',
        landedAt.length,
        test.landingPoints,
        test.fullStops ? test.landingPoints ?? 0 : 0,
      ),
      if (test.vfr &&
          (flight.ifrFlightPlanFiled ||
              (flight.ifrTime ?? FlightDuration.zero) > FlightDuration.zero))
        'flown under IFR',
      if (test.ifrPlan && !flight.ifrFlightPlanFiled) 'no IFR flight plan',
      if (test.approachKinds case final needed? when kinds < needed)
        '$kinds of $needed kinds of approach',
      if (test.approachAtEachLanding &&
          !landedAt.every(
            (icao) => flight.approaches.any(
              (a) => a.aerodromeIcao.toUpperCase() == icao,
            ),
          ))
        'no approach recorded at every airport',
    ];
  }
}

FlightDuration _least(FlightDuration value, FlightDuration? limit) =>
    limit == null || value < limit ? value : limit;

/// The class or type everything has to be in.
typedef AircraftGroup = ({String grouping, String? name});

/// How much of a flight meets every condition, in minutes: at least [least]
/// and at most [most]. It is [unsigned] if any of it is instruction that counts
/// without the instructor's signature.
typedef _Match = ({int least, int most, String? reason, bool unsigned});

const _unknown = 'not recorded whether the aircraft qualifies';

/// Null if [aircraft] passes, [_unknown] if the records do not say, and anything
/// else if it does not.
String? _fits(AircraftFilter filter, Aircraft aircraft, String jurisdictionId) {
  if (filter.categories.isNotEmpty &&
      !filter.categories.contains(aircraft.category)) {
    return 'other category';
  }
  if (filter.engines case final engines?
      when (engines == Engines.multi) != (aircraft.engineCount > 1)) {
    return 'other number of engines';
  }
  if (filter.requires.isEmpty ||
      filter.orEngineTypes.contains(aircraft.engineType)) {
    return null;
  }
  final recorded = aircraft.requiredQualifications[jurisdictionId];
  if (recorded == null) return _unknown;
  return recorded.containsAll(filter.requires) ? null : 'not equipped';
}

/// Finds the flights, and the part of each, that a requirement is about.
class _Matcher {
  _Matcher(
    this.requirement,
    this.jurisdictionId, {
    required this.from,
    required this.group,
    required this.assumptions,
  }) : factors = requirement.time,
       aircraft = requirement.aircraft;

  _Matcher._credit(_Matcher of, TimeCredit credit)
    : requirement = of.requirement,
      jurisdictionId = of.jurisdictionId,
      from = of.from,
      group = null,
      assumptions = of.assumptions,
      factors = credit.time,
      aircraft = credit.aircraft;

  _Matcher forCredit(TimeCredit credit) => _Matcher._credit(this, credit);

  final ExperienceRequirement requirement;
  final String jurisdictionId;
  final CalendarDate? from;
  final Set<Assumption> assumptions;
  final List<TimeFactor> factors;
  final AircraftFilter aircraft;

  /// Set by [time] for a requirement that is about one class.
  AircraftGroup? group;

  List<FlightShare<FlightDuration>> time(List<ProjectedRecord> flights) {
    if (requirement.inOne case final grouping? when group == null) {
      group = (
        grouping: grouping,
        name: _largestGroup(aircraftGroupings[grouping]!, flights),
      );
    }
    final shares = <FlightShare<FlightDuration>>[];
    for (final (record, result) in flights) {
      final match = this.match(record, result);
      if (match == null || match.most == 0) continue;
      if (match.least > 0 && match.least < match.most) {
        assumptions.add(Assumption.overlap);
      }
      shares.add(
        match.least > 0
            ? FlightShare(
                record,
                FlightDuration(match.least),
                unsigned: match.unsigned,
              )
            : FlightShare(
                record,
                FlightDuration(match.most),
                notCounted: match.reason,
              ),
      );
    }
    return shares;
  }

  /// The class with the most time that certainly counts.
  String? _largestGroup(
    AircraftGrouping grouping,
    List<ProjectedRecord> flights,
  ) {
    final minutes = <String, int>{};
    for (final (record, result) in flights) {
      final match = this.match(record, result);
      if (match == null || match.least == 0) continue;
      if (groupOf(grouping, record.flight, record.aircraft) case final name?) {
        minutes[name] = (minutes[name] ?? 0) + match.least;
      }
    }
    if (minutes.isEmpty) return null;
    return minutes.entries.reduce((a, b) => b.value > a.value ? b : a).key;
  }

  List<FlightShare<int>> stops(
    List<ProjectedRecord> flights,
    StopsMeasure measure,
  ) {
    final shares = <FlightShare<int>>[];
    for (final (record, result) in flights) {
      final flight = record.flight;
      final counts = measure.landings ? flight.landings : flight.takeoffs;
      final fullStops =
          counts.nightFullStop + (measure.night ? 0 : counts.dayFullStop);
      final touchAndGoes =
          counts.nightTouchAndGo + (measure.night ? 0 : counts.dayTouchAndGo);
      final unsorted = measure.fullStop && !flight.landingTypesRecorded;
      final count = measure.fullStop && !unsorted
          ? fullStops
          : fullStops + touchAndGoes;
      if (count == 0) continue;
      final match = this.match(record, result);
      if (match == null || match.most == 0) continue;
      shares.add(
        FlightShare(
          record,
          count,
          notCounted: match.least == 0
              ? match.reason
              : unsorted
              ? 'Not recorded which landings were full stops'
              : null,
          unsigned: match.unsigned,
        ),
      );
    }
    return shares;
  }

  /// Null for a flight this has nothing to do with.
  _Match? match(FlightRecord record, ProjectionResult result) {
    if (from case final from? when flightDate(record) < from) return null;
    final fits = _fits(aircraft, record.aircraft, jurisdictionId);
    if (fits != null && fits != _unknown) return null;
    var reason = fits == null
        ? null
        : 'Not recorded whether ${record.aircraft.registration} meets the '
              'requirement. Check its details under Aircraft';
    if (group case (:final grouping, :final name?)) {
      final of = aircraftGroupings[grouping]!;
      final own = groupOf(of, record.flight, record.aircraft);
      if (own == null) {
        // Something else altogether is no candidate for this class.
        if (!_couldBe(of, record.aircraft, name)) return null;
        reason ??= 'Not recorded which class or type this flight was in';
      } else if (own != name) {
        return null;
      }
    }

    final whole =
        (result['flightTime']?.value ?? record.flight.blockTime).inMinutes;
    var least = whole;
    var most = whole;
    var unsigned = false;
    for (final factor in factors) {
      final part = _part(factor, record.flight, result, whole);
      if (part.most == 0) return null;
      // Two parts of one flight share at least what does not fit side by side.
      least += part.least - whole;
      if (part.most < most) most = part.most;
      if (part.least == 0) reason ??= part.reason;
      if (part.unsigned) unsigned = true;
    }
    if (reason != null || least < 0) least = 0;
    return (
      least: least,
      most: most,
      reason: least > 0
          ? null
          : reason ??
                'The logbook does not say whether these parts of the flight '
                    'were at the same time',
      unsigned: unsigned,
    );
  }

  static bool _couldBe(AircraftGrouping of, Aircraft aircraft, String name) {
    final groups = of(aircraft);
    return groups.isEmpty || groups.contains(name);
  }

  _Match _part(
    TimeFactor factor,
    Flight flight,
    ProjectionResult result,
    int whole,
  ) {
    switch (factor) {
      case SoleOccupantFactor():
        final minutes = flight.capacity.soleOccupant ? whole : 0;
        return (least: minutes, most: minutes, reason: null, unsigned: false);
      case QuantityFactor(:final name, :final except):
        final excluded = except.any(
          (other) => _quantity(other, result, whole).most > 0,
        );
        return excluded
            ? (least: 0, most: 0, reason: null, unsigned: false)
            : _quantity(name, result, whole);
      case AnyOfFactor(:final factors):
        // The longest of them. Adding them up would count an hour twice that
        // is both PIC and dual, as under §61.51(e)(1)(i).
        _Match best = (least: 0, most: 0, reason: null, unsigned: false);
        for (final option in factors) {
          final part = _part(option, flight, result, whole);
          best = (
            least: part.least > best.least ? part.least : best.least,
            most: part.most > best.most ? part.most : best.most,
            reason: best.reason ?? part.reason,
            // An hour that also counts some other way, such as FAA PIC, does
            // not depend on the signature.
            unsigned: part.least > best.least
                ? part.unsigned
                : best.unsigned && (part.unsigned || part.least < best.least),
          );
        }
        return best;
      case OutsideFactor(:final name):
        final part = _quantity(name, result, whole);
        return (
          least: whole - part.most,
          most: whole - part.least,
          reason: part.reason,
          unsigned: false,
        );
    }
  }

  /// A quantity that cannot be relied on is somewhere between nothing and its
  /// value, or the whole flight where it has none.
  _Match _quantity(String name, ProjectionResult result, int whole) {
    final quantity = result[name];
    if (quantity == null) {
      throw ArgumentError.value(
        name,
        'name',
        'no quantity of ${result.jurisdictionId} is called this',
      );
    }
    final value = quantity.value.inMinutes;
    final minutes = value < whole ? value : whole;
    return quantity.creditable
        ? (
            least: minutes,
            most: minutes,
            reason: null,
            unsigned: quantity.unsigned,
          )
        : (
            least: 0,
            most: value == 0 ? whole : minutes,
            reason: quantity.explanation,
            unsigned: false,
          );
  }
}
