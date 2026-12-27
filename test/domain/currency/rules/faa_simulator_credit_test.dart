import 'dart:io';

import 'package:easa_digital_log/domain/currency/currency_rule_evaluator.dart';
import 'package:easa_digital_log/domain/currency/currency_rule_loader.dart';
import 'package:easa_digital_log/domain/currency/currency_rule_yaml.dart';
import 'package:easa_digital_log/domain/currency/evaluation_subject.dart';
import 'package:easa_digital_log/domain/currency/rule_result.dart';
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

const _faa = 'us.faa.part61';
const _easa = 'eu.easa.part-fcl';
const _today = CalendarDate(2026, 12, 27);

const _landings = 'us.faa.61_57_a.takeoff_landing_currency';
const _night = 'us.faa.61_57_b.night_takeoff_landing_currency';
const _tailwheel = 'us.faa.61_57_a2.tailwheel_takeoff_landing_currency';
const _instrument = 'us.faa.61_57_c.instrument_currency';

final _twin = testAircraft.copyWith(registration: 'N-TWIN', engineCount: 2);

Fstd _device(
  FstdQualificationLevel? level, {
  bool? approvedForLandings = true,
  int engineCount = 2,
  String authority = _faa,
  bool qualified = true,
}) => Fstd(
  name: 'Test device',
  represents: RepresentedAircraft(
    category: AircraftCategory.aeroplane,
    engineType: EngineType.piston,
    engineCount: engineCount,
    operatingSurface: OperatingSurface.land,
    requiresMultiCrew: false,
  ),
  qualifications: {
    authority: FstdQualification(
      qualified: qualified,
      level: level,
      approvedForLandings: approvedForLandings,
    ),
  },
);

const _ffs = FstdQualificationLevel.fullFlightSimulatorLevelC;
const _ftd = FstdQualificationLevel.flightTrainingDeviceLevel6;
const _atd = FstdQualificationLevel.advancedAviationTrainingDevice;

/// Three day landings and three in the §61.57(b) period, all as sole
/// manipulator, in an approved course.
SimulatorSession _circuits(Fstd device) => SimulatorSession(
  date: const CalendarDate(2026, 12, 1),
  device: device,
  totalTime: const FlightDuration(120),
  role: SessionRole.pilot,
  multiPilotOperation: false,
  soleManipulator: true,
  approvedCourse: true,
  takeoffs: const CircuitCounts(nightFullStop: 3),
  landings: const CircuitCounts(nightFullStop: 3),
  nightCurrencyTakeoffs: 3,
  nightCurrencyLandings: 3,
);

SimulatorSession _approaches(Fstd device, {int count = 6}) => SimulatorSession(
  date: const CalendarDate(2026, 11, 1),
  device: device,
  totalTime: const FlightDuration(120),
  instrumentTime: const FlightDuration(120),
  role: SessionRole.pilot,
  multiPilotOperation: false,
  approaches: [
    Approach(
      type: ApproachType.ils,
      aerodromeIcao: 'KXXX',
      runway: '01',
      count: count,
      flownOnInstruments: true,
    ),
  ],
  holdingProceduresCount: 1,
  trackingPerformed: true,
);

final _loader = CurrencyRuleLoader.fromYaml([
  for (final file in Directory('assets/rules/faa').listSync())
    if (file is File) file.readAsStringSync(),
]);

RuleResult _evaluate(
  String ruleId,
  List<SimulatorSession> sessions, {
  List<FlightRecord> flights = const [],
  Aircraft? aircraft,
}) => const CurrencyRuleEvaluator()
    .evaluateRule(
      _loader.resolve(ruleId, _today),
      EvaluationSubject(
        flights: flights,
        sessions: [
          for (final (i, session) in sessions.indexed)
            SimulatorSessionRecord(id: 'session $i', session: session),
        ],
        referenceAircraft: aircraft ?? _twin,
      ),
      _today,
    )
    .result;

void main() {
  bool met(String ruleId, SimulatorSession session, {Aircraft? aircraft}) =>
      _evaluate(ruleId, [session], aircraft: aircraft).satisfied;

  group('§61.57(a)(3) and (b)(2), take-offs and landings', () {
    test('by day a simulator or a training device counts, by night only a '
        'simulator, and an aviation training device never', () {
      for (final (level, day, night) in [
        (_ffs, true, true),
        (_ftd, true, false),
        (_atd, false, false),
      ]) {
        final session = _circuits(_device(level));
        expect(met(_landings, session), day, reason: '$level by day');
        expect(met(_night, session), night, reason: '$level by night');
      }
    });

    test('only in the class the device represents', () {
      final session = _circuits(_device(_ffs));
      expect(met(_landings, session, aircraft: testAircraft), isFalse);
      expect(
        met(
          _landings,
          _circuits(_device(_ffs, engineCount: 1)),
          aircraft: testAircraft,
        ),
        isTrue,
      );
    });

    test('never for a tailwheel aeroplane', () {
      final tailwheel = _twin.copyWith(
        requiredQualifications: const {
          _faa: {AircraftQualification.faaTailwheel},
        },
      );
      expect(
        met(_tailwheel, _circuits(_device(_ffs)), aircraft: tailwheel),
        isFalse,
      );
    });

    test('an EASA qualification gives no FAA credit, but leaves the question '
        'open', () {
      final result = _evaluate(_landings, [
        _circuits(_device(_ffs, authority: _easa)),
      ]);
      expect(result.satisfied, isFalse);
      expect(result.unconfirmedFlightIds, ['session 0']);
    });

    test('a device the authority never qualified is ruled out, not listed to '
        'confirm', () {
      final result = _evaluate(_landings, [
        _circuits(
          _device(null).copyWith(
            qualifications: const {_faa: FstdQualification(qualified: false)},
          ),
        ),
      ]);
      expect(result.satisfied, isFalse);
      expect(result.unconfirmedFlightIds, isEmpty);
    });

    test('what the session rules out does not count, and what it leaves out is '
        'listed to confirm', () {
      final full = _circuits(_device(_ffs));
      for (final (ruledOut, unsaid) in [
        (
          _circuits(_device(_ffs, approvedForLandings: false)),
          _circuits(_device(_ffs, approvedForLandings: null)),
        ),
        (
          full.copyWith(approvedCourse: false),
          full.copyWith(approvedCourse: null),
        ),
        (
          full.copyWith(soleManipulator: false),
          full.copyWith(soleManipulator: null),
        ),
        (_circuits(_device(_atd)), _circuits(_device(null))),
        // Said not to be qualified, against no level given.
        (
          _circuits(_device(null, qualified: false, approvedForLandings: null)),
          _circuits(_device(null)),
        ),
      ]) {
        final no = _evaluate(_landings, [ruledOut]);
        expect(no.satisfied, isFalse);
        expect(no.unconfirmedFlightIds, isEmpty);

        final unknown = _evaluate(_landings, [unsaid]);
        expect(unknown.satisfied, isFalse);
        expect(unknown.unconfirmedFlightIds, ['session 0']);
        expect(unknown.unconfirmedFact, UnconfirmedFact.simulatorDetails);
      }
    });

    test('not as the instructor', () {
      final session = _circuits(
        _device(_ffs),
      ).copyWith(role: SessionRole.instructor);
      expect(met(_landings, session), isFalse);
    });

    test('mixes with flights, and names both', () {
      final session = _circuits(_device(_ffs)).copyWith(
        takeoffs: const CircuitCounts(dayFullStop: 2),
        landings: const CircuitCounts(dayFullStop: 2),
      );
      final result = _evaluate(
        _landings,
        [session],
        flights: [
          currencyTestRecord(
            'flight',
            currencyTestFlight(
              date: const CalendarDate(2026, 12, 10),
              takeoffs: const CircuitCounts(dayFullStop: 1),
              landings: const CircuitCounts(dayFullStop: 1),
            ),
            aircraft: _twin,
          ),
        ],
      );
      expect(result.satisfied, isTrue);
      expect(result.contributingFlightIds.toSet(), {'flight', 'session 0'});
    });
  });

  group('§61.57(c)(2), instrument tasks', () {
    test('all three kinds of device count, in any mix', () {
      for (final level in [_ffs, _ftd, _atd]) {
        expect(met(_instrument, _approaches(_device(level))), isTrue);
      }
      expect(
        _evaluate(_instrument, [
          _approaches(_device(_atd), count: 3),
          _approaches(_device(_ftd), count: 3),
        ]).satisfied,
        isTrue,
      );
    });

    test('only for the category the device represents', () {
      final helicopter = testAircraft.copyWith(
        category: AircraftCategory.helicopter,
      );
      expect(
        met(_instrument, _approaches(_device(_atd)), aircraft: helicopter),
        isFalse,
      );
    });

    test('a session that never says it was on instruments is listed', () {
      final session = _approaches(_device(_atd)).copyWith(
        instrumentTime: null,
        approaches: const [
          Approach(
            type: ApproachType.ils,
            aerodromeIcao: 'KXXX',
            runway: '01',
            count: 6,
          ),
        ],
      );
      final result = _evaluate(_instrument, [session]);
      expect(result.satisfied, isFalse);
      expect(result.unconfirmedFlightIds, ['session 0']);
    });

    test('the proficiency check itself cannot be in an aviation training '
        'device (§61.57(d)(2)(ii))', () {
      for (final (level, counts) in [(_ftd, true), (_atd, false)]) {
        final session = _approaches(_device(level), count: 1).copyWith(
          alternativeComplianceEvents: const {
            AlternativeComplianceEvent.faaInstrumentProficiencyCheck,
          },
        );
        expect(met(_instrument, session), counts, reason: '$level');
      }
    });
  });

  group('the simulator field', () {
    String rule(String simulator, {String jurisdiction = _faa}) =>
        '''
id: test.rule
jurisdiction: $jurisdiction
citation: "test"
title: "Test"
effective_from: 2011-01-01
requirement:
  kind: flight_event_count
  event: landings
  count: 1
  window: {kind: rolling_days, days: 90}
$simulator
''';
    final subject = EvaluationSubject(
      flights: [
        currencyTestRecord(
          'flight',
          currencyTestFlight(
            date: const CalendarDate(2026, 12, 10),
            landings: const CircuitCounts(dayFullStop: 1),
          ),
        ),
      ],
      sessions: [
        SimulatorSessionRecord(
          id: 'session',
          session: _circuits(_device(_ffs)),
        ),
      ],
    );
    List<String> counted(String yaml) => const CurrencyRuleEvaluator()
        .evaluateRule(parseCurrencyRuleYaml(yaml), subject, _today)
        .result
        .contributingFlightIds;

    test('left out, only flights count; with only, only sessions', () {
      expect(counted(rule('')), ['flight']);
      expect(
        counted(
          rule('  simulator: {devices: [full_flight_simulator], only: true}'),
        ),
        ['session'],
      );
    });

    test('a single level can be named, and the rule reads its own '
        "authority's qualification", () {
      const yaml =
          '  simulator: {devices: [fullFlightSimulatorLevelC], only: true}';
      expect(counted(rule(yaml)), ['session']);
      expect(counted(rule(yaml, jurisdiction: _easa)), isEmpty);
      expect(
        counted(
          rule(
            '  simulator: {devices: [fullFlightSimulatorLevelD], only: true}',
          ),
        ),
        isEmpty,
      );
    });

    test('a mistake fails at load, naming the rule', () {
      for (final yaml in [
        '  simulator: {devices: [nope]}',
        '  simulator: {}',
        '  simulator: {devices: [full_flight_simulator], only: 3}',
      ]) {
        expect(
          () => parseCurrencyRuleYaml(rule(yaml)),
          throwsA(
            isA<FormatException>().having(
              (e) => e.message,
              'message',
              contains('test.rule'),
            ),
          ),
          reason: yaml,
        );
      }
    });
  });
}
