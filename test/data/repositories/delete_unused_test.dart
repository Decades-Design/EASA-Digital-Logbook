import 'package:drift/native.dart';
import 'package:easa_digital_log/data/database.dart';
import 'package:easa_digital_log/data/repositories/aircraft_repository.dart';
import 'package:easa_digital_log/data/repositories/export_record_repository_drift.dart';
import 'package:easa_digital_log/data/repositories/flight_repository_drift.dart';
import 'package:easa_digital_log/data/repositories/record_uses.dart';
import 'package:easa_digital_log/data/repositories/simulator_repository.dart';
import 'package:easa_digital_log/data/repositories/simulator_session_repository_drift.dart';
import 'package:easa_digital_log/domain/model/aircraft.dart';
import 'package:easa_digital_log/domain/model/calendar_date.dart';
import 'package:easa_digital_log/domain/model/flight.dart';
import 'package:easa_digital_log/domain/model/flight_duration.dart';
import 'package:easa_digital_log/domain/model/fstd.dart';
import 'package:easa_digital_log/domain/model/incomplete_flight.dart';
import 'package:easa_digital_log/domain/model/pilot_capacity.dart';
import 'package:easa_digital_log/domain/model/utc_instant.dart';
import 'package:easa_digital_log/ui/aircraft/delete_unused.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/export_flight.dart';
import '../../support/sample_sessions.dart';

const _c152 = Aircraft(
  registration: 'G-ABCD',
  manufacturer: 'Cessna',
  model: '152',
  category: AircraftCategory.aeroplane,
  engineType: EngineType.piston,
  engineCount: 1,
  operatingSurface: OperatingSurface.land,
  requiresMultiCrew: false,
  requiredQualifications: {
    'us.faa.part61': {AircraftQualification.faaHighPerformance},
  },
);

final _flight = Flight(
  aircraftRegistration: 'G-ABCD',
  route: const ['EGKA', 'EGKB'],
  prePlannedNavigation: false,
  offBlocks: UtcInstant.utc(2026, 6, 1, 10),
  onBlocks: UtcInstant.utc(2026, 6, 1, 11),
  capacity: const PilotCapacity(
    commandAuthority: true,
    soleManipulator: true,
    soleOccupant: true,
    multiPilotOperation: false,
    additionalCrewRequiredByRule: false,
    actingAsInstructor: false,
    actingAsExaminer: false,
    picusClaimed: false,
    picInterventionNotRequired: false,
  ),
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

  setUp(() => db = AppDatabase(NativeDatabase.memory()));
  tearDown(() => db.close());

  Matcher uses({int active = 0, int deleted = 0, int incomplete = 0}) =>
      isA<RecordUses>()
          .having((u) => u.active, 'active', active)
          .having((u) => u.deleted, 'deleted', deleted)
          .having((u) => u.incomplete, 'incomplete', incomplete);

  group('an aircraft', () {
    late AircraftRepository aircraft;
    late DriftFlightRepository flights;
    late String id;

    setUp(() async {
      aircraft = AircraftRepository(db);
      flights = DriftFlightRepository(db);
      id = await aircraft.upsert(_c152);
      // Flown, so that what is used is told apart by aircraft.
      final other = await aircraft.upsert(
        _c152.copyWith(registration: 'G-OTHR'),
      );
      await flights.createDraft(_flight, aircraftId: other);
    });

    Future<void> isKept(Matcher found) async {
      expect(await aircraft.deleteIfUnused(id), found);
      expect(await aircraft.find(id), _c152);
    }

    Future<void> isDeleted() async {
      expect((await aircraft.deleteIfUnused(id)).isEmpty, isTrue);
      expect(await aircraft.find(id), isNull);
    }

    test('that nothing uses is deleted, and its registration is free '
        'again', () async {
      await isDeleted();
      expect(
        await db.select(db.aircraftRequiredQualificationsTable).get(),
        hasLength(1),
        reason: 'only the other aircraft’s',
      );
      await aircraft.upsert(_c152);
    });

    test(
      'is kept for a flight never exported, until that is deleted',
      () async {
        final flight = await flights.createDraft(_flight, aircraftId: id);
        await isKept(uses(active: 1));
        await flights.deleteDraft(flight);
        await isDeleted();
      },
    );

    test('is kept for an exported flight, deleted or not', () async {
      final flight = await flights.createDraft(_flight, aircraftId: id);
      await exportFlight(db, flight);
      await isKept(uses(active: 1));
      await flights.tombstone(flight);
      await isKept(uses(deleted: 1));
    });

    test('is kept for an entry that still needs information, however its file '
        'spelled the registration', () async {
      await flights.applyImportBatch(
        sourceLabel: 'test',
        flights: const [],
        incomplete: const [
          IncompleteFlight(
            aircraftRegistration: ' g-abcd ',
            route: ['EGKA', 'EGKB'],
          ),
          IncompleteFlight(aircraftRegistration: '', route: []),
        ],
      );
      await isKept(uses(incomplete: 1));
    });
  });

  group('a simulator', () {
    late SimulatorRepository simulators;
    late DriftSimulatorSessionRepository sessions;
    late String id;

    setUp(() async {
      sessions = DriftSimulatorSessionRepository(db);
      simulators = SimulatorRepository(db, sessions);
      id = await simulators.create(genericTrainer);
      await simulators.create(fullSession.device);
      await sessions.create(fullSession);
    });

    Future<List<Fstd>> stored() async => [
      for (final s in await simulators.watchAll().first) s.device,
    ];

    Future<void> isKept(Matcher found) async {
      final before = await stored();
      expect(await simulators.deleteIfUnused(id), found);
      expect(await stored(), before);
    }

    Future<void> isDeleted() async {
      expect((await simulators.deleteIfUnused(id)).isEmpty, isTrue);
      expect(await stored(), [fullSession.device]);
    }

    test('that nothing uses is deleted', isDeleted);

    test('is kept for a session never exported, until that is '
        'deleted', () async {
      final session = await sessions.create(plainSession);
      await isKept(uses(active: 1));
      await sessions.remove(session);
      await isDeleted();
    });

    test('is kept for a deleted session that can be restored', () async {
      final session = await sessions.create(plainSession);
      final export = await DriftExportRecordRepository(db).recordExport(
        format: 'test',
        from: const CalendarDate(2026, 1, 1),
        to: const CalendarDate(2026, 12, 31),
      );
      await sessions.sealForExport(ids: [session], exportRecordId: export);
      await isKept(uses(active: 1));
      await sessions.remove(session);
      await isKept(uses(deleted: 1));
    });

    test('is kept for a session from before it was changed', () async {
      await sessions.create(plainSession);
      await simulators.update(id, genericTrainer.copyWith(location: 'Rome'));
      await isKept(uses(active: 1));
    });

    test('entered twice can be deleted once', () async {
      await sessions.create(plainSession);
      final twin = await simulators.create(genericTrainer);
      expect((await simulators.deleteIfUnused(twin)).isEmpty, isTrue);
      await isKept(uses(active: 1));
    });
  });

  test('what uses it is put in words', () {
    expect(
      describeUses(const RecordUses(active: 3), 'flight'),
      '3 flights in your logbook',
    );
    expect(
      describeUses(
        const RecordUses(active: 1, deleted: 1, incomplete: 2),
        'flight',
      ),
      '1 flight in your logbook, 1 deleted flight that can still be restored '
      'and 2 imported entries that still need information',
    );
    expect(
      describeUses(const RecordUses(active: 1, deleted: 2), 'session'),
      '1 session in your logbook and 2 deleted sessions that can still be '
      'restored',
    );
  });
}
