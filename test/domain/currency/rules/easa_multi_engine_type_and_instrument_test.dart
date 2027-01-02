import 'dart:io';

import 'package:easa_digital_log/domain/currency/applicable_rules.dart';
import 'package:easa_digital_log/domain/currency/currency_dashboard.dart';
import 'package:easa_digital_log/domain/currency/currency_rule_loader.dart';
import 'package:easa_digital_log/domain/currency/evaluation_subject.dart';
import 'package:easa_digital_log/domain/currency/held_record.dart';
import 'package:easa_digital_log/domain/currency/rule_result.dart';
import 'package:easa_digital_log/domain/model/aircraft.dart';
import 'package:easa_digital_log/domain/model/calendar_date.dart';
import 'package:easa_digital_log/domain/model/countersignature.dart';
import 'package:easa_digital_log/domain/model/flight.dart';
import 'package:easa_digital_log/domain/model/flight_duration.dart';
import 'package:easa_digital_log/domain/model/fstd.dart';
import 'package:easa_digital_log/domain/model/instructor_presence.dart';
import 'package:easa_digital_log/domain/model/pilot_capacity.dart';
import 'package:easa_digital_log/domain/model/simulator_session.dart';
import 'package:easa_digital_log/domain/pilot_record/licence.dart';
import 'package:easa_digital_log/domain/repository/flight_read_repository.dart';
import 'package:easa_digital_log/domain/repository/simulator_session_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import '../currency_test_helpers.dart';

const _easa = 'eu.easa.part-fcl';
const _expiry = CalendarDate(2026, 12, 31);
const _asOf = CalendarDate(2026, 12, 20);
const _inLast3Months = CalendarDate(2026, 11, 10);
const _earlierInTheYear = CalendarDate(2026, 5, 10);

const _ratingCheck = AlternativeComplianceEvent.easaClassRatingProficiencyCheck;
const _irCheck = AlternativeComplianceEvent.easaInstrumentProficiencyCheck;

final _twin = testAircraft.copyWith(registration: 'G-TWIN', engineCount: 2);
final _setAircraft = testAircraft.copyWith(
  registration: 'G-TURB',
  engineType: EngineType.turboprop,
);
final _a320 = testAircraft.copyWith(
  registration: 'G-AIRB',
  engineType: EngineType.turbofan,
  engineCount: 2,
  requiresMultiCrew: true,
  typeRatingDesignator: 'A320',
);
final _b737 = _a320.copyWith(
  registration: 'G-BOEI',
  typeRatingDesignator: 'B737',
);

HeldRecord _rating(String name) => HeldRecord(
  kind: 'rating.$_easa.$name',
  validFrom: const CalendarDate(2025, 12, 31),
  validUntil: _expiry,
);

/// The rows shown for [held], by title, from the shipped rule files.
Map<String, CurrencyDashboardRow> _rows(
  List<String> held, {
  List<FlightRecord> flights = const [],
  List<SimulatorSessionRecord> sessions = const [],
  CalendarDate asOf = _asOf,
}) {
  const licences = [Licence(jurisdictionId: _easa)];
  final records = [for (final name in held) _rating(name)];
  final loader = CurrencyRuleLoader.fromYaml([
    for (final file in Directory('assets/rules/easa').listSync())
      if (file is File) file.readAsStringSync(),
  ]).forHeldRecords(records);
  final dashboard = buildCurrencyDashboard(
    licences: currencyLicences(
      licences: licences,
      rules: applicableRules(
        loader: loader,
        licences: licences,
        heldRecords: records,
        referenceAircraft: testAircraft,
        asOf: asOf,
      ),
      labels: const {},
    ),
    loader: loader,
    subject: EvaluationSubject(
      flights: flights,
      sessions: sessions,
      referenceAircraft: testAircraft,
      multiPilotOperation: false,
      heldRecords: records,
    ),
    asOf: asOf,
  );
  return {for (final row in dashboard.groups.single.rows) row.title: row};
}

PilotCapacity _with(
  InstructorCapacity instructor, {
  bool signed = true,
  bool instructed = true,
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
    capacity: instructor,
    influencedFlight: instructed,
    name: 'A. Person',
  ),
  countersignature: Countersignature(
    status: signed
        ? CountersignatureStatus.signed
        : CountersignatureStatus.pending,
  ),
);

var _nextId = 0;

FlightRecord _flight(
  Aircraft aircraft,
  CalendarDate date, {
  int? sectors,
  PilotCapacity? capacity,
  int minutes = 60,
  Flight Function(Flight flight)? change,
}) {
  var flight = currencyTestFlight(date: date, capacity: capacity);
  flight = flight.copyWith(
    routeSectors: sectors,
    onBlocks: flight.offBlocks!.add(Duration(minutes: minutes)),
  );
  return currencyTestRecord(
    '${_nextId++}',
    change?.call(flight) ?? flight,
    aircraft: aircraft,
  );
}

FlightRecord _check(
  Aircraft aircraft,
  CalendarDate date, {
  Set<AlternativeComplianceEvent> events = const {_ratingCheck},
  int? sectors = 0,
  AssessmentResult? result = AssessmentResult.passed,
}) => _flight(
  aircraft,
  date,
  sectors: sectors,
  capacity: _with(InstructorCapacity.flightExaminer, instructed: false),
  change: (flight) => flight.copyWith(
    alternativeComplianceEvents: events,
    assessmentResult: result,
  ),
);

const _ffs = FstdQualificationLevel.fullFlightSimulatorLevelD;
const _ftd = FstdQualificationLevel.flightTrainingDeviceLevel2;
const _fnpt1 = FstdQualificationLevel.flightNavigationProceduresTrainerLevel1;
const _fnpt2 = FstdQualificationLevel.flightNavigationProceduresTrainerLevel2;

/// A check passed with an examiner in a device representing [aircraft].
SimulatorSessionRecord _simulatorCheck(
  Aircraft aircraft, {
  FstdQualificationLevel level = _ffs,
  Set<AlternativeComplianceEvent> events = const {_ratingCheck},
  int? sectors = 0,
}) => SimulatorSessionRecord(
  id: '${_nextId++}',
  session: SimulatorSession(
    date: _inLast3Months,
    device: Fstd(
      name: 'Test device',
      represents: RepresentedAircraft(
        category: aircraft.category,
        engineType: aircraft.engineType,
        engineCount: aircraft.engineCount,
        operatingSurface: aircraft.operatingSurface,
        requiresMultiCrew: aircraft.requiresMultiCrew,
        typeRatingDesignator: aircraft.typeRatingDesignator,
      ),
      qualifications: {_easa: FstdQualification(level: level)},
    ),
    totalTime: const FlightDuration(240),
    role: SessionRole.pilot,
    multiPilotOperation: false,
    supervisor: const SessionSupervisor(
      capacity: InstructorCapacity.flightExaminer,
    ),
    routeSectors: sectors,
    alternativeComplianceEvents: events,
    assessmentResult: AssessmentResult.passed,
  ),
);

void main() {
  group('one row per rating', () {
    test('each type and multi-engine class has its own, named after it', () {
      final titles = _rows([
        'typeRating.A320',
        'typeRating.B737 300-900',
        'typeRating.Do 328.100',
        'classRating.MEP(land)',
      ]).keys;
      expect(
        titles,
        containsAll([
          'A320 revalidation',
          'B737 300-900 revalidation',
          'Do 328.100 revalidation',
          'MEP(land) revalidation',
        ]),
      );
    });

    test('a pilot with only SEP(land) sees none of the new rules', () {
      expect(
        _rows(['classRating.SEP(land)']).keys,
        unorderedEquals([
          'Ratings valid',
          'Passenger recency',
          'SEP (land) revalidation',
        ]),
      );
    });

    test('flying one type does nothing for another', () {
      final rows = _rows(
        ['typeRating.A320', 'typeRating.B737'],
        flights: [_check(_a320, _inLast3Months, sectors: 1)],
      );
      expect(rows['A320 revalidation']!.evaluation.result.satisfied, isTrue);
      expect(rows['B737 revalidation']!.evaluation.result.satisfied, isFalse);
    });
  });

  for (final (rating, aircraft, other) in [
    ('classRating.MEP(land)', _twin, testAircraft),
    ('typeRating.A320', _a320, _b737),
  ]) {
    group('$rating, FCL.740.A(a)', () {
      CurrencyDashboardRow row(
        List<FlightRecord> flights, {
        CalendarDate asOf = _asOf,
      }) => _rows(
        [rating],
        flights: flights,
        asOf: asOf,
      ).entries.singleWhere((e) => e.key.endsWith(' revalidation')).value;
      bool met(List<FlightRecord> flights) =>
          row(flights).evaluation.result.satisfied;

      test('needs the check and 10 sectors', () {
        final check = _check(aircraft, _inLast3Months);
        final nine = _flight(aircraft, _earlierInTheYear, sectors: 9);
        final one = _flight(aircraft, _earlierInTheYear, sectors: 1);
        expect(met([check, nine, one]), isTrue);
        expect(met([check, nine]), isFalse);
        expect(met([nine, one]), isFalse);
      });

      test('or the check and 1 sector with an examiner, which can be the '
          'check', () {
        expect(met([_check(aircraft, _inLast3Months, sectors: 1)]), isTrue);
        expect(
          met([
            _check(aircraft, _inLast3Months),
            _flight(aircraft, _earlierInTheYear, sectors: 1),
          ]),
          isFalse,
        );
      });

      test('only a passed check, in the last 3 months, on this rating', () {
        expect(
          met([
            _check(
              aircraft,
              _inLast3Months,
              sectors: 1,
              result: AssessmentResult.partiallyPassed,
            ),
          ]),
          isFalse,
        );
        expect(
          met([_check(aircraft, const CalendarDate(2026, 9, 29), sectors: 1)]),
          isFalse,
        );
        expect(met([_check(other, _inLast3Months, sectors: 1)]), isFalse);
      });

      test('asks about a flight whose cruise nobody described', () {
        final asked = _flight(aircraft, _earlierInTheYear);
        final tooShort = _flight(aircraft, _earlierInTheYear, minutes: 15);
        final answered = _flight(aircraft, _earlierInTheYear, sectors: 0);
        final result = row([
          _check(aircraft, _inLast3Months),
          asked,
          tooShort,
          answered,
        ]).evaluation.result;
        expect(result.satisfied, isFalse);
        expect(result.unconfirmedFact, UnconfirmedFact.routeSectors);
        expect(result.unconfirmedFlightIds, [asked.id]);
      });

      test('is not red while the rating is valid, and is once it is not', () {
        expect(row([]).isNotCurrent, isFalse);
        expect(row([]).dueBy, _expiry);
        expect(
          row([], asOf: const CalendarDate(2027, 1, 1)).isNotCurrent,
          isTrue,
        );
      });
    });
  }

  test('SET, FCL.740.A(b)(3): the check alone, with no sectors asked', () {
    bool met(List<FlightRecord> flights) => _rows([
      'classRating.SET(land)',
    ], flights: flights)['SET(land) revalidation']!.evaluation.result.satisfied;
    expect(met([_check(_setAircraft, _inLast3Months)]), isTrue);
    expect(met([_check(_setAircraft, _earlierInTheYear)]), isFalse);
    expect(met([_check(testAircraft, _inLast3Months)]), isFalse);
  });

  group('IR, FCL.625.A', () {
    bool met(List<FlightRecord> flights) => _rows(
      ['instrumentRating.IR'],
      flights: flights,
    )['Instrument rating revalidation']!.evaluation.result.satisfied;

    test('needs an instrument check passed in the last 3 months', () {
      expect(
        met([
          _check(_twin, _inLast3Months, events: {_irCheck}),
        ]),
        isTrue,
      );
      expect(
        met([
          _check(_twin, _inLast3Months, events: {_ratingCheck, _irCheck}),
        ]),
        isTrue,
      );
      expect(met([_check(_twin, _inLast3Months)]), isFalse);
      expect(
        met([
          _check(_twin, _earlierInTheYear, events: {_irCheck}),
        ]),
        isFalse,
      );
      expect(
        met([
          _check(_twin, _inLast3Months, events: {_irCheck}, result: null),
        ]),
        isFalse,
      );
    });

    test('a helicopter check does not count', () {
      final helicopter = testAircraft.copyWith(
        category: AircraftCategory.helicopter,
      );
      expect(
        met([
          _check(helicopter, _inLast3Months, events: {_irCheck}),
        ]),
        isFalse,
      );
    });
  });

  group('BIR, FCL.835(g)', () {
    RuleResult result(
      List<FlightRecord> flights, {
      String rating = 'BIR',
      String title = 'Basic instrument rating revalidation',
    }) => _rows([
      'instrumentRating.$rating',
    ], flights: flights)[title]!.evaluation.result;

    FlightRecord ifr(
      Aircraft aircraft, {
      int hours = 6,
      int approaches = 3,
      FlightDuration? recorded,
      bool answered = true,
    }) => _flight(
      aircraft,
      _earlierInTheYear,
      minutes: hours * 60,
      change: (flight) => flight.copyWith(
        ifrFlightPlanFiled: true,
        ifrTime: answered ? recorded ?? FlightDuration(hours * 60) : null,
        approaches: [
          Approach(
            type: ApproachType.ils,
            aerodromeIcao: 'EGXX',
            runway: '27',
            count: approaches,
          ),
        ],
      ),
    );
    FlightRecord training(
      Aircraft aircraft, {
      int minutes = 60,
      bool signed = true,
      bool instruments = true,
    }) => _flight(
      aircraft,
      _earlierInTheYear,
      minutes: minutes,
      capacity: _with(InstructorCapacity.flightInstructor, signed: signed),
      change: (flight) => flight.copyWith(
        simulatedInstrumentTime: FlightDuration(instruments ? 45 : 0),
      ),
    );
    FlightRecord lastCheck([Aircraft? aircraft]) => _check(
      aircraft ?? testAircraft,
      const CalendarDate(2025, 11, 1),
      events: {_irCheck},
    );
    FlightRecord skillTest() => _check(
      testAircraft,
      const CalendarDate(2025, 12, 20),
      events: {AlternativeComplianceEvent.easaSkillTest},
    );

    test('a check in the last 3 months is enough', () {
      final check = _check(testAircraft, _inLast3Months, events: {_irCheck});
      expect(result([check]).satisfied, isTrue);
    });

    test('so is the flying, a training flight and a check last time', () {
      final all = [ifr(testAircraft), training(testAircraft), lastCheck()];
      expect(result(all).satisfied, isTrue);
      for (final missing in all) {
        expect(
          result([
            for (final record in all)
              if (record != missing) record,
          ]).satisfied,
          isFalse,
        );
      }
    });

    test('the flying is 6 hours under IFR and 3 approaches', () {
      bool met(FlightRecord flown) =>
          result([flown, training(testAircraft), lastCheck()]).satisfied;
      expect(met(ifr(testAircraft, hours: 5)), isFalse);
      expect(met(ifr(testAircraft, approaches: 2)), isFalse);
      expect(
        met(ifr(testAircraft, recorded: const FlightDuration(359))),
        isFalse,
      );
      expect(
        met(ifr(testAircraft, recorded: const FlightDuration(361))),
        isFalse,
        reason: 'longer than the flight, so a mistake',
      );
    });

    test('asks how much of a flight was under IFR', () {
      final flown = ifr(testAircraft, answered: false);
      final answer = result([flown, training(testAircraft), lastCheck()]);
      expect(answer.satisfied, isFalse);
      expect(answer.unconfirmedFact, UnconfirmedFact.ifrTime);
      expect(answer.unconfirmedFlightIds, [flown.id]);
    });

    test('the training is one signed instrument flight of an hour', () {
      bool met(List<FlightRecord> trained) =>
          result([ifr(testAircraft), ...trained, lastCheck()]).satisfied;
      expect(
        met([
          training(testAircraft, minutes: 59),
          training(testAircraft, minutes: 59),
        ]),
        isFalse,
      );
      expect(met([training(testAircraft, signed: false)]), isFalse);
      expect(met([training(testAircraft, instruments: false)]), isFalse);
    });

    test('the skill test it was issued on counts as the check last time, when '
        'it had instrument flying', () {
      final flown = [ifr(testAircraft), training(testAircraft)];
      final test = skillTest();
      expect(result([...flown, test]).satisfied, isFalse);
      expect(
        result([
          ...flown,
          FlightRecord(
            id: test.id,
            flight: test.flight.copyWith(
              actualInstrumentTime: const FlightDuration(40),
            ),
            aircraft: test.aircraft,
          ),
        ]).satisfied,
        isTrue,
      );
    });

    test(
      'the multi-engine one needs its check and training in a twin, (g)(7)',
      () {
        RuleResult multi(List<FlightRecord> flights) => result(
          flights,
          rating: 'BIR ME',
          title: 'Multi-engine basic instrument rating revalidation',
        );
        FlightRecord check(Aircraft aircraft) =>
            _check(aircraft, _inLast3Months, events: {_irCheck});
        expect(multi([check(testAircraft)]).satisfied, isFalse);
        expect(multi([check(_twin)]).satisfied, isTrue);
        expect(
          multi([
            ifr(testAircraft),
            training(testAircraft),
            lastCheck(),
          ]).satisfied,
          isFalse,
        );
        expect(
          multi([ifr(testAircraft), training(_twin), lastCheck()]).satisfied,
          isTrue,
        );
      },
    );
  });

  group('simulator sessions', () {
    RuleResult result(
      String rating,
      List<SimulatorSessionRecord> sessions, [
      List<FlightRecord> flights = const [],
    ]) => _rows([rating], flights: flights, sessions: sessions).entries
        .singleWhere((row) => row.key.endsWith('revalidation'))
        .value
        .evaluation
        .result;

    test('a type rating can be revalidated wholly in a full flight simulator, '
        'FCL.740.A(a)', () {
      const rating = 'typeRating.A320';
      expect(
        result(rating, [_simulatorCheck(_a320, sectors: 1)]).satisfied,
        isTrue,
      );
      expect(result(rating, [_simulatorCheck(_a320)]).satisfied, isFalse);
      expect(
        result(rating, [_simulatorCheck(_b737, sectors: 1)]).satisfied,
        isFalse,
      );
    });

    test('a training device does for the check, not the sector', () {
      const rating = 'typeRating.A320';
      final check = _simulatorCheck(_a320, level: _ftd, sectors: 1);
      expect(result(rating, [check]).satisfied, isFalse);
      expect(
        result(
          rating,
          [check],
          [_flight(_a320, _earlierInTheYear, sectors: 10)],
        ).satisfied,
        isTrue,
      );
    });

    test('the 10 sectors need an aeroplane', () {
      expect(
        result('typeRating.A320', [
          _simulatorCheck(_a320, level: _ftd, sectors: 10),
        ]).satisfied,
        isFalse,
      );
    });

    test('asks about the cruise when the session does not say', () {
      final session = _simulatorCheck(_a320, sectors: null);
      final answer = result('typeRating.A320', [session]);
      expect(answer.satisfied, isFalse);
      expect(answer.unconfirmedFact, UnconfirmedFact.routeSectors);
      expect(answer.unconfirmedFlightIds, [session.id]);
    });

    test('SET has no simulator route, FCL.740.A(b)(3)', () {
      expect(
        result('classRating.SET(land)', [
          _simulatorCheck(_setAircraft),
        ]).satisfied,
        isFalse,
      );
    });

    final aeroplaneLastTime = _check(
      _twin,
      const CalendarDate(2025, 11, 1),
      events: {_irCheck},
    );

    test('a combined instrument check counts every time, FCL.625.A(a)(2)', () {
      expect(
        result('instrumentRating.IR', [
          _simulatorCheck(_a320, events: {_ratingCheck, _irCheck}),
        ]).satisfied,
        isTrue,
      );
    });

    for (final (rating, aircraft) in [('IR', _twin), ('BIR', testAircraft)]) {
      test('a separate $rating check counts every other time, in an FNPT II '
          'or a full flight simulator', () {
        bool met(
          FstdQualificationLevel level, [
          List<FlightRecord> flights = const [],
        ]) => result('instrumentRating.$rating', [
          _simulatorCheck(aircraft, level: level, events: {_irCheck}),
        ], flights).satisfied;
        for (final level in [_ffs, _fnpt2]) {
          expect(met(level), isFalse);
          expect(met(level, [aeroplaneLastTime]), isTrue);
        }
        for (final level in [_fnpt1, _ftd]) {
          expect(met(level, [aeroplaneLastTime]), isFalse);
        }
      });
    }

    test('the multi-engine BIR needs an aeroplane, FCL.835(g)(7)', () {
      expect(
        result(
          'instrumentRating.BIR ME',
          [
            _simulatorCheck(_twin, events: {_irCheck}),
          ],
          [aeroplaneLastTime],
        ).satisfied,
        isFalse,
      );
    });
  });
}
