import 'package:drift/native.dart';
import 'package:easa_digital_log/data/database.dart';
import 'package:easa_digital_log/data/database_backup.dart';
import 'package:easa_digital_log/data/mappers/incomplete_flight_mapper.dart';
import 'package:easa_digital_log/data/repositories/aircraft_repository.dart';
import 'package:easa_digital_log/data/repositories/flight_read_repository_drift.dart';
import 'package:easa_digital_log/data/repositories/flight_repository_drift.dart';
import 'package:easa_digital_log/data/unexported_flights.dart';
import 'package:easa_digital_log/domain/model/calendar_date.dart';
import 'package:easa_digital_log/domain/model/flight.dart';
import 'package:easa_digital_log/domain/model/flight_duration.dart';
import 'package:easa_digital_log/domain/model/flight_logbook_date.dart';
import 'package:easa_digital_log/domain/model/flight_question.dart';
import 'package:easa_digital_log/domain/model/flight_times.dart';
import 'package:easa_digital_log/domain/model/incomplete_flight.dart';
import 'package:easa_digital_log/domain/repository/flight_read_repository.dart';
import 'package:easa_digital_log/export/amc1_fcl050_layout.dart';
import 'package:easa_digital_log/export/logbook_export_plan.dart';
import 'package:easa_digital_log/io/canonical_import_row.dart';
import 'package:easa_digital_log/io/duplicate_matcher.dart';
import 'package:easa_digital_log/io/foreflight/foreflight_adapter.dart';
import 'package:easa_digital_log/io/foreflight/foreflight_exporter.dart';
import 'package:easa_digital_log/io/import_adapter.dart';
import 'package:easa_digital_log/io/import_pipeline.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/experience_logbook.dart';
import '../support/export_flight.dart';

/// Storing, importing and exporting flights logged with a total alone.
void main() {
  late AppDatabase db;
  late DriftFlightRepository flights;
  late DriftFlightReadRepository reader;
  late String aircraftId;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    flights = DriftFlightRepository(db);
    reader = DriftFlightReadRepository(db);
    aircraftId = await AircraftRepository(db).upsert(sep);
  });
  tearDown(() => db.close());

  final untimed = withoutTimes(flight(hours: 1.4)).flight;
  Future<String> add(Flight flight) =>
      flights.createDraft(flight, aircraftId: aircraftId);

  test('one is stored whole, and can be given its times later', () async {
    final id = await add(untimed);
    expect((await reader.findDraft(id))!.flight, untimed);

    await exportFlight(db, id);
    final timed = flight(hours: 1.4).flight;
    await flights.updateCommitted(id, timed);
    final edit = (await reader.revisionHistory(id))!.entries.first;
    expect((edit.before, edit.after), (untimed, timed));
  });

  test('one is found by its date', () async {
    await exportFlight(db, await add(untimed));
    Future<int> between(CalendarDate from, CalendarDate to) async =>
        (await reader
                .watchFlights(
                  projection: projectionOf(easa),
                  query: FlightQuery(from: from, to: to),
                )
                .first)
            .length;
    const day = CalendarDate(2026, 6, 1);
    expect(await between(day, day), 1);
    expect(await between(const CalendarDate(2026, 6, 2), today), 0);
    expect(await between(const CalendarDate(2026, 1, 1), day.addDays(-1)), 0);
    expect((await readLogbookContents(db)).lastFlight, day);

    await reopenUnexportedFlights(db);
    expect(
      (await db.select(db.flightsTable).get()).single.committedAt,
      isNotNull,
      reason: 'it was exported on its date',
    );
  });

  test('the printed page has it last on its day, without times', () async {
    await add(untimed);
    await add(flight(hours: 10).flight);
    final plan = await buildExportPlan(
      amc1Fcl050Sheet,
      flightReadRepository: reader,
      projection: projectionOf(easa),
      from: const CalendarDate(2026, 6, 1),
      to: const CalendarDate(2026, 6, 1),
    );
    expect(
      [
        for (final row in plan.contentRows)
          (
            row.date,
            row.departureTime,
            row.arrivalTime,
            row.totalTimeOfFlight.inMinutes,
          ),
      ],
      [
        (plan.contentRows.first.date, '08:00', '18:00', 600),
        (plan.contentRows.first.date, '', '', 84),
      ],
    );
  });

  test('ForeFlight gets its total, and gives it back', () {
    final csv = exportForeFlightCsv(
      flights: [FlightRecord(id: 'f', flight: untimed, aircraft: sep)],
      faaProjection: projectionOf(faa),
    );
    final parsed = ForeFlightAdapter().parse({
      ForeFlightAdapter.logbookKey: csv,
    });
    expect(parsed.rows, isEmpty);
    final entry = parsed.incomplete.single;
    expect(entry.missing, [RequiredFact.offBlocks, RequiredFact.onBlocks]);
    final back = entry.flight.withSourceTotal!.toFlight()!;
    expect(back.logbookDate, untimed.logbookDate);
    expect(back.blockTime, untimed.blockTime);
  });

  group('an import', () {
    final entry = IncompleteFlight(
      aircraftRegistration: sep.registration,
      route: const ['HOME', 'HOME'],
      date: const CalendarDate(2026, 6, 1),
      capacity: capacityOf(Seat.pic),
      notes: const ['Total duration in ForeFlight: 1.4 h.'],
    );
    ImportPreview preview(
      List<IncompleteFlight> entries, {
      List<FlightRecord> existing = const [],
      List<IncompleteFlightRecord> waiting = const [],
    }) => buildImportPreview(
      parseResult: ImportParseResult(
        rows: const [],
        incomplete: [
          for (final (i, entry) in entries.indexed)
            IncompleteImportRow(
              sourceRowNumber: i,
              flight: entry,
              aircraft: sep,
            ),
        ],
        errors: const [],
      ),
      existingFlights: existing,
      existingIncomplete: waiting,
    );

    test('takes the totals where no licence asks for the times, and leaves '
        'what it cannot', () {
      final parsed = preview([
        entry,
        entry.copyWith(date: const CalendarDate(2026, 6, 2), capacity: null),
        entry.copyWith(date: const CalendarDate(2026, 6, 3), notes: const []),
      ]);
      expect(parsed.rows, isEmpty);
      final taken = parsed.withTotalsForMissingTimes();
      expect(taken.rows.single.row.flight.recordedTotal!.inMinutes, 84);
      expect(
        [for (final row in taken.incomplete) row.row.missing],
        [
          [RequiredFact.crew],
          [RequiredFact.offBlocks, RequiredFact.onBlocks],
        ],
      );
    });

    test('lists the waiting flights newest first', () async {
      const days = [
        CalendarDate(2026, 6, 2),
        null,
        CalendarDate(2026, 6, 3),
        CalendarDate(2026, 6, 1),
      ];
      await flights.applyImportBatch(
        sourceLabel: 'Test',
        flights: const [],
        incomplete: [for (final day in days) entry.copyWith(date: day)],
      );
      expect(
        [
          for (final record in await reader.watchIncomplete().first)
            record.flight.date?.day,
        ],
        [null, 3, 2, 1],
      );
    });

    test('recognises a flight without times by its day and length', () {
      final stored = FlightRecord(id: 'f', flight: untimed, aircraft: sep);
      DuplicateMatch? again(IncompleteFlight entry) =>
          preview([entry], existing: [stored]).incomplete.single.duplicate;
      expect(again(entry), isNotNull);
      expect(
        again(
          entry.copyWith(notes: const ['Total duration in ForeFlight: 0.9 h.']),
        ),
        isNull,
      );

      DuplicateMatch? same(Flight candidate) =>
          findDuplicate(candidate: candidate, existingFlights: [stored]);
      expect(same(untimed), isNotNull);
      expect(
        same(flight(hours: 1.4).flight),
        isNotNull,
        reason: 'the same flight from a file with times',
      );
      expect(same(flight(hours: 0.9).flight), isNull);
      expect(
        same(flight(hours: 1.4, date: const CalendarDate(2026, 6, 2)).flight),
        isNull,
      );
    });

    test('keeps a flight review that the file marks', () {
      final review = entry.copyWith(
        alternativeComplianceEvents: {
          AlternativeComplianceEvent.faaFlightReview,
        },
        recordedTotal: const FlightDuration(84),
      );
      expect(decodeIncompleteFlight(encodeIncompleteFlight(review)), review);
      expect(review.toFlight()!.alternativeComplianceEvents, {
        AlternativeComplianceEvent.faaFlightReview,
      });
    });

    test(
      'remembers that nobody asked for the times, where no licence does',
      () async {
        await applyImport(
          rows: const [],
          incomplete: [
            IncompleteImportRow(
              sourceRowNumber: 1,
              flight: entry,
              aircraft: sep,
            ),
          ],
          sourceLabel: 'Test',
          aircraftRepository: AircraftRepository(db),
          flightRepository: flights,
        );
        final waiting = (await reader.watchIncomplete().first).single;
        final applied = await flights.updateIncomplete([
          (
            id: waiting.id,
            flight: waiting.flight.withSourceTotal!,
            aircraftId: aircraftId,
          ),
        ], asked: registry.resolve(faa).questions);
        final stored = (await db.select(db.flightsTable).get()).single;
        final done = (await reader.findDraft(stored.id))!.flight;
        expect(done.notAsked, contains(FlightQuestion.blockTimes));

        await flights.undoIncompleteUpdates(applied);
        expect(await db.select(db.flightsTable).get(), isEmpty);
        expect((await reader.watchIncomplete().first).single.flight, entry);
      },
    );
  });
}
