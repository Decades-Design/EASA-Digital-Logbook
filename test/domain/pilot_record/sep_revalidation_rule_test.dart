import 'dart:io';

import 'package:easa_digital_log/domain/currency/currency_rule_evaluator.dart';
import 'package:easa_digital_log/domain/currency/currency_rule_yaml.dart';
import 'package:easa_digital_log/domain/currency/evaluation_subject.dart';
import 'package:easa_digital_log/domain/currency/held_record.dart';
import 'package:easa_digital_log/domain/model/aircraft.dart';
import 'package:easa_digital_log/domain/model/calendar_date.dart';
import 'package:easa_digital_log/domain/model/countersignature.dart';
import 'package:easa_digital_log/domain/model/flight.dart';
import 'package:easa_digital_log/domain/model/instructor_presence.dart';
import 'package:easa_digital_log/domain/model/pilot_capacity.dart';
import 'package:easa_digital_log/domain/repository/flight_read_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import '../currency/currency_test_helpers.dart';

const _prefix = 'rating.eu.easa.part-fcl.classRating';
const _expiry = CalendarDate(2025, 1, 1);
const _asOf = CalendarDate(2024, 12, 15);

HeldRecord _rating(String designator, {CalendarDate until = _expiry}) =>
    HeldRecord(
      kind: '$_prefix.$designator',
      validFrom: const CalendarDate(2023, 1, 1),
      validUntil: until,
    );

PilotCapacity _dual({
  bool instructed = true,
  CountersignatureStatus status = CountersignatureStatus.signed,
}) => PilotCapacity(
  commandAuthority: false,
  soleManipulator: true,
  soleOccupant: false,
  multiPilotOperation: false,
  additionalCrewRequiredByRule: false,
  actingAsInstructor: false,
  actingAsExaminer: false,
  picusClaimed: false,
  picInterventionNotRequired: false,
  instructor: InstructorPresence(
    capacity: InstructorCapacity.flightInstructor,
    influencedFlight: instructed,
    name: 'A. Instructor',
  ),
  countersignature: Countersignature(status: status),
);

final _sea = testAircraft.copyWith(
  registration: 'G-SEA',
  operatingSurface: OperatingSurface.sea,
);
final _tmg = testAircraft.copyWith(
  registration: 'G-TMG',
  category: AircraftCategory.touringMotorGlider,
);
final _mep = testAircraft.copyWith(registration: 'G-MEP', engineCount: 2);
final _helicopter = testAircraft.copyWith(
  registration: 'G-HELI',
  category: AircraftCategory.helicopter,
);

var _nextId = 0;

/// [count] one-hour flights as PIC with [circuits] take-offs and landings
/// each, on consecutive days from [from].
List<FlightRecord> _pic(
  int count, {
  CalendarDate from = const CalendarDate(2024, 3, 1),
  Aircraft? aircraft,
  int circuits = 1,
}) => [
  for (var i = 0; i < count; i++)
    currencyTestRecord(
      '${_nextId++}',
      currencyTestFlight(
        date: from.addDays(i),
        takeoffs: CircuitCounts(dayFullStop: circuits),
        landings: CircuitCounts(dayFullStop: circuits),
      ),
      aircraft: aircraft,
    ),
];

FlightRecord _refresher({
  PilotCapacity? capacity,
  CalendarDate date = const CalendarDate(2024, 6, 1),
  Aircraft? aircraft,
}) => currencyTestRecord(
  '${_nextId++}',
  currencyTestFlight(date: date, capacity: capacity ?? _dual()),
  aircraft: aircraft,
);

FlightRecord _test(
  AlternativeComplianceEvent event, {
  CalendarDate date = const CalendarDate(2024, 11, 1),
  AssessmentResult? result = AssessmentResult.passed,
  Aircraft? aircraft,
}) => currencyTestRecord(
  '${_nextId++}',
  currencyTestFlight(
    date: date,
    alternativeComplianceEvents: {event},
    capacity: _dual(instructed: false),
  ).copyWith(assessmentResult: result),
  aircraft: aircraft,
);

const _check = AlternativeComplianceEvent.easaClassRatingProficiencyCheck;

void main() {
  final rule = parseCurrencyRuleYaml(
    File(
      'assets/rules/easa/fcl740a_sep_land_revalidation.yaml',
    ).readAsStringSync(),
  );

  bool met(
    List<FlightRecord> flights, {
    List<HeldRecord>? held,
    CalendarDate asOf = _asOf,
  }) => const CurrencyRuleEvaluator()
      .evaluateRequirement(
        rule.requirement,
        EvaluationSubject(
          referenceAircraft: testAircraft,
          flights: flights,
          heldRecords: held ?? [_rating('SEP(land)')],
        ),
        asOf,
      )
      .satisfied;

  test('metadata matches the regulation', () {
    expect(rule.citation, 'FCL.740.A(b)');
    expect(rule.effectiveFrom, const CalendarDate(2024, 8, 14));
  });

  test('nothing flown: unsatisfied', () => expect(met(const []), isFalse));

  group('proficiency check (FCL.740.A(b)(1)(i))', () {
    test('passed in the last 3 months before expiry: satisfied', () {
      expect(met([_test(_check)]), isTrue);
    });

    test('earlier than that, failed, or with no result: unsatisfied', () {
      expect(
        met([_test(_check, date: const CalendarDate(2024, 9, 30))]),
        isFalse,
      );
      for (final result in [
        null,
        AssessmentResult.partiallyPassed,
        AssessmentResult.failed,
      ]) {
        expect(
          met([_test(_check, result: result)]),
          isFalse,
          reason: '$result',
        );
      }
    });

    test('in another class: unsatisfied', () {
      expect(met([_test(_check, aircraft: _mep)]), isFalse);
    });
  });

  group('experience (FCL.740.A(b)(1)(ii))', () {
    test('12 hours, 12 of each, and signed refresher training: satisfied', () {
      expect(met([..._pic(12), _refresher()]), isTrue);
    });

    test('hours count on a flight with no landing by this pilot', () {
      expect(
        met([..._pic(6, circuits: 2), ..._pic(6, circuits: 0), _refresher()]),
        isTrue,
      );
    });

    test('any one part missing: unsatisfied', () {
      final cases = {
        'no refresher': _pic(12),
        'only 11 hours': [..._pic(10, circuits: 2), _refresher()],
        'only 11 landings': [
          ..._pic(11),
          ..._pic(1, circuits: 0),
          _refresher(),
        ],
        'only 5 hours as PIC': [
          ..._pic(5, circuits: 3),
          for (var i = 0; i < 7; i++) _refresher(),
        ],
        'flown before the last 12 months': [
          ..._pic(12, from: const CalendarDate(2023, 12, 1)),
          _refresher(),
        ],
      };
      for (final MapEntry(key: reason, value: flights) in cases.entries) {
        expect(met(flights), isFalse, reason: reason);
      }
    });

    test('the refresher needs an instructor who instructed and signed', () {
      for (final capacity in [
        _dual(instructed: false),
        _dual(status: CountersignatureStatus.pending),
      ]) {
        expect(met([..._pic(12), _refresher(capacity: capacity)]), isFalse);
      }
    });

    test('a test passed in any aeroplane replaces the refresher', () {
      for (final event in [
        _check,
        AlternativeComplianceEvent.easaSkillTest,
        AlternativeComplianceEvent.easaAssessmentOfCompetence,
      ]) {
        final date = const CalendarDate(2024, 5, 1);
        expect(
          met([..._pic(12), _test(event, date: date, aircraft: _mep)]),
          isTrue,
          reason: '$event',
        );
        expect(
          met([..._pic(12), _test(event, date: date, aircraft: _helicopter)]),
          isFalse,
          reason: '$event in a helicopter',
        );
        expect(
          met([
            ..._pic(12),
            _test(event, date: date, result: AssessmentResult.failed),
          ]),
          isFalse,
          reason: '$event failed',
        );
      }
    });
  });

  group('SEP(land) and TMG together (FCL.740.A(b)(2))', () {
    final flights = [
      ..._pic(6),
      ..._pic(6, aircraft: _tmg),
      _refresher(aircraft: _tmg),
    ];

    test('counts for a pilot holding both, not for one holding SEP only', () {
      expect(
        met(flights, held: [_rating('SEP(land)'), _rating('TMG')]),
        isTrue,
      );
      expect(met(flights), isFalse);
    });

    test('a check in the TMG revalidates both', () {
      final check = [_test(_check, aircraft: _tmg)];
      expect(met(check, held: [_rating('SEP(land)'), _rating('TMG')]), isTrue);
      expect(met(check), isFalse);
    });
  });

  group('SEP(land) and SEP(sea) together (FCL.740.A(b)(4))', () {
    final both = [_rating('SEP(land)'), _rating('SEP(sea)')];

    test('12 hours between them with 6 take-offs and landings in each', () {
      final flights = [..._pic(6), ..._pic(6, aircraft: _sea), _refresher()];
      expect(met(flights, held: both), isTrue);
      expect(met(flights), isFalse, reason: 'SEP(sea) not held');
    });

    test('5 in one of them is not enough', () {
      expect(
        met([..._pic(8), ..._pic(5, aircraft: _sea), _refresher()], held: both),
        isFalse,
      );
    });
  });

  test('a rating that has expired cannot be revalidated', () {
    expect(
      met([
        ..._pic(12),
        _refresher(),
        _test(_check),
      ], asOf: const CalendarDate(2025, 1, 2)),
      isFalse,
    );
  });
}
