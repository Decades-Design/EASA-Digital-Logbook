import 'dart:io';

import 'package:easa_digital_log/data/unexported_flights.dart';
import 'package:easa_digital_log/data/repositories/flight_read_repository_drift.dart';
import 'package:easa_digital_log/domain/repository/export_record_repository.dart';

import 'package:drift/native.dart';
import 'package:easa_digital_log/data/database.dart';
import 'package:easa_digital_log/data/repositories/aircraft_repository.dart';
import 'package:easa_digital_log/data/repositories/flight_repository_drift.dart';
import 'package:easa_digital_log/domain/model/aircraft.dart';
import 'package:easa_digital_log/domain/model/flight.dart';
import 'package:easa_digital_log/domain/model/flight_duration.dart';
import 'package:easa_digital_log/domain/model/pilot_capacity.dart';
import 'package:easa_digital_log/domain/model/utc_instant.dart';
import 'package:flutter_test/flutter_test.dart';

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

Flight _draft({String remarks = ''}) {
  return Flight(
    aircraftRegistration: 'G-ABCD',
    route: const ['EGKA', 'EGKB'],
    prePlannedNavigation: false,
    offBlocks: UtcInstant.utc(2026, 6, 1, 10),
    onBlocks: UtcInstant.utc(2026, 6, 1, 11),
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
    remarks: remarks,
  );
}

const _aircraft = Aircraft(
  registration: 'G-ABCD',
  manufacturer: 'Cessna',
  model: '152',
  category: AircraftCategory.aeroplane,
  engineType: EngineType.piston,
  engineCount: 1,
  operatingSurface: OperatingSurface.land,
  requiresMultiCrew: false,
);

void main() {
  late AppDatabase db;
  late DriftFlightRepository flights;
  late String aircraftId;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    flights = DriftFlightRepository(db);
    aircraftId = await AircraftRepository(db).upsert(_aircraft);
  });

  tearDown(() => db.close());

  const label = amc1Fcl050ExportFormatLabel;

  /// Saved the way the entry form used to: committed by no export.
  Future<String> savedFlight() async {
    final id = await flights.createDraft(_draft(), aircraftId: aircraftId);
    await flights.commit(id);
    return id;
  }

  /// An export of 1 June 2026, the day of the flight, unless told otherwise.
  Future<void> export({
    required Duration afterSaving,
    String format = label,
    String day = '2026-06-01',
  }) => db
      .into(db.exportRecordsTable)
      .insert(
        ExportRecordRow(
          id: 'export',
          format: format,
          rangeFrom: day,
          rangeTo: day,
          exportedAt: DateTime.now().add(afterSaving).millisecondsSinceEpoch,
        ),
      );

  Future<bool> sealed(String id) async {
    final row = await (db.select(
      db.flightsTable,
    )..where((t) => t.id.equals(id))).getSingle();
    return row.committedAt != null;
  }

  const hour = Duration(hours: 1);

  test('a flight saved after an export of the same day is reopened, and its '
      'edits go', () async {
    await export(afterSaving: -hour);
    final id = await savedFlight();
    await flights.updateCommitted(id, _draft(remarks: 'changed'));

    await reopenUnexportedFlights(db);

    expect(await sealed(id), isFalse);
    expect(await db.select(db.flightRevisionsTable).get(), isEmpty);
    final kept = await DriftFlightReadRepository(db).findDraft(id);
    expect(kept!.flight, _draft(remarks: 'changed'));
    await flights.deleteDraft(id);
  });

  test('a flight exported after it was saved stays sealed', () async {
    final id = await savedFlight();
    await export(afterSaving: hour);
    await reopenUnexportedFlights(db);
    expect(await sealed(id), isTrue);
  });

  test('the FAA logbook seals as the EASA one does', () async {
    final id = await savedFlight();
    await export(afterSaving: hour, format: faaLogbookExportFormatLabel);
    await reopenUnexportedFlights(db);
    expect(await sealed(id), isTrue);
  });

  test('an export of another day, or to another app, does not count', () async {
    final id = await savedFlight();
    await export(afterSaving: hour, day: '2026-06-02');
    await reopenUnexportedFlights(db);
    expect(await sealed(id), isFalse);

    await db.delete(db.exportRecordsTable).go();
    await flights.commit(id);
    await export(afterSaving: hour, format: 'Another app');
    await reopenUnexportedFlights(db);
    expect(await sealed(id), isFalse);
  });

  test('a flight whose date was changed after saving stays sealed if anything '
      'was exported since', () async {
    final id = await savedFlight();
    await flights.updateCommitted(
      id,
      _draft().copyWith(
        offBlocks: UtcInstant.utc(2026, 5, 1, 10),
        onBlocks: UtcInstant.utc(2026, 5, 1, 11),
      ),
    );
    await export(afterSaving: hour);
    await reopenUnexportedFlights(db);
    expect(await sealed(id), isTrue);
  });

  test('a deleted flight stays deleted, and one an export sealed stays '
      'sealed', () async {
    final deleted = await savedFlight();
    await flights.tombstone(deleted);
    final exported = await flights.createDraft(
      _draft(),
      aircraftId: aircraftId,
    );
    await export(afterSaving: -hour);
    await flights.sealForExport(
      flightIds: [exported],
      exportRecordId: 'export',
    );
    await reopenUnexportedFlights(db);
    expect(await sealed(deleted), isTrue);
    expect(await sealed(exported), isTrue);
  });

  test('runs when the database is opened', () async {
    final dir = Directory.systemTemp.createTempSync();
    addTearDown(() => dir.deleteSync(recursive: true));
    await db.close();
    db = AppDatabase(NativeDatabase(File('${dir.path}/log.db')));
    flights = DriftFlightRepository(db);
    aircraftId = await AircraftRepository(db).upsert(_aircraft);
    final id = await savedFlight();
    await db.close();

    db = AppDatabase(NativeDatabase(File('${dir.path}/log.db')));
    expect(await sealed(id), isFalse);
  });
}
