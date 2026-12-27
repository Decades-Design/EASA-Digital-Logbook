import 'dart:io';

import 'package:easa_digital_log/domain/currency/applicable_rules.dart';
import 'package:easa_digital_log/domain/currency/currency_dashboard.dart';
import 'package:easa_digital_log/domain/currency/currency_rule_loader.dart';
import 'package:easa_digital_log/domain/currency/currency_rule_yaml.dart';
import 'package:easa_digital_log/domain/currency/evaluation_subject.dart';
import 'package:easa_digital_log/domain/currency/held_record.dart';
import 'package:easa_digital_log/domain/model/aircraft.dart';
import 'package:easa_digital_log/domain/model/calendar_date.dart';
import 'package:easa_digital_log/domain/model/flight.dart';
import 'package:easa_digital_log/domain/model/flight_duration.dart';
import 'package:easa_digital_log/domain/model/pilot_capacity.dart';
import 'package:easa_digital_log/domain/model/utc_instant.dart';
import 'package:easa_digital_log/domain/pilot_record/licence.dart';
import 'package:easa_digital_log/domain/repository/flight_read_repository.dart';
import 'package:easa_digital_log/ui/currency/rule_asset_paths.dart';
import 'package:flutter_test/flutter_test.dart';

const _asOf = CalendarDate(2026, 6, 1);
const _issued = CalendarDate(2025, 1, 1);

HeldRecord _held(String kind, {CalendarDate? until}) =>
    HeldRecord(kind: kind, validFrom: _issued, validUntil: until);

const _sep = Aircraft(
  registration: 'G-SEPL',
  manufacturer: 'Cessna',
  model: '172',
  category: AircraftCategory.aeroplane,
  engineType: EngineType.piston,
  engineCount: 1,
  operatingSurface: OperatingSurface.land,
  requiresMultiCrew: false,
);

FlightRecord _flight(String id, Aircraft aircraft) {
  final offBlocks = UtcInstant.utc(2026, 5, 1, 10);
  return FlightRecord(
    id: id,
    aircraft: aircraft,
    flight: Flight(
      aircraftRegistration: aircraft.registration,
      route: const ['EGKA', 'EGKA'],
      prePlannedNavigation: false,
      offBlocks: offBlocks,
      onBlocks: offBlocks.add(const Duration(hours: 13)),
      capacity: const PilotCapacity(
        commandAuthority: true,
        soleManipulator: true,
        soleOccupant: true,
        multiPilotOperation: false,
        additionalCrewRequiredByRule: false,
        actingAsInstructor: false,
        actingAsExaminer: false,
        picusClaimed: false,
        picInterventionNotRequired: false,
      ),
      carryingPassengers: false,
      takeoffs: const CircuitCounts(dayFullStop: 12),
      landings: const CircuitCounts(dayFullStop: 12),
      ifrFlightPlanFiled: false,
      actualInstrumentTime: FlightDuration.zero,
      simulatedInstrumentTime: FlightDuration.zero,
      approaches: const [],
      holdingProceduresCount: 0,
      trackingPerformed: false,
      remarks: '',
    ),
  );
}

void main() {
  late CurrencyRuleLoader loader;

  setUpAll(() {
    loader = CurrencyRuleLoader.fromYaml([
      for (final path in ruleAssetPaths) File(path).readAsStringSync(),
    ]);
  });

  Set<String> ids(
    List<HeldRecord> held, {
    Aircraft? aircraft = _sep,
    List<Licence> licences = const [],
  }) => {
    for (final rule in applicableRules(
      loader: loader,
      licences: licences,
      heldRecords: held,
      referenceAircraft: aircraft,
      asOf: _asOf,
    ))
      rule.id,
  };

  test('every shipped rule file is listed, and says who it applies to', () {
    final onDisk = Directory('assets/rules')
        .listSync(recursive: true)
        .map((f) => f.path.replaceAll(r'\', '/'))
        .where((path) => path.endsWith('.yaml'));
    expect(ruleAssetPaths, unorderedEquals(onDisk));
    for (final rule in loader.allInForce(_asOf)) {
      expect(rule.appliesTo, isNotNull, reason: rule.id);
    }
  });

  test('a malformed applies_to fails at load, naming the rule and field', () {
    String rule(String appliesTo) =>
        '''
id: test.rule
jurisdiction: us.faa.part61
citation: "test"
title: "Test"
effective_from: 2011-01-01
applies_to: $appliesTo
requirement: {kind: held_record_currently_valid, held_record_kind: x}
''';
    for (final (yaml, field) in [
      ('{}', 'any_held_record'),
      ('{any_held_record: []}', 'any_held_record'),
      ('{any_held_record: [x], aircraft_requires: nope}', 'aircraft_requires'),
      ('{any_held_record: [x], also_held_record: 3}', 'also_held_record'),
      ('{any_held_record: [x], basis_must_hold: {a: 3}}', 'basis_must_hold'),
      ('{any_held_record: [x], reference_class: {category: nope}}', 'category'),
    ]) {
      expect(
        () => parseCurrencyRuleYaml(rule(yaml)),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            allOf(contains('test.rule'), contains(field)),
          ),
        ),
        reason: yaml,
      );
    }
  });

  test('a pilot holding nothing sees no rules', () {
    expect(ids(const []), isEmpty);
  });

  test('an EASA SEP holder sees EASA rules and no FAA ones', () {
    expect(
      ids([
        _held(
          'rating.eu.easa.part-fcl.classRating.SEP(land)',
          until: const CalendarDate(2027, 1, 31),
        ),
      ]),
      {
        'eu.easa.fcl040.ratings_valid',
        'easa.fcl060.b1_passenger_recency',
        'eu.easa.fcl740a.sep_land_revalidation',
      },
    );
  });

  group('night currency', () {
    const easaNight = 'eu.easa.fcl060.b3_night_passenger_recency';
    const faaNight = 'us.faa.61_57_b.night_takeoff_landing_currency';
    const easa = Licence(jurisdictionId: 'eu.easa.part-fcl');
    const standalone = Licence(jurisdictionId: 'us.faa.part61');
    const based = Licence(
      jurisdictionId: 'us.faa.part61',
      basedOnJurisdictionId: 'eu.easa.part-fcl',
    );
    final day = [
      _held('rating.eu.easa.part-fcl.classRating.SEP(land)'),
      _held('rating.us.faa.part61.classRating.ASEL'),
    ];
    final night = [...day, _held('rating.eu.easa.part-fcl.nightRating.Night')];

    test('without an EASA night rating, neither EASA nor an FAA certificate '
        'based on that licence shows it', () {
      final shown = ids(day, licences: const [easa, based]);
      expect(shown, isNot(contains(easaNight)));
      expect(shown, isNot(contains(faaNight)));
      expect(shown, contains('us.faa.61_57_a.takeoff_landing_currency'));
    });

    test('a standalone FAA certificate shows it whatever EASA says', () {
      final shown = ids(day, licences: const [easa, standalone]);
      expect(shown, isNot(contains(easaNight)));
      expect(shown, contains(faaNight));
    });

    test('with an EASA night rating both show it', () {
      expect(
        ids(night, licences: const [easa, based]),
        containsAll([easaNight, faaNight]),
      );
    });

    test('an EASA IR does not stand in for the night rating', () {
      final held = [
        ...day,
        _held('rating.eu.easa.part-fcl.instrumentRating.IR'),
      ];
      expect(ids(held, licences: const [easa]), isNot(contains(easaNight)));
    });
  });

  test('a MEP holder is not shown SEP revalidation', () {
    expect(
      ids([
        _held(
          'rating.eu.easa.part-fcl.classRating.MEP(land)',
          until: const CalendarDate(2027, 1, 31),
        ),
      ]),
      isNot(contains('eu.easa.fcl740a.sep_land_revalidation')),
    );
  });

  test('SEP revalidation is left out when the rating has no expiry, since '
      'the window has nothing to anchor to', () {
    expect(
      ids([_held('rating.eu.easa.part-fcl.classRating.SEP(land)')]),
      isNot(contains('eu.easa.fcl740a.sep_land_revalidation')),
    );
  });

  test(
    'FAA instrument rules need an FAA instrument rating, not an EASA one',
    () {
      expect(ids([_held('rating.us.faa.part61.instrumentRating.IR')]), {
        'us.faa.61_57_c.instrument_currency',
        'us.faa.61_57_c.instrument_currency_grace_period',
      });
      expect(ids([_held('rating.eu.easa.part-fcl.instrumentRating.IR')]), {
        'eu.easa.fcl040.ratings_valid',
      });
    },
  );

  test('a lapsed medical still shows its rule', () {
    expect(
      ids([
        _held(
          'medical_certificate.easaClass2',
          until: const CalendarDate(2025, 6, 1),
        ),
      ]),
      {'eu.easa.med_a045.class2_validity'},
    );
  });

  test('§61.57(a)(2) replaces §61.57(a) for a tailwheel aircraft', () {
    const ordinary = 'us.faa.61_57_a.takeoff_landing_currency';
    const tailwheel = 'us.faa.61_57_a2.tailwheel_takeoff_landing_currency';
    final held = [_held('rating.us.faa.part61.classRating.ASEL')];

    expect(ids(held), allOf(contains(ordinary), isNot(contains(tailwheel))));
    expect(
      ids(
        held,
        aircraft: _sep.copyWith(
          requiredQualifications: const {
            'us.faa.part61': {AircraftQualification.faaTailwheel},
          },
        ),
      ),
      allOf(contains(tailwheel), isNot(contains(ordinary))),
    );
  });

  group('SEP revalidation counts SEP time only', () {
    ({int contributing, int recency}) evaluate(
      List<FlightRecord> flights,
      Aircraft reference,
    ) {
      final held = [
        _held(
          'rating.eu.easa.part-fcl.classRating.SEP(land)',
          until: const CalendarDate(2026, 12, 31),
        ),
      ];
      final rows = buildCurrencyDashboard(
        licences: const [
          CurrencyLicenceSpec(
            jurisdictionId: 'eu.easa.part-fcl',
            label: 'EASA',
            isPrimary: true,
            privilegeSummary: '',
            ruleIds: [
              'eu.easa.fcl740a.sep_land_revalidation',
              'easa.fcl060.b1_passenger_recency',
            ],
          ),
        ],
        loader: loader,
        subject: EvaluationSubject(
          flights: flights,
          referenceAircraft: reference,
          heldRecords: held,
        ),
        asOf: _asOf,
      ).groups.single.rows;
      return (
        contributing: rows[0].evaluation.result.contributingFlightIds
            .toSet()
            .length,
        recency: rows[1].evaluation.result.contributingFlightIds.length,
      );
    }

    final mep = _sep.copyWith(registration: 'G-TWIN', engineCount: 2);
    final helicopter = _sep.copyWith(
      registration: 'G-HELI',
      category: AircraftCategory.helicopter,
    );

    test('even when the last aircraft flown was a twin', () {
      expect(evaluate([_flight('sep', _sep)], mep).contributing, 1);
      expect(evaluate([_flight('mep', mep)], mep).contributing, 0);
    });

    test('and a single-engine piston helicopter is not in the class', () {
      final result = evaluate([_flight('heli', helicopter)], _sep);
      expect(result.contributing, 0);
      expect(result.recency, 0);
    });
  });
}
