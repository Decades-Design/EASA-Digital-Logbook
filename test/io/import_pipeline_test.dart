import 'dart:io';

import 'package:drift/native.dart';
import 'package:easa_digital_log/data/database.dart';
import 'package:easa_digital_log/data/repositories/aircraft_repository.dart';
import 'package:easa_digital_log/data/repositories/flight_repository_drift.dart';
import 'package:easa_digital_log/data/repositories/simulator_repository.dart';
import 'package:easa_digital_log/data/repositories/simulator_session_repository_drift.dart';
import 'package:easa_digital_log/domain/model/aircraft.dart';
import 'package:easa_digital_log/domain/model/calendar_date.dart';
import 'package:easa_digital_log/domain/model/flight.dart';
import 'package:easa_digital_log/domain/model/flight_duration.dart';
import 'package:easa_digital_log/domain/model/incomplete_flight.dart';
import 'package:easa_digital_log/domain/model/pilot_capacity.dart';
import 'package:easa_digital_log/domain/model/utc_instant.dart';
import 'package:easa_digital_log/domain/repository/flight_read_repository.dart';
import 'package:easa_digital_log/io/canonical_import_row.dart';
import 'package:easa_digital_log/io/duplicate_matcher.dart';
import 'package:easa_digital_log/io/foreflight/foreflight_adapter.dart';
import 'package:easa_digital_log/io/garmin/garmin_adapter.dart';
import 'package:easa_digital_log/io/import_adapter.dart';
import 'package:easa_digital_log/io/import_pipeline.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/sample_sessions.dart';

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

Flight _flight({String registration = 'N100AB', int hour = 10}) => Flight(
  aircraftRegistration: registration,
  route: const ['KABC', 'KDEF'],
  prePlannedNavigation: false,
  offBlocks: UtcInstant.utc(2026, 1, 1, hour),
  onBlocks: UtcInstant.utc(2026, 1, 1, hour + 1),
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

const _importedAircraft = Aircraft(
  registration: 'N100AB',
  manufacturer: 'Cessna',
  model: '172',
  category: AircraftCategory.aeroplane,
  engineType: EngineType.piston,
  engineCount: 1,
  operatingSurface: OperatingSurface.land,
  requiresMultiCrew: false,
);

ImportParseResult _parseGarmin() => GarminAdapter().parse({
  GarminAdapter.aircraftTypesKey: File(
    'test/io/garmin/fixtures/aircraft_types_sample.csv',
  ).readAsStringSync(),
  GarminAdapter.logEntriesKey: File(
    'test/io/garmin/fixtures/logbook_entries_sample.csv',
  ).readAsStringSync(),
});

ImportParseResult _parseForeFlight() => ForeFlightAdapter().parse({
  ForeFlightAdapter.logbookKey: File(
    'test/io/foreflight/fixtures/logbook_template_sample.csv',
  ).readAsStringSync(),
});

void main() {
  group('buildImportPreview', () {
    test('names stored flights the file marks as cross-country, also from '
        'wheel times, unless an unmarked row matches them too', () {
      FlightRecord stored(String id, int hour) => FlightRecord(
        id: id,
        flight: _flight(hour: hour),
        aircraft: _importedAircraft,
      );
      CanonicalImportRow row(int number, int hour, {required bool marked}) =>
          CanonicalImportRow(
            sourceRowNumber: number,
            flight: _flight(hour: hour).copyWith(prePlannedNavigation: marked),
            aircraft: _importedAircraft,
          );

      final preview = buildImportPreview(
        parseResult: ImportParseResult(
          rows: [
            row(2, 8, marked: true),
            row(3, 10, marked: false),
            row(4, 12, marked: true),
            row(5, 12, marked: false),
            row(6, 18, marked: true),
          ],
          incomplete: [
            IncompleteImportRow(
              sourceRowNumber: 7,
              flight: IncompleteFlight(
                aircraftRegistration: 'N100AB',
                route: const ['KABC', 'KDEF'],
                date: const CalendarDate(2026, 1, 1),
                takeoff: UtcInstant.utc(2026, 1, 1, 14),
                landing: UtcInstant.utc(2026, 1, 1, 15),
                prePlannedNavigation: true,
              ),
            ),
          ],
          errors: const [],
        ),
        existingFlights: [
          stored('marked', 8),
          stored('unmarked', 10),
          stored('both', 12),
          stored('wheels', 14),
        ],
      );

      expect(preview.crossCountryDuplicateIds, {'marked', 'wheels'});
    });

    test('pairs every row with its duplicate verdict and passes errors '
        'through unchanged', () {
      final duplicateFlight = _flight(hour: 10);
      final newFlight = _flight(hour: 14);
      final existing = FlightRecord(
        id: 'existing-1',
        flight: duplicateFlight,
        aircraft: _importedAircraft,
      );

      final parseResult = ImportParseResult(
        rows: [
          CanonicalImportRow(
            sourceRowNumber: 2,
            flight: duplicateFlight,
            aircraft: _importedAircraft,
          ),
          CanonicalImportRow(
            sourceRowNumber: 3,
            flight: newFlight,
            aircraft: _importedAircraft,
          ),
        ],
        errors: const [ImportRowError(rowNumber: 4, message: 'bad row')],
      );

      final preview = buildImportPreview(
        parseResult: parseResult,
        existingFlights: [existing],
      );

      expect(preview.rows, hasLength(2));
      expect(preview.rows[0].duplicate?.confidence, DuplicateConfidence.exact);
      expect(preview.rows[1].duplicate, isNull);
      expect(preview.errors, parseResult.errors);
    });
  });

  group('applyImport', () {
    late AppDatabase db;
    late AircraftRepository aircraftRepository;
    late DriftFlightRepository flightRepository;

    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      aircraftRepository = AircraftRepository(db);
      flightRepository = DriftFlightRepository(db);
    });

    tearDown(() => db.close());

    test(
      'a never-seen registration gets a new aircraft record created for it',
      () async {
        await applyImport(
          rows: [
            CanonicalImportRow(
              sourceRowNumber: 2,
              flight: _flight(),
              aircraft: _importedAircraft,
            ),
          ],
          sourceLabel: 'Test importer',
          aircraftRepository: aircraftRepository,
          flightRepository: flightRepository,
        );

        final storedAircraft = await db.select(db.aircraftsTable).get();
        expect(storedAircraft, hasLength(1));
        expect(storedAircraft.single.registration, 'N100AB');

        final storedFlights = await db.select(db.flightsTable).get();
        expect(storedFlights, hasLength(1));
        expect(storedFlights.single.aircraftId, storedAircraft.single.id);
      },
    );

    test('an existing registration reuses its stored aircraft id rather than '
        'overwriting it with the freshly-parsed aircraft', () async {
      final existingId = await aircraftRepository.upsert(
        const Aircraft(
          registration: 'N100AB',
          manufacturer: 'Cessna',
          model: '172 (hand-corrected)',
          category: AircraftCategory.aeroplane,
          engineType: EngineType.piston,
          engineCount: 1,
          operatingSurface: OperatingSurface.land,
          requiresMultiCrew: false,
        ),
      );

      await applyImport(
        rows: [
          CanonicalImportRow(
            sourceRowNumber: 2,
            flight: _flight(),
            // A freshly-parsed aircraft with different model text --
            // must not clobber the pilot's hand-corrected record.
            aircraft: _importedAircraft,
          ),
        ],
        sourceLabel: 'Test importer',
        aircraftRepository: aircraftRepository,
        flightRepository: flightRepository,
      );

      final storedAircraft = await db.select(db.aircraftsTable).get();
      expect(storedAircraft, hasLength(1));
      expect(storedAircraft.single.id, existingId);
      expect(storedAircraft.single.model, '172 (hand-corrected)');
    });

    test('two rows sharing a registration resolve to the same stored aircraft, '
        'created once', () async {
      await applyImport(
        rows: [
          CanonicalImportRow(
            sourceRowNumber: 2,
            flight: _flight(hour: 9),
            aircraft: _importedAircraft,
          ),
          CanonicalImportRow(
            sourceRowNumber: 3,
            flight: _flight(hour: 14),
            aircraft: _importedAircraft,
          ),
        ],
        sourceLabel: 'Test importer',
        aircraftRepository: aircraftRepository,
        flightRepository: flightRepository,
      );

      final storedAircraft = await db.select(db.aircraftsTable).get();
      expect(storedAircraft, hasLength(1));

      final storedFlights = await db.select(db.flightsTable).get();
      expect(storedFlights, hasLength(2));
      expect(
        storedFlights.every((f) => f.aircraftId == storedAircraft.single.id),
        isTrue,
      );
    });

    test('an aircraft is the same whatever its hyphens and capitals, in the '
        'file and in the logbook', () async {
      const spellings = ['GABCD', 'g-abcd', 'G ABCD'];
      Future<List<String>> import(int hour) async => (await applyImport(
        rows: [
          for (final (i, spelling) in spellings.indexed)
            CanonicalImportRow(
              sourceRowNumber: i,
              flight: _flight(hour: hour + i),
              aircraft: _importedAircraft.copyWith(registration: spelling),
            ),
        ],
        sourceLabel: 'Test importer',
        aircraftRepository: aircraftRepository,
        flightRepository: flightRepository,
      )).addedAircraftIds;

      expect(await import(9), hasLength(1));
      expect(await import(14), isEmpty);
      expect(await db.select(db.aircraftsTable).get(), hasLength(1));
    });

    test('undoing an import removes the aircraft it added, unless something '
        'else uses them', () async {
      CanonicalImportRow row(int hour, String registration) =>
          CanonicalImportRow(
            sourceRowNumber: hour,
            flight: _flight(hour: hour),
            aircraft: _importedAircraft.copyWith(registration: registration),
          );
      await aircraftRepository.upsert(
        _importedAircraft.copyWith(registration: 'G-MINE'),
      );
      final imported = await applyImport(
        rows: [row(8, 'G-MINE'), row(9, 'G-USED'), row(10, 'G-GONE')],
        sourceLabel: 'Test importer',
        aircraftRepository: aircraftRepository,
        flightRepository: flightRepository,
      );
      await flightRepository.createDraft(
        _flight(hour: 20),
        aircraftId: (await aircraftRepository.findIdByRegistration('G-USED'))!,
      );

      await flightRepository.undoImportBatch(
        imported.batchId,
        aircraftIds: imported.addedAircraftIds,
      );
      expect([
        for (final a in await db.select(db.aircraftsTable).get())
          a.registration,
      ], unorderedEquals(['G-MINE', 'G-USED']));
    });

    group('simulator sessions', () {
      final parsed = _parseForeFlight().sessions;

      Future<String> import() async => (await applyImport(
        rows: const [],
        sessions: {'s1': parsed[0], 's2': parsed[1]},
        sourceLabel: 'Test importer',
        aircraftRepository: aircraftRepository,
        flightRepository: flightRepository,
      )).batchId;

      test('are saved with their simulator once, flagged when the file is '
          'opened again, and undone', () async {
        final batchId = await import();
        final sessions = DriftSimulatorSessionRepository(db);

        expect(await db.select(db.simulatorsTable).get(), hasLength(1));
        expect(await db.select(db.flightsTable).get(), isEmpty);
        final stored = [
          for (final id in ['s1', 's2']) (await sessions.find(id))!,
        ];
        expect(
          [for (final s in stored) s.session],
          [for (final row in parsed) row.session],
        );

        final again = buildImportPreview(
          parseResult: _parseForeFlight(),
          existingFlights: const [],
          existingSessions: stored,
        );
        expect(again.sessions.map((s) => s.duplicate?.existingFlightId), [
          's1',
          's2',
        ]);

        final undone = await flightRepository.undoImportBatch(
          batchId,
          sessionIds: ['s1', 's2'],
        );
        expect(undone.deletedDraftCount, 2);
        expect(await db.select(db.simulatorSessionsTable).get(), isEmpty);
      });

      test('take the details of a simulator the pilot already saved', () async {
        final device = genericTrainer.copyWith(name: 'sim01');
        await SimulatorRepository(
          db,
          DriftSimulatorSessionRepository(db),
        ).create(device);

        await import();

        expect(await db.select(db.simulatorsTable).get(), hasLength(1));
        final stored = await DriftSimulatorSessionRepository(db).find('s1');
        expect(stored!.session.device, device);
      });
    });

    test(
      'the returned batch id is recorded and covers every imported row',
      () async {
        final (:batchId, :addedAircraftIds) = await applyImport(
          rows: [
            CanonicalImportRow(
              sourceRowNumber: 2,
              flight: _flight(hour: 9),
              aircraft: _importedAircraft,
            ),
            CanonicalImportRow(
              sourceRowNumber: 3,
              flight: _flight(hour: 14),
              aircraft: _importedAircraft,
            ),
          ],
          sourceLabel: 'Test importer',
          aircraftRepository: aircraftRepository,
          flightRepository: flightRepository,
        );

        final batches = await flightRepository.listImportBatches();
        expect(batches.single.id, batchId);
        expect(addedAircraftIds, hasLength(1));
        expect(batches.single.sourceLabel, 'Test importer');
        expect(batches.single.flightCount, 2);
      },
    );

    for (final (name, parse, expected) in [
      ('Garmin', _parseGarmin, 'Great VFR day'),
      ('ForeFlight', _parseForeFlight, 'Great flight, smooth air throughout'),
    ]) {
      test('remarks in a $name file are stored with the flight', () async {
        await applyImport(
          rows: parse().rows,
          sourceLabel: name,
          aircraftRepository: aircraftRepository,
          flightRepository: flightRepository,
        );

        final stored = await db.select(db.flightsTable).get();
        expect(stored.map((f) => f.remarks), contains(expected));
      });
    }
  });
}
