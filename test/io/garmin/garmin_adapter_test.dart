import 'dart:io';

import 'package:easa_digital_log/domain/model/calendar_date.dart';
import 'package:easa_digital_log/domain/model/flight.dart';
import 'package:easa_digital_log/domain/model/flight_duration.dart';
import 'package:easa_digital_log/domain/model/incomplete_flight.dart';
import 'package:easa_digital_log/domain/model/instructor_presence.dart';
import 'package:easa_digital_log/domain/model/pilot_capacity.dart';
import 'package:easa_digital_log/domain/model/simulator_session.dart';
import 'package:easa_digital_log/io/garmin/garmin_adapter.dart';
import 'package:easa_digital_log/io/import_adapter.dart';
import 'package:flutter_test/flutter_test.dart';

/// Exercises [GarminAdapter] against a pair of anonymised fixtures built to
/// mirror the real structural shape of a Garmin Pilot export (an
/// aircraft-types file keyed by type name, joined against a separate
/// flight-log file; decimal-only, wheels-only and edit-artifact rows that must
/// be kept as incomplete rather than given a fabricated block time; a safety-pilot-style
/// SIC arrangement; an evaluator flight; Garmin's quoted approach format)
/// without carrying anyone's real name or flight history — see the
/// fixture files' own header for provenance.
void main() {
  late String aircraftTypesCsv;
  late String logEntriesCsv;

  setUpAll(() {
    aircraftTypesCsv = File(
      'test/io/garmin/fixtures/aircraft_types_sample.csv',
    ).readAsStringSync();
    logEntriesCsv = File(
      'test/io/garmin/fixtures/logbook_entries_sample.csv',
    ).readAsStringSync();
  });

  ImportParseResult parse({String? aircraftTypes, String? logEntries}) =>
      GarminAdapter().parse({
        GarminAdapter.aircraftTypesKey: aircraftTypes ?? aircraftTypesCsv,
        GarminAdapter.logEntriesKey: logEntries ?? logEntriesCsv,
      });

  test('keeps every row but a simulator session with no length', () {
    final result = parse();

    expect(result.rows, hasLength(7));
    expect(result.incomplete, hasLength(5));
    expect(result.sessions, hasLength(2));
    expect(result.errors, hasLength(1));
    expect(result.hasErrors, isTrue);
  });

  test('a plain solo PIC flight maps cleanly, with its approach parsed', () {
    final result = parse();
    final row = result.rows.firstWhere((r) => r.sourceRowNumber == 2);

    expect(row.flight.route, ['LIQB', 'LIRZ']);
    expect(row.flight.capacity.commandAuthority, isTrue);
    expect(row.flight.capacity.soleManipulator, isTrue);
    expect(row.flight.capacity.soleOccupant, isTrue);
    expect(row.flight.approaches, hasLength(1));
    expect(row.flight.approaches.single.type, ApproachType.ils);
    expect(row.flight.approaches.single.aerodromeIcao, 'LIRZ');
    expect(row.aircraft.registration, 'N100AB');
    expect(row.reviewNotes, isEmpty);
    expect(row.flight.remarks, 'Great VFR day');
  });

  test('dual received is mapped with commandAuthority false and a review '
      'note about the SPIC/dual gap', () {
    final result = parse();
    final row = result.rows.firstWhere((r) => r.sourceRowNumber == 3);

    expect(row.flight.capacity.commandAuthority, isFalse);
    expect(row.flight.capacity.instructor?.influencedFlight, isTrue);
    expect(row.flight.capacity.instructor?.name, 'Jane Instructor');
    expect(row.reviewNotes, contains(contains('not SPIC')));
  });

  test('an SIC / safety-pilot-style arrangement records the other pilot\'s '
      'name and flags the Multi-Pilot flag override', () {
    final result = parse();
    final row = result.rows.firstWhere((r) => r.sourceRowNumber == 4);

    expect(row.flight.capacity.commandAuthority, isFalse);
    expect(row.flight.capacity.additionalCrewRequiredByRule, isTrue);
    expect(row.flight.capacity.multiPilotOperation, isFalse);
    expect(row.flight.capacity.otherPilotRole, OtherPilotRole.requiredCrew);
    expect(row.flight.otherPilotName, 'Sam Otherpilot');
    expect(row.reviewNotes, contains(contains('safety pilot')));
    expect(
      row.reviewNotes,
      contains(contains('marks this flight as multi-pilot')),
    );
  });

  test('evaluator time is read as this pilot being examined, not acting as '
      'the examiner', () {
    final result = parse();
    final row = result.rows.firstWhere((r) => r.sourceRowNumber == 5);

    expect(row.flight.capacity.commandAuthority, isTrue);
    expect(row.flight.capacity.actingAsExaminer, isFalse);
    expect(
      row.flight.capacity.instructor?.capacity,
      InstructorCapacity.flightExaminer,
    );
    expect(row.flight.capacity.instructor?.name, 'Pat Examiner');
    expect(row.reviewNotes, contains(contains('being examined')));
  });

  test('more landings than the route has legs is flagged as likely circuits, '
      'all counted as full-stop', () {
    final result = parse();
    final row = result.rows.firstWhere((r) => r.sourceRowNumber == 6);

    expect(row.flight.landings.dayFullStop, 3);
    expect(row.flight.landings.dayTouchAndGo, 0);
    expect(row.reviewNotes, contains(contains('which were touch-and-go')));
  });

  test('an aircraft the types file does not describe is left for the pilot, '
      'never guessed', () {
    final row = parse().incomplete.firstWhere((r) => r.sourceRowNumber == 7);

    expect(row.missing, [RequiredFact.aircraft]);
    expect(row.aircraft, isNull);
    expect(row.flight.aircraftRegistration, 'N400GH');
    expect(row.flight.offBlocks, isNotNull);
    expect(row.flight.notes, contains(contains('GHOSTTYPE')));
  });

  test('a row in a simulator becomes a session, even under the id of an '
      'aircraft, with nothing assumed that Garmin does not say', () {
    final session = parse().sessions
        .firstWhere((r) => r.sourceRowNumber == 15)
        .session;

    expect(session.date, const CalendarDate(2026, 1, 13));
    expect(session.totalTime, const FlightDuration(90));
    expect(session.instrumentTime, const FlightDuration(72));
    expect(session.role, SessionRole.pilot);
    expect(session.multiPilotOperation, isTrue);
    expect(session.landings.dayFullStop, 2);
    expect(session.approaches.single.count, 2);
    expect(session.holdingProceduresCount, 1);
    expect(session.remarks, 'Engine failures');
    expect(
      session.supervisor,
      const SessionSupervisor(
        capacity: InstructorCapacity.flightInstructor,
        name: 'Jane Instructor',
        credentialNumber: 'IT.FI.1',
        credentialExpiry: CalendarDate(2027, 6, 30),
      ),
    );
    expect(session.device.name, 'N100AB');
    expect(session.device.represents.name, 'Redbird SIM01');
    expect(session.device.qualifications, isEmpty);
    expect(session.soleManipulator, isNull);
    expect(session.countersignature, isNull);
  });

  test('a session without simulator time takes its total duration', () {
    final row = parse().sessions.firstWhere((r) => r.sourceRowNumber == 8);

    expect(row.session.totalTime, const FlightDuration(120));
    expect(row.session.supervisor, isNull);
  });

  test('a session with no length is an error naming the simulator', () {
    final error = parse().errors.single;

    expect(error.rowNumber, 16);
    expect(error.message, contains('Redbird SIM01'));
  });

  test('a row with only a decimal Total Duration has no times, and says what '
      'the total was', () {
    final row = parse().incomplete.firstWhere((r) => r.sourceRowNumber == 9);

    expect(row.missing, [RequiredFact.offBlocks, RequiredFact.onBlocks]);
    expect(row.flight.date, const CalendarDate(2026, 1, 8));
    expect(row.flight.notes, contains(contains('0.50 h')));
  });

  test('a row with only take-off and landing times keeps them, and does not '
      'use them as block times', () {
    final row = parse().incomplete.firstWhere((r) => r.sourceRowNumber == 13);

    expect(row.missing, [RequiredFact.offBlocks, RequiredFact.onBlocks]);
    expect(row.flight.offBlocks, isNull);
    expect(row.flight.onBlocks, isNull);
    expect(row.flight.takeoff!.toIso8601String(), '2026-01-11T10:07:00.000Z');
    expect(row.flight.landing!.toIso8601String(), '2026-01-11T10:58:00.000Z');
    expect(row.flight.remarks, 'Wheels times only');
    expect(row.flight.capacity!.soleOccupant, isTrue);
  });

  test('one good block time is kept when the other is missing', () {
    final row = parse().incomplete.firstWhere((r) => r.sourceRowNumber == 14);

    expect(row.missing, [RequiredFact.route, RequiredFact.onBlocks]);
    expect(row.flight.offBlocks, isNotNull);
    expect(row.flight.capacity!.actingAsInstructor, isTrue);
  });

  test('Time Out/Time In stamped with an edit-session date far from the '
      "flight's own Date are not used, and are quoted", () {
    final row = parse().incomplete.firstWhere((r) => r.sourceRowNumber == 10);

    expect(row.missing, [RequiredFact.offBlocks, RequiredFact.onBlocks]);
    expect(row.flight.notes, contains(contains('2023-10-29T11:00:00Z')));
  });

  test('a flight crossing midnight Zulu rolls the on-blocks date forward '
      'rather than reading as a negative block time', () {
    final result = parse();
    final row = result.rows.firstWhere((r) => r.sourceRowNumber == 11);

    expect(row.flight.offBlocks!.toIso8601String(), '2026-01-09T23:50:00.000Z');
    expect(row.flight.onBlocks!.toIso8601String(), '2026-01-10T00:20:00.000Z');
    expect(
      row.flight.onBlocks!.difference(row.flight.offBlocks!).inMinutes,
      30,
    );
    expect(row.flight.landings.nightFullStop, 1);
  });

  test(
    'an unparseable approach cell, actual instrument time and simulator time each produce their own review '
    'note on one flight',
    () {
      final result = parse();
      final row = result.rows.firstWhere((r) => r.sourceRowNumber == 12);

      expect(row.flight.approaches, isEmpty);
      expect(row.reviewNotes, hasLength(3));
      expect(row.reviewNotes, contains(contains('could not be read')));
      expect(row.reviewNotes, contains(contains('IFR flight plan')));
      expect(row.reviewNotes, contains(contains('simulator time')));
    },
  );

  test(
    'throws FormatException for a file with no Garmin aircraft-types columns',
    () {
      expect(
        () => parse(aircraftTypes: 'just,some,csv\n1,2,3\n'),
        throwsFormatException,
      );
    },
  );

  test('throws FormatException for a file with no Garmin logbook columns', () {
    expect(
      () => parse(logEntries: 'just,some,csv\n1,2,3\n'),
      throwsFormatException,
    );
  });

  test('cross-country time means a pre-planned route, and only then', () {
    final rows = parse().rows;

    expect(
      [
        for (final row in rows)
          if (row.flight.prePlannedNavigation) row.sourceRowNumber,
      ],
      [12],
    );
  });

  test('an incomplete entry keeps the cross-country answer until it is '
      'completed', () {
    final lines = logEntriesCsv.split('\n');
    final column = lines.first.split(',').indexOf('Cross Country Duration');
    // Row 13 has wheel times only.
    final cells = lines[12].split(',')..[column] = '0.80';
    lines[12] = cells.join(',');
    IncompleteFlight entry(ImportParseResult result) =>
        result.incomplete.firstWhere((r) => r.sourceRowNumber == 13).flight;

    expect(entry(parse()).prePlannedNavigation, isNull);
    final marked = entry(parse(logEntries: lines.join('\n')));
    expect(marked.prePlannedNavigation, isTrue);
    expect(
      marked.wheelTimesAsBlockTimes!.toFlight()!.prePlannedNavigation,
      isTrue,
    );
  });

  group('a row filled in another way', () {
    /// The fixture's first flight with [changes] made to it.
    ImportParseResult parseFlight(Map<String, String> changes) {
      final [header, row, ...] = logEntriesCsv.split('\n');
      final columns = header.trim().split(',');
      final cells = row.trim().split(',');
      changes.forEach((column, value) {
        expect(columns, contains(column));
        cells[columns.indexOf(column)] = value;
      });
      return parse(logEntries: '$header\n${cells.join(',')}\n');
    }

    test('departure and destination stand in for a blank route', () {
      List<String> route(String departure, String destination, String route) =>
          parseFlight({
            'Departure': departure,
            'Destination': destination,
            'Route': route,
          }).rows.single.flight.route;

      expect(route('LIQB', 'LIRZ', ''), ['LIQB', 'LIRZ']);
      expect(route('LIQB', 'LIQB', ''), ['LIQB', 'LIQB']);
      expect(route('LIQB', 'LIQB', 'LIQB'), ['LIQB', 'LIQB']);
      expect(route('LIQB', 'LIRZ', 'LIPY'), ['LIQB', 'LIPY', 'LIRZ']);
      expect(route('LIQB', 'LIRZ', 'LIQB LIPY LIRZ'), ['LIQB', 'LIPY', 'LIRZ']);
    });

    test('hours and minutes are read like decimal hours', () {
      final flight = parseFlight({
        'PIC Duration': '1:30',
        'Actual Instrument Duration': '0:20',
      }).rows.single.flight;

      expect(flight.capacity.commandAuthority, isTrue);
      expect(flight.actualInstrumentTime, const FlightDuration(20));
    });

    test('the night time in the file is used, and the app works it out only '
        'where the file gives none', () {
      ImportParseResult night(String figure) =>
          parseFlight({'Night Duration': figure});

      // On blocks for 1:30. A tenth of an hour can round up past the flight.
      for (final (figure, minutes) in [
        ('0.5', 30),
        ('1:30', 90),
        ('1.55', 90),
        ('', null),
        ('0.0', null),
      ]) {
        final row = night(figure).rows.single;
        expect(row.flight.recordedNight?.inMinutes, minutes, reason: figure);
        expect(row.reviewNotes, isEmpty, reason: figure);
      }

      final tooLong = night('2.5').rows.single;
      expect(tooLong.flight.recordedNight, isNull);
      expect(tooLong.reviewNotes.single, contains('longer than the flight'));
    });

    test('each approach that cannot be kept is mentioned, beside one that '
        'can', () {
      final row = parseFlight({
        'Approaches':
            "'LIRZ' 'ILS' '27' (1) 'LIRZ' 'VISUAL' '09' (1) "
            "'LIRZ' 'RNAV (GPS) Y' '09' (2)",
      }).rows.single;

      expect(
        [for (final approach in row.flight.approaches) approach.type],
        [ApproachType.ils, ApproachType.rnav],
      );
      expect(row.reviewNotes.single, contains('VISUAL'));
      expect(row.reviewNotes.single, isNot(contains('ILS')));
    });

    test('an air time that was left out is mentioned', () {
      final row = parseFlight({'Time Off': '2026-01-01T13:00:00Z'}).rows.single;

      expect(row.flight.takeoff, isNull);
      expect(row.reviewNotes.single, contains('outside the block times'));
    });
  });
}
