import 'package:easa_digital_log/domain/experience/experience_goal_yaml.dart';
import 'package:easa_digital_log/domain/experience/experience_progress.dart';
import 'package:easa_digital_log/domain/model/aircraft.dart';
import 'package:easa_digital_log/domain/model/calendar_date.dart';
import 'package:easa_digital_log/domain/model/flight.dart';
import 'package:easa_digital_log/domain/model/flight_duration.dart';
import 'package:easa_digital_log/domain/model/fstd.dart';
import 'package:easa_digital_log/domain/model/simulator_session.dart';
import 'package:easa_digital_log/domain/pilot_record/licence.dart';
import 'package:easa_digital_log/domain/repository/flight_read_repository.dart';
import 'package:easa_digital_log/domain/totals/starting_totals.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/experience_logbook.dart';

FlightDuration h(num hours) => FlightDuration((hours * 60).round());

/// Two hours by night, with every take-off and landing at night.
const _nightStops = CircuitCounts(nightFullStop: 3, nightTouchAndGo: 2);

void main() {
  final cpl = shippedGoal('easa/cpl_a');
  final commercial = shippedGoal('faa/commercial_asel');

  group('EASA CPL(A)', () {
    test('names what is missing', () {
      final progress = progressOf(cpl, hoursOf(144, flight));
      final total = progress.time('Flight time');
      expect(total.total, h(144));
      expect(total.missing, h(56));
      expect(total.met, isFalse);
      expect(progress.time('PIC').met, isTrue);
      expect(progress.time('Cross-country as PIC').missing, h(20));
      expect(progress.time('Instrument instruction').missing, h(10));
      expect(progress.count('Solo take-offs at night').missing, 5);
    });

    test('is complete with the experience Appendix 3 asks for', () {
      final flights = [
        ...hoursOf(150, () => flight(route: ['HOME', 'AWAY', 'HOME'])),
        flight(
          route: ['HOME', 'AWAY', 'FAR', 'HOME'],
          hours: 4,
          landings: const CircuitCounts(dayFullStop: 3),
        ),
        ...hoursOf(
          40,
          () => flight(
            seat: Seat.dual,
            route: ['HOME', 'NEAR', 'HOME'],
            night: 2,
            hood: 2,
          ),
        ),
        ...hoursOf(
          10,
          () => flight(
            seat: Seat.solo,
            night: 2,
            landings: _nightStops,
            takeoffs: _nightStops,
          ),
        ),
      ];
      final progress = progressOf(cpl, flights);
      expect([
        for (final r in progress.needed)
          if (!r.met) r.requirement.title,
      ], isEmpty);
      expect(progress.met, isTrue);
      // Asked only for a multi-engine skill test, so shown and not needed.
      expect(progress.named('Multi-engine aeroplanes').met, isFalse);
      expect(progress.named('Multi-engine aeroplanes').optional, isTrue);
    });

    test('glider and TMG hours as PIC count up to 30, and no others do', () {
      final progress = progressOf(cpl, [
        ...hoursOf(40, () => flight(aircraft: tmg)),
        ...hoursOf(20, () => flight(aircraft: tmg, seat: Seat.dual)),
        ...hoursOf(10, flight),
      ]);
      final total = progress.time('Flight time');
      expect(total.total, h(40));
      expect(total.capped.single.logged, h(40));
      expect(total.capped.single.credited, h(30));
      expect(
        progress.time('Flight time before the flying course').total,
        h(20),
      );
      expect(progress.time('PIC').total, h(10));
    });

    // FCL.035(a)(2), (3).
    test('PICUS and SPIC count as flight time but not as PIC', () {
      final progress = progressOf(cpl, [
        flight(),
        flight(seat: Seat.picus),
        flight(seat: Seat.spic),
      ]);
      expect(progress.time('Flight time').total, h(6));
      expect(progress.time('PIC').total, h(2));
    });

    test('the 540 km flight has to be one flight that does it all', () {
      SingleFlightAmount best(List<FlightRecord> flights) =>
          progressOf(cpl, flights).single('VFR cross-country of 540 km as PIC');
      const stops = CircuitCounts(dayFullStop: 3);
      final route = ['HOME', 'AWAY', 'FAR', 'HOME'];

      final good = flight(route: route, landings: stops);
      expect(best([flight(), good]).met, isTrue);
      expect(best([flight(), good]).flight, good);

      expect(
        best([
          flight(route: ['HOME', 'NEAR', 'AWAY', 'HOME'], landings: stops),
        ]).problems,
        ['route of 222 km, needs 540 km'],
      );
      expect(
        best([
          flight(route: ['HOME', 'FAR', 'HOME'], landings: stops),
        ]).problems,
        ['1 of 2 landings at other aerodromes'],
      );
      expect(best([flight(route: route)]).problems, [
        'too few of the landings were full stops',
      ]);
      expect(
        best([
          flight(route: route, landings: stops, landingTypesRecorded: false),
        ]).met,
        isTrue,
        reason: 'three full stops are enough whatever the others were',
      );
      expect(best([flight(route: route, landings: stops, ifr: 1)]).problems, [
        'flown under IFR',
      ]);
      expect(best([flight(route: route, seat: Seat.dual)]).flight, isNull);
      expect(best([]).flight, isNull);
    });

    test('says so when the position of an aerodrome is unknown', () {
      expect(
        progressOf(cpl, [
          flight(
            route: ['HOME', 'XXXX', 'AWAY', 'HOME'],
            landings: const CircuitCounts(dayFullStop: 3),
          ),
        ]).single('VFR cross-country of 540 km as PIC').problems,
        ['the position of an aerodrome is not known'],
      );
    });

    test('solo night landings have to be recorded as full stops', () {
      CountAmount landings({required bool recorded}) => progressOf(cpl, [
        flight(
          seat: Seat.solo,
          night: 2,
          landings: _nightStops,
          landingTypesRecorded: recorded,
        ),
      ]).count('Solo full-stop landings at night');
      expect(landings(recorded: true).total, 3);
      expect(landings(recorded: false).total, 0);
      expect(landings(recorded: false).pending, 5);
    });
  });

  group('time that has to be two things at once', () {
    final both = parseExperienceGoalYaml('''
id: t
jurisdiction: $easa
title: T
citation: T
effective_from: 2020-01-01
requirements:
  - {title: Both, citation: T, hours: 10, time: [night, instrument]}
  - {title: Day, citation: T, hours: 10, time: [instrument, {outside: night}]}
''');

    test('counts only the part that certainly was', () {
      final progress = progressOf(both, [flight(night: 1.5, hood: 1)]);
      expect(progress.time('Both').total, h(0.5));
      expect(progress.named('Both').assumptions, {Assumption.overlap});
      // Half an hour by day at most, and maybe none of it by instruments.
      expect(progress.time('Day').total, h(0));
      expect(progress.time('Day').pending, h(0.5));
    });

    test('counts nothing, but says so, when it may not have been', () {
      final progress = progressOf(both, [flight(night: 1, hood: 1)]);
      final amount = progress.time('Both');
      expect(amount.total, h(0));
      expect(amount.pending, h(1));
      expect(amount.shares.single.notCounted, contains('same time'));
    });

    test('ignores a flight that has none of one of them', () {
      expect(progressOf(both, [flight(hood: 1)]).time('Both').shares, isEmpty);
      expect(progressOf(both, [flight(hood: 1)]).time('Day').total, h(1));
    });
  });

  group('EASA and the FAA read the same flights differently', () {
    test('dual with the pilot at the controls', () {
      final flights = hoursOf(20, () => flight(seat: Seat.dual));
      // §61.51(e)(1)(i): sole manipulator. FCL.010 calls it dual.
      expect(progressOf(commercial, flights).time('PIC').total, h(20));
      expect(progressOf(cpl, flights).time('PIC').total, h(0));
      // The FAA hour that is both counts once towards the total.
      expect(
        progressOf(commercial, flights).time('Flight time as a pilot').total,
        h(20),
      );
    });

    test('a landing 30 NM away', () {
      final flights = [
        flight(route: ['HOME', 'NEAR', 'HOME']),
      ];
      expect(progressOf(cpl, flights).time('Cross-country as PIC').total, h(2));
      expect(
        progressOf(commercial, flights).time('Cross-country as PIC').total,
        h(0),
      );
    });
  });

  group('FAA commercial', () {
    test('unsigned training waits for the signature, unlike EASA dual', () {
      final flights = [
        flight(seat: Seat.dual),
        flight(seat: Seat.unsignedDual),
      ];
      final easaTotal = progressOf(cpl, flights).time('Flight time');
      expect(easaTotal.total, h(4));
      expect(easaTotal.unsigned, h(2));
      expect(easaTotal.pending, h(0));

      final training = progressOf(commercial, flights).time('Training');
      expect(training.unsigned, h(0));
      // The hour is also PIC as sole manipulator, which needs no signature.
      expect(
        progressOf(commercial, flights).time('Flight time as a pilot').unsigned,
        h(0),
      );
      expect(training.total, h(2));
      expect(training.pending, h(2));
      expect(training.shares.last.notCounted, contains('signature'));
    });

    test('a complex aircraft has to be recorded as one, or be a turbine', () {
      TimeAmount complex(Aircraft aircraft) => progressOf(commercial, [
        flight(seat: Seat.dual, aircraft: aircraft),
      ]).time('Training in a complex or turbine airplane');
      Aircraft marked(Set<AircraftQualification> set) =>
          sep.copyWith(requiredQualifications: {faa: set});

      expect(complex(marked({AircraftQualification.faaComplex})).total, h(2));
      expect(complex(marked({})).pending, h(0));
      expect(complex(sep).total, h(0));
      expect(complex(sep).pending, h(2));
      expect(
        complex(sep.copyWith(engineType: EngineType.turboprop)).total,
        h(2),
      );
    });

    test('the 2-hour cross-countries: more than 100 NM, by day or night', () {
      const day = '2-hour day cross-country of over 100 NM';
      const night = '2-hour night cross-country of over 100 NM';
      GoalProgress of(FlightRecord record) => progressOf(commercial, [record]);
      const route = ['HOME', 'FAR'];
      expect(of(flight(seat: Seat.dual, route: route)).single(day).met, isTrue);
      expect(
        of(flight(seat: Seat.dual, route: route)).single(night).flight,
        isNull,
      );
      expect(
        of(flight(seat: Seat.dual, route: route, night: 2)).single(night).met,
        isTrue,
      );
      expect(
        of(
          flight(seat: Seat.dual, route: route, night: 1),
        ).single(night).problems,
        ['too short: 01:00 of 02:00'],
      );
      expect(
        of(
          flight(seat: Seat.dual, route: ['HOME', 'AWAY']),
        ).single(day).problems,
        ['furthest landing at 60 NM, needs more than 100 NM'],
      );
      expect(
        of(flight(seat: Seat.unsignedDual, route: route)).single(day).problems,
        [contains('signature')],
      );
    });

    test('simulator time goes further in an approved course', () {
      TimeAmount total(List<bool?> approved) => progressOf(
        commercial,
        const [],
        sessions: [
          for (final course in approved)
            session(
              hours: 60,
              jurisdiction: faa,
              level: FstdQualificationLevel.fullFlightSimulatorLevelD,
              approvedCourse: course,
            ),
        ],
      ).time('Flight time as a pilot');
      expect(total([null]).total, h(50));
      expect(total([true]).total, h(60));
      expect(total([true, false]).total, h(100));
      expect(total([null]).capped.single.limit, h(50));
      expect(total([true]).capped.single.limit, h(100));
    });
  });

  group('simulator time', () {
    TimeAmount instruments(List<SimulatorSession Function()> sessions) =>
        progressOf(
          cpl,
          const [],
          sessions: [for (final build in sessions) build()],
        ).time('Instrument instruction');

    test('counts up to the limit', () {
      final amount = instruments([() => session(hours: 7, instrument: 6.5)]);
      expect(amount.total, h(5));
      expect(amount.capped.single.logged, h(6.5));
      expect(amount.capped.single.simulator, isTrue);
    });

    test('waits for what is not recorded, and leaves out what is not it', () {
      expect(instruments([() => session(signed: false)]).pending, h(2));
      expect(instruments([() => session(instrument: null)]).pending, h(2));
      expect(instruments([() => session(level: null)]).pending, h(2));
      expect(
        instruments([() => session(jurisdiction: faa)]).pending,
        h(2),
        reason: 'nobody was asked what EASA says about it',
      );
      expect(instruments([() => session(instructor: false)]).capped, isEmpty);
      expect(
        instruments([
          () => session(
            level: FstdQualificationLevel.basicInstrumentTrainingDevice,
          ),
        ]).capped,
        isEmpty,
      );
    });

    test('takes the better of two allowances', () {
      final ir = shippedGoal('easa/ir_a');
      TimeAmount full(FstdQualificationLevel level) => progressOf(
        ir,
        const [],
        sessions: [session(hours: 40, instrument: 40, level: level)],
      ).time('Full modular course');
      expect(
        full(
          FstdQualificationLevel.flightNavigationProceduresTrainerLevel1,
        ).total,
        h(20),
      );
      expect(
        full(
          FstdQualificationLevel.flightNavigationProceduresTrainerLevel2,
        ).total,
        h(35),
      );
    });

    test('keeps the smaller limit of one kind of device inside the whole', () {
      final amount = progressOf(
        shippedGoal('easa/atpl_a'),
        const [],
        sessions: [
          session(hours: 60),
          session(
            hours: 90,
            level: FstdQualificationLevel.fullFlightSimulatorLevelD,
          ),
        ],
      ).time('Flight time in aeroplanes');
      expect(amount.total, h(100));
      expect(amount.capped.single.logged, h(150));
    });
  });

  group('in one class', () {
    final cri = shippedGoal('easa/cri_se_a');
    const title = 'PIC in the class or type';
    final sea = sep.copyWith(
      registration: 'I-SEAA',
      operatingSurface: OperatingSurface.sea,
    );
    final amphibian = sep.copyWith(
      registration: 'I-AMPH',
      operatingSurface: OperatingSurface.amphibian,
    );

    test('uses the class with the most hours, and names it', () {
      final progress = progressOf(cri, [
        ...hoursOf(6, flight),
        ...hoursOf(10, () => flight(aircraft: sea)),
        ...hoursOf(40, () => flight(aircraft: mep)),
      ]);
      expect(progress.named(title).group?.name, 'SEP(sea)');
      expect(progress.time(title).total, h(10));
    });

    test('an amphibian counts where its landings say it was', () {
      final progress = progressOf(cri, [
        ...hoursOf(6, flight),
        flight(aircraft: amphibian, waterLandings: 0),
        flight(aircraft: amphibian, waterLandings: 1),
        flight(aircraft: amphibian),
      ]);
      expect(progress.time(title).total, h(8));
      expect(progress.time(title).pending, h(2));
    });

    test('what is asked inside it is about the same class', () {
      final progress = progressOf(shippedGoal('easa/fi_a'), [
        ...hoursOf(20, () => flight(date: const CalendarDate(2025, 1, 1))),
        ...hoursOf(
          6,
          () => flight(aircraft: tmg, date: const CalendarDate(2026, 12, 1)),
        ),
      ]);
      expect(
        progress.named('In the class or type of the course').group?.name,
        'SEP(land)',
      );
      expect(progress.time('In the last 6 months').total, h(0));
    });
  });

  test('recent hours are counted back from today, to the day', () {
    TimeAmount recent(CalendarDate date) => progressOf(
      shippedGoal('easa/fi_a'),
      [flight(date: date)],
    ).time('In the last 6 months');
    expect(recent(const CalendarDate(2026, 6, 28)).total, h(2));
    expect(recent(const CalendarDate(2026, 6, 27)).total, h(0));
  });

  test('a requirement is not asked of a pilot with a higher licence', () {
    final fi = shippedGoal('easa/fi_a');
    final ppl = progressOf(fi, const [], levels: {LicenceLevel.ppl});
    final cpl = progressOf(fi, const [], levels: {LicenceLevel.cpl});
    expect(ppl.neededCount, cpl.neededCount + 2);
  });

  test('alternatives: one is enough, with everything inside it', () {
    final atpl = shippedGoal('easa/atpl_a');
    bool met(int pic, int picus) => progressOf(atpl, [
      ...hoursOf(pic, flight),
      ...hoursOf(picus, () => flight(seat: Seat.picus)),
    ]).named('PIC or PICUS').met;
    expect(met(250, 0), isTrue);
    expect(met(70, 180), isTrue);
    expect(met(68, 200), isFalse, reason: 'at least 70 of them as PIC');
    expect(met(0, 500), isTrue);
  });

  test('the best allowance wins wherever it is listed, and what is inside an '
      'optional requirement is no more needed than it', () {
    final goal = parseExperienceGoalYaml('''
id: t
jurisdiction: $easa
title: T
citation: T
effective_from: 2020-01-01
requirements:
  - title: Asked
    citation: T
    hours: 10
    time: [dual]
    simulator: [{up_to: 1, time: total}, {up_to: 2, time: total}]
  - title: Maybe
    citation: T
    hours: 10
    time: [dual]
    only_if: you want to
    of_which: [{title: Inside, citation: T, hours: 5, time: [dual]}]
''');
    final progress = progressOf(goal, const [], sessions: [session(hours: 4)]);
    expect(progress.time('Asked').total, h(2));
    expect(progress.neededCount, 1);
  });

  group('starting totals', () {
    final paper = StartingTotals(
      upTo: const CalendarDate(2025, 12, 31),
      totalTime: h(120),
      byJurisdiction: {
        easa: {'pic': h(80), 'picus': h(5), 'spic': h(10)},
      },
    );
    final flights = [
      flight(date: const CalendarDate(2025, 6, 1)),
      flight(date: const CalendarDate(2026, 6, 1)),
    ];

    test('add to the flights they do not include', () {
      final progress = progressOf(cpl, flights, starting: paper);
      final total = progress.time('Flight time');
      expect(total.carried, h(120));
      expect(total.total, h(122));
      expect(progress.named('Flight time').assumptions, {
        Assumption.startingAircraft,
      });
    });

    test('PIC carried over leaves out the PICUS and SPIC in it', () {
      final progress = progressOf(cpl, flights, starting: paper);
      expect(progress.time('PIC').carried, h(65));
      expect(
        progress.named('PIC').assumptions,
        isNot(contains(Assumption.startingExceptions)),
      );
    });

    test('or says that it could not', () {
      final progress = progressOf(
        cpl,
        flights,
        starting: paper.copyWith(
          byJurisdiction: {
            easa: {'pic': h(80)},
          },
        ),
      );
      expect(progress.time('PIC').carried, h(80));
      expect(
        progress.named('PIC').assumptions,
        contains(Assumption.startingExceptions),
      );
    });

    test('without a figure, every flight in the app counts instead', () {
      final progress = progressOf(cpl, [
        for (final record in flights)
          record.copyWith(
            flight: record.flight.copyWith(route: ['HOME', 'AWAY']),
          ),
      ], starting: paper);
      final crossCountry = progress.named('Cross-country as PIC');
      expect((crossCountry.amount as TimeAmount).carried, isNull);
      expect(crossCountry.assumptions, {Assumption.startingMissing});
      expect(progress.named('Solo take-offs at night').assumptions, {
        Assumption.startingMissing,
      });
    });
  });
}
