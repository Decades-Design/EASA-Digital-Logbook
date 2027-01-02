import 'package:easa_digital_log/domain/jurisdiction/jurisdiction_profile.dart';
import 'package:easa_digital_log/domain/jurisdiction/jurisdiction_registry.dart';
import 'package:easa_digital_log/domain/model/calendar_date.dart';
import 'package:easa_digital_log/domain/model/flight.dart';
import 'package:easa_digital_log/domain/model/flight_question.dart';
import 'package:easa_digital_log/domain/model/utc_instant.dart';
import 'package:easa_digital_log/domain/repository/flight_read_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/experience_logbook.dart';

void main() {
  const all = FlightQuestion.values;
  final everything = all.toSet();
  final easaAsks = registry.resolve(easa).questions;
  final faaAsks = registry.resolve(faa).questions;

  group('what a licence needs answered', () {
    test(
      'is in its profile, and every question has a profile that needs it',
      () {
        expect(easaAsks, {
          FlightQuestion.blockTimes,
          FlightQuestion.prePlannedRoute,
          FlightQuestion.ifr,
        });
        expect(faaAsks, everything.difference(easaAsks));
      },
    );

    test('is inherited until a profile names its own', () {
      final family = JurisdictionRegistry([
        parseJurisdictionProfileYaml('id: root\nflight_questions: [ifr]\n'),
        parseJurisdictionProfileYaml('id: same\nextends: root\n'),
        parseJurisdictionProfileYaml(
          'id: own\nextends: root\noverrides:\n  flight_questions: [own_power]\n',
        ),
      ]);
      expect(family.resolve('same').questions, {FlightQuestion.ifr});
      expect(family.resolve('own').questions, {FlightQuestion.ownPower});
    });

    test('cannot be a question the form does not have', () {
      expect(
        () => parseJurisdictionProfileYaml(
          'id: root\nflight_questions: [favourite_colour]\n',
        ),
        throwsA(anything),
      );
    });
  });

  group('openQuestions', () {
    Set<FlightQuestion> open(
      FlightRecord record, {
      Set<FlightQuestion>? notAsked,
      Set<FlightQuestion>? asked,
    }) => openQuestions(
      record.flight.copyWith(notAsked: notAsked ?? everything),
      asked: asked ?? everything,
      today: UtcInstant.utc(2026, 12, 28, 12),
    );

    test('holds only what was never asked and a licence needs', () {
      expect(open(withoutTimes(flight()), notAsked: {}), isEmpty);
      expect(open(withoutTimes(flight()), asked: easaAsks), easaAsks);
    });

    test('asks for the times only where the flight has none', () {
      expect(open(flight()), isNot(contains(FlightQuestion.blockTimes)));
    });

    test('asks about the FAA night hours for 90 days, where there were night '
        'landings', () {
      bool asks(CalendarDate date, CircuitCounts landings) => open(
        flight(date: date, landings: landings),
      ).contains(FlightQuestion.nightCurrencyWindow);

      const atNight = CircuitCounts(nightFullStop: 1);
      expect(asks(const CalendarDate(2026, 10, 1), atNight), isTrue);
      expect(asks(const CalendarDate(2026, 9, 1), atNight), isFalse);
      expect(
        asks(
          const CalendarDate(2026, 10, 1),
          const CircuitCounts(dayFullStop: 1),
        ),
        isFalse,
      );
    });

    test('asks about approaches for six calendar months', () {
      bool asks(CalendarDate date) => open(
        flight(date: date),
      ).contains(FlightQuestion.instrumentProcedures);

      expect(asks(const CalendarDate(2026, 6, 1)), isTrue);
      expect(asks(const CalendarDate(2026, 5, 31)), isFalse);
    });
  });

  test('an answer settles its own question and nothing else', () {
    final unasked = flight(
      route: const ['HOME', 'AWAY'],
    ).flight.copyWith(prePlannedNavigation: false, notAsked: everything);

    final planned = answerYes(unasked, FlightQuestion.prePlannedRoute);
    expect(
      planned,
      unasked.copyWith(
        prePlannedNavigation: true,
        notAsked: everything.difference({FlightQuestion.prePlannedRoute}),
      ),
    );
    final notRated = answerNo(unasked, FlightQuestion.ratedForAircraft);
    expect(notRated.capacity.ratedForAircraft, isFalse);
    expect(notRated.notAsked, isNot(contains(FlightQuestion.ratedForAircraft)));
    for (final question in all) {
      expect(answerNo(unasked, question).notAsked, hasLength(all.length - 1));
    }
  });

  group('an imported flight', () {
    test('remembers what its file left open and no licence needs', () {
      expect(markNotAsked(flight().flight, everything).notAsked, isEmpty);
      expect(
        markNotAsked(
          flight(seat: Seat.dual, landings: const CircuitCounts()).flight,
          easaAsks,
        ).notAsked,
        {
          FlightQuestion.ratedForAircraft,
          FlightQuestion.overflownPoints,
          FlightQuestion.ownPower,
          FlightQuestion.nightCurrencyWindow,
        },
      );
      expect(
        markNotAsked(withoutTimes(flight()).flight, faaAsks).notAsked,
        easaAsks,
      );
      expect(
        markNotAsked(flight().flight, faaAsks).notAsked,
        easaAsks.difference({FlightQuestion.blockTimes}),
      );
    });

    test('was asked what its file answers', () {
      final answered = flight(
        route: const ['HOME', 'AWAY'],
        ifr: 1,
      ).flight.copyWith(ownPowerMovement: UtcInstant.utc(2026, 6, 1, 8, 5));
      expect(markNotAsked(answered, faaAsks).notAsked, isEmpty);
      expect(
        markNotAsked(answered, easaAsks).notAsked,
        isNot(contains(FlightQuestion.ownPower)),
      );
    });
  });

  group('a figure says that it rests on a question nobody asked', () {
    String why(
      FlightRecord record,
      String jurisdiction,
      String quantity,
      Set<FlightQuestion> notAsked,
    ) => projectionOf(jurisdiction)
        .project(
          record.flight.copyWith(notAsked: notAsked),
          record.aircraft,
        )[quantity]!
        .explanation;

    final away = flight(route: const ['HOME', 'AWAY']);
    final unplanned = FlightRecord(
      id: away.id,
      aircraft: away.aircraft,
      flight: away.flight.copyWith(prePlannedNavigation: false),
    );
    for (final (name, record, jurisdiction, quantity, question) in [
      (
        'EASA cross-country',
        unplanned,
        easa,
        'crossCountry',
        FlightQuestion.prePlannedRoute,
      ),
      ('EASA IFR time', flight(), easa, 'ifr', FlightQuestion.ifr),
      (
        'FAA instrument time',
        flight(),
        faa,
        'instrument',
        FlightQuestion.instrumentTime,
      ),
      (
        'FAA cross-country for an ATP certificate',
        flight(),
        faa,
        'crossCountryAirlineTransportPilot',
        FlightQuestion.overflownPoints,
      ),
      ('FAA flight time', flight(), faa, 'flightTime', FlightQuestion.ownPower),
    ]) {
      test(name, () {
        expect(
          why(record, jurisdiction, quantity, {question}),
          contains('you were not asked'),
        );
        expect(
          why(record, jurisdiction, quantity, {}),
          isNot(contains('you were not asked')),
        );
      });
    }
  });

  test('a name from a newer version is refused, not dropped', () {
    expect(() => FlightQuestion.byId('from_the_future'), throwsArgumentError);
  });
}
