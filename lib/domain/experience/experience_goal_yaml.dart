import 'package:yaml/yaml.dart';

import '../model/aircraft.dart';
import '../model/calendar_date.dart';
import '../model/flight_duration.dart';
import '../model/fstd.dart';
import '../pilot_record/held_rating.dart';
import '../pilot_record/licence.dart';
import 'aircraft_grouping.dart';
import 'experience_goal.dart';

/// Parses one `assets/goals/` file. A key it does not know is an error, as is
/// anything missing: a requirement read wrongly would tell a pilot they have
/// hours they do not.
///
/// Throws [FormatException] naming the goal and the place in it.
ExperienceGoal parseExperienceGoalYaml(String content) {
  final yaml = loadYaml(content);
  if (yaml is! YamlMap) {
    throw const FormatException('An experience goal must be a map');
  }
  final id = yaml['id'];
  if (id is! String) throw const FormatException('Experience goal has no "id"');

  final map = _Reader(yaml, 'Experience goal "$id"')
    ..allow(const {
      'id',
      'jurisdiction',
      'title',
      'subtitle',
      'citation',
      'effective_from',
      'held_when',
      'requirements',
      'check_yourself',
    });
  final held = map.optionalMap('held_when')
    ?..allow(const {'level', 'rating', 'designator'});
  return ExperienceGoal(
    id: id,
    jurisdictionId: map.string('jurisdiction'),
    title: map.string('title'),
    subtitle: map.optionalString('subtitle'),
    citation: map.string('citation'),
    effectiveFrom: CalendarDate.parse(map.string('effective_from')),
    heldWhen: held == null
        ? const HeldWhen()
        : HeldWhen(
            licenceLevels: held.enums('level', LicenceLevel.values),
            ratings: held.enums('rating', HeldRatingKind.values),
            designators: held.strings('designator').toSet(),
          ),
    requirements: _requirements(map, 'requirements'),
    checkYourself: map.strings('check_yourself'),
  );
}

List<ExperienceRequirement> _requirements(_Reader map, String key) {
  final list = [for (final item in map.maps(key)) _requirement(item)];
  if (list.isEmpty) throw map.error('"$key" is empty or missing');
  return list;
}

const _measures = ['hours', 'takeoffs', 'landings', 'flight', 'either'];

ExperienceRequirement _requirement(_Reader map) {
  final title = map.string('title');
  map = map.at('"$title"');
  final measures = _measures.where(map.has).toList();
  if (measures.length != 1) {
    throw map.error('needs exactly one of ${_measures.join(', ')}');
  }
  final kind = measures.single;
  map.allow({
    'title',
    'citation',
    kind,
    'only_if',
    'unless_level',
    'note',
    if (kind != 'either') ...['time', 'aircraft', 'of_which', 'within_months'],
    if (kind == 'hours') ...['in_one', 'credits', 'simulator', 'starting'],
    if (kind == 'takeoffs' || kind == 'landings') 'night',
    if (kind == 'landings') 'full_stop',
  });
  final inOne = map.optionalString('in_one');
  if (inOne != null && !aircraftGroupings.containsKey(inOne)) {
    throw map.error('"in_one" has no grouping called "$inOne"');
  }
  final time = kind == 'either' ? const <TimeFactor>[] : _time(map);
  return ExperienceRequirement(
    title: title,
    citation: map.string('citation'),
    measure: switch (kind) {
      'hours' => HoursMeasure(map.hours('hours')),
      'flight' => _singleFlight(map.map('flight')),
      'either' => EitherMeasure(_requirements(map, 'either')),
      _ => StopsMeasure(
        map.integer(kind),
        landings: kind == 'landings',
        night: map.flag('night'),
        fullStop: map.flag('full_stop'),
      ),
    },
    time: time,
    aircraft: _aircraft(map.optionalMap('aircraft')),
    inOne: inOne,
    credits: [for (final item in map.maps('credits')) _credit(item)],
    simulators: [for (final item in map.maps('simulator')) _simulator(item)],
    starting: map.optionalString('starting'),
    withinMonths: map.optionalInteger('within_months'),
    onlyIf: map.optionalString('only_if'),
    unlessLevels: map.enums('unless_level', LicenceLevel.values),
    ofWhich: map.has('of_which') ? _requirements(map, 'of_which') : const [],
    note: map.optionalString('note'),
  );
}

List<TimeFactor> _time(_Reader map, [String key = 'time']) {
  final items = map.list(key);
  if (items.isEmpty) throw map.error('"$key" is empty or missing');
  return [
    for (final item in items)
      switch (item) {
        'soleOccupant' => const SoleOccupantFactor(),
        final String name => QuantityFactor(name),
        final YamlMap yaml => _factor(_Reader(yaml, '${map.where}, "$key"')),
        _ => throw map.error('"$key" cannot contain "$item"'),
      },
  ];
}

TimeFactor _factor(_Reader map) {
  if (map.has('any_of')) {
    map.allow(const {'any_of'});
    return AnyOfFactor(_time(map, 'any_of'));
  }
  if (map.has('outside')) {
    map.allow(const {'outside'});
    return OutsideFactor(map.string('outside'));
  }
  map.allow(const {'quantity', 'except'});
  return QuantityFactor(map.string('quantity'), except: map.strings('except'));
}

AircraftFilter _aircraft(_Reader? map) {
  if (map == null) return const AircraftFilter();
  map.allow(const {'category', 'engines', 'requires', 'or_engine'});
  return AircraftFilter(
    categories: map.enums('category', AircraftCategory.values),
    engines: map.has('engines') ? map.oneOf('engines', Engines.values) : null,
    requires: map.enums('requires', AircraftQualification.values),
    orEngineTypes: map.enums('or_engine', EngineType.values),
  );
}

TimeCredit _credit(_Reader map) {
  map.allow(const {'title', 'up_to', 'time', 'aircraft'});
  return TimeCredit(
    title: map.string('title'),
    upTo: map.hours('up_to'),
    time: _time(map),
    aircraft: _aircraft(map.map('aircraft')),
  );
}

SimulatorAllowance _simulator(_Reader map) {
  map.allow(const {
    'up_to',
    'approved_course_up_to',
    'time',
    'instruction',
    'aircraft',
    'devices',
  });
  if (!map.has('up_to') && !map.has('approved_course_up_to')) {
    throw map.error('a simulator allowance needs a limit');
  }
  return SimulatorAllowance(
    upTo: map.has('up_to') ? map.hours('up_to') : null,
    approvedCourseUpTo: map.has('approved_course_up_to')
        ? map.hours('approved_course_up_to')
        : null,
    instrumentTime: switch (map.string('time')) {
      'instrument' => true,
      'total' => false,
      final other => throw map.error('simulator "time" cannot be "$other"'),
    },
    instruction: map.flag('instruction'),
    aircraft: map.has('aircraft') ? _aircraft(map.map('aircraft')) : null,
    devices: [
      for (final item in map.maps('devices'))
        DeviceAllowance(
          _levels(item..allow(const {'types', 'up_to'})),
          upTo: item.has('up_to') ? item.hours('up_to') : null,
        ),
    ],
  );
}

const _deviceTypes = {
  'ffs': {
    FstdQualificationLevel.fullFlightSimulatorLevelA,
    FstdQualificationLevel.fullFlightSimulatorLevelB,
    FstdQualificationLevel.fullFlightSimulatorLevelC,
    FstdQualificationLevel.fullFlightSimulatorLevelD,
  },
  'ftd': {
    FstdQualificationLevel.flightTrainingDeviceLevel1,
    FstdQualificationLevel.flightTrainingDeviceLevel2,
    FstdQualificationLevel.flightTrainingDeviceLevel3,
    FstdQualificationLevel.flightTrainingDeviceLevel4,
    FstdQualificationLevel.flightTrainingDeviceLevel5,
    FstdQualificationLevel.flightTrainingDeviceLevel6,
    FstdQualificationLevel.flightTrainingDeviceLevel7,
  },
  'fnpt_i': {FstdQualificationLevel.flightNavigationProceduresTrainerLevel1},
  'fnpt_ii': {
    FstdQualificationLevel.flightNavigationProceduresTrainerLevel2,
    FstdQualificationLevel.flightNavigationProceduresTrainerLevel2Mcc,
  },
  'bitd': {FstdQualificationLevel.basicInstrumentTrainingDevice},
  'batd': {FstdQualificationLevel.basicAviationTrainingDevice},
  'aatd': {FstdQualificationLevel.advancedAviationTrainingDevice},
};

Set<FstdQualificationLevel> _levels(_Reader map) => {
  for (final type in map.strings('types'))
    ...(_deviceTypes[type] ??
        (throw map.error('there is no device type "$type"'))),
};

SingleFlightMeasure _singleFlight(_Reader map) {
  map.allow(const {
    'hours',
    'route_km',
    'route_nm',
    'route_nm_over',
    'furthest_nm',
    'furthest_nm_over',
    'leg_nm_over',
    'other_aerodromes',
    'landing_points',
    'full_stops',
    'vfr',
    'ifr_plan',
    'approach_kinds',
    'approach_at_each_landing',
  });
  DistanceTest? distance(String name) {
    final keys = [
      '${name}_km',
      '${name}_nm',
      '${name}_nm_over',
    ].where(map.has).toList();
    if (keys.isEmpty) return null;
    if (keys.length > 1) throw map.error('has two limits for "$name"');
    return DistanceTest(
      map.number(keys.single),
      km: keys.single.endsWith('_km'),
      orEqual: !keys.single.endsWith('_over'),
    );
  }

  return SingleFlightMeasure(
    hours: map.has('hours') ? map.hours('hours') : null,
    route: distance('route'),
    furthest: distance('furthest'),
    leg: distance('leg'),
    otherAerodromes: map.optionalInteger('other_aerodromes'),
    landingPoints: map.optionalInteger('landing_points'),
    fullStops: map.flag('full_stops'),
    vfr: map.flag('vfr'),
    ifrPlan: map.flag('ifr_plan'),
    approachKinds: map.optionalInteger('approach_kinds'),
    approachAtEachLanding: map.flag('approach_at_each_landing'),
  );
}

/// A map that knows where it is, so every error can say so.
class _Reader {
  const _Reader(this._yaml, this.where);

  final YamlMap _yaml;
  final String where;

  FormatException error(String problem) => FormatException('$where: $problem');

  _Reader at(String place) => _Reader(_yaml, '$where, $place');

  bool has(String key) => _yaml.containsKey(key);

  void allow(Set<String> keys) {
    for (final key in _yaml.keys) {
      if (!keys.contains(key)) throw error('does not take "$key" here');
    }
  }

  T _value<T>(String key, String kind) => switch (_yaml[key]) {
    final T value => value,
    null => throw error('"$key" is missing'),
    _ => throw error('"$key" must be $kind'),
  };

  String string(String key) => _value(key, 'text');
  String? optionalString(String key) => has(key) ? string(key) : null;
  int integer(String key) => _value(key, 'a whole number');
  int? optionalInteger(String key) => has(key) ? integer(key) : null;
  double number(String key) => _value<num>(key, 'a number').toDouble();
  FlightDuration hours(String key) =>
      FlightDuration((number(key) * 60).round());
  bool flag(String key) => has(key) && _value<bool>(key, 'true or false');
  _Reader map(String key) => _Reader(_value(key, 'a map'), where);
  _Reader? optionalMap(String key) => has(key) ? map(key) : null;

  List<Object?> list(String key) =>
      has(key) ? _value<YamlList>(key, 'a list') : const [];

  List<String> strings(String key) => [
    for (final item in list(key))
      item is String ? item : throw error('"$key" must be a list of text'),
  ];

  /// A single map is a list of one.
  List<_Reader> maps(String key) => [
    for (final item in _yaml[key] is YamlMap ? [_yaml[key]] : list(key))
      item is YamlMap
          ? _Reader(item, where)
          : throw error('"$key" must be a list of maps'),
  ];

  T _named<T extends Enum>(String key, String name, List<T> values) =>
      values.asNameMap()[name] ?? (throw error('"$key" cannot be "$name"'));

  T oneOf<T extends Enum>(String key, List<T> values) =>
      _named(key, string(key), values);

  Set<T> enums<T extends Enum>(String key, List<T> values) => {
    for (final name in strings(key)) _named(key, name, values),
  };
}
