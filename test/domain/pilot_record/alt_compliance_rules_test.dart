import 'dart:io';

import 'package:easa_digital_log/domain/currency/currency_rule.dart';
import 'package:easa_digital_log/domain/currency/currency_rule_evaluator.dart';
import 'package:easa_digital_log/domain/currency/currency_rule_yaml.dart';
import 'package:easa_digital_log/domain/currency/evaluation_subject.dart';
import 'package:easa_digital_log/domain/currency/held_record.dart';
import 'package:easa_digital_log/domain/currency/rule_result.dart';
import 'package:easa_digital_log/domain/model/aircraft.dart';
import 'package:easa_digital_log/domain/model/calendar_date.dart';
import 'package:easa_digital_log/domain/model/flight.dart';
import 'package:easa_digital_log/domain/model/flight_duration.dart';
import 'package:easa_digital_log/domain/model/instructor_presence.dart';
import 'package:flutter_test/flutter_test.dart';

import '../currency/currency_test_helpers.dart';

CurrencyRule _loadRule(String path) =>
    parseCurrencyRuleYaml(File(path).readAsStringSync());

void main() {
  const evaluator = CurrencyRuleEvaluator();

  group('eu.easa.fcl060.b3_night_passenger_recency (#46)', () {
    final rule = _loadRule(
      'assets/rules/easa/fcl060_b3_night_passenger_recency.yaml',
    );

    test('metadata matches the regulation', () {
      expect(rule.citation, 'FCL.060(b)(3)');
    });

    test('3 landings with 1 at night, no IR held: satisfied', () {
      final asOf = CalendarDate(2024, 6, 1);
      final subject = EvaluationSubject(
        referenceAircraft: testAircraft,
        flights: [
          currencyTestRecord(
            '1',
            currencyTestFlight(
              date: CalendarDate(2024, 5, 1),
              landings: const CircuitCounts(nightFullStop: 1),
            ),
          ),
          currencyTestRecord(
            '2',
            currencyTestFlight(
              date: CalendarDate(2024, 5, 2),
              landings: const CircuitCounts(dayFullStop: 1),
            ),
          ),
          currencyTestRecord(
            '3',
            currencyTestFlight(
              date: CalendarDate(2024, 5, 3),
              landings: const CircuitCounts(dayFullStop: 1),
            ),
          ),
        ],
      );

      final result = evaluator.evaluateRequirement(
        rule.requirement,
        subject,
        asOf,
      );

      expect(result.satisfied, isTrue);
    });

    test('3 landings, none at night, but a valid IR is held: satisfied', () {
      final asOf = CalendarDate(2024, 6, 1);
      final subject = EvaluationSubject(
        referenceAircraft: testAircraft,
        flights: [
          for (var i = 0; i < 3; i++)
            currencyTestRecord(
              '$i',
              currencyTestFlight(
                date: CalendarDate(2024, 5, i + 1),
                landings: const CircuitCounts(dayFullStop: 1),
              ),
            ),
        ],
        heldRecords: [
          HeldRecord(
            kind: 'rating.eu.easa.part-fcl.instrumentRating.IR',
            validFrom: CalendarDate(2023, 1, 1),
            validUntil: CalendarDate(2025, 1, 1),
          ),
        ],
      );

      final result = evaluator.evaluateRequirement(
        rule.requirement,
        subject,
        asOf,
      );

      expect(result.satisfied, isTrue);
    });

    test('3 landings, none at night, no IR held: unsatisfied', () {
      final asOf = CalendarDate(2024, 6, 1);
      final subject = EvaluationSubject(
        referenceAircraft: testAircraft,
        flights: [
          for (var i = 0; i < 3; i++)
            currencyTestRecord(
              '$i',
              currencyTestFlight(
                date: CalendarDate(2024, 5, i + 1),
                landings: const CircuitCounts(dayFullStop: 1),
              ),
            ),
        ],
      );

      final result = evaluator.evaluateRequirement(
        rule.requirement,
        subject,
        asOf,
      );

      expect(result.satisfied, isFalse);
    });

    test(
      'only 2 landings total, one at night, no IR: unsatisfied -- the b1 base is not met',
      () {
        final asOf = CalendarDate(2024, 6, 1);
        final subject = EvaluationSubject(
          referenceAircraft: testAircraft,
          flights: [
            currencyTestRecord(
              '1',
              currencyTestFlight(
                date: CalendarDate(2024, 5, 1),
                landings: const CircuitCounts(nightFullStop: 1),
              ),
            ),
            currencyTestRecord(
              '2',
              currencyTestFlight(
                date: CalendarDate(2024, 5, 2),
                landings: const CircuitCounts(dayFullStop: 1),
              ),
            ),
          ],
        );

        final result = evaluator.evaluateRequirement(
          rule.requirement,
          subject,
          asOf,
        );

        expect(result.satisfied, isFalse);
      },
    );

    test('an expired IR does not substitute for the night landing', () {
      final asOf = CalendarDate(2024, 6, 1);
      final subject = EvaluationSubject(
        referenceAircraft: testAircraft,
        flights: [
          for (var i = 0; i < 3; i++)
            currencyTestRecord(
              '$i',
              currencyTestFlight(
                date: CalendarDate(2024, 5, i + 1),
                landings: const CircuitCounts(dayFullStop: 1),
              ),
            ),
        ],
        heldRecords: [
          HeldRecord(
            kind: 'rating.eu.easa.part-fcl.instrumentRating.IR',
            validFrom: CalendarDate(2018, 1, 1),
            validUntil: CalendarDate(2019, 1, 1), // lapsed
          ),
        ],
      );

      final result = evaluator.evaluateRequirement(
        rule.requirement,
        subject,
        asOf,
      );

      expect(result.satisfied, isFalse);
    });
  });

  group('us.faa.61_56.flight_review (#49)', () {
    final rule = _loadRule('assets/rules/faa/61_56_flight_review.yaml');

    test('metadata matches the regulation', () {
      expect(rule.citation, '§61.56(c)-(e)');
    });

    test('valid through the end of the 24th calendar month, not 730 days', () {
      final subject = EvaluationSubject(
        flights: [
          currencyTestRecord(
            '1',
            currencyTestFlight(
              date: CalendarDate(2022, 1, 31),
              alternativeComplianceEvents: const {
                AlternativeComplianceEvent.faaFlightReview,
              },
            ),
          ),
        ],
      );

      final lastValidDay = evaluator.evaluateRequirement(
        rule.requirement,
        subject,
        CalendarDate(2024, 1, 31),
      );
      final firstLapsedDay = evaluator.evaluateRequirement(
        rule.requirement,
        subject,
        CalendarDate(2024, 2, 1),
      );

      expect(lastValidDay.satisfied, isTrue);
      expect(firstLapsedDay.satisfied, isFalse);
    });

    test('an instrument proficiency check replaces it only from an examiner -- '
        '§61.56(d)(1)', () {
      bool satisfiedBy(InstructorCapacity givenBy) {
        final flight = currencyTestFlight(
          date: CalendarDate(2023, 6, 1),
          alternativeComplianceEvents: const {
            AlternativeComplianceEvent.faaInstrumentProficiencyCheck,
          },
        );
        final subject = EvaluationSubject(
          flights: [
            currencyTestRecord(
              '1',
              flight.copyWith(
                capacity: flight.capacity.copyWith(
                  instructor: InstructorPresence(
                    capacity: givenBy,
                    influencedFlight: true,
                  ),
                ),
              ),
            ),
          ],
        );
        return evaluator
            .evaluateRequirement(
              rule.requirement,
              subject,
              CalendarDate(2024, 1, 1),
            )
            .satisfied;
      }

      expect(satisfiedBy(InstructorCapacity.flightExaminer), isTrue);
      expect(satisfiedBy(InstructorCapacity.flightInstructor), isFalse);
    });

    test('a passed practical test or a proficiency programme phase replaces it '
        '-- §61.56(d), (e)', () {
      for (final event in [
        AlternativeComplianceEvent.faaPracticalTestPassed,
        AlternativeComplianceEvent.faaProficiencyProgramPhase,
      ]) {
        final result = evaluator.evaluateRequirement(
          rule.requirement,
          EvaluationSubject(
            flights: [
              currencyTestRecord(
                '1',
                currencyTestFlight(
                  date: CalendarDate(2023, 6, 1),
                  alternativeComplianceEvents: {event},
                ),
              ),
            ],
          ),
          CalendarDate(2024, 1, 1),
        );
        expect(result.satisfied, isTrue, reason: event.name);
      }
    });

    test('no flight review and no IPC: unsatisfied', () {
      final result = evaluator.evaluateRequirement(
        rule.requirement,
        const EvaluationSubject(flights: []),
        CalendarDate(2024, 1, 1),
      );

      expect(result.satisfied, isFalse);
    });
  });

  group('us.faa.61_57_c instrument currency + grace period (#50)', () {
    final currentRule = _loadRule(
      'assets/rules/faa/61_57_c_instrument_currency.yaml',
    );
    final graceRule = _loadRule(
      'assets/rules/faa/61_57_c_instrument_currency_grace_period.yaml',
    );

    Flight instrumentFlight(CalendarDate date) => currencyTestFlight(
      date: date,
      approaches: const [
        Approach(
          type: ApproachType.ils,
          aerodromeIcao: 'EGXX',
          runway: '27',
          count: 6,
          flownOnInstruments: true,
        ),
      ],
      holdingProceduresCount: 1,
      trackingPerformed: true,
    );

    test(
      'six approaches, holding and tracking within 6 months: fully current',
      () {
        final subject = EvaluationSubject(
          referenceAircraft: testAircraft,
          flights: [
            currencyTestRecord('1', instrumentFlight(CalendarDate(2024, 1, 1))),
          ],
        );
        final asOf = CalendarDate(2024, 6, 1);

        expect(
          evaluator
              .evaluateRequirement(currentRule.requirement, subject, asOf)
              .satisfied,
          isTrue,
        );
      },
    );

    test(
      'lapsed but in grace: fails the 6-month rule, but can still regain currency alone',
      () {
        // Current until 31 July, so within 6 calendar months of lapsing.
        final subject = EvaluationSubject(
          referenceAircraft: testAircraft,
          flights: [
            currencyTestRecord('1', instrumentFlight(CalendarDate(2024, 1, 1))),
          ],
        );
        final asOf = CalendarDate(2024, 9, 1);

        final current = evaluator.evaluateRequirement(
          currentRule.requirement,
          subject,
          asOf,
        );
        final inGrace = evaluator.evaluateRequirement(
          graceRule.requirement,
          subject,
          asOf,
        );

        expect(current.satisfied, isFalse);
        expect(inGrace.satisfied, isTrue);
      },
    );

    test('lapsed past grace: fails both, an IPC is required', () {
      // Current until 31 July 2023: lapsed for more than 6 calendar months.
      final subject = EvaluationSubject(
        referenceAircraft: testAircraft,
        flights: [
          currencyTestRecord('1', instrumentFlight(CalendarDate(2023, 1, 1))),
        ],
      );
      final asOf = CalendarDate(2024, 2, 1);

      final current = evaluator.evaluateRequirement(
        currentRule.requirement,
        subject,
        asOf,
      );
      final inGrace = evaluator.evaluateRequirement(
        graceRule.requirement,
        subject,
        asOf,
      );

      expect(current.satisfied, isFalse);
      expect(inGrace.satisfied, isFalse);
    });

    test('an IPC alone satisfies currency without any approaches at all', () {
      final subject = EvaluationSubject(
        referenceAircraft: testAircraft,
        flights: [
          currencyTestRecord(
            '1',
            currencyTestFlight(
              date: CalendarDate(2024, 3, 1),
              alternativeComplianceEvents: const {
                AlternativeComplianceEvent.faaInstrumentProficiencyCheck,
              },
            ),
          ),
        ],
      );

      final result = evaluator.evaluateRequirement(
        currentRule.requirement,
        subject,
        CalendarDate(2024, 6, 1),
      );

      expect(result.satisfied, isTrue);
    });

    test(
      'five approaches is not enough -- the count is exactly six, not "several"',
      () {
        final subject = EvaluationSubject(
          referenceAircraft: testAircraft,
          flights: [
            currencyTestRecord(
              '1',
              currencyTestFlight(
                date: CalendarDate(2024, 1, 1),
                approaches: const [
                  Approach(
                    type: ApproachType.ils,
                    aerodromeIcao: 'EGXX',
                    runway: '27',
                    count: 5,
                    flownOnInstruments: true,
                  ),
                ],
                holdingProceduresCount: 1,
                trackingPerformed: true,
              ),
            ),
          ],
        );

        final result = evaluator.evaluateRequirement(
          currentRule.requirement,
          subject,
          CalendarDate(2024, 6, 1),
        );

        expect(result.satisfied, isFalse);
      },
    );

    Flight tasks(CalendarDate date, {int approaches = 3, bool? onInstruments}) {
      final flight = instrumentFlight(date);
      return flight.copyWith(
        approaches: [
          flight.approaches.single.copyWith(
            count: approaches,
            flownOnInstruments: onInstruments,
          ),
        ],
      );
    }

    test('tasks too spread out ever to have made the pilot current do not open '
        'the grace period -- §61.57(d)(1)', () {
      final subject = EvaluationSubject(
        referenceAircraft: testAircraft,
        flights: [
          currencyTestRecord(
            '1',
            tasks(CalendarDate(2024, 1, 10), onInstruments: true),
          ),
          currencyTestRecord(
            '2',
            tasks(CalendarDate(2024, 11, 10), onInstruments: true),
          ),
        ],
      );

      final inGrace = evaluator.evaluateRequirement(
        graceRule.requirement,
        subject,
        CalendarDate(2024, 12, 1),
      );

      expect(inGrace.satisfied, isFalse);
    });

    test('the grace period ends 6 calendar months after currency did', () {
      final subject = EvaluationSubject(
        referenceAircraft: testAircraft,
        flights: [
          currencyTestRecord('1', instrumentFlight(CalendarDate(2024, 1, 10))),
        ],
      );
      RuleResult on(CalendarDate asOf) =>
          evaluator.evaluateRequirement(graceRule.requirement, subject, asOf);

      expect(on(CalendarDate(2024, 9, 1)).expiresOn, CalendarDate(2025, 1, 31));
      expect(on(CalendarDate(2025, 1, 31)).satisfied, isTrue);
      expect(on(CalendarDate(2025, 2, 1)).satisfied, isFalse);
    });

    test('a visual approach does not count, and one nobody described is '
        'reported as unconfirmed -- §61.57(c)(1)', () {
      RuleResult withApproaches({required bool? onInstruments}) {
        final flight = tasks(
          CalendarDate(2024, 5, 1),
          approaches: 6,
          onInstruments: onInstruments,
        ).copyWith(actualInstrumentTime: const FlightDuration(30));
        return evaluator.evaluateRequirement(
          currentRule.requirement,
          EvaluationSubject(
            referenceAircraft: testAircraft,
            flights: [currencyTestRecord('1', flight)],
          ),
          CalendarDate(2024, 6, 1),
        );
      }

      expect(withApproaches(onInstruments: true).satisfied, isTrue);

      final visual = withApproaches(onInstruments: false);
      expect(visual.satisfied, isFalse);
      expect(visual.unconfirmedFlightIds, isEmpty);

      final unknown = withApproaches(onInstruments: null);
      expect(unknown.satisfied, isFalse);
      expect(unknown.unconfirmedFlightIds, ['1']);
    });

    test('helicopter tasks do not keep aeroplane privileges current', () {
      final subject = EvaluationSubject(
        referenceAircraft: testAircraft,
        flights: [
          currencyTestRecord(
            '1',
            instrumentFlight(CalendarDate(2024, 5, 1)),
            aircraft: testAircraft.copyWith(
              category: AircraftCategory.helicopter,
            ),
          ),
        ],
      );

      final result = evaluator.evaluateRequirement(
        currentRule.requirement,
        subject,
        CalendarDate(2024, 6, 1),
      );

      expect(result.satisfied, isFalse);
    });
  });
}
