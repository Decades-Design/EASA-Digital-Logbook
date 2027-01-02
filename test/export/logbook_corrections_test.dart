import 'dart:io';

import 'package:drift/drift.dart' show InsertMode;
import 'package:drift/native.dart';
import 'package:easa_digital_log/data/database.dart';
import 'package:easa_digital_log/data/repositories/aircraft_repository.dart';
import 'package:easa_digital_log/data/repositories/flight_read_repository_drift.dart';
import 'package:easa_digital_log/data/repositories/flight_repository_drift.dart';
import 'package:easa_digital_log/data/repositories/simulator_session_repository_drift.dart';
import 'package:easa_digital_log/domain/jurisdiction/jurisdiction_profile.dart';
import 'package:easa_digital_log/domain/jurisdiction/jurisdiction_registry.dart';
import 'package:easa_digital_log/domain/model/calendar_date.dart';
import 'package:easa_digital_log/domain/model/flight.dart';
import 'package:easa_digital_log/domain/model/flight_duration.dart';
import 'package:easa_digital_log/domain/model/flight_question.dart';
import 'package:easa_digital_log/domain/primitives/default_primitives.dart';
import 'package:easa_digital_log/domain/projection/jurisdiction_projection.dart';
import 'package:easa_digital_log/domain/totals/starting_totals.dart';
import 'package:easa_digital_log/export/logbook_corrections.dart';
import 'package:easa_digital_log/export/logbook_export_plan.dart';
import 'package:easa_digital_log/export/logbook_layout.dart';
import 'package:easa_digital_log/export/logbook_sheets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/experience_logbook.dart';
import '../support/sample_sessions.dart';

void main() {
  late AppDatabase db;
  late DriftFlightRepository flights;
  late DriftSimulatorSessionRepository sessions;
  late String aircraftId;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    flights = DriftFlightRepository(db);
    sessions = DriftSimulatorSessionRepository(db);
    aircraftId = await AircraftRepository(db).upsert(sep);
  });
  tearDown(() => db.close());

  Flight flown(CalendarDate date, {double hours = 1.5, String remarks = ''}) =>
      flight(
        route: ['HOME', 'AWAY'],
        hours: hours,
        date: date,
      ).flight.copyWith(remarks: remarks);

  /// An exported flight, unless [exported] is false.
  Future<String> log(Flight flight, {bool exported = true}) async {
    final id = await flights.createDraft(flight, aircraftId: aircraftId);
    if (exported) {
      await flights.sealForExport(
        flightIds: [id],
        exportRecordId: await _exportRecord(db),
      );
    }
    return id;
  }

  Future<LogbookExportPlan<Object?, Object?>> plan(
    String jurisdictionId, {
    CalendarDate from = const CalendarDate(2026, 1, 1),
    CalendarDate to = const CalendarDate(2026, 12, 31),
    StartingTotals? startingTotals,
  }) async {
    final registry = JurisdictionRegistry([
      parseJurisdictionProfileYaml(
        File('assets/jurisdictions/$jurisdictionId.yaml').readAsStringSync(),
      ),
    ]);
    return logbookSheetOf(registry.resolve(jurisdictionId)).plan(
      flightReadRepository: DriftFlightReadRepository(db),
      projection: JurisdictionProjection(
        registry: registry,
        primitives: defaultPrimitives,
        aerodromes: aerodromes,
        jurisdictionId: jurisdictionId,
      ),
      from: from,
      to: to,
      sessions: await sessions.watchAll().first,
      correctedSessions: await sessions.correctedSessions(),
      startingTotals: startingTotals,
    );
  }

  /// Each printed row's remarks, the last cell of either sheet.
  List<String> remarks(
    String jurisdictionId,
    LogbookExportPlan<Object?, Object?> plan,
  ) {
    final sheet =
        logbookSheets[jurisdictionId == easa
            ? 'easa.amc1_fcl050'
            : 'faa.section_61_51']!;
    return [for (final row in plan.contentRows) sheet.pageTwoCells(row).last];
  }

  test('a correction lists what each sheet printed before and after, and the '
      "entry's remarks point to it", () async {
    const date = CalendarDate(2026, 3, 14);
    final id = await log(flown(date, remarks: 'Coast'));
    await log(flown(const CalendarDate(2026, 3, 15)));
    await flights.updateCommitted(
      id,
      flown(date, hours: 1.2, remarks: 'Coast'),
      reason: 'Misread the clock',
    );

    final onEasa = await plan(easa);
    final correction = onEasa.corrections.changes.single;
    expect(correction.entry, startsWith('14/03/2026 '));
    expect(correction.entry, endsWith('\nHOME-AWAY I-SEPA'));
    expect(correction.reason, 'Misread the clock');
    expect(
      correction.columns,
      containsAll(<PrintedChange>[
        (column: '6. TOTAL TIME OF FLIGHT', before: '01:30', after: '01:12'),
        (
          column: '10. PILOT FUNCTION TIME, PIC',
          before: '01:30',
          after: '01:12',
        ),
      ]),
    );
    expect(
      correction.columns.map((c) => c.column),
      isNot(contains(startsWith('1. '))),
    );
    expect(remarks(easa, onEasa), ['Coast\nSee correction 1', '']);

    final onFaa = await plan(faa);
    expect(onFaa.corrections.changes.single.entry, startsWith('03/14/2026 '));
    expect(
      onFaa.corrections.changes.single.columns,
      containsAll(<PrintedChange>[
        (column: 'TOTAL FLIGHT TIME', before: '01:30', after: '01:12'),
        (column: 'CROSS-COUNTRY', before: '01:30', after: '01:12'),
      ]),
    );
    expect(remarks(faa, onFaa), ['Coast\nSee correction 1', '']);
  });

  test('changes are numbered in the order they were made, and a deleted entry '
      'keeps what it said', () async {
    const date = CalendarDate(2026, 3, 14);
    final first = await log(flown(date));
    final second = await log(
      flown(const CalendarDate(2026, 3, 1), remarks: 'Twice'),
    );
    Future<void> later() =>
        Future<void>.delayed(const Duration(milliseconds: 2));
    await flights.updateCommitted(first, flown(date, remarks: 'One'));
    await later();
    await flights.tombstone(second, reason: 'Entered twice');
    await later();
    await flights.updateCommitted(first, flown(date, remarks: 'Two'));

    final exported = await plan(easa);
    final changes = exported.corrections.changes;
    expect(changes.map((c) => c.entryId), [first, second, first]);
    final deleted = changes[1].columns.single;
    expect(deleted.column, 'Whole entry');
    expect(deleted.after, 'Deleted');
    expect(deleted.before, contains('6. TOTAL TIME OF FLIGHT: 01:30'));
    expect(deleted.before, contains('12. REMARKS AND ENDORSEMENTS: Twice'));
    expect(remarks(easa, exported), ['Two\nSee corrections 1, 3']);

    await flights.restore(second);
    final restored = await plan(easa);
    expect(restored.corrections.changes.last.columns, const [
      (column: 'Whole entry', before: 'Deleted', after: 'Restored'),
    ]);
    expect(remarks(easa, restored).first, 'Twice\nSee corrections 2, 4');
  });

  test('a change a sheet does not print is counted there, and listed on the '
      'one that prints it', () async {
    const date = CalendarDate(2026, 3, 14);
    final id = await log(flown(date));
    final solo = flown(date);
    await flights.updateCommitted(
      id,
      solo.copyWith(
        landings: const CircuitCounts(dayTouchAndGo: 1),
        capacity: solo.capacity.copyWith(
          soleOccupant: !solo.capacity.soleOccupant,
        ),
      ),
    );

    final onEasa = await plan(easa);
    expect(onEasa.corrections.changes, isEmpty);
    expect(onEasa.corrections.notPrinted, 1);
    expect(remarks(easa, onEasa), ['']);

    final onFaa = await plan(faa);
    expect(onFaa.corrections.notPrinted, 0);
    expect(
      onFaa.corrections.changes.single.columns.map((c) => c.column),
      contains('TYPE OF PILOT TIME, SOLO'),
    );
  });

  test(
    'a flight exported with a total alone has its times listed once they are '
    'known, and an answer to a new question is only counted',
    () async {
      final times = flight(route: ['HOME', 'AWAY'], hours: 1.5);
      final total = withoutTimes(times).flight.copyWith(
        notAsked: {FlightQuestion.blockTimes, FlightQuestion.ownPower},
      );
      final id = await log(total);
      final timed = times.flight.copyWith(notAsked: {FlightQuestion.ownPower});
      await flights.updateCommitted(id, timed);
      await flights.updateCommitted(
        id,
        answerNo(timed, FlightQuestion.ownPower),
      );

      final onEasa = await plan(easa);
      final correction = onEasa.corrections.changes.single;
      final date = correction.entry.split('\n').first;
      expect(date, hasLength('14/03/2026'.length));
      expect(correction.entry, endsWith('\nHOME-AWAY I-SEPA'));
      final [departure, arrival] = correction.columns;
      expect(departure.column, '2. DEPARTURE, TIME');
      expect(arrival.column, '3. ARRIVAL, TIME');
      expect([departure.before, arrival.before], ['', '']);
      expect([departure.after, arrival.after], everyElement(hasLength(5)));
      expect(onEasa.corrections.notPrinted, 1);

      // That sheet has no times of departure and arrival.
      final onFaa = await plan(faa);
      expect(onFaa.corrections.changes, isEmpty);
      expect(onFaa.corrections.notPrinted, 2);
    },
  );

  test('a logbook lists the changes to what it prints or brings forward, and '
      'no others', () async {
    for (final (date, remark) in const [
      (CalendarDate(2025, 1, 1), 'on paper'),
      (CalendarDate(2026, 1, 20), 'brought forward'),
      (CalendarDate(2026, 2, 10), 'printed'),
      (CalendarDate(2026, 3, 5), 'after it'),
    ]) {
      await flights.updateCommitted(
        await log(flown(date)),
        flown(date, remarks: remark),
      );
    }
    // Printed in February until its date was put right.
    await flights.updateCommitted(
      await log(flown(const CalendarDate(2026, 2, 11))),
      flown(const CalendarDate(2026, 3, 11), remarks: 'moved out'),
    );
    // Never exported, so never corrected.
    final draft = await log(
      flown(const CalendarDate(2026, 2, 12)),
      exported: false,
    );
    await flights.updateDraft(
      draft,
      flown(const CalendarDate(2026, 2, 12), remarks: 'draft'),
    );

    final february = await plan(
      easa,
      from: const CalendarDate(2026, 2, 1),
      to: const CalendarDate(2026, 2, 28),
      startingTotals: const StartingTotals(
        upTo: CalendarDate(2025, 12, 31),
        totalTime: FlightDuration(600),
      ),
    );
    expect([
      for (final change in february.corrections.changes)
        change.columns.last.after,
    ], unorderedEquals(['brought forward', 'printed', 'moved out']));
  });

  test('a simulator session is corrected like a flight', () async {
    final session = plainSession.copyWith(date: const CalendarDate(2026, 5, 2));
    final id = await sessions.create(session);
    await sessions.sealForExport(
      ids: [id],
      exportRecordId: await _exportRecord(db),
    );
    await sessions.update(
      id,
      session.copyWith(totalTime: const FlightDuration(60)),
    );
    await sessions.update(
      id,
      session.copyWith(totalTime: const FlightDuration(75)),
    );

    final exported = await plan(easa);
    expect(exported.corrections.changes.first.entry, '02/05/2026\nALSIM AL250');
    expect(
      [for (final c in exported.corrections.changes) c.columns.single],
      const [
        (
          column: '11. FSTD SESSION, TOTAL TIME OF SESSION',
          before: '01:30',
          after: '01:00',
        ),
        (
          column: '11. FSTD SESSION, TOTAL TIME OF SESSION',
          before: '01:00',
          after: '01:15',
        ),
      ],
    );
    expect(remarks(easa, exported), ['See corrections 1, 2']);

    await sessions.remove(id);
    final removed = await plan(faa);
    expect(removed.contentRows, isEmpty);
    expect(removed.corrections.changes.last.columns.single.after, 'Deleted');
  });

  test('the list says how many changes it leaves out', () {
    expect(correctionsClosingNote(0), isNull);
    expect(correctionsClosingNote(1), startsWith('One more change is not'));
    expect(correctionsClosingNote(12), startsWith('12 more changes are not'));
  });
}

Future<String> _exportRecord(AppDatabase db) async {
  await db
      .into(db.exportRecordsTable)
      .insert(
        const ExportRecordRow(
          id: 'export',
          format: 'AMC1 FCL.050',
          rangeFrom: '2026-01-01',
          rangeTo: '2026-12-31',
          exportedAt: 0,
        ),
        mode: InsertMode.insertOrIgnore,
      );
  return 'export';
}
