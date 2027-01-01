import 'dart:io';

import 'package:easa_digital_log/domain/currency/applicable_rules.dart';
import 'package:easa_digital_log/domain/currency/currency_dashboard.dart';
import 'package:easa_digital_log/domain/currency/currency_rule_loader.dart';
import 'package:easa_digital_log/domain/currency/currency_rule_yaml.dart';
import 'package:easa_digital_log/domain/currency/evaluation_subject.dart';
import 'package:easa_digital_log/domain/currency/held_record.dart';
import 'package:easa_digital_log/domain/currency/recency_group.dart';
import 'package:easa_digital_log/domain/model/aircraft.dart';
import 'package:easa_digital_log/domain/model/calendar_date.dart';
import 'package:easa_digital_log/domain/model/flight.dart';
import 'package:easa_digital_log/domain/pilot_record/held_qualification_records.dart';
import 'package:easa_digital_log/domain/pilot_record/licence.dart';
import 'package:easa_digital_log/domain/repository/flight_read_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import '../currency_test_helpers.dart';

const _faa = 'us.faa.part61';
const _today = CalendarDate(2026, 12, 27);

final _citation = testAircraft.copyWith(
  registration: 'N-CITN',
  engineType: EngineType.turbofan,
  engineCount: 2,
  requiresMultiCrew: true,
  typeRatingDesignator: 'CE-500',
);
final _learjet = _citation.copyWith(
  registration: 'N-LEAR',
  typeRatingDesignator: 'LR-JET',
);

/// Turbojet-powered but flown by one pilot.
final _singlePilotJet = _citation.copyWith(
  registration: 'N-VLJT',
  requiresMultiCrew: false,
  typeRatingDesignator: 'CE-510S',
);
final _baron = testAircraft.copyWith(registration: 'N-TWIN', engineCount: 2);

HeldRecord _rating(String rest) => HeldRecord(
  kind: 'rating.$_faa.$rest',
  validFrom: const CalendarDate(2015, 1, 1),
);

final _captain = [
  _rating('classRating.AMEL'),
  _rating('typeRating.CE-500'),
  _rating('typeRating.LR-JET'),
];
final _firstOfficer = [
  _rating('classRating.AMEL'),
  _rating('secondInCommandTypeRating.CE-500'),
];

final _loader = CurrencyRuleLoader.fromYaml([
  for (final file in Directory('assets/rules/faa').listSync())
    if (file is File) file.readAsStringSync(),
]);

/// The FAA rows of a pilot whose certificate stands on its own.
Map<String, CurrencyDashboardRow> _rows(
  Aircraft aircraft,
  List<HeldRecord> held, [
  List<FlightRecord> flights = const [],
]) {
  const licences = [Licence(jurisdictionId: _faa)];
  final dashboard = buildCurrencyDashboard(
    licences: currencyLicences(
      licences: licences,
      rules: applicableRules(
        loader: _loader,
        licences: licences,
        heldRecords: held,
        referenceAircraft: aircraft,
        asOf: _today,
      ),
      labels: const {},
    ),
    loader: _loader,
    subject: EvaluationSubject(
      flights: flights,
      referenceAircraft: aircraft,
      heldRecords: held,
    ),
    asOf: _today,
  );
  return {for (final row in dashboard.groups.single.rows) row.title: row};
}

FlightRecord _flight(
  Aircraft aircraft,
  CalendarDate date, {
  AlternativeComplianceEvent? event,
  AssessmentResult? result,
  CircuitCounts circuits = const CircuitCounts(),
}) => currencyTestRecord(
  '${aircraft.registration} $date',
  currencyTestFlight(
    date: date,
    takeoffs: circuits,
    landings: circuits,
    alternativeComplianceEvents: {?event},
  ).copyWith(assessmentResult: result),
  aircraft: aircraft,
);

FlightRecord _picCheck(
  Aircraft aircraft,
  CalendarDate date, [
  AssessmentResult result = AssessmentResult.passed,
]) => _flight(
  aircraft,
  date,
  event: AlternativeComplianceEvent.faaPicProficiencyCheck,
  result: result,
);

void main() {
  const anyType = 'PIC check, jet or two-pilot aircraft';
  const inType = 'PIC check in this type';
  const sic = 'Second in command';

  bool met(Map<String, CurrencyDashboardRow> rows, String title) =>
      rows[title]!.evaluation.result.satisfied;

  group('§61.58 PIC proficiency check', () {
    test('is asked of a two-pilot aircraft and of a single-pilot jet, not of a '
        'piston twin', () {
      for (final aircraft in [_citation, _singlePilotJet]) {
        expect(
          _rows(aircraft, _captain).keys,
          containsAll([anyType, inType]),
          reason: aircraft.registration,
        );
      }
      final twin = _rows(_baron, _captain).keys;
      expect(twin, isNot(contains(anyType)));
      expect(twin, isNot(contains(inType)));
    });

    test('a check in another type meets the 12 months but not the type', () {
      final rows = _rows(_citation, _captain, [
        _picCheck(_learjet, const CalendarDate(2026, 6, 10)),
      ]);
      expect(met(rows, anyType), isTrue);
      expect(met(rows, inType), isFalse);
    });

    test('a check in type lasts 24 calendar months for the type and 12 for '
        'any', () {
      final rows = _rows(_citation, _captain, [
        _picCheck(_citation, const CalendarDate(2025, 11, 30)),
      ]);
      expect(met(rows, anyType), isFalse);
      expect(met(rows, inType), isTrue);
      expect(
        rows[inType]!.evaluation.result.expiresOn,
        const CalendarDate(2027, 11, 30),
      );
      // Taken any day in December 2025, it is good to the end of this month.
      final december = _rows(_citation, _captain, [
        _picCheck(_citation, const CalendarDate(2025, 12, 1)),
      ]);
      expect(met(december, anyType), isTrue);
    });

    test('a failed check, or another practical test, does not count', () {
      for (final flight in [
        _picCheck(
          _citation,
          const CalendarDate(2026, 6, 10),
          AssessmentResult.failed,
        ),
        _flight(
          _citation,
          const CalendarDate(2026, 6, 10),
          event: AlternativeComplianceEvent.faaPracticalTest,
          result: AssessmentResult.passed,
        ),
      ]) {
        final rows = _rows(_citation, _captain, [flight]);
        expect(met(rows, anyType), isFalse);
        expect(met(rows, inType), isFalse);
      }
    });

    test('also stands in for the flight review (§61.56(d)(1))', () {
      final rows = _rows(_citation, _captain, [
        _picCheck(_citation, const CalendarDate(2026, 6, 10)),
      ]);
      expect(met(rows, 'Flight review'), isTrue);
    });
  });

  group('§61.55 second in command', () {
    final training = _flight(
      _citation,
      const CalendarDate(2026, 3, 1),
      event: AlternativeComplianceEvent.faaSecondInCommandTraining,
    );
    FlightRecord circuits(CircuitCounts counts, [Aircraft? aircraft]) =>
        _flight(
          aircraft ?? _citation,
          const CalendarDate(2026, 4, 1),
          circuits: counts,
        );
    const threeFullStops = CircuitCounts(dayFullStop: 3);

    test('is asked of a second-in-command rating, not of a captain', () {
      final rows = _rows(_citation, _firstOfficer);
      expect(rows.keys, contains(sic));
      expect(rows.keys, isNot(contains(anyType)));
      expect(_rows(_citation, _captain).keys, isNot(contains(sic)));
      expect(_rows(_baron, _firstOfficer).keys, isNot(contains(sic)));
    });

    test('needs the training and three full-stop landings in type', () {
      expect(
        met(
          _rows(_citation, _firstOfficer, [training, circuits(threeFullStops)]),
          sic,
        ),
        isTrue,
      );
      for (final flights in [
        [training],
        [circuits(threeFullStops)],
        [training, circuits(const CircuitCounts(dayTouchAndGo: 3))],
        [training, circuits(threeFullStops, _learjet)],
      ]) {
        expect(met(_rows(_citation, _firstOfficer, flights), sic), isFalse);
      }
    });
  });

  test('an airline transport certificate brings instrument currency without '
      'an instrument rating (§61.3(e)(2))', () {
    List<HeldRecord> held(LicenceLevel level) => [
      _rating('classRating.AMEL'),
      ...licenceHeldRecords(Licence(jurisdictionId: _faa, level: level)),
    ];
    expect(
      _rows(_baron, held(LicenceLevel.atpl)).keys,
      containsAll([
        'Instrument currency',
        'Instrument currency (grace period)',
      ]),
    );
    expect(
      _rows(_baron, held(LicenceLevel.cpl)).keys,
      isNot(contains('Instrument currency')),
    );
  });

  test('the per-type check does not split piston twins into types', () {
    final groups = recencyGroups(
      flown: [
        for (final aircraft in [
          _baron,
          _baron.copyWith(registration: 'N-SENE', icaoTypeDesignator: 'PA34'),
          _citation,
        ])
          (aircraft: aircraft, multiPilotOperation: false),
      ],
      jurisdictionId: _faa,
      rules: _loader.allInForce(_today),
    );
    expect(groups.map((g) => g.name), ['AMEL', 'CE-500']);
  });

  test('an unknown aircraft_is fails at load, naming the rule', () {
    for (final yaml in [
      'applies_to: {any_held_record: [x], aircraft_is: nope}\n'
          'requirement: {kind: held_record_currently_valid, '
          'held_record_kind: x}',
      'requirement: {kind: flight_event_count, event: flights, count: 1, '
          'window: {kind: calendar_months, months: 1}, '
          'conditions: [{kind: aircraft_is, value: nope}]}',
    ]) {
      expect(
        () => parseCurrencyRuleYaml(
          'id: test.rule\njurisdiction: $_faa\ncitation: "t"\ntitle: "T"\n'
          'effective_from: 2011-01-01\n$yaml',
        ),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            allOf(contains('test.rule'), contains('aircraft_is')),
          ),
        ),
      );
    }
  });
}
