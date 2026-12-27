import 'dart:io';

import 'package:easa_digital_log/domain/currency/currency_rule_evaluator.dart';
import 'package:easa_digital_log/domain/currency/currency_rule_yaml.dart';
import 'package:easa_digital_log/domain/currency/evaluation_subject.dart';
import 'package:easa_digital_log/domain/currency/rule_result.dart';
import 'package:easa_digital_log/domain/model/aircraft.dart';
import 'package:easa_digital_log/domain/model/calendar_date.dart';
import 'package:easa_digital_log/domain/model/flight.dart';
import 'package:flutter_test/flutter_test.dart';

import '../currency_test_helpers.dart';

/// What the FAA landing rules do with landings whose type, or time of night,
/// was never recorded: never count them, and never drop them silently.
void main() {
  final tailwheel = testAircraft.copyWith(
    requiredQualifications: const {
      'us.faa.part61': {AircraftQualification.faaTailwheel},
    },
  );

  RuleResult evaluate(
    String file,
    Flight flight, {
    Aircraft? flown,
    Aircraft? reference,
  }) => const CurrencyRuleEvaluator().evaluateRequirement(
    parseCurrencyRuleYaml(
      File('assets/rules/faa/$file.yaml').readAsStringSync(),
    ).requirement,
    EvaluationSubject(
      referenceAircraft: reference ?? testAircraft,
      flights: [
        currencyTestRecord('1', flight, aircraft: flown ?? testAircraft),
      ],
    ),
    const CalendarDate(2024, 6, 1),
  );

  Flight circuits(CircuitCounts counts) => currencyTestFlight(
    date: const CalendarDate(2024, 5, 1),
    takeoffs: counts,
    landings: counts,
  );

  group('night, §61.57(b)(1)', () {
    const rule = '61_57_b_night_takeoff_landing_currency';
    final night = circuits(const CircuitCounts(nightFullStop: 3));

    test('three inside the window count', () {
      final result = evaluate(
        rule,
        night.copyWith(nightCurrencyTakeoffs: 3, nightCurrencyLandings: 3),
      );
      expect(result.satisfied, isTrue);
      expect(result.unconfirmedFlightIds, isEmpty);
    });

    test('three in civil-twilight night but outside the window do not', () {
      final result = evaluate(
        rule,
        night.copyWith(nightCurrencyTakeoffs: 0, nightCurrencyLandings: 0),
      );
      expect(result.satisfied, isFalse);
      expect(result.unconfirmedFlightIds, isEmpty);
    });

    test('three nobody placed are unconfirmed', () {
      final result = evaluate(rule, night);
      expect(result.satisfied, isFalse);
      expect(result.unconfirmedFlightIds, ['1']);
      expect(result.unconfirmedFact, UnconfirmedFact.nightCurrencyWindow);
    });

    test('day landings raise no question', () {
      final result = evaluate(
        rule,
        circuits(const CircuitCounts(dayFullStop: 3)),
      );
      expect(result.satisfied, isFalse);
      expect(result.unconfirmedFlightIds, isEmpty);
    });
  });

  group('tailwheel, §61.57(a)(1)(ii)', () {
    const rule = '61_57_a2_tailwheel_takeoff_landing_currency';
    final day = circuits(const CircuitCounts(dayFullStop: 3));

    test('landings of unrecorded type are unconfirmed', () {
      final result = evaluate(
        rule,
        day.copyWith(landingTypesRecorded: false),
        flown: tailwheel,
        reference: tailwheel,
      );
      expect(result.satisfied, isFalse);
      expect(result.unconfirmedFlightIds, ['1']);
      expect(result.unconfirmedFact, UnconfirmedFact.landingTypes);
    });

    test(
      'but still count for §61.57(a)(1) by day, which takes any landing',
      () {
        final result = evaluate(
          '61_57_a_takeoff_landing_currency',
          day.copyWith(landingTypesRecorded: false),
        );
        expect(result.satisfied, isTrue);
      },
    );
  });

  group('same class, §61.5(b)', () {
    const rule = '61_57_a_takeoff_landing_currency';
    final day = circuits(const CircuitCounts(dayFullStop: 3));

    for (final (name, flown, counts) in [
      (
        'a turboprop single and a piston single',
        testAircraft.copyWith(engineType: EngineType.turboprop),
        true,
      ),
      ('a twin and a single', testAircraft.copyWith(engineCount: 2), false),
      (
        'a seaplane and a landplane',
        testAircraft.copyWith(operatingSurface: OperatingSurface.sea),
        false,
      ),
      (
        'a helicopter and an aeroplane',
        testAircraft.copyWith(category: AircraftCategory.helicopter),
        false,
      ),
    ]) {
      test('$name ${counts ? 'share' : 'do not share'} a class', () {
        expect(evaluate(rule, day, flown: flown).satisfied, counts);
      });
    }
  });
}
