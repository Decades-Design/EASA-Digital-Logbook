import 'dart:io';

import 'package:easa_digital_log/domain/currency/currency_rule_loader.dart';
import 'package:easa_digital_log/domain/currency/recency_group.dart';
import 'package:easa_digital_log/domain/model/aircraft.dart';
import 'package:easa_digital_log/domain/model/calendar_date.dart';
import 'package:easa_digital_log/ui/currency/rule_asset_paths.dart';
import 'package:flutter_test/flutter_test.dart';

const _easa = 'eu.easa.part-fcl';
const _faa = 'us.faa.part61';

/// Set up for the FAA with nothing required, so nothing about it is assumed.
const _sep = Aircraft(
  registration: 'G-SEPL',
  manufacturer: 'Cessna',
  model: '172',
  icaoTypeDesignator: 'C172',
  category: AircraftCategory.aeroplane,
  engineType: EngineType.piston,
  engineCount: 1,
  operatingSurface: OperatingSurface.land,
  requiresMultiCrew: false,
  requiredQualifications: {_faa: {}},
);

void main() {
  final rules = CurrencyRuleLoader.fromYaml([
    for (final path in ruleAssetPaths) File(path).readAsStringSync(),
  ]).allInForce(const CalendarDate(2026, 12, 27));

  List<RecencyGroup> groupsOf(String jurisdiction, List<FlownAircraft> flown) =>
      recencyGroups(flown: flown, jurisdictionId: jurisdiction, rules: rules);

  List<RecencyGroup> groups(String jurisdiction, List<Aircraft> flown) =>
      groupsOf(jurisdiction, [
        for (final aircraft in flown)
          (aircraft: aircraft, multiPilotOperation: false),
      ]);

  Map<String, List<String>> members(String jurisdiction, List<Aircraft> a) => {
    for (final group in groups(jurisdiction, a))
      group.key: [for (final aircraft in group.aircraft) aircraft.registration],
  };

  test('a class is one entry however many of its aircraft were flown', () {
    final flown = [
      _sep,
      _sep.copyWith(registration: 'G-PIPR', icaoTypeDesignator: 'P28A'),
      _sep,
    ];
    expect(members(_easa, flown), {
      'SEP(land)': ['G-SEPL', 'G-PIPR'],
    });
    expect(members(_faa, flown), {
      'ASEL': ['G-SEPL', 'G-PIPR'],
    });
  });

  test('tailwheel is its own entry for the FAA, §61.57(a)(1)(ii), and not for '
      'EASA', () {
    final flown = [
      _sep,
      _sep.copyWith(
        registration: 'G-CUBB',
        requiredQualifications: const {
          _faa: {AircraftQualification.faaTailwheel},
          _easa: {AircraftQualification.easaTailwheel},
        },
      ),
    ];
    expect(members(_faa, flown), {
      'ASEL': ['G-SEPL'],
      'ASEL+faaTailwheel': ['G-CUBB'],
    });
    expect(members(_easa, flown).keys, ['SEP(land)']);
  });

  test('a single-engine turboprop is another class for EASA only', () {
    final flown = [
      _sep,
      _sep.copyWith(registration: 'G-TURB', engineType: EngineType.turboprop),
    ];
    expect(members(_easa, flown).keys, ['SEP(land)', 'SET(land)']);
    expect(members(_faa, flown).keys, ['ASEL']);
  });

  test('a type rating is its own entry for both', () {
    final flown = [
      for (final registration in ['G-JETA', 'G-JETB'])
        _sep.copyWith(
          registration: registration,
          engineType: EngineType.turbofan,
          engineCount: 2,
          requiresMultiCrew: true,
          typeRatingDesignator: 'A320',
        ),
    ];
    for (final jurisdiction in [_easa, _faa]) {
      final group = groups(jurisdiction, flown).single;
      expect(group.name, 'A320');
      expect(group.aircraft, hasLength(2));
      expect(group.unconfirmedClass, isEmpty);
    }
  });

  test('an amphibian is in both EASA classes, and in both of the '
      'FAA\'s, each asked about alone', () {
    final flown = [
      _sep.copyWith(operatingSurface: OperatingSurface.amphibian),
      _sep.copyWith(registration: 'G-LAND'),
    ];
    final easa = groups(_easa, flown);
    expect(easa.map((g) => g.name), ['SEP(land)', 'SEP(sea)']);
    expect(easa.map((g) => g.reference.operatingSurface), [
      OperatingSurface.land,
      OperatingSurface.sea,
    ]);
    expect(easa.first.aircraft, hasLength(2));
    final faa = groups(_faa, flown);
    expect(faa.map((g) => g.name), ['ASEL', 'ASES']);
    expect(faa.map((g) => g.reference.operatingSurface), [
      OperatingSurface.land,
      OperatingSurface.sea,
    ]);
    expect(faa.first.aircraft, hasLength(2));
  });

  group('single-pilot and multi-pilot operations, FCL.060(b)(1)', () {
    final turboprop = _sep.copyWith(
      registration: 'G-TURB',
      engineType: EngineType.turboprop,
      engineCount: 2,
      typeRatingDesignator: 'BE90/99/100/200',
    );
    final single = (aircraft: turboprop, multiPilotOperation: false);
    final multi = (aircraft: turboprop, multiPilotOperation: true);

    /// Each group's form of operation, and whether the pilot is told it.
    List<(bool?, bool)> forms(String jurisdiction, List<FlownAircraft> flown) {
      final found = groupsOf(jurisdiction, flown);
      return [
        for (final group in found)
          (group.multiPilotOperation, group.namesFormOfOperation(found)),
      ];
    }

    test('flown both ways is two entries for EASA, the latest first', () {
      expect(forms(_easa, [multi, single, multi]), [
        (true, true),
        (false, true),
      ]);
      expect(groupsOf(_easa, [multi, single]).map((g) => g.key).toSet(), {
        'BE90/99/100/200+multiPilot',
        'BE90/99/100/200',
      });
    });

    test('and one for the FAA, whose §61.57 makes no such difference', () {
      expect(forms(_faa, [multi, single]), [(null, false)]);
    });

    test('flown one way is one entry, named only where multi-pilot flying '
        'says nothing about single-pilot', () {
      expect(forms(_easa, [single]), [(false, false)]);
      expect(forms(_easa, [multi]), [(true, true)]);
    });

    test('an aircraft needing two pilots is multi-pilot whatever its flights '
        'say', () {
      final airliner = turboprop.copyWith(requiresMultiCrew: true);
      expect(
        forms(_easa, [
          (aircraft: airliner, multiPilotOperation: false),
          (aircraft: airliner, multiPilotOperation: true),
        ]),
        [(true, false)],
      );
    });

    test('another class flown multi-pilot leaves the first one alone', () {
      expect(
        forms(_easa, [(aircraft: _sep, multiPilotOperation: false), multi]),
        [(false, false), (true, true)],
      );
    });
  });

  group('details never filled in', () {
    test('an import without an engine is not put in an EASA class or type, and '
        'its FAA class is marked as assumed', () {
      final blank = _sep.copyWith(
        registration: 'G-BLNK',
        engineType: EngineType.none,
      );
      final easa = groups(_easa, [_sep, blank]);
      expect(easa.map((g) => (g.name, g.unplaced)), [
        ('SEP(land)', false),
        ('G-BLNK', true),
      ]);
      expect(groups(_faa, [_sep, blank]).single.unconfirmedClass, [blank]);
    });

    test('a jet without a type rating is marked, §61.31(a)(2)', () {
      final jet = _sep.copyWith(
        engineType: EngineType.turbofan,
        engineCount: 2,
      );
      expect(groups(_faa, [jet]).single.unconfirmedClass, [jet]);
      expect(groups(_easa, [jet]).single.unplaced, isTrue);
    });

    test('FAA requirements nobody entered differ from none required', () {
      final unknown = _sep.copyWith(
        registration: 'G-UNKN',
        requiredQualifications: const {},
      );
      expect(groups(_faa, [_sep, unknown]).single.unconfirmedQualifications, [
        unknown,
      ]);
      expect(
        groups(_easa, [unknown]).single.unconfirmedQualifications,
        isEmpty,
      );
    });
  });

  test('a jurisdiction whose rules ask about no class has no groups', () {
    expect(groups('ca.tc.cars', [_sep]), isEmpty);
  });

  test('knows which rules are answered for a class', () {
    final asking = {
      for (final rule in rules)
        if (asksAboutClass(rule)) rule.id,
    };
    expect(asking, {
      'easa.fcl060.b1_passenger_recency',
      'eu.easa.fcl060.b3_night_passenger_recency',
      'us.faa.61_55_b.second_in_command',
      'us.faa.61_57_a.takeoff_landing_currency',
      'us.faa.61_57_a2.tailwheel_takeoff_landing_currency',
      'us.faa.61_57_b.night_takeoff_landing_currency',
      'us.faa.61_58_a1.pic_proficiency_check',
      'us.faa.61_58_a2.pic_proficiency_check_in_type',
      'us.faa.61_75.easa_rating',
    });
  });

  test('knows which rules look only at documents', () {
    final documents = {
      for (final rule in rules)
        if (needsOnlyDocuments(rule)) rule.id,
    };
    expect(documents, {
      'eu.easa.fcl040.ratings_valid',
      'eu.easa.fcl055.language_proficiency',
      'eu.easa.fcl055d.english_for_ir',
      'eu.easa.med_a045.class1_validity',
      'eu.easa.med_a045.class2_validity',
      'eu.easa.med_a045.lapl_validity',
      'us.faa.61_23.first_class_medical_airline_transport',
      'us.faa.61_23.first_class_medical_commercial',
      'us.faa.61_23.first_class_medical_validity',
      'us.faa.61_23.second_class_medical_commercial',
      'us.faa.61_23.second_class_medical_validity',
      'us.faa.61_23.student_medical',
      'us.faa.61_23.third_class_medical_validity',
      'us.faa.61_3_c.medical_foreign_based',
      'us.faa.61_75.easa_instrument_rating',
    });
  });
}
