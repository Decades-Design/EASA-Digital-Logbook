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
    expect(row.reviewNotes, contains(contains('SPIC vs. dual')));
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

    expect(row.flight.offBlocks.toIso8601String(), '2026-01-08T23:50:00.000Z');
    expect(row.flight.onBlocks.toIso8601String(), '2026-01-09T00:20:00.000Z');
    expect(row.flight.onBlocks.difference(row.flight.offBlocks).inMinutes, 30);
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
    expect(row.reviewNotes, contains(contains('could not be parsed')));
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
}
