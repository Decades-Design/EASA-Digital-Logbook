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
import 'package:easa_digital_log/domain/model/instructor_presence.dart';
import 'package:easa_digital_log/domain/model/pilot_capacity.dart';
import 'package:easa_digital_log/domain/model/special_operations.dart';
import 'package:easa_digital_log/domain/pilot_record/held_qualification_records.dart';
import 'package:easa_digital_log/domain/pilot_record/licence.dart';
import 'package:easa_digital_log/domain/repository/flight_read_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import '../currency_test_helpers.dart';

const _easa = 'eu.easa.part-fcl';
const _faa = 'us.faa.part61';
const _asOf = CalendarDate(2026, 12, 20);
const _recent = CalendarDate(2026, 11, 10);

final _seaplane = testAircraft.copyWith(
  registration: 'G-SEA',
  operatingSurface: OperatingSurface.sea,
);
final _amphibian = testAircraft.copyWith(
  registration: 'G-BOTH',
  operatingSurface: OperatingSurface.amphibian,
);
final _tmg = testAircraft.copyWith(
  registration: 'G-TMG',
  category: AircraftCategory.touringMotorGlider,
);
final _glider = testAircraft.copyWith(
  registration: 'G-GLID',
  category: AircraftCategory.glider,
  engineType: EngineType.none,
  engineCount: 0,
);

HeldRecord _rating(
  String name, {
  String authority = _easa,
  CalendarDate? until,
}) => HeldRecord(
  kind: 'rating.$authority.$name',
  validFrom: const CalendarDate(2020, 1, 1),
  validUntil: until,
);

List<HeldRecord> _lapl({
  CalendarDate issued = const CalendarDate(2026, 1, 10),
  bool heldHigher = false,
}) => licenceHeldRecords(
  Licence(
    jurisdictionId: _easa,
    level: LicenceLevel.lapl,
    issueDate: issued,
    heldHigherLicence: heldHigher,
  ),
);

/// The rows shown by the shipped rule files of [authority], by title.
Map<String, RuleResult> _rows(
  List<HeldRecord> held, {
  List<FlightRecord> flights = const [],
  Aircraft? reference,
  String authority = _easa,
}) {
  final licences = [Licence(jurisdictionId: authority)];
  final directory = authority == _easa ? 'easa' : 'faa';
  final loader = CurrencyRuleLoader.fromYaml([
    for (final file in Directory('assets/rules/$directory').listSync())
      if (file is File) file.readAsStringSync(),
  ]).forHeldRecords(held);
  final dashboard = buildCurrencyDashboard(
    licences: currencyLicences(
      licences: licences,
      rules: applicableRules(
        loader: loader,
        licences: licences,
        heldRecords: held,
        referenceAircraft: reference ?? testAircraft,
        asOf: _asOf,
      ),
      labels: const {},
    ),
    loader: loader,
    subject: EvaluationSubject(
      flights: flights,
      referenceAircraft: reference ?? testAircraft,
      multiPilotOperation: false,
      heldRecords: held,
    ),
    asOf: _asOf,
  );
  return {
    for (final group in dashboard.groups)
      for (final row in group.rows) row.title: row.evaluation.result,
  };
}

var _nextId = 0;

FlightRecord _flight({
  Aircraft? aircraft,
  CalendarDate date = _recent,
  int circuits = 1,
  int minutes = 60,
  SpecialOperations special = const SpecialOperations(),
  PilotCapacity? capacity,
  AlternativeComplianceEvent? event,
  AssessmentResult? result,
}) {
  final counts = CircuitCounts(dayFullStop: circuits);
  final flight = currencyTestFlight(
    date: date,
    takeoffs: counts,
    landings: counts,
    capacity: capacity,
    alternativeComplianceEvents: {?event},
  );
  return currencyTestRecord(
    'f${_nextId++}',
    flight.copyWith(
      special: special,
      assessmentResult: result,
      onBlocks: flight.offBlocks!.add(Duration(minutes: minutes)),
    ),
    aircraft: aircraft,
  );
}

PilotCapacity _dual({bool signed = true}) => PilotCapacity(
  commandAuthority: false,
  soleManipulator: true,
  soleOccupant: false,
  multiPilotOperation: false,
  additionalCrewRequiredByRule: false,
  actingAsInstructor: false,
  actingAsExaminer: false,
  picusClaimed: false,
  picInterventionNotRequired: false,
  instructor: const InstructorPresence(
    capacity: InstructorCapacity.flightInstructor,
    influencedFlight: true,
    name: 'A. Person',
  ),
  countersignature: Countersignature(
    status: signed
        ? CountersignatureStatus.signed
        : CountersignatureStatus.pending,
  ),
);

SpecialOperations _onWater(int circuits) =>
    SpecialOperations(waterTakeoffs: circuits, waterLandings: circuits);

void main() {
  group('EASA towing (FCL.805(e))', () {
    final sailplane = [_rating('towingRating.Sailplane')];
    final banner = [_rating('towingRating.Banner')];

    test('needs 5 tows of its own kind in 24 months, date to date', () {
      final flights = [
        _flight(special: const SpecialOperations(sailplaneTows: 4)),
        _flight(
          date: const CalendarDate(2024, 12, 20),
          special: const SpecialOperations(sailplaneTows: 1),
        ),
      ];
      final rows = _rows(sailplane, flights: flights);
      expect(rows['Sailplane towing']!.satisfied, isTrue);
      expect(rows.keys, isNot(contains('Banner towing')));
      expect(
        _rows(banner, flights: flights)['Banner towing']!.satisfied,
        isFalse,
      );
      expect(
        _rows(
          banner,
          flights: [_flight(special: const SpecialOperations(bannerTows: 5))],
        )['Banner towing']!.satisfied,
        isTrue,
      );
    });

    test('a tow the day before the window does not count', () {
      final flights = [
        _flight(special: const SpecialOperations(sailplaneTows: 4)),
        _flight(
          date: const CalendarDate(2024, 12, 19),
          special: const SpecialOperations(sailplaneTows: 9),
        ),
      ];
      expect(
        _rows(sailplane, flights: flights)['Sailplane towing']!.satisfied,
        isFalse,
      );
    });
  });

  group('FAA glider towing (§61.69(a)(6))', () {
    const title = 'Glider towing';
    RuleResult result(List<FlightRecord> flights) => _rows(
      [_rating('towingRating.Glider', authority: _faa)],
      flights: flights,
      authority: _faa,
    )[title]!;
    SpecialOperations tows(int actual, int simulated, bool? qualified) =>
        SpecialOperations(
          sailplaneTows: actual,
          simulatedTows: simulated,
          qualifiedTowPilotAboard: qualified,
        );

    test('counts actual and simulated tows with a tow pilot aboard, over '
        'calendar months', () {
      expect(result([_flight(special: tows(2, 1, true))]).satisfied, isTrue);
      expect(result([_flight(special: tows(2, 0, true))]).satisfied, isFalse);
      expect(
        result([
          _flight(
            date: const CalendarDate(2024, 12, 1),
            special: tows(3, 0, true),
          ),
        ]).satisfied,
        isTrue,
      );
    });

    test('tows made alone satisfy EASA and not the FAA', () {
      final flights = [_flight(special: tows(5, 0, false))];
      expect(result(flights).satisfied, isFalse);
      expect(result(flights).components.first.unconfirmedFlightIds, isEmpty);
      expect(
        _rows([
          _rating('towingRating.Sailplane'),
        ], flights: flights)['Sailplane towing']!.satisfied,
        isTrue,
      );
    });

    test('tows without an answer are unconfirmed, not counted', () {
      final tow = result([_flight(special: tows(3, 0, null))]);
      expect(tow.satisfied, isFalse);
      expect(
        tow.components.first.unconfirmedFact,
        UnconfirmedFact.towPilotAboard,
      );
    });

    test('or 3 flights as PIC of a glider launched by aerotow, not added to '
        'tows', () {
      FlightRecord launched(LaunchMethod? method, int circuits) => _flight(
        aircraft: _glider,
        circuits: circuits,
        special: SpecialOperations(launchMethod: method),
      );
      expect(result([launched(LaunchMethod.aerotow, 3)]).satisfied, isTrue);
      expect(result([launched(LaunchMethod.winch, 3)]).satisfied, isFalse);
      expect(
        result([
          launched(LaunchMethod.aerotow, 1),
          _flight(special: tows(2, 0, true)),
        ]).satisfied,
        isFalse,
      );
      expect(
        result([launched(null, 3)]).components.last.unconfirmedFact,
        UnconfirmedFact.launchMethod,
      );
    });
  });

  group('mountain rating (FCL.815(d))', () {
    RuleResult result(List<FlightRecord> flights) => _rows([
      _rating('mountainRating.Wheels'),
    ], flights: flights)['Mountain rating']!;

    test('needs 6 mountain landings in 2 years, not any 6 landings', () {
      expect(
        result([
          _flight(
            circuits: 6,
            special: const SpecialOperations(mountainLandings: 6),
          ),
        ]).satisfied,
        isTrue,
      );
      expect(
        result([
          _flight(
            circuits: 9,
            special: const SpecialOperations(mountainLandings: 5),
          ),
        ]).satisfied,
        isFalse,
      );
    });

    test('or a passed check', () {
      for (final (outcome, met) in [
        (AssessmentResult.passed, true),
        (AssessmentResult.failed, false),
      ]) {
        final check = _flight(
          event: AlternativeComplianceEvent.easaMountainRatingProficiencyCheck,
          result: outcome,
        );
        expect(result([check]).satisfied, met);
      }
    });
  });

  test('aerobatic ratings ask for nothing (FCL.800)', () {
    expect(_rows([_rating('aerobaticRating.Aeroplane')]), isEmpty);
  });

  group('SEP(sea) and TMG revalidation (FCL.740.A(b))', () {
    const until = CalendarDate(2026, 12, 31);
    final sea = _rating('classRating.SEP(sea)', until: until);
    final land = _rating('classRating.SEP(land)', until: until);
    final tmg = _rating('classRating.TMG', until: until);
    const seaTitle = 'SEP (sea) revalidation';
    const tmgTitle = 'TMG revalidation';

    List<FlightRecord> year(
      Aircraft aircraft, {
      int minutes = 660,
      int circuits = 11,
      SpecialOperations special = const SpecialOperations(),
    }) => [
      _flight(
        aircraft: aircraft,
        minutes: minutes,
        circuits: circuits,
        special: special,
      ),
      _flight(
        aircraft: aircraft,
        capacity: _dual(),
        special: special.waterLandings == null ? special : _onWater(1),
      ),
    ];

    test('each needs its year of flying in its own class', () {
      for (final (rating, title, own, other) in [
        (sea, seaTitle, _seaplane, testAircraft),
        (tmg, tmgTitle, _tmg, testAircraft),
      ]) {
        expect(_rows([rating], flights: year(own))[title]!.satisfied, isTrue);
        expect(
          _rows([rating], flights: year(other))[title]!.satisfied,
          isFalse,
        );
      }
    });

    test('with SEP(land) and TMG, or SEP(land) and SEP(sea), flying in either '
        'counts', () {
      expect(
        _rows([land, tmg], flights: year(testAircraft))[tmgTitle]!.satisfied,
        isTrue,
      );
      // Combined, but nothing flown on water: 1 hour and 6 of each needed.
      expect(
        _rows([land, sea], flights: year(testAircraft))[seaTitle]!.satisfied,
        isFalse,
      );
      expect(
        _rows(
          [land, sea],
          flights: [
            ...year(testAircraft),
            _flight(aircraft: _seaplane, circuits: 6),
          ],
        )[seaTitle]!.satisfied,
        isTrue,
      );
    });

    test('an amphibian counts for the surface it used, and for neither until '
        'that is recorded', () {
      final onWater = year(_amphibian, special: _onWater(11));
      expect(_rows([sea], flights: onWater)[seaTitle]!.satisfied, isTrue);
      final landRows = _rows([land], flights: onWater);
      expect(landRows['SEP (land) revalidation']!.satisfied, isFalse);

      final unanswered = _rows([sea], flights: year(_amphibian))[seaTitle]!;
      expect(unanswered.satisfied, isFalse);
      Iterable<RuleResult> all(RuleResult r) =>
          [r].followedBy(r.components.expand(all));
      expect(
        all(unanswered).map((r) => r.unconfirmedFact),
        contains(UnconfirmedFact.waterLandings),
      );
    });

    test('an amphibian flown only on land adds no hours on water', () {
      bool met(SpecialOperations special) => _rows(
        [land, sea],
        flights: [
          ...year(testAircraft),
          _flight(aircraft: _seaplane, minutes: 20, circuits: 6),
          _flight(aircraft: _amphibian, special: special),
        ],
      )[seaTitle]!.satisfied;
      expect(met(_onWater(1)), isTrue);
      expect(met(_onWater(0)), isFalse);
    });
  });

  test('passenger recency in a seaplane counts only water landings, for both '
      'authorities', () {
    for (final (authority, rating, title) in [
      (_easa, 'classRating.SEP(sea)', 'Passenger recency'),
      (_faa, 'classRating.ASES', 'Take-off & landing currency'),
    ]) {
      bool current(SpecialOperations special) {
        final rows = _rows(
          [
            _rating(
              rating,
              authority: authority,
              until: const CalendarDate(2027, 12, 31),
            ),
          ],
          authority: authority,
          reference: _seaplane,
          flights: [
            _flight(aircraft: _amphibian, circuits: 4, special: special),
          ],
        );
        return rows[title]!.satisfied;
      }

      expect(current(_onWater(3)), isTrue, reason: authority);
      expect(current(_onWater(2)), isFalse, reason: authority);
      expect(current(const SpecialOperations()), isFalse, reason: authority);
    }
  });

  group('LAPL', () {
    const recency = 'Recent experience (LAPL)';
    const passengers = 'First 10 hours before passengers (LAPL)';
    final land = _rating('classRating.SEP(land)');
    final sea = _rating('classRating.SEP(sea)');

    test('replaces the PPL rows for revalidation and the Class 2', () {
      final rows = _rows([..._lapl(), land]).keys;
      expect(rows, containsAll([recency, passengers, 'LAPL medical']));
      expect(rows.where((t) => t.contains('revalidation')), isEmpty);
      expect(rows, isNot(contains('Class 2 medical')));
      // A pilot without one sees none of it.
      expect(
        _rows([
          _rating('classRating.SEP(land)', until: _asOf),
          ...licenceHeldRecords(
            const Licence(jurisdictionId: _easa, level: LicenceLevel.ppl),
          ),
        ]).keys.where((t) => t.contains('LAPL')),
        isEmpty,
      );
    });

    test('recency needs 12 hours, 12 circuits and an hour of signed '
        'instruction in 2 years (FCL.140.A(a)(1))', () {
      final solo = _flight(minutes: 660, circuits: 11);
      bool met(List<FlightRecord> flights) =>
          _rows([..._lapl(), land], flights: flights)[recency]!.satisfied;
      expect(met([solo, _flight(capacity: _dual())]), isTrue);
      expect(met([solo, _flight()]), isFalse);
      expect(met([solo, _flight(capacity: _dual(signed: false))]), isFalse);
      expect(met([solo, _flight(aircraft: _tmg, capacity: _dual())]), isTrue);
      expect(
        met([_flight(minutes: 600, circuits: 11), _flight(capacity: _dual())]),
        isFalse,
      );
    });

    test('other dual counts without a signature, and says how much '
        '(FCL.140.A(d))', () {
      final solo = _flight(minutes: 600, circuits: 12);
      final refresher = _flight(capacity: _dual());
      RuleResult result(List<FlightRecord> flights) =>
          _rows([..._lapl(), land], flights: flights)[recency]!;

      final unsigned = result([
        solo,
        refresher,
        _flight(capacity: _dual(signed: false)),
      ]);
      expect(unsigned.satisfied, isTrue);
      expect(unsigned.unsignedInstruction, const FlightDuration(60));

      final signed = result([solo, refresher, _flight(capacity: _dual())]);
      expect(signed.satisfied, isTrue);
      expect(signed.unsignedInstruction, FlightDuration.zero);

      // A passed check needs none of those hours.
      final check = result([
        _flight(capacity: _dual(signed: false)),
        _flight(
          capacity: _dual(),
          event: AlternativeComplianceEvent.easaClassRatingProficiencyCheck,
          result: AssessmentResult.passed,
        ),
      ]);
      expect(check.satisfied, isTrue);
      expect(check.unsignedInstruction, FlightDuration.zero);
    });

    test('or a passed proficiency check (FCL.140.A(a)(2))', () {
      final check = _flight(
        capacity: _dual(),
        event: AlternativeComplianceEvent.easaClassRatingProficiencyCheck,
        result: AssessmentResult.passed,
      );
      expect(
        _rows([..._lapl(), land], flights: [check])[recency]!.satisfied,
        isTrue,
      );
    });

    test('with land and sea, part of it has to be in each', () {
      final onLand = [
        _flight(minutes: 660, circuits: 12),
        _flight(capacity: _dual()),
      ];
      final both = [..._lapl(), land, sea];
      expect(_rows(both, flights: onLand)[recency]!.satisfied, isFalse);
      expect(
        _rows(
          both,
          flights: [
            ...onLand,
            _flight(aircraft: _seaplane, circuits: 6),
          ],
        )[recency]!.satisfied,
        isTrue,
      );
    });

    test('passengers wait for 10 hours as PIC since the licence, for good '
        '(FCL.105.A(b))', () {
      RuleResult result(List<FlightRecord> flights) =>
          _rows([..._lapl(), land], flights: flights)[passengers]!;
      final met = result([_flight(minutes: 600)]);
      expect(met.satisfied, isTrue);
      expect(met.expiresOn, isNull);
      expect(
        result([
          _flight(minutes: 600, date: const CalendarDate(2026, 1, 9)),
        ]).satisfied,
        isFalse,
      );
      expect(
        result([_flight(minutes: 600, capacity: _dual())]).satisfied,
        isFalse,
      );
    });

    test('a pilot who held a PPL before is exempt (FCL.105.A(b)(2))', () {
      expect(
        _rows([..._lapl(heldHigher: true), land]).keys,
        isNot(contains(passengers)),
      );
    });
  });
}
