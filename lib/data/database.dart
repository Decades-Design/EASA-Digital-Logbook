import 'package:drift/drift.dart';

import 'mappers/simulator_session_mapper.dart';
import 'ulid.dart';
import 'tables/aircraft_tables.dart';
import 'tables/csv_mapping_profile_table.dart';
import 'tables/custom_aerodrome_table.dart';
import 'tables/custom_goal_table.dart';
import 'tables/export_record_table.dart';
import 'tables/flight_tables.dart';
import 'tables/held_qualification_tables.dart';
import 'tables/import_batch_table.dart';
import 'tables/incomplete_flight_table.dart';
import 'tables/pilot_record_tables.dart';
import 'tables/simulator_session_tables.dart';
import 'tables/starting_totals_tables.dart';
import 'tables/sync_tables.dart';
import 'unexported_flights.dart';

part 'database.g.dart';

@DriftDatabase(
  tables: [
    AircraftsTable,
    AircraftQualificationJurisdictionsTable,
    AircraftRequiredQualificationsTable,
    CustomAerodromesTable,
    FlightsTable,
    FlightRouteLegsTable,
    FlightApproachesTable,
    FlightRevisionsTable,
    PilotProfileTable,
    LicencesTable,
    HolderAddressesTable,
    MedicalCertificatesTable,
    HeldAircraftQualificationsTable,
    HeldRatingsTable,
    ImportBatchesTable,
    IncompleteFlightsTable,
    ExportRecordsTable,
    CsvMappingProfilesTable,
    StartingTotalsTable,
    StartingTotalFiguresTable,
    SimulatorsTable,
    SimulatorSessionsTable,
    SimulatorSessionRevisionsTable,
    CustomGoalsTable,
    SyncBaseTable,
    SyncStateTable,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.executor);

  @override
  int get schemaVersion => 27;

  // SQLite does not enforce foreign keys — including this schema's
  // `onDelete: KeyAction.cascade` on the flight/aircraft child tables —
  // unless a connection turns it on explicitly. Without this, deleting a
  // draft flight silently orphans its route-leg and approach rows instead
  // of cascading, which is exactly what it looked like happen before this
  // was added.
  @override
  MigrationStrategy get migration => MigrationStrategy(
    onUpgrade: (Migrator m, int from, int to) async {
      // #51: adds pilot_profile and medical_certificates. Neither
      // references an existing table, so the upgrade is two plain CREATE
      // TABLEs — no data migration, nothing to backfill.
      if (from < 2) {
        await m.createTable(pilotProfileTable);
        await m.createTable(medicalCertificatesTable);
      }
      // #52: adds held_aircraft_qualifications and held_ratings, same
      // shape of upgrade as #51's.
      if (from < 3) {
        await m.createTable(heldAircraftQualificationsTable);
        await m.createTable(heldRatingsTable);
      }
      // #121: adds alternativeComplianceEvents to the existing flights
      // table. Unlike the previous two steps, this alters a table that can
      // already hold real rows (M2's dev seed data) rather than creating a
      // new one — addColumn backfills the column's default ('', via the
      // table definition's withDefault) on every existing row, so no
      // explicit UPDATE is needed to keep old flights readable.
      if (from < 4) {
        await m.addColumn(
          flightsTable,
          flightsTable.alternativeComplianceEvents,
        );
      }
      // Adds primaryJurisdictionId to pilot_profile — CLAUDE.md's "primary
      // jurisdiction must be an explicit settings value". The column's
      // withDefault backfills the one pre-existing singleton row to EASA;
      // a real pilot changes it in Settings same as any other preference.
      //
      // Guarded to `from >= 2`: a database upgrading from v1 hits the
      // `from < 2` branch above first, and `createTable` always builds from
      // *today's* Dart table definition — which already includes this
      // column — so running `addColumn` again on the same upgrade would
      // fail with "duplicate column name". Only a database whose
      // pilot_profile table was created by an *older* build (schema v2-v4,
      // genuinely missing the column) needs this step.
      if (from >= 2 && from < 5) {
        await m.addColumn(
          pilotProfileTable,
          pilotProfileTable.primaryJurisdictionId,
        );
      }
      // Adds homeBaseIcao to pilot_profile — the Aerodromes screen's
      // "furthest" figure. Nullable and never defaulted, so the column's
      // backfill leaves every existing row with no home base set rather than
      // guessing one.
      //
      // Guarded to `from >= 2`, same reasoning as the `primaryJurisdictionId`
      // step above: `from < 2`'s `createTable` already builds from today's
      // Dart schema, which already includes this column.
      if (from >= 2 && from < 6) {
        await m.addColumn(pilotProfileTable, pilotProfileTable.homeBaseIcao);
      }
      // #61: adds archived to aircraft, so the management screen can hide a
      // retired registration from the entry-form picker without deleting
      // it — a past flight still references it. withDefault(false)
      // backfills every existing aircraft row to "not archived".
      if (from < 7) {
        await m.addColumn(aircraftsTable, aircraftsTable.archived);
      }
      // #73: adds import_batches and export_records (folded in from #70's
      // own leftover "warn about overlap" criterion), plus importBatchId
      // on flights. import_batches must exist before the column that
      // references it is added.
      if (from < 8) {
        await m.createTable(importBatchesTable);
        await m.createTable(exportRecordsTable);
        await m.addColumn(flightsTable, flightsTable.importBatchId);
      }
      // #72: adds csv_mapping_profiles. References nothing and nothing
      // references it, so a plain CREATE TABLE with no ordering concerns.
      if (from < 9) {
        await m.createTable(csvMappingProfilesTable);
      }
      // #83: adds sealedByExportId to flights (which export, if any,
      // sealed this flight to committed — separate from committedAt,
      // since #58's "log this flight now" can commit a flight with no
      // export involved). flights is never freshly created by an earlier
      // step in this chain (unlike pilot_profile below), so this needs no
      // `from >= N` guard.
      if (from < 10) {
        await m.addColumn(flightsTable, flightsTable.sealedByExportId);
      }
      // Adds holderName/primaryLicenceNumber to pilot_profile (group 1 of
      // the AMC1 FCL.050 front matter — never defaulted, same as
      // homeBaseIcao).
      //
      // Guarded to `from >= 2`, same reasoning as the `primaryJurisdictionId`/
      // `homeBaseIcao` steps above: a database upgrading from v1 hits the
      // `from < 2` branch first, and `createTable` always builds from
      // *today's* Dart schema — which already includes these two columns —
      // so running `addColumn` again on the same upgrade would fail with
      // "duplicate column name".
      if (from >= 2 && from < 10) {
        await m.addColumn(pilotProfileTable, pilotProfileTable.holderName);
        await m.addColumn(
          pilotProfileTable,
          pilotProfileTable.primaryLicenceNumber,
        );
      }
      // Adds incomplete_flights: imported entries waiting for a missing fact.
      // It references import_batches, which exists by v8 on every path here.
      if (from < 11) {
        await m.createTable(incompleteFlightsTable);
      }
      // Adds the facts Part-FCL needs that no earlier build asked for. All
      // nullable and left null on existing flights: whether a test was passed
      // or how long a flight was under IFR is not ours to guess.
      if (from < 12) {
        for (final column in [
          flightsTable.ifrTimeMinutes,
          flightsTable.assessmentResult,
          flightsTable.assessedRating,
          flightsTable.capacityExaminerInPilotSeat,
          flightsTable.capacityStudentPilot,
        ]) {
          await m.addColumn(flightsTable, column);
        }
      }
      // Guarded to `from >= 2` for the reason given at `primaryJurisdictionId`.
      if (from >= 2 && from < 12) {
        await m.addColumn(
          medicalCertificatesTable,
          medicalCertificatesTable.previousExpiryDate,
        );
        await m.addColumn(
          medicalCertificatesTable,
          medicalCertificatesTable.singlePilotCommercialPassengers,
        );
      }
      // Adds the facts 14 CFR Part 61 needs that no earlier build asked for.
      // landingTypesRecorded backfills to false: until now every landing was
      // saved as a full stop whether or not anyone had said so, and only the
      // pilot can say which were.
      if (from < 13) {
        for (final column in [
          flightsTable.landingTypesRecorded,
          flightsTable.nightCurrencyTakeoffs,
          flightsTable.nightCurrencyLandings,
          flightsTable.ownPowerMovement,
          flightsTable.overflownPoints,
          flightsTable.capacitySafetyPilotTimeMinutes,
          flightsTable.capacityRatedForAircraft,
        ]) {
          await m.addColumn(flightsTable, column);
        }
        await m.addColumn(
          flightApproachesTable,
          flightApproachesTable.flownOnInstruments,
        );
      }
      // Adds licences. Until now a licence was implied by the authority chosen
      // on the profile and by whatever ratings and medicals were entered, so
      // each authority named in any of them becomes one, primary first, and
      // the profile's one number goes to the primary licence it was typed for.
      if (from < 14) {
        await m.createTable(licencesTable);
        await customStatement('''
          INSERT INTO licences (jurisdiction_id, number, position)
          SELECT held.authority,
                 (SELECT primary_licence_number FROM pilot_profile
                  WHERE primary_jurisdiction_id = held.authority),
                 ROW_NUMBER() OVER (
                   ORDER BY held.authority NOT IN (
                     SELECT primary_jurisdiction_id FROM pilot_profile
                   ), held.authority
                 ) - 1
          FROM (
            SELECT primary_jurisdiction_id AS authority FROM pilot_profile
            UNION SELECT jurisdiction_id FROM held_ratings
            UNION SELECT jurisdiction_id FROM medical_certificates
          ) AS held
        ''');
      }
      // Adds holder_addresses, for the address page of the printed logbook.
      // Empty until the pilot chooses to fill it in.
      if (from < 15) {
        await m.createTable(holderAddressesTable);
      }
      // #81: adds the totals carried over from a paper logbook. Empty until
      // the pilot enters them.
      if (from < 16) {
        await m.createTable(startingTotalsTable);
        await m.createTable(startingTotalFiguresTable);
      }
      // Adds the night time a pilot typed. Null on existing flights, whose
      // night stays worked out from the route and times: the form used to
      // discard the figure, so there is nothing to recover.
      if (from < 17) {
        await m.addColumn(flightsTable, flightsTable.recordedNightMinutes);
      }
      // Adds level to licences, left null: only the pilot knows it. Guarded to
      // `from >= 14` for the reason given at `primaryJurisdictionId`.
      if (from >= 14 && from < 18) {
        await m.addColumn(licencesTable, licencesTable.level);
      }
      // Adds route sectors, null on existing flights: only the pilot knows
      // whether the cruise lasted 15 minutes.
      if (from < 19) {
        await m.addColumn(flightsTable, flightsTable.routeSectors);
      }
      // #28: adds simulator sessions. References only export_records, which
      // exists by v8 on every path here.
      if (from < 20) {
        await m.createTable(simulatorSessionsTable);
        await m.createTable(simulatorSessionRevisionsTable);
      }
      // And the simulator time of a paper logbook, null where never asked.
      if (from >= 16 && from < 20) {
        await m.addColumn(
          startingTotalsTable,
          startingTotalsTable.simulatorMinutes,
        );
      }
      // Moves the §61.51(j) question to the aircraft. Left null even where its
      // flights have an answer: they keep theirs, and one flight's answer was
      // never given for the others.
      if (from < 21) {
        await m.addColumn(aircraftsTable, aircraftsTable.airworthinessBasis);
      }
      if (from < 22) {
        await m.createTable(simulatorsTable);
      }
      // Adds what only some pilots or aircraft need, null on existing rows:
      // nobody was asked.
      if (from < 23) {
        for (final column in [
          flightsTable.sailplaneTows,
          flightsTable.bannerTows,
          flightsTable.simulatedTows,
          flightsTable.qualifiedTowPilotAboard,
          flightsTable.launchMethod,
          flightsTable.mountainLandings,
          flightsTable.waterTakeoffs,
          flightsTable.waterLandings,
        ]) {
          await m.addColumn(flightsTable, column);
        }
      }
      if (from >= 14 && from < 23) {
        await m.addColumn(licencesTable, licencesTable.issueDate);
        await m.addColumn(licencesTable, licencesTable.heldHigherLicence);
      }
      // #86: goals the pilot sets for themselves.
      if (from < 24) {
        await m.createTable(customGoalsTable);
      }
      // What syncing needs to find changes. Empty: nothing was ever synced.
      if (from < 25) {
        await m.createTable(syncBaseTable);
        await m.createTable(syncStateTable);
      }
      // Article 2(8c). Null on existing rows: nobody was asked.
      if (from < 26) {
        await m.addColumn(
          aircraftsTable,
          aircraftsTable.certificatedSingleEngine,
        );
      }
      // Every licence entered so far is held: the app could not say otherwise.
      if (from >= 14 && from < 27) {
        await m.addColumn(licencesTable, licencesTable.held);
      }
      if (from < 27) {
        await m.addColumn(aircraftsTable, aircraftsTable.usuallyTwoPilots);
        // Block times become optional, which SQLite allows only by building
        // the table again, and it does so from today's definition. A later
        // version that adds a column to flights must name it here as well, and
        // add it by itself only to a database that was at v27 or later.
        //
        // No question is marked as not asked on existing rows: the form asked
        // everything until now.
        await m.alterTable(
          TableMigration(
            flightsTable,
            newColumns: [
              flightsTable.notAsked,
              flightsTable.recordedDate,
              flightsTable.recordedTotalMinutes,
            ],
          ),
        );
      }
      // A device used to be described in each session, so the ones already
      // logged give the first saved simulators, each as it last was.
      if (from >= 20 && from < 22) {
        final sessions = [
          for (final row in await customSelect(
            'SELECT session FROM simulator_sessions '
            'WHERE tombstoned_at IS NULL',
          ).get())
            decodeSimulatorSession(row.read<String>('session')),
        ]..sort((a, b) => a.date.compareTo(b.date));
        final latest = {for (final s in sessions) s.device.name: s.device};
        for (final device in latest.values) {
          await customInsert(
            'INSERT INTO simulators (id, device) VALUES (?, ?)',
            variables: [
              Variable.withString(generateUlid()),
              Variable.withString(encodeFstd(device)),
            ],
          );
        }
      }
    },
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
      // #90: crash safety. WAL survives a killed process without corruption
      // (the old rollback-journal default does too, but WAL also lets a
      // reader run concurrently with a writer, which nothing here needs yet
      // but costs nothing to have). synchronous=FULL, not WAL's own
      // NORMAL default, because NORMAL can lose the most recently committed
      // transaction on a hard power cut — acceptable for most apps, not for
      // a legal flight record (CLAUDE.md: "treat data integrity as a hard
      // requirement"). journal_mode is sticky in the file header, so this
      // is a no-op after the first open, but setting it every time keeps
      // the intended mode explicit rather than inherited from whatever a
      // past version left behind.
      await customStatement('PRAGMA journal_mode = WAL');
      await customStatement('PRAGMA synchronous = FULL');
      await reopenUnexportedFlights(this);
    },
  );
}

/// #90 AC5: `PRAGMA quick_check` is fast enough to run on every startup for
/// a personal logbook's data volume (structural checks only, not
/// `integrity_check`'s full index-content verification) and catches
/// corruption an open that otherwise succeeds wouldn't surface on its
/// own — the detection half of #90, distinct from the WAL/synchronous
/// configuration above that aims to prevent ever needing it.
Future<bool> isDatabaseHealthy(AppDatabase db) async {
  try {
    final result = await db.customSelect('PRAGMA quick_check').getSingle();
    return result.data.values.single == 'ok';
  } catch (_) {
    return false;
  }
}
