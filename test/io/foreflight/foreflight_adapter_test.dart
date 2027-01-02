import 'dart:io';

import 'package:easa_digital_log/data/mappers/incomplete_flight_mapper.dart';
import 'package:easa_digital_log/domain/model/calendar_date.dart';
import 'package:easa_digital_log/domain/model/flight.dart';
import 'package:easa_digital_log/domain/model/flight_duration.dart';
import 'package:easa_digital_log/domain/model/incomplete_flight.dart';
import 'package:easa_digital_log/domain/model/pilot_capacity.dart';
import 'package:easa_digital_log/domain/model/simulator_session.dart';
import 'package:easa_digital_log/domain/model/utc_instant.dart';
import 'package:easa_digital_log/io/foreflight/foreflight_adapter.dart';
import 'package:easa_digital_log/io/import_adapter.dart';
import 'package:flutter_test/flutter_test.dart';

/// Exercises [ForeFlightAdapter] against an anonymised fixture built to
/// mirror the real structural shape of a `logbook_template.csv` export
/// (two embedded tables, a typed custom field, an FTD/equipType row, a
/// blank-data placeholder aircraft, touch-and-go ambiguity, a quoted
/// comma, an unparseable approach cell) without carrying anyone's real
/// name or flight history — see the fixture file's own header for
/// provenance.
void main() {
  late String csv;

  setUpAll(() {
    csv = File(
      'test/io/foreflight/fixtures/logbook_template_sample.csv',
    ).readAsStringSync();
  });

  ImportParseResult parse(String source) =>
      ForeFlightAdapter().parse({ForeFlightAdapter.logbookKey: source});

  test('maps every clean row and reports every unmappable one', () {
    final result = parse(csv);

    expect(result.rows, hasLength(8));
    expect(result.incomplete, hasLength(2));
    expect(result.sessions, hasLength(2));
    expect(result.errors, hasLength(1));
    expect(result.hasErrors, isTrue);
  });

  test('a plain solo PIC flight maps cleanly, with its approach parsed', () {
    final result = parse(csv);
    final row = result.rows.firstWhere((r) => r.sourceRowNumber == 11);

    expect(row.flight.route, ['KABC', 'KDEF']);
    expect(row.flight.capacity.commandAuthority, isTrue);
    expect(row.flight.capacity.soleManipulator, isTrue);
    expect(row.flight.capacity.soleOccupant, isTrue);
    expect(row.flight.approaches, hasLength(1));
    expect(row.flight.approaches.single.type, ApproachType.ils);
    expect(row.flight.approaches.single.aerodromeIcao, 'KDEF');
    expect(row.aircraft.registration, 'N100AB');
    expect(row.reviewNotes, isEmpty);
  });

  test('dual received is mapped with commandAuthority false and a review '
      'note about the SPIC/dual gap', () {
    final result = parse(csv);
    final row = result.rows.firstWhere((r) => r.sourceRowNumber == 12);

    expect(row.flight.capacity.commandAuthority, isFalse);
    expect(row.flight.capacity.instructor?.influencedFlight, isTrue);
    expect(row.flight.capacity.instructor?.name, 'Jane Instructor');
    expect(row.reviewNotes, contains(contains('not SPIC')));
  });

  test('a PICUS claim is mapped, flagged for countersignature review', () {
    final result = parse(csv);
    final row = result.rows.firstWhere((r) => r.sourceRowNumber == 13);

    expect(row.flight.capacity.picusClaimed, isTrue);
    expect(row.flight.capacity.commandAuthority, isFalse);
    expect(row.reviewNotes, contains(contains('PICUS')));
  });

  test('AllLandings exceeding the full-stop counts is read as touch-and-go, '
      'flagged for a day/night review', () {
    final result = parse(csv);
    final row = result.rows.firstWhere((r) => r.sourceRowNumber == 14);

    expect(row.flight.landings.dayFullStop, 1);
    expect(row.flight.landings.dayTouchAndGo, 2);
    expect(row.flight.landings.nightTouchAndGo, 0);
    expect(row.reviewNotes, contains(contains('touch-and-go')));
  });

  test('a flight in an aircraft with no make or model is kept, still needing '
      'its aircraft', () {
    final row = parse(
      csv,
    ).incomplete.firstWhere((r) => r.sourceRowNumber == 15);

    expect(row.missing, [RequiredFact.aircraft]);
    expect(row.flight.aircraftRegistration, 'XXXX');
    expect(row.flight.capacity?.commandAuthority, isTrue);
  });

  test('a flight without its off-blocks time is kept, and a landing time that '
      'looks like it is only mentioned', () {
    final row = parse(
      csv,
    ).incomplete.firstWhere((r) => r.sourceRowNumber == 21);
    final flight = row.flight;

    expect(row.missing, [RequiredFact.offBlocks]);
    expect(flight.date, const CalendarDate(2026, 1, 11));
    expect(flight.onBlocks, UtcInstant.utc(2026, 1, 11, 16, 43));
    expect(flight.landing, isNull);
    expect(flight.notes, contains(contains('15:22')));
    expect(flight.sourceTotal, const FlightDuration(81));
    // One landing, so the points on the route were flown over.
    expect(flight.route, ['KABC', 'KDEF']);
    expect(flight.overflownPoints, ['FIXAA', 'FIXBB']);
    expect(flight.ifrFlightPlanFiled, isTrue);
    expect(flight.ifrTime, const FlightDuration(70));
    expect(decodeIncompleteFlight(encodeIncompleteFlight(flight)), flight);

    final completed = flight
        .copyWith(offBlocks: UtcInstant.utc(2026, 1, 11, 15, 22))
        .toFlight()!;
    expect(completed.overflownPoints, ['FIXAA', 'FIXBB']);
    expect(completed.ifrTime, const FlightDuration(70));
  });

  test('a simulator row becomes a session, with nothing assumed about the '
      'qualification, the controls or the signature', () {
    final row = parse(csv).sessions.firstWhere((r) => r.sourceRowNumber == 22);
    final session = row.session;

    expect(session.date, const CalendarDate(2026, 1, 12));
    expect(session.totalTime, const FlightDuration(105));
    expect(session.instrumentTime, const FlightDuration(90));
    expect(session.role, SessionRole.pilot);
    expect(session.supervisor?.name, 'Sam Trainer');
    expect(session.landings.dayFullStop, 4);
    expect(session.approaches.single.type, ApproachType.vor);
    expect(session.remarks, 'Holds and VOR approaches');
    expect(session.device.name, 'SIM01');
    expect(session.device.represents.name, 'Piper Aircraft PA28R-201 Arrow');
    expect(session.device.represents.icaoTypeDesignator, 'P28R');
    expect(session.device.qualifications, isEmpty);
    expect(session.soleManipulator, isNull);
    expect(session.countersignature, isNull);
  });

  test('a simulator session with no session time takes its start and end', () {
    final row = parse(csv).sessions.firstWhere((r) => r.sourceRowNumber == 16);

    expect(row.session.totalTime, const FlightDuration(120));
    expect(row.session.instrumentTime, isNull);
  });

  test('a simulator session with no length at all cannot be read', () {
    final error = parse(csv).errors.single;

    expect(error.rowNumber, 23);
    expect(error.message, contains('SIM01'));
  });

  test('the [Text]Safety pilot custom field maps to otherPilotName and '
      'OtherPilotRole.safetyPilot, not a preserved string', () {
    final result = parse(csv);
    final row = result.rows.firstWhere((r) => r.sourceRowNumber == 17);

    expect(row.flight.otherPilotName, 'Alex Rivera');
    expect(row.flight.capacity.otherPilotRole, OtherPilotRole.safetyPilot);
  });

  test('a flight crossing midnight Zulu rolls the on-blocks date forward '
      'rather than reading as a negative block time', () {
    final result = parse(csv);
    final row = result.rows.firstWhere((r) => r.sourceRowNumber == 18);

    expect(row.flight.offBlocks!.toIso8601String(), '2026-01-08T23:50:00.000Z');
    expect(row.flight.onBlocks!.toIso8601String(), '2026-01-09T00:20:00.000Z');
    expect(
      row.flight.onBlocks!.difference(row.flight.offBlocks!).inMinutes,
      30,
    );
  });

  test('a quoted field containing an embedded comma survives intact — proves '
      'real CSV parsing, not a naive comma split', () {
    final result = parse(csv);
    final row = result.rows.firstWhere((r) => r.sourceRowNumber == 19);

    expect(row.flight.remarks, 'Great flight, smooth air throughout');
  });

  test('an approach cell with no aerodrome is dropped with a review note, '
      'not left in Flight.approaches and not failing the whole row', () {
    final result = parse(csv);
    final row = result.rows.firstWhere((r) => r.sourceRowNumber == 20);

    expect(row.flight.approaches, isEmpty);
    expect(row.reviewNotes, contains(contains('could not be read')));
  });

  test(
    'throws FormatException for a file with no ForeFlight table markers',
    () {
      expect(() => parse('just,some,csv\n1,2,3\n'), throwsFormatException);
    },
  );

  test('cross-country time means a pre-planned route, and only then', () {
    final credited = parse(
      csv,
    ).rows.where((row) => row.flight.prePlannedNavigation);

    expect(credited.single.flight.route, ['KABC', 'KGHI']);
  });

  group('a file edited by hand or kept by another pilot', () {
    /// A file with one row in the fixture's shape for each of [flights],
    /// holding only what it gives. A null one is a row of blanks.
    ImportParseResult parseFlights(List<Map<String, String>?> flights) {
      final lines = csv.split('\n');
      final header = lines.indexWhere((line) => line.startsWith('Date,'));
      final columns = lines[header].trim().split(',');
      String line(Map<String, String>? flight) {
        final values = {
          if (flight == null)
            'Date': ' '
          else ...{
            'Date': '2026-02-01',
            'AircraftID': 'N100AB',
            'From': 'KABC',
            'To': 'KDEF',
            'TimeOut': '14:00',
            'TimeIn': '15:30',
            ...flight,
          },
        };
        expect(columns, containsAll(values.keys));
        return [for (final column in columns) values[column] ?? ''].join(',');
      }

      return parse(
        [...lines.take(header + 1), ...flights.map(line), ''].join('\n'),
      );
    }

    test('decimal hours are read like hours and minutes', () {
      final flight = parseFlights([
        {
          'PIC': '1.5',
          'Solo': '1.5',
          'CrossCountry': '1.5',
          'IFR': '1.2',
          'ActualInstrument': '.5',
        },
      ]).rows.single.flight;

      expect(flight.capacity.commandAuthority, isTrue);
      expect(flight.capacity.soleOccupant, isTrue);
      expect(flight.prePlannedNavigation, isTrue);
      expect(flight.ifrTime, const FlightDuration(72));
      expect(flight.actualInstrumentTime, const FlightDuration(30));
    });

    test('the night time in the file is used, and the app works it out only '
        'where the file gives none', () {
      ImportParseResult night(String figure) => parseFlights([
        {'PIC': '1:30', 'Solo': '1:30', 'Night': figure},
      ]);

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

    test('a figure that cannot be read is mentioned', () {
      final row = parseFlights([
        {'PIC': '1:30', 'CrossCountry': '1h30', 'Holds': 'two'},
      ]).rows.single;

      expect(row.reviewNotes, contains(contains('CrossCountry')));
      expect(row.reviewNotes, contains(contains('"two"')));
    });

    test('second-in-command time counts as EASA co-pilot time', () {
      final capacity = parseFlights([
        {'SIC': '1:30'},
      ]).rows.single.flight.capacity;

      expect(capacity.multiPilotOperation, isTrue);
      expect(capacity.otherPilotRole, OtherPilotRole.requiredCrew);
    });

    test('solo time alone says that the pilot was in command', () {
      final capacity = parseFlights([
        {'Solo': '1:30'},
      ]).rows.single.flight.capacity;

      expect(capacity.commandAuthority, isTrue);
      expect(capacity.soleOccupant, isTrue);
    });

    test('a flight without a role waits for it, rather than counting as '
        'flight time that nobody flew', () {
      final result = parseFlights([
        {'TotalTime': '1:30'},
      ]);

      expect(result.rows, isEmpty);
      expect(result.incomplete.single.missing, [RequiredFact.crew]);
    });

    test('a day or time that does not exist is left for the pilot, and is '
        'not counted on into the next month or day', () {
      final result = parseFlights([
        {'Date': '2026-02-30', 'PIC': '1:30'},
        {'Date': '02-01-2026', 'PIC': '1:30'},
        {'TimeIn': '25:30', 'PIC': '1:30'},
      ]);

      expect(result.rows, isEmpty);
      expect(
        [for (final row in result.incomplete) row.missing],
        [
          [RequiredFact.date, RequiredFact.offBlocks, RequiredFact.onBlocks],
          [RequiredFact.date, RequiredFact.offBlocks, RequiredFact.onBlocks],
          [RequiredFact.onBlocks],
        ],
      );
      expect(
        result.incomplete.first.flight.notes,
        contains('Date in ForeFlight: 2026-02-30.'),
      );
    });

    test('taking off after midnight Zulu is the day after off blocks', () {
      final flight = parseFlights([
        {
          'TimeOut': '23:55',
          'TimeOff': '00:05',
          'TimeOn': '00:55',
          'TimeIn': '01:00',
          'PIC': '1:05',
        },
      ]).rows.single.flight;

      expect(flight.takeoff, UtcInstant.utc(2026, 2, 2, 0, 5));
      expect(flight.landing, UtcInstant.utc(2026, 2, 2, 0, 55));
      expect(flight.onBlocks, UtcInstant.utc(2026, 2, 2, 1, 0));
    });

    test('times in the air outside the block times are left out', () {
      final row = parseFlights([
        {'TimeOff': '13:50', 'TimeOn': '15:25', 'PIC': '1:30'},
      ]).rows.single;

      expect(row.flight.takeoff, isNull);
      expect(row.flight.landing, UtcInstant.utc(2026, 2, 1, 15, 25));
      expect(row.reviewNotes.single, contains('13:50'));
    });

    test('a flight that ends when it starts has no block times', () {
      final row = parseFlights([
        {'TimeIn': '14:00', 'TotalTime': '1.5', 'PIC': '1.5'},
      ]).incomplete.single;

      expect(row.missing, [RequiredFact.offBlocks, RequiredFact.onBlocks]);
      expect(row.flight.sourceTotal, const FlightDuration(90));
    });

    test('block times far from the total are pointed out', () {
      final row = parseFlights([
        // On blocks before off blocks, so read as the next day.
        {'TimeIn': '13:30', 'TotalTime': '0:30', 'PIC': '0:30'},
      ]).rows.single;

      expect(
        row.reviewNotes.single,
        allOf(contains('23:30'), contains('0:30')),
      );
    });

    test('a flight ticked as a review or check is one, with its result still '
        'to be given', () {
      final result = parseFlights([
        {'DualReceived': '1:30', 'Flight Review (FAA)': 'TRUE'},
        {'PIC': '1:30', 'Flight Review (FAA)': 'FALSE'},
        {'TimeIn': '', 'DualReceived': '1:30', 'IPC (FAA)': 'TRUE'},
      ]);
      final [review, plain] = result.rows;

      expect(review.flight.alternativeComplianceEvents, {
        AlternativeComplianceEvent.faaFlightReview,
      });
      expect(review.flight.assessmentResult, isNull);
      expect(review.reviewNotes, contains(contains('flight review')));
      expect(plain.flight.alternativeComplianceEvents, isEmpty);
      expect(
        result.incomplete.single.flight.notes,
        contains(contains('instrument proficiency check')),
      );
    });

    test('a blank row does not end the file', () {
      final result = parseFlights([
        {'PIC': '1:30'},
        null,
        {'Date': '2026-02-03', 'PIC': '1:30'},
      ]);

      expect([for (final row in result.rows) row.sourceRowNumber], [11, 13]);
    });
  });

  test('a file whose tables have no column names is refused', () {
    expect(
      () => parse('Aircraft Table\n\nFlights Table\n'),
      throwsFormatException,
    );
  });
}
