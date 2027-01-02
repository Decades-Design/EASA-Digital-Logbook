import 'dart:io';

import 'package:easa_digital_log/domain/currency/currency_rule_evaluator.dart';
import 'package:easa_digital_log/domain/currency/currency_rule.dart';
import 'package:easa_digital_log/domain/currency/currency_rule_yaml.dart';
import 'package:easa_digital_log/domain/currency/evaluation_subject.dart';
import 'package:easa_digital_log/domain/currency/rule_result.dart';
import 'package:easa_digital_log/domain/model/calendar_date.dart';
import 'package:easa_digital_log/domain/model/flight.dart';
import 'package:easa_digital_log/domain/model/flight_duration.dart';
import 'package:easa_digital_log/domain/model/flight_logbook_date.dart';
import 'package:easa_digital_log/domain/model/flight_times.dart';
import 'package:easa_digital_log/domain/model/incomplete_flight.dart';
import 'package:easa_digital_log/domain/repository/flight_read_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/experience_logbook.dart';

/// A flight logged with its date and a total, because nobody wrote down when it
/// left and arrived. `§61.51(b)(1)` asks for no more.
void main() {
  final timed = flight(route: const ['HOME', 'AWAY'], hours: 1.5);
  final untimed = withoutTimes(timed);

  test('a flight holds its two times or a total, never a mix', () {
    final both = timed.flight;
    expect(untimed.flight.blockTimes, isNull);
    expect(untimed.flight.blockTime, both.blockTime);
    expect(untimed.flight.logbookDate, both.logbookDate);
    for (final wrong in [
      () => both.copyWith(offBlocks: null),
      () => both.copyWith(offBlocks: null, onBlocks: null),
      () => both.copyWith(recordedTotal: const FlightDuration(90)),
      () => untimed.flight.copyWith(recordedDate: null),
      () => untimed.flight.copyWith(offBlocks: both.offBlocks),
    ]) {
      expect(wrong, throwsA(isA<AssertionError>()));
    }
  });

  test('it comes after the other flights of its day', () {
    final late = flight(hours: 12);
    expect(untimed.flight.logbookOrder > late.flight.logbookOrder, isTrue);
    expect(
      untimed.flight.logbookOrder <
          flight(date: const CalendarDate(2026, 6, 2)).flight.logbookOrder,
      isTrue,
    );
  });

  group('every figure is that of the same flight with times', () {
    for (final jurisdiction in [easa, faa]) {
      for (final seat in Seat.values) {
        test('$jurisdiction, ${seat.name}', () {
          final record = flight(
            seat: seat,
            route: const ['HOME', 'AWAY'],
            night: 0.5,
            hood: 0.3,
            ifr: 1,
          );
          Map<String, FlightDuration> figures(FlightRecord record) => {
            for (final MapEntry(:key, :value) in projectionOf(
              jurisdiction,
            ).project(record.flight, record.aircraft).quantities.entries)
              key: value.value,
          };
          expect(figures(withoutTimes(record)), figures(record));
        });
      }
    }
  });

  for (final (jurisdiction, quantity) in [
    (easa, 'night'),
    (faa, 'nightFlightTime'),
  ]) {
    test('$jurisdiction says why it has no night time, and takes the one '
        'recorded', () {
      final projection = projectionOf(jurisdiction);
      final blank = untimed.flight.copyWith(recordedNight: null);
      final night = projection.project(blank, sep)[quantity]!;
      expect(night.value, FlightDuration.zero);
      expect(night.explanation, contains('logged without its times'));

      final recorded = blank.copyWith(recordedNight: const FlightDuration(30));
      expect(
        projection.project(recorded, sep)[quantity]!.value,
        const FlightDuration(30),
      );
    });
  }

  test('every currency rule reads it as it reads one with times', () {
    final rules = [
      for (final file
          in Directory('assets/rules')
              .listSync(recursive: true)
              .whereType<File>()
              .where((file) => file.path.endsWith('.yaml')))
        parseCurrencyRuleYaml(file.readAsStringSync()),
    ];
    final flights = [
      for (var day = 1; day <= 28; day++)
        flight(
          date: CalendarDate(2026, 12, day),
          seat: day % 7 == 0 ? Seat.dual : Seat.pic,
          landings: const CircuitCounts(dayFullStop: 1, nightFullStop: 1),
          approaches: const [
            Approach(
              type: ApproachType.ils,
              aerodromeIcao: 'HOME',
              runway: '9',
            ),
          ],
        ),
    ];
    RuleResult? evaluate(CurrencyRule rule, List<FlightRecord> flights) {
      try {
        return const CurrencyRuleEvaluator().evaluateRequirement(
          rule.requirement,
          EvaluationSubject(
            flights: flights,
            referenceAircraft: sep,
            multiPilotOperation: false,
          ),
          today,
        );
        // Counts from a rating or certificate, and this pilot has none.
      } on StateError {
        return null;
      }
    }

    var counted = 0;
    for (final rule in rules) {
      final withTimes = evaluate(rule, flights);
      expect(
        evaluate(rule, flights.map(withoutTimes).toList()),
        withTimes,
        reason: rule.id,
      );
      if (withTimes != null && '$withTimes'.contains('flight-')) counted++;
    }
    expect(counted, greaterThan(3));
  });

  group('a waiting entry', () {
    final entry = IncompleteFlight(
      aircraftRegistration: 'N1',
      route: const ['KABC', 'KDEF'],
      date: const CalendarDate(2026, 6, 1),
      capacity: capacityOf(Seat.pic),
      recordedNight: const FlightDuration(20),
      notes: const ['Total duration in ForeFlight: 1.4 h.'],
    );

    test('becomes a flight with the total from its file', () {
      expect(entry.missing(aircraftKnown: true), [
        RequiredFact.offBlocks,
        RequiredFact.onBlocks,
      ]);
      expect(entry.toFlight(), isNull);

      final accepted = entry.withSourceTotal!;
      expect(accepted.missing(aircraftKnown: true), isEmpty);
      final flight = accepted.toFlight()!;
      expect(flight.recordedDate, entry.date);
      expect(flight.recordedTotal, const FlightDuration(84));
      expect(flight.recordedNight, const FlightDuration(20));
      expect(flight.blockTimes, isNull);
    });

    test('leaves out a night longer than its total', () {
      final accepted = entry
          .copyWith(recordedNight: const FlightDuration(120))
          .withSourceTotal!;
      expect(accepted.nightLongerThanFlight, isTrue);
      expect(accepted.toFlight()!.recordedNight, isNull);
    });

    test('has nothing to offer with a block time, no date, or no total', () {
      for (final other in [
        entry.copyWith(offBlocks: timed.flight.offBlocks),
        entry.copyWith(onBlocks: timed.flight.onBlocks),
        entry.copyWith(date: null),
        entry.copyWith(notes: const []),
        entry.copyWith(notes: const ['Total duration in ForeFlight: 0.0 h.']),
        entry.withSourceTotal!,
      ]) {
        expect(other.withSourceTotal, isNull);
      }
    });
  });
}
