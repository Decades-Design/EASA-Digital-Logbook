import 'dart:io';

import 'package:easa_digital_log/domain/currency/currency_rule.dart';
import 'package:easa_digital_log/domain/currency/currency_rule_evaluator.dart';
import 'package:easa_digital_log/domain/currency/currency_rule_yaml.dart';
import 'package:easa_digital_log/domain/currency/evaluation_subject.dart';
import 'package:easa_digital_log/domain/currency/held_record.dart';
import 'package:easa_digital_log/domain/model/aircraft.dart';
import 'package:easa_digital_log/domain/model/calendar_date.dart';
import 'package:easa_digital_log/domain/model/flight.dart';
import 'package:easa_digital_log/domain/model/flight_duration.dart';
import 'package:easa_digital_log/domain/model/fstd.dart';
import 'package:easa_digital_log/domain/model/simulator_session.dart';
import 'package:easa_digital_log/domain/repository/flight_read_repository.dart';
import 'package:easa_digital_log/domain/repository/simulator_session_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import '../currency_test_helpers.dart';

const _asOf = CalendarDate(2026, 6, 1);
const _day = CircuitCounts(dayFullStop: 1);
const _night = CircuitCounts(nightFullStop: 1);

CurrencyRule _load(String name) =>
    parseCurrencyRuleYaml(File('assets/rules/easa/$name').readAsStringSync());

HeldRecord _held(String rating, {bool expired = false}) => HeldRecord(
  kind: 'rating.eu.easa.part-fcl.$rating',
  validFrom: const CalendarDate(2024, 1, 1),
  validUntil: expired
      ? const CalendarDate(2026, 5, 31)
      : const CalendarDate(2027, 1, 1),
);

final _sepLand = _held('classRating.SEP(land)');

FlightRecord _flight(
  int daysAgo, {
  CircuitCounts takeoffs = _day,
  CircuitCounts landings = _day,
  Aircraft? aircraft,
  bool multiPilot = false,
}) {
  final flight = currencyTestFlight(
    date: _asOf.addDays(-daysAgo),
    takeoffs: takeoffs,
    landings: landings,
  );
  return currencyTestRecord(
    '$daysAgo',
    flight.copyWith(
      capacity: flight.capacity.copyWith(multiPilotOperation: multiPilot),
    ),
    aircraft: aircraft,
  );
}

/// Three take-offs and landings, the last at night.
SimulatorSessionRecord _session(
  FstdQualificationLevel level, {
  int engineCount = 1,
  bool multiPilot = false,
}) => SimulatorSessionRecord(
  id: 'session',
  session: SimulatorSession(
    date: _asOf.addDays(-10),
    device: Fstd(
      name: 'Test device',
      represents: RepresentedAircraft(
        category: testAircraft.category,
        engineType: testAircraft.engineType,
        engineCount: engineCount,
        operatingSurface: testAircraft.operatingSurface,
        requiresMultiCrew: false,
      ),
      qualifications: {'eu.easa.part-fcl': FstdQualification(level: level)},
    ),
    totalTime: const FlightDuration(60),
    role: SessionRole.pilot,
    multiPilotOperation: multiPilot,
    takeoffs: const CircuitCounts(dayFullStop: 2, nightFullStop: 1),
    landings: const CircuitCounts(dayFullStop: 2, nightFullStop: 1),
  ),
);

void main() {
  bool met(
    CurrencyRule rule,
    List<FlightRecord> flights, {
    List<HeldRecord>? held,
    List<SimulatorSessionRecord> sessions = const [],
    Aircraft aircraft = testAircraft,
    bool multiPilot = false,
  }) => const CurrencyRuleEvaluator()
      .evaluateRequirement(
        rule.requirement,
        EvaluationSubject(
          referenceAircraft: aircraft,
          multiPilotOperation: multiPilot,
          flights: flights,
          sessions: sessions,
          heldRecords: held ?? [_sepLand],
        ),
        _asOf,
      )
      .satisfied;

  group('FCL.060(b)(1) passenger recency', () {
    final rule = _load('fcl060_b1_passenger_recency.yaml');

    test('metadata matches the regulation', () {
      expect(rule.citation, 'FCL.060(b)(1)');
      expect(rule.effectiveFrom, const CalendarDate(2026, 2, 18));
    });

    test('3 of each, the oldest exactly 90 days back: satisfied', () {
      expect(met(rule, [_flight(90), _flight(60), _flight(30)]), isTrue);
    });

    test('91 days back is outside the window', () {
      expect(met(rule, [_flight(91), _flight(60), _flight(30)]), isFalse);
    });

    test('3 landings with only 2 take-offs: unsatisfied', () {
      expect(
        met(rule, [
          _flight(30),
          _flight(20),
          _flight(10, takeoffs: const CircuitCounts()),
        ]),
        isFalse,
      );
    });

    test('recent flying does not make up for an expired rating', () {
      final flights = [_flight(30), _flight(20), _flight(10)];
      expect(
        met(
          rule,
          flights,
          held: [_held('classRating.SEP(land)', expired: true)],
        ),
        isFalse,
      );
      expect(
        met(rule, flights, held: [_held('classRating.MEP(land)')]),
        isFalse,
      );
    });

    test('another class does not count', () {
      final twin = testAircraft.copyWith(
        registration: 'G-TWIN',
        engineCount: 2,
      );
      expect(
        met(rule, [
          for (final d in [30, 20, 10]) _flight(d, aircraft: twin),
        ]),
        isFalse,
      );
    });

    test('SEP(land) and SEP(sea) are separate classes', () {
      final seaplane = testAircraft.copyWith(
        registration: 'G-SEA',
        operatingSurface: OperatingSurface.sea,
      );
      expect(
        met(rule, [
          for (final d in [30, 20, 10]) _flight(d, aircraft: seaplane),
        ]),
        isFalse,
      );
    });

    test('an electric single is in the SEP class', () {
      final electric = testAircraft.copyWith(
        registration: 'G-ELEC',
        engineType: EngineType.electric,
      );
      expect(
        met(rule, [
          for (final d in [30, 20, 10]) _flight(d, aircraft: electric),
        ]),
        isTrue,
      );
    });
  });

  group('FCL.060(b)(2) night passenger recency', () {
    final rule = _load('fcl060_b2_night_passenger_recency.yaml');
    final day = [_flight(30), _flight(20), _flight(10)];
    final night = _flight(5, takeoffs: _night, landings: _night);

    test('metadata matches the regulation, and the id has not changed', () {
      expect(rule.citation, 'FCL.060(b)(2)');
      expect(rule.id, 'eu.easa.fcl060.b3_night_passenger_recency');
    });

    test('one night take-off and landing among three: satisfied', () {
      expect(met(rule, [_flight(30), _flight(20), night]), isTrue);
    });

    test('a night landing without a night take-off: unsatisfied', () {
      expect(met(rule, [...day, _flight(5, landings: _night)]), isFalse);
    });

    test('a valid IR stands in for the night flying', () {
      expect(
        met(rule, day, held: [_sepLand, _held('instrumentRating.IR')]),
        isTrue,
      );
    });

    test('no IR, an expired one, or a BIR does not', () {
      expect(met(rule, day), isFalse);
      for (final rating in [
        _held('instrumentRating.IR', expired: true),
        _held('instrumentRating.BIR'),
      ]) {
        expect(met(rule, day, held: [_sepLand, rating]), isFalse);
      }
    });

    test('(b)(1) still applies: two landings are not enough', () {
      expect(met(rule, [_flight(30), night]), isFalse);
    });
  });

  group('single-pilot and multi-pilot operations', () {
    final dayRule = _load('fcl060_b1_passenger_recency.yaml');
    final nightRule = _load('fcl060_b2_night_passenger_recency.yaml');
    final multi = [
      for (final d in [30, 20, 10]) _flight(d, multiPilot: true),
    ];

    test('(b)(1): recent in one does not make the pilot recent in the '
        'other', () {
      expect(met(dayRule, multi, multiPilot: true), isTrue);
      expect(met(dayRule, multi), isFalse);
      final single = [_flight(31), _flight(21), _flight(11)];
      expect(met(dayRule, single), isTrue);
      expect(met(dayRule, single, multiPilot: true), isFalse);
    });

    test('(b)(1): the two are not added together', () {
      final mixed = [_flight(40), _flight(35), multi.first];
      expect(met(dayRule, mixed), isFalse);
      expect(met(dayRule, mixed, multiPilot: true), isFalse);
    });

    test('a simulator session counts for the form it was flown in', () {
      final session = _session(
        FstdQualificationLevel.fullFlightSimulatorLevelD,
        multiPilot: true,
      );
      expect(
        met(dayRule, const [], sessions: [session], multiPilot: true),
        isTrue,
      );
      expect(met(dayRule, const [], sessions: [session]), isFalse);
    });

    test('a flight in an aircraft needing two pilots is multi-pilot, even '
        'where an import did not say so', () {
      final airliner = testAircraft.copyWith(
        requiresMultiCrew: true,
        typeRatingDesignator: 'A320',
      );
      final flights = [
        for (final d in [30, 20, 10]) _flight(d, aircraft: airliner),
      ];
      expect(
        met(
          dayRule,
          flights,
          aircraft: airliner,
          multiPilot: true,
          held: [_held('typeRating.A320')],
        ),
        isTrue,
      );
    });

    test('(b)(2): the night take-off and landing have to be in the same form '
        'as the three of (b)(1)', () {
      FlightRecord night({required bool multiPilot}) => _flight(
        5,
        takeoffs: _night,
        landings: _night,
        multiPilot: multiPilot,
      );
      final single = [_flight(31), _flight(21), _flight(11)];
      expect(met(nightRule, [...single, night(multiPilot: false)]), isTrue);
      expect(met(nightRule, [...single, night(multiPilot: true)]), isFalse);
      expect(
        met(nightRule, [...multi, night(multiPilot: true)], multiPilot: true),
        isTrue,
      );
      // An IR stands in for the night ones in either form, (b)(2)(ii).
      final ir = [_sepLand, _held('instrumentRating.IR')];
      expect(met(nightRule, multi, held: ir, multiPilot: true), isTrue);
      expect(met(nightRule, multi, held: ir), isFalse);
    });
  });

  group('FCL.040 ratings valid', () {
    final rule = _load('fcl040_ratings_valid.yaml');

    test('satisfied while every rating is, unsatisfied once one lapses', () {
      expect(
        met(rule, const [], held: [_sepLand, _held('instrumentRating.IR')]),
        isTrue,
      );
      expect(
        met(
          rule,
          const [],
          held: [_sepLand, _held('instrumentRating.IR', expired: true)],
        ),
        isFalse,
      );
    });

    test('a renewed rating is not held back by its old record', () {
      expect(
        met(
          rule,
          const [],
          held: [_held('classRating.SEP(land)', expired: true), _sepLand],
        ),
        isTrue,
      );
    });
  });

  for (final name in [
    'fcl060_b1_passenger_recency.yaml',
    'fcl060_b2_night_passenger_recency.yaml',
  ]) {
    test('$name counts a full flight simulator of the class and no other '
        'device', () {
      final rule = _load(name);
      bool counts(SimulatorSessionRecord session) =>
          met(rule, const [], sessions: [session]);
      const ffs = FstdQualificationLevel.fullFlightSimulatorLevelD;
      expect(counts(_session(ffs)), isTrue);
      expect(counts(_session(ffs, engineCount: 2)), isFalse);
      expect(
        counts(_session(FstdQualificationLevel.flightTrainingDeviceLevel2)),
        isFalse,
      );
    });
  }
}
