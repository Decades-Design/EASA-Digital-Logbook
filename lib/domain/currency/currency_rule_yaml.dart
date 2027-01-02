import 'package:yaml/yaml.dart';

import '../model/aircraft.dart';
import '../model/calendar_date.dart';
import '../model/flight_duration.dart';
import '../model/fstd.dart';
import 'currency_rule.dart';
import 'flight_condition.dart';
import 'rule_window.dart';
import 'simulator_credit.dart';

/// Parses one `assets/rules/*.yaml` document into a [CurrencyRule] — #40.
///
/// Validation happens here, in Dart, the same way
/// `parseJurisdictionProfileYaml` validates jurisdiction profiles: every
/// failure is a [FormatException] naming the rule id (once known) and the
/// offending field, never a silent default. `currency_rule.schema.json`
/// (published alongside this file) exists for editor autocomplete and as an
/// independently-checked cross-reference — see the test that asserts the
/// two agree on which fields are required — not as the enforcement
/// mechanism itself.
CurrencyRule parseCurrencyRuleYaml(String yamlContent) {
  final yaml = loadYaml(yamlContent);
  if (yaml is! YamlMap) {
    throw const FormatException('Currency rule YAML must be a map');
  }

  final id = _requiredString(yaml, 'id', 'currency rule');
  final jurisdictionId = _requiredString(yaml, 'jurisdiction', id);
  final citation = _requiredString(yaml, 'citation', id);
  final title = _requiredString(yaml, 'title', id);
  final effectiveFrom = _requiredDate(yaml, 'effective_from', id);
  final expiresOn = _optionalDate(yaml, 'expires_on', id);

  final requirementYaml = yaml['requirement'];
  if (requirementYaml is! YamlMap) {
    throw FormatException('Currency rule "$id" is missing a "requirement" map');
  }
  final requirement = _parseRequirement(requirementYaml, id, jurisdictionId);

  return CurrencyRule(
    id: id,
    jurisdictionId: jurisdictionId,
    citation: citation,
    title: title,
    effectiveFrom: effectiveFrom,
    expiresOn: expiresOn,
    requirement: requirement,
    appliesTo: _parseAppliesTo(yaml, id),
  );
}

RuleApplicability? _parseAppliesTo(YamlMap yaml, String ruleId) {
  if (!yaml.containsKey('applies_to')) return null;
  final map = _requiredMap(yaml, 'applies_to', ruleId);

  final forEach = map.containsKey('for_each_held_record')
      ? _requiredStrings(map, 'for_each_held_record', ruleId)
      : const <String>[];
  if (forEach.isNotEmpty && map.containsKey('any_held_record')) {
    throw FormatException(
      'Currency rule "$ruleId": applies_to takes "any_held_record" or '
      '"for_each_held_record", not both',
    );
  }
  final held = forEach.isEmpty
      ? _requiredStrings(map, 'any_held_record', ruleId)
      : const <String>[];

  final basisMustHold = <String, List<String>>{};
  if (map.containsKey('basis_must_hold')) {
    final basis = _requiredMap(map, 'basis_must_hold', ruleId);
    for (final key in basis.keys) {
      if (key is! String) {
        throw FormatException(
          'Currency rule "$ruleId": "basis_must_hold" keys must be '
          'jurisdiction ids, got "$key"',
        );
      }
      basisMustHold[key] = _requiredStrings(
        basis,
        key,
        ruleId,
        context: 'basis_must_hold',
      );
    }
  }

  Aircraft? referenceClass;
  if (map.containsKey('reference_class')) {
    final ref = _requiredMap(map, 'reference_class', ruleId);
    referenceClass = Aircraft(
      registration: '',
      manufacturer: '',
      model: '',
      category: _enumValue(AircraftCategory.values, ref, 'category', ruleId)!,
      engineType: _enumValue(EngineType.values, ref, 'engine_type', ruleId)!,
      engineCount: _requiredInt(ref, 'engine_count', ruleId),
      operatingSurface: _enumValue(
        OperatingSurface.values,
        ref,
        'operating_surface',
        ruleId,
      )!,
      requiresMultiCrew: false,
    );
  }

  return RuleApplicability(
    anyHeldRecord: held,
    forEachHeldRecord: forEach,
    licenceBasis: map.containsKey('licence_basis')
        ? _requiredString(map, 'licence_basis', ruleId, context: 'applies_to')
        : null,
    alsoHeldRecords: map.containsKey('also_held_records')
        ? _requiredStrings(map, 'also_held_records', ruleId)
        : const [],
    alsoAnyHeldRecord: map.containsKey('also_any_held_record')
        ? _requiredStrings(map, 'also_any_held_record', ruleId)
        : const [],
    unlessHeldRecords: map.containsKey('unless_held_records')
        ? _requiredStrings(map, 'unless_held_records', ruleId)
        : const [],
    basisMustHold: basisMustHold,
    aircraftRequires: _enumValue(
      AircraftQualification.values,
      map,
      'aircraft_requires',
      ruleId,
      optional: true,
    ),
    aircraftDoesNotRequire: _enumValue(
      AircraftQualification.values,
      map,
      'aircraft_does_not_require',
      ruleId,
      optional: true,
    ),
    aircraftIs: map.containsKey('aircraft_is')
        ? _aircraftTrait(
            _requiredString(map, 'aircraft_is', ruleId, context: 'applies_to'),
            ruleId,
          )
        : null,
    referenceClass: referenceClass,
  );
}

const Map<String, AircraftTrait> _aircraftTraits = {
  'multi_crew': AircraftTrait.multiCrew,
  'faa_multi_crew_or_turbojet': AircraftTrait.faaMultiCrewOrTurbojet,
};

AircraftTrait _aircraftTrait(String value, String ruleId) =>
    _aircraftTraits[value] ??
    (throw FormatException(
      'Currency rule "$ruleId": "aircraft_is" must be one of '
      '${_aircraftTraits.keys.join(', ')}, got "$value"',
    ));

T? _enumValue<T extends Enum>(
  List<T> values,
  YamlMap yaml,
  String key,
  String ruleId, {
  bool optional = false,
}) {
  if (optional && !yaml.containsKey(key)) return null;
  for (final value in values) {
    if (value.name == yaml[key]) return value;
  }
  throw FormatException(
    'Currency rule "$ruleId": "$key" must be one of '
    '${values.map((v) => v.name).join(', ')}, got "${yaml[key]}"',
  );
}

const Map<String, RequirementKind> _requirementKinds = {
  'flight_event_count': RequirementKind.flightEventCount,
  'flight_event_hours': RequirementKind.flightEventHours,
  'held_record_currently_valid': RequirementKind.heldRecordCurrentlyValid,
  'met_within_months': RequirementKind.metWithinMonths,
  'aircraft_rating_currently_valid':
      RequirementKind.aircraftRatingCurrentlyValid,
  'held_records_all_valid': RequirementKind.heldRecordsAllValid,
  'held_records_any_valid': RequirementKind.heldRecordsAnyValid,
  'all_of': RequirementKind.allOf,
  'any_of': RequirementKind.anyOf,
};

Requirement _parseRequirement(
  YamlMap yaml,
  String ruleId,
  String jurisdictionId,
) {
  final kindText = _requiredString(
    yaml,
    'kind',
    ruleId,
    context: 'requirement',
  );
  final kind = _requirementKinds[kindText];
  if (kind == null) {
    throw FormatException(
      'Currency rule "$ruleId": requirement "kind" must be one of '
      '${_requirementKinds.keys.join(', ')}, got "$kindText"',
    );
  }

  switch (kind) {
    case RequirementKind.flightEventCount:
      return Requirement.flightEventCount(
        event: _requiredEvent(yaml, ruleId),
        count: _requiredInt(yaml, 'count', ruleId, context: 'requirement'),
        window: _parseWindow(_requiredMap(yaml, 'window', ruleId), ruleId),
        conditions: _parseConditions(yaml, ruleId),
        simulator: _parseSimulator(yaml, ruleId, jurisdictionId),
      );
    case RequirementKind.flightEventHours:
      return Requirement.flightEventHours(
        event: _requiredEvent(yaml, ruleId),
        hours: _requiredHours(yaml, ruleId),
        window: _parseWindow(_requiredMap(yaml, 'window', ruleId), ruleId),
        conditions: _parseConditions(yaml, ruleId),
      );
    case RequirementKind.heldRecordCurrentlyValid:
      return Requirement.heldRecordCurrentlyValid(
        _requiredString(
          yaml,
          'held_record_kind',
          ruleId,
          context: 'requirement',
        ),
      );
    case RequirementKind.metWithinMonths:
      return Requirement.metWithinMonths(
        _requiredInt(yaml, 'months', ruleId, context: 'requirement'),
        _parseRequirement(
          _requiredMap(yaml, 'requirement', ruleId),
          ruleId,
          jurisdictionId,
        ),
      );
    case RequirementKind.aircraftRatingCurrentlyValid:
      return Requirement.aircraftRatingCurrentlyValid(
        _requiredString(
          yaml,
          'held_record_prefix',
          ruleId,
          context: 'requirement',
        ),
      );
    case RequirementKind.heldRecordsAllValid:
      return Requirement.heldRecordsAllValid(
        _requiredStrings(yaml, 'held_record_kinds', ruleId),
      );
    case RequirementKind.heldRecordsAnyValid:
      return Requirement.heldRecordsAnyValid(
        _requiredStrings(yaml, 'held_record_kinds', ruleId),
      );
    case RequirementKind.allOf:
      return Requirement.allOf(
        _parseSubRequirements(yaml, ruleId, jurisdictionId),
      );
    case RequirementKind.anyOf:
      return Requirement.anyOf(
        _parseSubRequirements(yaml, ruleId, jurisdictionId),
      );
  }
}

List<Requirement> _parseSubRequirements(
  YamlMap yaml,
  String ruleId,
  String jurisdictionId,
) {
  final of = yaml['of'];
  if (of is! YamlList || of.isEmpty) {
    throw FormatException(
      'Currency rule "$ruleId": requirement "of" must be a non-empty list',
    );
  }
  return [
    for (final entry in of)
      if (entry is YamlMap)
        _parseRequirement(entry, ruleId, jurisdictionId)
      else
        throw FormatException(
          'Currency rule "$ruleId": requirement "of" entries must be maps',
        ),
  ];
}

const Map<String, CountableFlightEvent> _events = {
  'landings': CountableFlightEvent.landings,
  'takeoffs': CountableFlightEvent.takeoffs,
  'approaches': CountableFlightEvent.approaches,
  'holding_procedures': CountableFlightEvent.holdingProcedures,
  'tracking_performed': CountableFlightEvent.trackingPerformed,
  'flights': CountableFlightEvent.flights,
  'route_sectors': CountableFlightEvent.routeSectors,
  'ifr_time': CountableFlightEvent.ifrTime,
  'sailplane_tows': CountableFlightEvent.sailplaneTows,
  'banner_tows': CountableFlightEvent.bannerTows,
  'mountain_landings': CountableFlightEvent.mountainLandings,
  'faa_glider_tows': CountableFlightEvent.faaGliderTows,
  'aerotow_launches': CountableFlightEvent.aerotowLaunches,
  'faa_flight_review': CountableFlightEvent.faaFlightReview,
  'faa_instrument_proficiency_check':
      CountableFlightEvent.faaInstrumentProficiencyCheck,
  'faa_practical_test_passed': CountableFlightEvent.faaPracticalTestPassed,
  'faa_proficiency_program_phase':
      CountableFlightEvent.faaProficiencyProgramPhase,
  'faa_pic_proficiency_check_passed':
      CountableFlightEvent.faaPicProficiencyCheckPassed,
  'faa_second_in_command_training':
      CountableFlightEvent.faaSecondInCommandTraining,
  'easa_class_rating_proficiency_check':
      CountableFlightEvent.easaClassRatingProficiencyCheck,
  'easa_instrument_proficiency_check':
      CountableFlightEvent.easaInstrumentProficiencyCheck,
  'easa_mountain_rating_proficiency_check':
      CountableFlightEvent.easaMountainRatingProficiencyCheck,
  'easa_skill_test': CountableFlightEvent.easaSkillTest,
  'easa_assessment_of_competence':
      CountableFlightEvent.easaAssessmentOfCompetence,
};

CountableFlightEvent _requiredEvent(YamlMap yaml, String ruleId) {
  final text = _requiredString(yaml, 'event', ruleId, context: 'requirement');
  final event = _events[text];
  if (event == null) {
    throw FormatException(
      'Currency rule "$ruleId": requirement "event" must be one of '
      '${_events.keys.join(', ')}, got "$text"',
    );
  }
  return event;
}

FlightDuration _requiredHours(YamlMap yaml, String ruleId) {
  final value = yaml['hours'];
  if (value is! num) {
    throw FormatException(
      'Currency rule "$ruleId": requirement is missing a numeric "hours"',
    );
  }
  return FlightDuration.parseDecimalHours(value.toString());
}

const Map<String, WindowAnchor> _anchors = {
  'evaluation_date': WindowAnchor.evaluationDate,
  'held_record_expiry': WindowAnchor.heldRecordExpiry,
};

RuleWindow _parseWindow(YamlMap yaml, String ruleId) {
  final kindText = _requiredString(yaml, 'kind', ruleId, context: 'window');
  switch (kindText) {
    case 'rolling_days':
      return RuleWindow.rollingDays(
        _requiredInt(yaml, 'days', ruleId, context: 'window'),
      );
    case 'calendar_months':
      final anchorText = yaml['anchor'] as String? ?? 'evaluation_date';
      final anchor = _anchors[anchorText];
      if (anchor == null) {
        throw FormatException(
          'Currency rule "$ruleId": window "anchor" must be one of '
          '${_anchors.keys.join(', ')}, got "$anchorText"',
        );
      }
      final anchorHeldRecordKind = yaml['anchor_held_record_kind'] as String?;
      if (anchor == WindowAnchor.heldRecordExpiry &&
          anchorHeldRecordKind == null) {
        throw FormatException(
          'Currency rule "$ruleId": window anchor "held_record_expiry" '
          'requires "anchor_held_record_kind"',
        );
      }
      return RuleWindow.calendarMonths(
        _requiredInt(yaml, 'months', ruleId, context: 'window'),
        anchor: anchor,
        anchorHeldRecordKind: anchorHeldRecordKind,
      );
    case 'rolling_months':
      return RuleWindow.rollingMonths(
        _requiredInt(yaml, 'months', ruleId, context: 'window'),
      );
    case 'since_held_record':
      return RuleWindow.sinceHeldRecord(
        _requiredString(yaml, 'held_record_kind', ruleId, context: 'window'),
      );
    default:
      throw FormatException(
        'Currency rule "$ruleId": window "kind" must be "rolling_days", '
        '"calendar_months", "rolling_months" or "since_held_record", got '
        '"$kindText"',
      );
  }
}

const Map<String, DayNight> _dayNightValues = {
  'day': DayNight.day,
  'night': DayNight.night,
};

const Map<String, LandingType> _landingTypeValues = {
  'full_stop': LandingType.fullStop,
  'touch_and_go': LandingType.touchAndGo,
};

const Map<String, AircraftMatch> _aircraftMatchValues = {
  'same_type': AircraftMatch.sameType,
  'same_class': AircraftMatch.sameClass,
  'same_type_or_class': AircraftMatch.sameTypeOrClass,
  'same_category': AircraftMatch.sameCategory,
  'class_or_type_if_required': AircraftMatch.classOrTypeIfRequired,
};

const Map<String, CapacityRequirement> _capacityValues = {
  'command_authority': CapacityRequirement.commandAuthority,
  'pic_or_under_instruction': CapacityRequirement.picOrUnderInstruction,
};

/// Families of levels, for a rule that names the kind of device. A rule that
/// asks for a particular level names it as [FstdQualificationLevel] does.
const Map<String, String> _deviceFamilies = {
  'full_flight_simulator': 'fullFlightSimulator',
  'flight_training_device': 'flightTrainingDevice',
  'flight_navigation_procedures_trainer': 'flightNavigationProceduresTrainer',
};

Set<FstdQualificationLevel> _deviceLevels(String name, String ruleId) {
  final levels = switch (_deviceFamilies[name]) {
    final prefix? => FstdQualificationLevel.values.where(
      (level) => level.name.startsWith(prefix),
    ),
    null when name == 'aviation_training_device' => const [
      FstdQualificationLevel.basicAviationTrainingDevice,
      FstdQualificationLevel.advancedAviationTrainingDevice,
    ],
    null => FstdQualificationLevel.values.where((level) => level.name == name),
  };
  if (levels.isEmpty) {
    throw FormatException(
      'Currency rule "$ruleId": simulator "devices" has an unknown device '
      '"$name"',
    );
  }
  return levels.toSet();
}

SimulatorCredit? _parseSimulator(
  YamlMap yaml,
  String ruleId,
  String jurisdictionId,
) {
  if (!yaml.containsKey('simulator')) return null;
  final map = _requiredMap(yaml, 'simulator', ruleId);
  bool flag(String key) => switch (map[key]) {
    null => false,
    final bool value => value,
    final other => throw FormatException(
      'Currency rule "$ruleId": simulator "$key" must be true or false, got '
      '"$other"',
    ),
  };
  return SimulatorCredit(
    jurisdictionId: jurisdictionId,
    levels: {
      for (final name in _requiredStrings(map, 'devices', ruleId))
        ..._deviceLevels(name, ruleId),
    },
    only: flag('only'),
    approvedForLandings: flag('approved_for_landings'),
    approvedCourse: flag('approved_course'),
    soleManipulator: flag('sole_manipulator'),
  );
}

List<FlightCondition> _parseConditions(YamlMap yaml, String ruleId) {
  final conditions = yaml['conditions'];
  if (conditions == null) {
    return const [];
  }
  if (conditions is! YamlList) {
    throw FormatException(
      'Currency rule "$ruleId": requirement "conditions" must be a list',
    );
  }
  return [for (final entry in conditions) _parseCondition(entry, ruleId)];
}

FlightCondition _parseCondition(Object? entry, String ruleId) {
  if (entry is! YamlMap) {
    throw FormatException(
      'Currency rule "$ruleId": each entry in "conditions" must be a map',
    );
  }
  final kindText = _requiredString(entry, 'kind', ruleId, context: 'condition');
  switch (kindText) {
    case 'day_night':
      final value = _requiredString(
        entry,
        'value',
        ruleId,
        context: 'condition',
      );
      final dayNight = _dayNightValues[value];
      if (dayNight == null) {
        throw FormatException(
          'Currency rule "$ruleId": condition "value" must be "day" or '
          '"night", got "$value"',
        );
      }
      return FlightCondition.dayNight(dayNight);
    case 'landing_type':
      final value = _requiredString(
        entry,
        'value',
        ruleId,
        context: 'condition',
      );
      final landingType = _landingTypeValues[value];
      if (landingType == null) {
        throw FormatException(
          'Currency rule "$ruleId": condition "value" must be "full_stop" '
          'or "touch_and_go", got "$value"',
        );
      }
      return FlightCondition.landingType(landingType);
    case 'aircraft_match':
      final level = _requiredString(
        entry,
        'level',
        ruleId,
        context: 'condition',
      );
      final match = _aircraftMatchValues[level];
      if (match == null) {
        throw FormatException(
          'Currency rule "$ruleId": condition "level" must be one of '
          '${_aircraftMatchValues.keys.join(', ')}, got "$level"',
        );
      }
      return FlightCondition.aircraftMatch(match);
    case 'same_form_of_operation':
      return FlightCondition.sameFormOfOperation();
    case 'aircraft_is':
      final value = _requiredString(
        entry,
        'value',
        ruleId,
        context: 'condition',
      );
      return FlightCondition.aircraftIs(_aircraftTrait(value, ruleId));
    case 'capacity':
      final value = _requiredString(
        entry,
        'value',
        ruleId,
        context: 'condition',
      );
      final capacity = _capacityValues[value];
      if (capacity == null) {
        throw FormatException(
          'Currency rule "$ruleId": condition "value" must be one of '
          '${_capacityValues.keys.join(', ')}, got "$value"',
        );
      }
      return FlightCondition.capacity(capacity);
    case 'instructor_aboard':
      return FlightCondition.instructorAboard();
    case 'examiner_aboard':
      return FlightCondition.examinerAboard();
    case 'faa_night_currency_window':
      return FlightCondition.faaNightCurrencyWindow();
    case 'instrument_conditions':
      return FlightCondition.instrumentConditions();
    case 'aircraft_qualification':
      return FlightCondition.aircraftQualification(
        _enumValue(AircraftQualification.values, entry, 'value', ruleId)!,
      );
    case 'aircraft_class':
      return FlightCondition.aircraftClass(
        _requiredStrings(entry, 'values', ruleId).toSet(),
      );
    case 'aircraft_category':
      return FlightCondition.aircraftCategory({
        for (final value in _requiredStrings(entry, 'values', ruleId))
          AircraftCategory.values.asNameMap()[value] ??
              (throw FormatException(
                'Currency rule "$ruleId": condition "values" has an unknown '
                'aircraft category "$value"',
              )),
      });
    case 'aircraft_rating':
      return FlightCondition.aircraftRating(
        _requiredString(entry, 'value', ruleId, context: 'condition'),
      );
    case 'instrument_flight':
      return FlightCondition.instrumentFlight();
    case 'combined_with_rating_check':
      return FlightCondition.combinedWithRatingCheck();
    case 'minimum_length':
      return FlightCondition.minimumLength(
        _requiredInt(entry, 'minutes', ruleId, context: 'condition'),
      );
    case 'signed_instruction':
      return FlightCondition.signedInstruction();
    case 'assessment_passed':
      return FlightCondition.assessmentPassed();
    default:
      throw FormatException(
        'Currency rule "$ruleId": condition "kind" must be "day_night", '
        '"landing_type", "aircraft_match", "same_form_of_operation", '
        '"capacity", "instructor_aboard", '
        '"examiner_aboard", "aircraft_qualification", '
        '"faa_night_currency_window", "instrument_conditions", '
        '"aircraft_class", "aircraft_category", "aircraft_rating", '
        '"instrument_flight", "combined_with_rating_check", '
        '"minimum_length", "signed_instruction" or "assessment_passed", got "$kindText"',
      );
  }
}

// ---- Small, shared field-reading helpers. Deliberately not imported from
// test/fixtures/decoders/fixture_fields.dart: that file is test-only, and
// production parsing needs its own error wording (rule id, not fixture
// name).

String _requiredString(
  YamlMap yaml,
  String key,
  String ruleId, {
  String? context,
}) {
  final value = yaml[key];
  if (value is! String || value.isEmpty) {
    final where = context == null
        ? 'Currency rule'
        : 'Currency rule "$ruleId"\'s $context';
    throw FormatException('$where is missing a non-empty "$key"');
  }
  return value;
}

List<String> _requiredStrings(
  YamlMap yaml,
  String key,
  String ruleId, {
  String? context,
}) {
  final values = yaml[key];
  if (values is! YamlList ||
      values.isEmpty ||
      values.any((e) => e is! String || e.isEmpty)) {
    throw FormatException(
      'Currency rule "$ruleId": "${context ?? key}" must be a non-empty list '
      'of strings',
    );
  }
  return values.cast<String>().toList();
}

int _requiredInt(YamlMap yaml, String key, String ruleId, {String? context}) {
  final value = yaml[key];
  if (value is! int) {
    final where = context == null
        ? 'Currency rule "$ruleId"'
        : 'Currency rule "$ruleId"\'s $context';
    throw FormatException('$where is missing an integer "$key"');
  }
  return value;
}

YamlMap _requiredMap(YamlMap yaml, String key, String ruleId) {
  final value = yaml[key];
  if (value is! YamlMap) {
    throw FormatException('Currency rule "$ruleId" is missing a "$key" map');
  }
  return value;
}

CalendarDate _requiredDate(YamlMap yaml, String key, String ruleId) {
  final value = yaml[key];
  if (value is! String) {
    throw FormatException('Currency rule "$ruleId" is missing a "$key" date');
  }
  try {
    return CalendarDate.parse(value);
  } on FormatException {
    throw FormatException(
      'Currency rule "$ruleId": "$key" must be YYYY-MM-DD, got "$value"',
    );
  }
}

CalendarDate? _optionalDate(YamlMap yaml, String key, String ruleId) {
  final value = yaml[key];
  if (value == null) {
    return null;
  }
  if (value is! String) {
    throw FormatException('Currency rule "$ruleId": "$key" must be a date');
  }
  try {
    return CalendarDate.parse(value);
  } on FormatException {
    throw FormatException(
      'Currency rule "$ruleId": "$key" must be YYYY-MM-DD, got "$value"',
    );
  }
}
