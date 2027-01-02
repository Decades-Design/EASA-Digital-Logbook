import 'dart:io';

import 'package:drift/native.dart';
import 'package:easa_digital_log/data/database.dart';
import 'package:easa_digital_log/data/database_backup.dart';
import 'package:easa_digital_log/data/database_files.dart';
import 'package:easa_digital_log/data/repositories/simulator_session_repository_drift.dart';
import 'package:easa_digital_log/data/repositories/aircraft_repository.dart';
import 'package:easa_digital_log/data/repositories/flight_repository_drift.dart';
import 'package:easa_digital_log/domain/model/aircraft.dart';
import 'package:easa_digital_log/domain/model/calendar_date.dart';
import 'package:easa_digital_log/domain/model/flight.dart';
import 'package:easa_digital_log/domain/model/flight_duration.dart';
import 'package:easa_digital_log/domain/model/pilot_capacity.dart';
import 'package:easa_digital_log/domain/model/utc_instant.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

import '../support/sample_sessions.dart';
import '../support/export_flight.dart';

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

Flight _flight({String remarks = ''}) {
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

Future<List<Object?>> _snapshot(AppDatabase db) async {
  final flights = await db.select(db.flightsTable).get();
  final revisions = await db.select(db.flightRevisionsTable).get();
  final aircraft = await db.select(db.aircraftsTable).get();
  return [
    flights.map((r) => r.toJson()).toList(),
    revisions.map((r) => r.toJson()).toList(),
    aircraft.map((r) => r.toJson()).toList(),
  ];
}

void main() {
  late Directory tempDir;
  late File dbFile;
  late File backupFile;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('database_backup_test');
    dbFile = File(p.join(tempDir.path, 'live.sqlite'));
    backupFile = File(p.join(tempDir.path, 'backup.sqlite'));
  });

  tearDown(() => tempDir.delete(recursive: true));

  test('export, wipe, restore round-trips flights, revisions and aircraft '
      'exactly', () async {
    var db = AppDatabase(NativeDatabase(dbFile));
    final aircraftId = await AircraftRepository(db).upsert(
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
    final flights = DriftFlightRepository(db);

    // Exercise the full lifecycle: a draft, a committed flight with a
    // revision, and a tombstoned flight — so the round trip actually
    // proves revision history and entry states survive, not just a bare
    // row.
    await flights.createDraft(
      _flight(remarks: 'still a draft'),
      aircraftId: aircraftId,
    );

    final committedId = await flights.createDraft(
      _flight(remarks: 'original'),
      aircraftId: aircraftId,
    );
    await exportFlight(db, committedId);
    await flights.updateCommitted(
      committedId,
      _flight(remarks: 'corrected'),
      reason: 'test correction',
    );

    final tombstonedId = await flights.createDraft(
      _flight(remarks: 'to be voided'),
      aircraftId: aircraftId,
    );
    await exportFlight(db, tombstonedId);
    await flights.tombstone(tombstonedId, reason: 'test void');

    final before = await _snapshot(db);

    await exportDatabaseBackup(db, backupFile);
    expect(await backupFile.exists(), isTrue);

    await db.close();
    await dbFile.delete();

    await restoreDatabaseBackup(backupFile, dbFile);
    expect(await dbFile.readAsBytes(), await backupFile.readAsBytes());

    db = AppDatabase(NativeDatabase(dbFile));
    final after = await _snapshot(db);
    await db.close();

    expect(after, equals(before));
  });

  test('restoreDatabaseBackup throws when the backup file is missing', () {
    expect(
      () => restoreDatabaseBackup(backupFile, dbFile),
      throwsArgumentError,
    );
  });

  test('restoreDatabaseBackup replaces an existing live file and its stale '
      'journal', () async {
    await backupFile.writeAsString('backup content');
    await dbFile.writeAsString('stale live content');
    final journal = File('${dbFile.path}-journal');
    await journal.writeAsString('stale journal');

    await restoreDatabaseBackup(backupFile, dbFile);

    expect(await dbFile.readAsString(), 'backup content');
    expect(await journal.exists(), isFalse);
  });

  test('restoreDatabaseBackup also clears stale WAL sidecars (#90: the live '
      'database runs in WAL mode, whose crash-recovery files are -wal/-shm, '
      'not the older -journal)', () async {
    await backupFile.writeAsString('backup content');
    await dbFile.writeAsString('stale live content');
    final wal = File('${dbFile.path}-wal');
    final shm = File('${dbFile.path}-shm');
    await wal.writeAsString('stale wal');
    await shm.writeAsString('stale shm');

    await restoreDatabaseBackup(backupFile, dbFile);

    expect(await dbFile.readAsString(), 'backup content');
    expect(await wal.exists(), isFalse);
    expect(await shm.exists(), isFalse);
  });

  group('stageBackup', () {
    Future<void> writeLogbook(File file, {required int flights}) async {
      final db = AppDatabase(NativeDatabase(file));
      final aircraftId = await AircraftRepository(db).upsert(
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
      for (var i = 0; i < flights; i++) {
        await DriftFlightRepository(
          db,
        ).createDraft(_flight(remarks: '$i'), aircraftId: aircraftId);
      }
      await db.close();
    }

    void setVersion(File file, int version) {
      final raw = sqlite3.open(file.path)
        ..execute('PRAGMA journal_mode = DELETE')
        ..userVersion = version;
      raw.close();
    }

    Future<void> expectRejected(String message) async {
      await expectLater(
        stageBackup(backupFile.openRead(), tempDir),
        throwsA(
          isA<BackupRejected>().having(
            (r) => r.message,
            'message',
            contains(message),
          ),
        ),
      );
      // Only the chosen file is left.
      expect(tempDir.listSync().map((f) => p.basename(f.path)), [
        'backup.sqlite',
      ]);
    }

    test('says what a good backup holds, and leaves the file alone', () async {
      await writeLogbook(backupFile, flights: 2);
      final bytes = await backupFile.readAsBytes();

      final staged = await stageBackup(backupFile.openRead(), tempDir);

      expect(staged.contents, (
        flightCount: 2,
        lastFlight: const CalendarDate(2026, 6, 1),
        incompleteCount: 0,
        sessionCount: 0,
      ));
      expect(await backupFile.readAsBytes(), bytes);
      expect(await staged.file.exists(), isTrue);
    });

    test(
      'counts flights that need information and simulator sessions',
      () async {
        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        await db
            .into(db.incompleteFlightsTable)
            .insert(
              IncompleteFlightsTableCompanion.insert(
                id: 'waiting',
                entry: '{}',
              ),
            );
        await DriftSimulatorSessionRepository(db).create(plainSession);

        expect(await readLogbookContents(db), (
          flightCount: 0,
          lastFlight: null,
          incompleteCount: 1,
          sessionCount: 1,
        ));
      },
    );

    test('refuses a backup from a newer version of the app', () async {
      await writeLogbook(backupFile, flights: 1);
      setVersion(backupFile, 999);
      await expectRejected('newer version of the app');
    });

    test('refuses a file that is not a database', () async {
      await backupFile.writeAsString('date,from,to\n' * 50);
      await expectRejected('not a logbook backup');
    });

    test('refuses an empty file', () async {
      await backupFile.create();
      await expectRejected('not a logbook backup');
    });

    test('refuses other databases, whatever version they claim', () async {
      final raw = sqlite3.open(backupFile.path)
        ..execute('CREATE TABLE notes (body TEXT)');
      raw.close();
      await expectRejected('not a logbook backup');
      for (final version in [5, 23]) {
        setVersion(backupFile, version);
        await expectRejected('not a logbook backup');
      }
    });

    test('refuses a backup cut short', () async {
      await writeLogbook(backupFile, flights: 30);
      final bytes = await backupFile.readAsBytes();
      await backupFile.writeAsBytes(bytes.sublist(0, bytes.length ~/ 2));
      await expectRejected('not a logbook backup');
    });
  });

  group('isBackupOverdue', () {
    test('true when no backup has ever been taken', () {
      expect(isBackupOverdue(null, DateTime.utc(2026, 1, 1)), isTrue);
    });

    test('false just under the interval', () {
      final lastBackup = DateTime.utc(2026, 1, 1);
      final now = lastBackup.add(const Duration(days: 29));
      expect(isBackupOverdue(lastBackup, now), isFalse);
    });

    test('true at and beyond the interval', () {
      final lastBackup = DateTime.utc(2026, 1, 1);
      expect(
        isBackupOverdue(lastBackup, lastBackup.add(const Duration(days: 30))),
        isTrue,
      );
      expect(
        isBackupOverdue(lastBackup, lastBackup.add(const Duration(days: 45))),
        isTrue,
      );
    });

    test('honours a custom interval', () {
      final lastBackup = DateTime.utc(2026, 1, 1);
      expect(
        isBackupOverdue(
          lastBackup,
          lastBackup.add(const Duration(days: 8)),
          interval: const Duration(days: 7),
        ),
        isTrue,
      );
    });
  });
}
