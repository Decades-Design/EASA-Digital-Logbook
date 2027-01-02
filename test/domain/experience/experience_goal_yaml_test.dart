import 'dart:io';

import 'package:easa_digital_log/domain/experience/experience_goal.dart';
import 'package:easa_digital_log/domain/experience/experience_goal_yaml.dart';
import 'package:easa_digital_log/domain/experience/experience_progress.dart';
import 'package:easa_digital_log/domain/model/calendar_date.dart';
import 'package:easa_digital_log/domain/model/flight_duration.dart';
import 'package:easa_digital_log/domain/model/fstd.dart';
import 'package:easa_digital_log/domain/pilot_record/held_rating.dart';
import 'package:easa_digital_log/domain/pilot_record/licence.dart';
import 'package:easa_digital_log/ui/jurisdiction_display.dart';
import 'package:easa_digital_log/ui/progress/goal_asset_paths.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/experience_logbook.dart';

String _goal(String requirement) =>
    '''
id: test.goal
jurisdiction: eu.easa.part-fcl
title: Test
citation: FCL.1
effective_from: 2020-01-01
requirements:
  - title: Asked
    citation: FCL.1(a)
$requirement
''';

Iterable<ExperienceRequirement> _walk(ExperienceRequirement r) sync* {
  yield r;
  if (r.measure case EitherMeasure(:final options)) {
    yield* options.expand(_walk);
  }
  yield* r.ofWhich.expand(_walk);
}

void main() {
  test('every goal file is listed, and nothing else', () {
    final onDisk = [
      for (final file in Directory('assets/goals').listSync(recursive: true))
        if (file.path.endsWith('.yaml')) file.path.replaceAll(r'\', '/'),
    ];
    expect(goalAssetPaths, unorderedEquals(onDisk));
  });

  test('the app bundles the folder of every goal file', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    for (final path in goalAssetPaths) {
      expect(
        pubspec,
        contains('- ${path.substring(0, path.lastIndexOf('/') + 1)}'),
      );
    }
  });

  for (final path in goalAssetPaths) {
    test('$path parses and can be measured', () {
      final goal = parseExperienceGoalYaml(File(path).readAsStringSync());
      expect(goal.jurisdictionId, path.contains('/easa/') ? easa : faa);
      expect(goal.checkYourself, isNotEmpty);

      // Every quantity it names has to exist, or this throws.
      final progress = progressOf(
        goal,
        [
          for (final aircraft in [sep, mep, tmg])
            for (final seat in Seat.values)
              flight(aircraft: aircraft, seat: seat, night: 1, hood: 0.5),
        ],
        sessions: [session(jurisdiction: goal.jurisdictionId)],
      );
      expect(progress.met, isFalse);
      expect(progress.neededCount, greaterThan(0));

      final startingNames = {
        'total',
        'solo',
        for (final (name, _) in startingTotalRows(goal.jurisdictionId)) name,
      };
      for (final requirement in goal.requirements.expand(_walk)) {
        final starting = requirement.starting;
        if (starting != null) expect(startingNames, contains(starting));
      }
    });
  }

  test('no goal is met in part by an empty logbook', () {
    for (final path in goalAssetPaths) {
      final goal = parseExperienceGoalYaml(File(path).readAsStringSync());
      expect(progressOf(goal, const []).metCount, 0, reason: path);
    }
  });

  test('reads half hours, distances and device types', () {
    final goal = parseExperienceGoalYaml(
      _goal('''
    hours: 40
    time: [dual]
    simulator: {up_to: 2.5, time: total, devices: [{types: [fnpt_ii]}]}
    of_which:
      - title: Inside
        citation: FCL.1(b)
        flight: {route_nm_over: 100}
        time: [{quantity: pic, except: [spic]}]
'''),
    );
    final asked = goal.requirements.single;
    expect((asked.measure as HoursMeasure).target, const FlightDuration(2400));
    expect(asked.simulators.single.upTo, const FlightDuration(150));
    expect(
      asked.simulators.single.devices.single.levels,
      contains(
        FstdQualificationLevel.flightNavigationProceduresTrainerLevel2Mcc,
      ),
    );
    final route = (asked.ofWhich.single.measure as SingleFlightMeasure).route!;
    expect(route.passes(100), isFalse);
    expect(route.passes(100.1), isTrue);
  });

  test('270 km is 145.8 NM, not the 150 it is often rounded to', () {
    const test = DistanceTest(270, km: true);
    expect(test.passes(145.8), isTrue);
    expect(test.passes(145.7), isFalse);
    expect(test.describe(145.7), '269.8 km');
  });

  group('rejects', () {
    void rejects(String what, String yaml, String message) => test(what, () {
      expect(
        () => parseExperienceGoalYaml(yaml),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            allOf(contains('test.goal'), contains(message)),
          ),
        ),
      );
    });

    rejects(
      'a key it does not know',
      _goal('    hours: 1\n    time: [pic]\n    minimum: 3'),
      '"minimum"',
    );
    rejects(
      'two measures at once',
      _goal('    hours: 1\n    landings: 3\n    time: [pic]'),
      'exactly one of',
    );
    rejects('no measure', _goal('    time: [pic]'), 'exactly one of');
    rejects('no time', _goal('    hours: 1'), '"time"');
    rejects(
      'text for a number',
      _goal('    hours: many\n    time: [pic]'),
      '"hours" must be a number',
    );
    rejects(
      'an unknown aircraft category',
      _goal('    hours: 1\n    time: [pic]\n    aircraft: {category: [plane]}'),
      '"plane"',
    );
    rejects(
      'an unknown device',
      _goal(
        '    hours: 1\n    time: [pic]\n'
        '    simulator: {up_to: 1, time: total, devices: [{types: [xbox]}]}',
      ),
      '"xbox"',
    );
    rejects(
      'a simulator allowance with no limit',
      _goal('    hours: 1\n    time: [pic]\n    simulator: {time: total}'),
      'needs a limit',
    );
    rejects(
      'an unknown grouping',
      _goal('    hours: 1\n    time: [pic]\n    in_one: uk.class'),
      '"uk.class"',
    );
    rejects(
      'a starting figure for something that is not hours',
      _goal('    landings: 5\n    time: [pic]\n    starting: pic'),
      '"starting"',
    );
  });

  group('is held', () {
    final cpl = shippedGoal('easa/cpl_a');
    final privatePilot = shippedGoal('faa/private_asel');

    test('with the licence or one above it, of the same authority', () {
      Licence licence(String authority, LicenceLevel level) =>
          Licence(jurisdictionId: authority, level: level);
      expect(cpl.isHeldWith([licence(easa, LicenceLevel.ppl)], []), isFalse);
      expect(cpl.isHeldWith([licence(easa, LicenceLevel.cpl)], []), isTrue);
      expect(cpl.isHeldWith([licence(easa, LicenceLevel.atpl)], []), isTrue);
      expect(cpl.isHeldWith([licence(faa, LicenceLevel.cpl)], []), isFalse);
    });

    test('a foreign-based FAA certificate is a private one, §61.75(a)', () {
      const based = Licence(jurisdictionId: faa, basedOnJurisdictionId: easa);
      expect(privatePilot.isHeldWith([based], []), isTrue);
      expect(
        privatePilot.isHeldWith([const Licence(jurisdictionId: faa)], []),
        isFalse,
      );
    });

    test('but not by a licence still in training, whose hours come first', () {
      const training = Licence(
        jurisdictionId: easa,
        held: false,
        level: LicenceLevel.cpl,
      );
      expect(cpl.isHeldWith([training], []), isFalse);

      final goals = [
        for (final goal in ['ir_a', 'lapl_a', 'ppl_a', 'cpl_a'])
          shippedGoal('easa/$goal'),
      ];
      List<String> order(LicenceLevel? level) => [
        for (final goal in goalsTowards(level, goals)) goal.id,
      ];
      expect(order(null), [for (final goal in goals) goal.id]);
      // Towards a CPL the PPL and the LAPL are on the way.
      expect(order(LicenceLevel.cpl), [
        for (final goal in ['cpl_a', 'ppl_a', 'lapl_a', 'ir_a'])
          shippedGoal('easa/$goal').id,
      ]);
      expect(order(LicenceLevel.lapl).first, shippedGoal('easa/lapl_a').id);
    });

    test('with a rating by kind or by name', () {
      HeldRating rating(HeldRatingKind kind, String name) => HeldRating(
        kind: kind,
        designator: name,
        jurisdictionId: easa,
        issueDate: const CalendarDate(2020, 1, 1),
      );
      final sepRating = rating(HeldRatingKind.classRating, 'SEP(land)');
      final mepRating = rating(HeldRatingKind.classRating, 'MEP(land)');
      final ir = rating(HeldRatingKind.instrumentRating, 'IR');
      final firstTwin = shippedGoal('easa/me_class');
      expect(firstTwin.isHeldWith([], [sepRating]), isFalse);
      expect(firstTwin.isHeldWith([], [mepRating]), isTrue);
      expect(shippedGoal('easa/ir_a').isHeldWith([], [ir]), isTrue);
      expect(
        shippedGoal('faa/instrument_airplane').isHeldWith([], [ir]),
        isFalse,
      );
    });
  });

  test('uses the newest version in force on the day', () {
    ExperienceGoal version(String from, int hours) => parseExperienceGoalYaml(
      _goal(
        '    hours: $hours\n    time: [pic]',
      ).replaceFirst('2020-01-01', from),
    );
    final versions = [version('2025-01-01', 2), version('2020-01-01', 1)];
    int hoursOn(CalendarDate date) =>
        (goalsInForce(versions, date).single.requirements.single.measure
                as HoursMeasure)
            .target
            .inMinutes ~/
        60;
    expect(hoursOn(const CalendarDate(2024, 12, 31)), 1);
    expect(hoursOn(const CalendarDate(2025, 1, 1)), 2);
    expect(goalsInForce(versions, const CalendarDate(2019, 1, 1)), isEmpty);
  });
}
