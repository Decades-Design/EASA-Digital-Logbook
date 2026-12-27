import 'package:drift/native.dart';
import 'package:easa_digital_log/data/database.dart';
import 'package:easa_digital_log/data/repositories/aircraft_repository.dart';
import 'package:easa_digital_log/data/repositories/flight_read_repository_drift.dart';
import 'package:easa_digital_log/data/repositories/flight_repository_drift.dart';
import 'package:easa_digital_log/data/repositories/export_record_repository_drift.dart';
import 'package:easa_digital_log/data/repositories/export_sealing_coordinator_drift.dart';
import 'package:easa_digital_log/data/unexported_flights.dart';
import 'package:easa_digital_log/domain/repository/export_record_repository.dart';
import 'package:easa_digital_log/domain/jurisdiction/jurisdiction_profile.dart';
import 'package:easa_digital_log/domain/jurisdiction/jurisdiction_registry.dart';
import 'package:easa_digital_log/domain/model/aerodrome_directory.dart';
import 'package:easa_digital_log/domain/model/aircraft.dart';
import 'package:easa_digital_log/domain/model/calendar_date.dart';
import 'package:easa_digital_log/domain/model/flight.dart';
import 'package:easa_digital_log/domain/model/flight_duration.dart';
import 'package:easa_digital_log/domain/model/pilot_capacity.dart';
import 'package:easa_digital_log/domain/model/utc_instant.dart';
import 'package:easa_digital_log/domain/primitives/default_primitives.dart';
import 'package:easa_digital_log/domain/projection/jurisdiction_projection.dart';
import 'package:easa_digital_log/domain/totals/starting_totals.dart';
import 'package:easa_digital_log/export/amc1_fcl050_export_plan.dart';
import 'package:easa_digital_log/export/amc1_fcl050_totals.dart';
import 'package:flutter_test/flutter_test.dart';
import 'dart:io';

const _capacity = PilotCapacity(
  commandAuthority: true,
  soleManipulator: true,
  soleOccupant: true,
  multiPilotOperation: false,
  additionalCrewRequiredByRule: false,
  actingAsInstructor: false,
  actingAsExaminer: false,
  picusClaimed: false,
  picInterventionNotRequired: false,
);

Flight _flightOn(DateTime offBlocksUtc) => Flight(
  aircraftRegistration: 'G-ABCD',
  route: const ['EGKA', 'EGKB'],
  prePlannedNavigation: false,
  offBlocks: UtcInstant.fromDateTime(offBlocksUtc),
  onBlocks: UtcInstant.fromDateTime(offBlocksUtc.add(const Duration(hours: 1))),
  capacity: _capacity,
  carryingPassengers: false,
  takeoffs: const CircuitCounts(dayFullStop: 1),
  landings: const CircuitCounts(dayFullStop: 1),
  ifrFlightPlanFiled: false,
  actualInstrumentTime: FlightDuration.zero,
  simulatedInstrumentTime: FlightDuration.zero,
  approaches: const [],
  holdingProceduresCount: 0,
  trackingPerformed: false,
  remarks: '',
);

void main() {
  late AppDatabase db;
  late JurisdictionProjection easaProjection;
  late DriftFlightRepository flights;
  late DriftFlightReadRepository flightReads;
  late String aircraftId;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    final yaml = File(
      'assets/jurisdictions/eu.easa.part-fcl.yaml',
    ).readAsStringSync();
    easaProjection = JurisdictionProjection(
      registry: JurisdictionRegistry([parseJurisdictionProfileYaml(yaml)]),
      primitives: defaultPrimitives,
      aerodromes: AerodromeDirectory(const []),
      jurisdictionId: 'eu.easa.part-fcl',
    );
    flights = DriftFlightRepository(db);
    flightReads = DriftFlightReadRepository(db);
    aircraftId = await AircraftRepository(db).upsert(
      const Aircraft(
        registration: 'G-ABCD',
        manufacturer: 'Cessna',
        model: '152',
        category: AircraftCategory.aeroplane,
        engineType: EngineType.piston,
        engineCount: 1,
        operatingSurface: OperatingSurface.land,
        requiresMultiCrew: false,
      ),
    );
  });

  tearDown(() => db.close());

  test('opening balance sums committed flights before the range; content '
      'rows are committed+draft flights in range; draft count is only '
      'drafts in range', () async {
    final beforeRangeId = await flights.createDraft(
      _flightOn(DateTime.utc(2025, 12, 15, 9)),
      aircraftId: aircraftId,
    );
    await flights.commit(beforeRangeId);
    final inRangeCommittedId = await flights.createDraft(
      _flightOn(DateTime.utc(2026, 1, 10, 9)),
      aircraftId: aircraftId,
    );
    await flights.commit(inRangeCommittedId);
    final inRangeDraftId = await flights.createDraft(
      _flightOn(DateTime.utc(2026, 1, 20, 9)),
      aircraftId: aircraftId,
    );
    final afterRangeId = await flights.createDraft(
      _flightOn(DateTime.utc(2026, 3, 1, 9)),
      aircraftId: aircraftId,
    );
    await flights.commit(afterRangeId);

    final plan = await buildAmc1Fcl050ExportPlan(
      flightReadRepository: flightReads,
      easaProjection: easaProjection,
      from: const CalendarDate(2026, 1, 1),
      to: const CalendarDate(2026, 1, 31),
    );

    expect(plan.draftFlightIds, [inRangeDraftId]);
    expect(
      plan.contentRows,
      hasLength(2),
    ); // in-range committed + in-range draft
    // The one before-range flight's block time is exactly the 1-hour
    // offBlocks-to-onBlocks span _flightOn always sets.
    expect(plan.openingBalance.totalTimeOfFlight.inMinutes, 60);
  });

  test('content rows are sorted by offBlocks, not by committed-before-draft '
      'insertion order', () async {
    // Same calendar day for both, so a CalendarDate-only sort can't tell
    // them apart -- the committed flight is built and appended to the
    // internal list before the draft (see the loop order in
    // buildAmc1Fcl050ExportPlan), but it flew LATER in the day. A correct
    // offBlocks sort must still print the draft (09:00) before the
    // committed flight (14:00).
    final laterCommittedId = await flights.createDraft(
      _flightOn(DateTime.utc(2026, 1, 20, 14)),
      aircraftId: aircraftId,
    );
    await flights.commit(laterCommittedId);
    await flights.createDraft(
      _flightOn(DateTime.utc(2026, 1, 20, 9)),
      aircraftId: aircraftId,
    );

    final plan = await buildAmc1Fcl050ExportPlan(
      flightReadRepository: flightReads,
      easaProjection: easaProjection,
      from: const CalendarDate(2026, 1, 1),
      to: const CalendarDate(2026, 1, 31),
    );

    expect(plan.contentRows.map((row) => row.departureTime), [
      '09:00',
      '14:00',
    ]);
  });

  test('all dates runs from the first flight to the last, drafts included, and '
      'is nothing in an empty logbook', () async {
    Future<Object?> span() => flightDateSpan(
      flightReadRepository: flightReads,
      projection: easaProjection,
    );
    expect(await span(), isNull);

    final committedId = await flights.createDraft(
      _flightOn(DateTime.utc(2026, 1, 10, 9)),
      aircraftId: aircraftId,
    );
    await flights.commit(committedId);
    for (final day in [
      DateTime.utc(2026, 3, 1, 9),
      DateTime.utc(2021, 11, 4),
    ]) {
      await flights.createDraft(_flightOn(day), aircraftId: aircraftId);
    }

    expect(await span(), (
      from: const CalendarDate(2021, 11, 4),
      to: const CalendarDate(2026, 3, 1),
    ));
  });

  group('with starting totals from a paper logbook', () {
    const starting = StartingTotals(
      upTo: CalendarDate(2020, 6, 30),
      totalTime: FlightDuration(1200 * 60 + 30),
      landingsDay: 900,
      byJurisdiction: {
        'eu.easa.part-fcl': {
          'pic': FlightDuration(1000 * 60),
          'singlePilotSingleEngine': FlightDuration(1200 * 60 + 30),
        },
        'us.faa.part61': {'loggedPic': FlightDuration(1100 * 60)},
      },
    );

    test('they are brought forward, and flights they include are neither '
        'printed, counted nor sealed', () async {
      Future<String> draft(DateTime offBlocks) =>
          flights.createDraft(_flightOn(offBlocks), aircraftId: aircraftId);
      // On the last day covered, committed and draft alike.
      await flights.commit(await draft(DateTime.utc(2020, 6, 30, 23)));
      await draft(DateTime.utc(2020, 5, 1, 9));
      // After it, but before the exported range.
      await flights.commit(await draft(DateTime.utc(2020, 7, 1, 1)));
      final inRange = await draft(DateTime.utc(2021, 1, 5, 9));

      final all = await buildAmc1Fcl050ExportPlan(
        flightReadRepository: flightReads,
        easaProjection: easaProjection,
        from: const CalendarDate(2000, 1, 1),
        to: const CalendarDate(2021, 12, 31),
        startingTotals: starting,
      );
      expect(all.contentRows.map((r) => r.date), ['01/07/20', '05/01/21']);
      expect(all.draftFlightIds, [inRange]);
      expect(all.openingBalance.totalTimeOfFlight, starting.totalTime);

      final later = await buildAmc1Fcl050ExportPlan(
        flightReadRepository: flightReads,
        easaProjection: easaProjection,
        from: const CalendarDate(2021, 1, 1),
        to: const CalendarDate(2021, 12, 31),
        startingTotals: starting,
      );
      final opening = later.openingBalance;
      expect(opening.totalTimeOfFlight.toHoursMinutes(), '1201:30');
      expect(opening.singlePilotSingleEngine.toHoursMinutes(), '1201:30');
      // The EASA figure, never the FAA one.
      expect(opening.pilotFunctionPic.toHoursMinutes(), '1001:00');
      expect(opening.landingsDay, 901);

      expect(
        await flightDateSpan(
          flightReadRepository: flightReads,
          projection: easaProjection,
          startingTotals: starting,
        ),
        (
          from: const CalendarDate(2020, 7, 1),
          to: const CalendarDate(2021, 1, 5),
        ),
      );
    });

    test('the columns they have no figure for are named', () {
      expect(amc1Fcl050MissingStartingFigures(starting), [
        'multi-engine',
        'multi-pilot',
        'night landings',
        'night',
        'IFR',
        'co-pilot',
        'dual',
        'instructor',
      ]);
      expect(
        amc1Fcl050StartingTotalsNote(starting),
        'Totals brought forward from an earlier logbook, up to and including '
        '30/06/2020',
      );
    });
  });

  test('correcting flights saved as committed keeps every one that was on an '
      'exported PDF, whatever dates it covered', () async {
    // Each side of midnight UTC around every edge of the ranges below, plus a
    // leap day and a year's end.
    final times = [
      for (final day in [
        DateTime.utc(2023, 12, 31),
        DateTime.utc(2024, 1, 1),
        DateTime.utc(2024, 2, 28),
        DateTime.utc(2024, 2, 29),
        DateTime.utc(2024, 3, 1),
        DateTime.utc(2026, 6, 15),
        DateTime.utc(2026, 6, 16),
      ]) ...[
        day,
        day.add(const Duration(hours: 12)),
        day.add(const Duration(hours: 23, minutes: 59)),
      ],
    ];
    const ranges = [
      (CalendarDate(2024, 1, 1), CalendarDate(2024, 2, 28)),
      (CalendarDate(2024, 2, 29), CalendarDate(2024, 2, 29)),
      (CalendarDate(2023, 12, 31), CalendarDate(2026, 6, 16)),
      (CalendarDate(2026, 6, 16), CalendarDate(2027, 1, 1)),
      (CalendarDate(2025, 1, 1), CalendarDate(2025, 12, 31)),
    ];

    for (final (from, to) in ranges) {
      await db.delete(db.flightsTable).go();
      await db.delete(db.exportRecordsTable).go();
      final ids = [
        for (final time in times)
          await flights.createDraft(_flightOn(time), aircraftId: aircraftId),
      ];
      // While nothing is committed, the plan names every flight it prints.
      final printed = (await buildAmc1Fcl050ExportPlan(
        flightReadRepository: flightReads,
        easaProjection: easaProjection,
        from: from,
        to: to,
      )).draftFlightIds;

      // What the entry form did before the fix, then the export itself, which
      // had nothing left to seal.
      for (final id in ids) {
        await flights.commit(id);
      }
      await DriftExportSealingCoordinator(
        db,
        DriftExportRecordRepository(db),
        flights,
      ).recordExportAndSeal(
        format: amc1Fcl050ExportFormatLabel,
        from: from,
        to: to,
        draftFlightIds: const [],
      );
      await reopenUnexportedFlights(db);

      final kept = await (db.select(
        db.flightsTable,
      )..where((t) => t.committedAt.isNotNull())).get();
      expect({for (final row in kept) row.id}, printed.toSet());
    }
  });
}
