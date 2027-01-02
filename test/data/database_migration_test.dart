import 'package:easa_digital_log/data/repositories/custom_goal_repository.dart';
import 'package:easa_digital_log/data/repositories/flight_read_repository_drift.dart';
import 'package:easa_digital_log/data/repositories/flight_repository_drift.dart';
import 'package:easa_digital_log/data/repositories/simulator_repository.dart';
import 'package:easa_digital_log/domain/experience/custom_goal.dart';
import 'package:easa_digital_log/data/repositories/simulator_session_repository_drift.dart';
import 'package:easa_digital_log/domain/totals/starting_totals.dart';
import 'package:easa_digital_log/domain/model/flight_duration.dart';
import 'dart:io';
import 'package:easa_digital_log/domain/pilot_record/licence.dart';
import 'package:easa_digital_log/data/repositories/holder_address_repository.dart';
import 'package:easa_digital_log/data/repositories/licence_repository.dart';

import 'package:drift/native.dart';
import 'package:easa_digital_log/data/database.dart';
import 'package:easa_digital_log/data/repositories/aircraft_repository.dart';
import 'package:easa_digital_log/domain/model/aircraft.dart';
import 'package:easa_digital_log/data/open_with_backup.dart';
import 'package:easa_digital_log/data/repositories/held_rating_repository.dart';
import 'package:easa_digital_log/data/repositories/medical_certificate_repository.dart';
import 'package:easa_digital_log/data/repositories/pilot_profile_repository.dart';
import 'package:easa_digital_log/data/repositories/starting_totals_repository.dart';
import 'package:easa_digital_log/domain/model/calendar_date.dart';
import 'package:easa_digital_log/domain/pilot_record/held_rating.dart';
import 'package:easa_digital_log/domain/pilot_record/medical_certificate.dart';
import 'package:easa_digital_log/domain/pilot_record/pilot_profile.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart' as sqlite3;
import '../support/experience_logbook.dart' as logbook;
import '../support/export_flight.dart';
import '../support/sample_sessions.dart';

import '../domain/currency/currency_test_helpers.dart';

/// The `medical_certificates` table's shape from v2, which created it, through
/// v11. Every seed from v2 on needs it: the v12 step alters it.
const String _createMedicalCertificatesTableV2ThroughV11 = '''
  CREATE TABLE medical_certificates (
    id TEXT NOT NULL,
    certificate_class TEXT NOT NULL,
    jurisdiction_id TEXT NOT NULL,
    issue_date TEXT NOT NULL,
    PRIMARY KEY (id)
  )
''';

/// The `held_ratings` table's shape from v3, which created it. Every seed from
/// v3 on needs it: the v14 step reads it.
const String _createHeldRatingsTableV3 = '''
  CREATE TABLE held_ratings (
    id TEXT NOT NULL,
    kind TEXT NOT NULL,
    designator TEXT NOT NULL,
    jurisdiction_id TEXT NOT NULL,
    issue_date TEXT NOT NULL,
    expiry_date TEXT NULL,
    language_proficiency_level INTEGER NULL,
    PRIMARY KEY (id)
  )
''';

/// The `flight_approaches` table's shape from v1 through v12. Every seed needs
/// it: the v13 step alters it.
const String _createFlightApproachesTableV1ThroughV12 = '''
  CREATE TABLE flight_approaches (
    id TEXT NOT NULL,
    flight_id TEXT NOT NULL REFERENCES flights (id) ON DELETE CASCADE,
    type TEXT NOT NULL,
    aerodrome_icao TEXT NOT NULL,
    runway TEXT NOT NULL,
    count INTEGER NOT NULL,
    PRIMARY KEY (id)
  )
''';

/// The `flights` table's shape from v1 through v3 -- unchanged by #51/#52,
/// only altered by #121 (v4). Column names mirror
/// `lib/data/tables/flight_tables.dart`'s drift-generated snake_case
/// exactly. Shared by [_seedV1Database] and [_seedV3Database]: a real v1
/// install has this table even though neither #51's nor #52's migration
/// step touches it, and skipping its creation would make #121's `addColumn`
/// step fail with "no such table" the moment a seed test exercises it.
const String _createFlightsTableV1ThroughV3 = '''
  CREATE TABLE flights (
    id TEXT NOT NULL,
    aircraft_id TEXT NOT NULL REFERENCES aircraft (id),
    pre_planned_navigation INTEGER NOT NULL,
    off_blocks INTEGER NOT NULL,
    on_blocks INTEGER NOT NULL,
    takeoff INTEGER NULL,
    landing INTEGER NULL,
    other_pilot_name TEXT NULL,
    other_pilot_credential_number TEXT NULL,
    carrying_passengers INTEGER NOT NULL,
    takeoffs_day_full_stop INTEGER NOT NULL,
    takeoffs_day_touch_and_go INTEGER NOT NULL,
    takeoffs_night_full_stop INTEGER NOT NULL,
    takeoffs_night_touch_and_go INTEGER NOT NULL,
    landings_day_full_stop INTEGER NOT NULL,
    landings_day_touch_and_go INTEGER NOT NULL,
    landings_night_full_stop INTEGER NOT NULL,
    landings_night_touch_and_go INTEGER NOT NULL,
    ifr_flight_plan_filed INTEGER NOT NULL,
    actual_instrument_minutes INTEGER NOT NULL,
    simulated_instrument_minutes INTEGER NOT NULL,
    holding_procedures_count INTEGER NOT NULL,
    tracking_performed INTEGER NOT NULL,
    series_group_id TEXT NULL,
    airworthiness_basis TEXT NULL,
    remarks TEXT NOT NULL,
    capacity_command_authority INTEGER NOT NULL,
    capacity_sole_manipulator INTEGER NOT NULL,
    capacity_sole_occupant INTEGER NOT NULL,
    capacity_multi_pilot_operation INTEGER NOT NULL,
    capacity_additional_crew_required_by_rule INTEGER NOT NULL,
    capacity_acting_as_instructor INTEGER NOT NULL,
    capacity_acting_as_examiner INTEGER NOT NULL,
    capacity_picus_claimed INTEGER NOT NULL,
    capacity_pic_intervention_not_required INTEGER NOT NULL,
    capacity_manipulation_time_minutes INTEGER NULL,
    capacity_solo_endorsement_held INTEGER NULL,
    capacity_endorsing_instructor_name TEXT NULL,
    capacity_instructor_capacity TEXT NULL,
    capacity_instructor_influenced_flight INTEGER NULL,
    capacity_instructor_name TEXT NULL,
    capacity_instructor_credential_number TEXT NULL,
    capacity_instructor_credential_expiry TEXT NULL,
    capacity_other_pilot_role TEXT NULL,
    capacity_countersignature_status TEXT NULL,
    capacity_countersignature_signatory_name TEXT NULL,
    capacity_countersignature_signatory_credential_number TEXT NULL,
    capacity_countersignature_signatory_credential_expiry TEXT NULL,
    capacity_countersignature_signed_at INTEGER NULL,
    committed_at INTEGER NULL,
    tombstoned_at INTEGER NULL,
    PRIMARY KEY (id)
  )
''';

/// As [_createFlightsTableV1ThroughV3], plus `alternative_compliance_events`
/// (#121's v4 addition) -- the shape a real v4-v6 database's `flights` table
/// has. Needed by [_seedV5Database]/[_seedV6Database]: #73's own `from < 8`
/// step touches `flights` unconditionally (adding `import_batch_id`), the
/// same way #61's `from < 7` step touches `aircraft` unconditionally, so any
/// fixture the migration chain runs through needs the table even when it
/// isn't what that fixture's own test is isolating.
const String _createFlightsTableV4ThroughV6 = '''
  CREATE TABLE flights (
    id TEXT NOT NULL,
    aircraft_id TEXT NOT NULL REFERENCES aircraft (id),
    pre_planned_navigation INTEGER NOT NULL,
    off_blocks INTEGER NOT NULL,
    on_blocks INTEGER NOT NULL,
    takeoff INTEGER NULL,
    landing INTEGER NULL,
    other_pilot_name TEXT NULL,
    other_pilot_credential_number TEXT NULL,
    carrying_passengers INTEGER NOT NULL,
    takeoffs_day_full_stop INTEGER NOT NULL,
    takeoffs_day_touch_and_go INTEGER NOT NULL,
    takeoffs_night_full_stop INTEGER NOT NULL,
    takeoffs_night_touch_and_go INTEGER NOT NULL,
    landings_day_full_stop INTEGER NOT NULL,
    landings_day_touch_and_go INTEGER NOT NULL,
    landings_night_full_stop INTEGER NOT NULL,
    landings_night_touch_and_go INTEGER NOT NULL,
    ifr_flight_plan_filed INTEGER NOT NULL,
    actual_instrument_minutes INTEGER NOT NULL,
    simulated_instrument_minutes INTEGER NOT NULL,
    holding_procedures_count INTEGER NOT NULL,
    tracking_performed INTEGER NOT NULL,
    series_group_id TEXT NULL,
    airworthiness_basis TEXT NULL,
    remarks TEXT NOT NULL,
    alternative_compliance_events TEXT NOT NULL DEFAULT '',
    capacity_command_authority INTEGER NOT NULL,
    capacity_sole_manipulator INTEGER NOT NULL,
    capacity_sole_occupant INTEGER NOT NULL,
    capacity_multi_pilot_operation INTEGER NOT NULL,
    capacity_additional_crew_required_by_rule INTEGER NOT NULL,
    capacity_acting_as_instructor INTEGER NOT NULL,
    capacity_acting_as_examiner INTEGER NOT NULL,
    capacity_picus_claimed INTEGER NOT NULL,
    capacity_pic_intervention_not_required INTEGER NOT NULL,
    capacity_manipulation_time_minutes INTEGER NULL,
    capacity_solo_endorsement_held INTEGER NULL,
    capacity_endorsing_instructor_name TEXT NULL,
    capacity_instructor_capacity TEXT NULL,
    capacity_instructor_influenced_flight INTEGER NULL,
    capacity_instructor_name TEXT NULL,
    capacity_instructor_credential_number TEXT NULL,
    capacity_instructor_credential_expiry TEXT NULL,
    capacity_other_pilot_role TEXT NULL,
    capacity_countersignature_status TEXT NULL,
    capacity_countersignature_signatory_name TEXT NULL,
    capacity_countersignature_signatory_credential_number TEXT NULL,
    capacity_countersignature_signatory_credential_expiry TEXT NULL,
    capacity_countersignature_signed_at INTEGER NULL,
    committed_at INTEGER NULL,
    tombstoned_at INTEGER NULL,
    PRIMARY KEY (id)
  )
''';

/// The `aircraft` table's shape from v1 through v6 -- unchanged until #61
/// (v7) adds `archived`. Column names mirror
/// `lib/data/tables/aircraft_tables.dart`'s drift-generated snake_case.
const String _createAircraftTableV1ThroughV6 = '''
  CREATE TABLE aircraft (
    id TEXT NOT NULL,
    registration TEXT NOT NULL UNIQUE,
    manufacturer TEXT NOT NULL,
    model TEXT NOT NULL,
    icao_type_designator TEXT NULL,
    category TEXT NOT NULL,
    engine_type TEXT NOT NULL,
    engine_count INTEGER NOT NULL,
    operating_surface TEXT NOT NULL,
    requires_multi_crew INTEGER NOT NULL,
    type_rating_designator TEXT NULL,
    PRIMARY KEY (id)
  )
''';

const _createFlightRevisionsTable = '''
  CREATE TABLE flight_revisions (
    id TEXT NOT NULL,
    flight_id TEXT NOT NULL REFERENCES flights (id),
    recorded_at INTEGER NOT NULL,
    kind TEXT NOT NULL,
    reason TEXT NULL,
    changed_fields TEXT NOT NULL,
    PRIMARY KEY (id)
  )
''';

const _createExportRecordsTableV8 = '''
  CREATE TABLE export_records (
    id TEXT NOT NULL,
    format TEXT NOT NULL,
    range_from TEXT NOT NULL,
    range_to TEXT NOT NULL,
    exported_at INTEGER NOT NULL,
    PRIMARY KEY (id)
  )
''';

/// Creates a v1-shaped database file directly with sqlite3, seeded with one
/// aircraft row — the only way to get a real "v1 database" to migrate from,
/// since `AircraftsTable` only ever represents the *current* schema. Column
/// order and names mirror `lib/data/tables/aircraft_tables.dart` exactly.
/// `flights` is created empty (no row) — enough for #121's `addColumn` step
/// to have a table to alter; the other five v1 tables aren't needed to
/// prove #51's migration step behaves, and hand-duplicating their DDL here
/// would just be more surface area to drift out of sync with the real
/// tables for no extra coverage.
void _seedV1Database(String path) {
  final db = sqlite3.sqlite3.open(path);
  try {
    db.execute(_createAircraftTableV1ThroughV6);
    db.execute(
      'INSERT INTO aircraft (id, registration, manufacturer, model, '
      'category, engine_type, engine_count, operating_surface, '
      'requires_multi_crew) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)',
      [
        'aircraft-1',
        'G-ABCD',
        'Cessna',
        '152',
        'aeroplane',
        'piston',
        1,
        'land',
        0,
      ],
    );
    db.execute(_createFlightsTableV1ThroughV3);
    db.execute(_createFlightApproachesTableV1ThroughV12);
    db.execute(_createFlightRevisionsTable);
    db.execute('PRAGMA user_version = 1');
  } finally {
    db.close();
  }
}

/// As [_seedV1Database], but already at v2 (the `pilot_profile` and
/// `medical_certificates` tables from #51 already exist and have a row),
/// to exercise the migration path a pilot who upgrades straight from v2 —
/// not from the very first v1 release — actually takes: the `from < 2`
/// block must be skipped and only `from < 3` must run.
void _seedV2Database(String path) {
  final db = sqlite3.sqlite3.open(path);
  try {
    db.execute('''
      CREATE TABLE pilot_profile (
        id TEXT NOT NULL,
        date_of_birth TEXT NOT NULL,
        PRIMARY KEY (id)
      )
    ''');
    db.execute('INSERT INTO pilot_profile (id, date_of_birth) VALUES (?, ?)', [
      'singleton',
      '1990-01-01',
    ]);
    // #121's `from < 4` step alters `flights` regardless of which earlier
    // version this database started at, so every seed at v3 or below needs
    // the table present, empty or not. Likewise #61's `from < 7` step
    // alters `aircraft`, which every real v1+ database has always had
    // (unlike `flights`, `aircraft` isn't touched by #121, but #61 is a
    // later addColumn that applies regardless of starting version).
    db.execute(_createFlightsTableV1ThroughV3);
    db.execute(_createAircraftTableV1ThroughV6);
    db.execute(_createMedicalCertificatesTableV2ThroughV11);
    db.execute(_createFlightApproachesTableV1ThroughV12);
    db.execute(_createFlightRevisionsTable);
    db.execute('PRAGMA user_version = 2');
  } finally {
    db.close();
  }
}

/// As [_seedV2Database], but at v3, with a `flights` row already on
/// disk — to prove #121's `addColumn` step preserves existing flight data
/// and backfills the new column's default rather than, say, requiring every
/// row to be rewritten by the app first. `held_*` is omitted for the same
/// reason [_seedV1Database] omits the other v1 tables: irrelevant to the one
/// step under test here, and the `from < 3` migration block never runs for a
/// database already at v3, so its absence doesn't trip anything.
///
/// `pilot_profile` **is** included, at its pre-v5 shape (no
/// `primary_jurisdiction_id`) — a real v3 database always has this table
/// from its earlier v1->v2 upgrade, and the later `from < 5` step in
/// `database.dart` alters it, so a seed that omitted it would fail that
/// step with "no such table" rather than exercising it honestly.
void _seedV3Database(String path) {
  final db = sqlite3.sqlite3.open(path);
  try {
    db.execute('''
      CREATE TABLE pilot_profile (
        id TEXT NOT NULL,
        date_of_birth TEXT NOT NULL,
        PRIMARY KEY (id)
      )
    ''');
    db.execute('INSERT INTO pilot_profile (id, date_of_birth) VALUES (?, ?)', [
      'singleton',
      '1990-01-01',
    ]);
    db.execute(_createAircraftTableV1ThroughV6);
    db.execute(
      'INSERT INTO aircraft (id, registration, manufacturer, model, '
      'category, engine_type, engine_count, operating_surface, '
      'requires_multi_crew) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)',
      [
        'aircraft-1',
        'G-ABCD',
        'Cessna',
        '152',
        'aeroplane',
        'piston',
        1,
        'land',
        0,
      ],
    );
    db.execute(_createFlightsTableV1ThroughV3);
    db.execute(
      'INSERT INTO flights (id, aircraft_id, pre_planned_navigation, '
      'off_blocks, on_blocks, carrying_passengers, takeoffs_day_full_stop, '
      'takeoffs_day_touch_and_go, takeoffs_night_full_stop, '
      'takeoffs_night_touch_and_go, landings_day_full_stop, '
      'landings_day_touch_and_go, landings_night_full_stop, '
      'landings_night_touch_and_go, ifr_flight_plan_filed, '
      'actual_instrument_minutes, simulated_instrument_minutes, '
      'holding_procedures_count, tracking_performed, remarks, '
      'capacity_command_authority, capacity_sole_manipulator, '
      'capacity_sole_occupant, capacity_multi_pilot_operation, '
      'capacity_additional_crew_required_by_rule, '
      'capacity_acting_as_instructor, capacity_acting_as_examiner, '
      'capacity_picus_claimed, capacity_pic_intervention_not_required) '
      'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, '
      '?, ?, ?, ?, ?, ?, ?, ?)',
      [
        'flight-1',
        'aircraft-1',
        0,
        1000,
        2000,
        0,
        1,
        0,
        0,
        0,
        1,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        'a pre-existing flight',
        1,
        1,
        1,
        0,
        0,
        0,
        0,
        0,
        0,
      ],
    );
    db.execute(_createMedicalCertificatesTableV2ThroughV11);
    db.execute(_createHeldRatingsTableV3);
    db.execute(_createFlightApproachesTableV1ThroughV12);
    db.execute(_createFlightRevisionsTable);
    db.execute('PRAGMA user_version = 3');
  } finally {
    db.close();
  }
}

/// As [_seedV3Database], but at v5 with `primary_jurisdiction_id` already
/// present (from the earlier v4->v5 step) — isolates the v5->v6 step under
/// test here, the same way [_seedV3Database] isolates v3->v4. Proves the new
/// step adds `home_base_icao` and backfills it to null rather than guessing a
/// value, and leaves the pre-existing `primary_jurisdiction_id` untouched.
/// Still carries `aircraft` (empty) and `flights` (empty) — #61's
/// `from < 7` step and #73's `from < 8` step each alter one of those
/// unconditionally, same reasoning as `_seedV2Database`'s.
void _seedV5Database(String path) {
  final db = sqlite3.sqlite3.open(path);
  try {
    db.execute('''
      CREATE TABLE pilot_profile (
        id TEXT NOT NULL,
        date_of_birth TEXT NOT NULL,
        primary_jurisdiction_id TEXT NOT NULL DEFAULT 'eu.easa.part-fcl',
        PRIMARY KEY (id)
      )
    ''');
    db.execute(
      'INSERT INTO pilot_profile (id, date_of_birth, primary_jurisdiction_id) '
      'VALUES (?, ?, ?)',
      ['singleton', '1990-01-01', 'us.faa.part61'],
    );
    db.execute(_createAircraftTableV1ThroughV6);
    db.execute(_createFlightsTableV4ThroughV6);
    db.execute(_createMedicalCertificatesTableV2ThroughV11);
    db.execute(_createHeldRatingsTableV3);
    db.execute(_createFlightApproachesTableV1ThroughV12);
    db.execute(_createFlightRevisionsTable);
    db.execute('PRAGMA user_version = 5');
  } finally {
    db.close();
  }
}

/// As [_seedV5Database], but at v6 with `home_base_icao` already present —
/// isolates the v6->v7 step under test here: #61's `archived` column on
/// `aircraft`, backfilled to `false` for a pre-existing registration. Still
/// carries `flights` (empty) for #73's `from < 8` step, same reasoning as
/// [_seedV5Database]'s.
void _seedV6Database(String path) {
  final db = sqlite3.sqlite3.open(path);
  try {
    db.execute('''
      CREATE TABLE pilot_profile (
        id TEXT NOT NULL,
        date_of_birth TEXT NOT NULL,
        primary_jurisdiction_id TEXT NOT NULL DEFAULT 'eu.easa.part-fcl',
        home_base_icao TEXT NULL,
        PRIMARY KEY (id)
      )
    ''');
    db.execute(
      'INSERT INTO pilot_profile (id, date_of_birth, primary_jurisdiction_id) '
      'VALUES (?, ?, ?)',
      ['singleton', '1990-01-01', 'eu.easa.part-fcl'],
    );
    db.execute(_createAircraftTableV1ThroughV6);
    db.execute(
      'INSERT INTO aircraft (id, registration, manufacturer, model, '
      'category, engine_type, engine_count, operating_surface, '
      'requires_multi_crew) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)',
      [
        'aircraft-1',
        'G-ABCD',
        'Cessna',
        '152',
        'aeroplane',
        'piston',
        1,
        'land',
        0,
      ],
    );
    db.execute(_createFlightsTableV4ThroughV6);
    db.execute(_createMedicalCertificatesTableV2ThroughV11);
    db.execute(_createHeldRatingsTableV3);
    db.execute(_createFlightApproachesTableV1ThroughV12);
    db.execute(_createFlightRevisionsTable);
    db.execute('PRAGMA user_version = 6');
  } finally {
    db.close();
  }
}

/// As [_seedV6Database]'s tables, but including `import_batch_id` on
/// `flights` (#73's v7->v8 step) and unchanged otherwise -- the real v9
/// shape, since no migration step between v8 and v9 touches either table
/// this test's own v9->v10 step alters. `import_batches`/`export_records`/
/// `csv_mapping_profiles` aren't created: nothing in the v9->v10 step
/// references them, and sqlite3.open here never turns foreign_keys on, so
/// the unresolved `REFERENCES` on `import_batch_id`/`sealed_by_export_id`
/// don't need a real target table to exist.
void _seedV9Database(String path) {
  final db = sqlite3.sqlite3.open(path);
  try {
    db.execute('''
      CREATE TABLE pilot_profile (
        id TEXT NOT NULL,
        date_of_birth TEXT NOT NULL,
        primary_jurisdiction_id TEXT NOT NULL DEFAULT 'eu.easa.part-fcl',
        home_base_icao TEXT NULL,
        PRIMARY KEY (id)
      )
    ''');
    db.execute(
      'INSERT INTO pilot_profile (id, date_of_birth, primary_jurisdiction_id) '
      'VALUES (?, ?, ?)',
      ['singleton', '1990-01-01', 'eu.easa.part-fcl'],
    );
    db.execute(_createAircraftTableV1ThroughV6);
    db.execute(
      'ALTER TABLE aircraft ADD COLUMN archived INTEGER NOT NULL DEFAULT 0',
    );
    db.execute('''
      CREATE TABLE flights (
        id TEXT NOT NULL,
        aircraft_id TEXT NOT NULL,
        pre_planned_navigation INTEGER NOT NULL,
        off_blocks INTEGER NOT NULL,
        on_blocks INTEGER NOT NULL,
        takeoff INTEGER NULL,
        landing INTEGER NULL,
        other_pilot_name TEXT NULL,
        other_pilot_credential_number TEXT NULL,
        carrying_passengers INTEGER NOT NULL,
        takeoffs_day_full_stop INTEGER NOT NULL,
        takeoffs_day_touch_and_go INTEGER NOT NULL,
        takeoffs_night_full_stop INTEGER NOT NULL,
        takeoffs_night_touch_and_go INTEGER NOT NULL,
        landings_day_full_stop INTEGER NOT NULL,
        landings_day_touch_and_go INTEGER NOT NULL,
        landings_night_full_stop INTEGER NOT NULL,
        landings_night_touch_and_go INTEGER NOT NULL,
        ifr_flight_plan_filed INTEGER NOT NULL,
        actual_instrument_minutes INTEGER NOT NULL,
        simulated_instrument_minutes INTEGER NOT NULL,
        holding_procedures_count INTEGER NOT NULL,
        tracking_performed INTEGER NOT NULL,
        series_group_id TEXT NULL,
        airworthiness_basis TEXT NULL,
        remarks TEXT NOT NULL,
        alternative_compliance_events TEXT NOT NULL DEFAULT '',
        capacity_command_authority INTEGER NOT NULL,
        capacity_sole_manipulator INTEGER NOT NULL,
        capacity_sole_occupant INTEGER NOT NULL,
        capacity_multi_pilot_operation INTEGER NOT NULL,
        capacity_additional_crew_required_by_rule INTEGER NOT NULL,
        capacity_acting_as_instructor INTEGER NOT NULL,
        capacity_acting_as_examiner INTEGER NOT NULL,
        capacity_picus_claimed INTEGER NOT NULL,
        capacity_pic_intervention_not_required INTEGER NOT NULL,
        capacity_manipulation_time_minutes INTEGER NULL,
        capacity_solo_endorsement_held INTEGER NULL,
        capacity_endorsing_instructor_name TEXT NULL,
        capacity_instructor_capacity TEXT NULL,
        capacity_instructor_influenced_flight INTEGER NULL,
        capacity_instructor_name TEXT NULL,
        capacity_instructor_credential_number TEXT NULL,
        capacity_instructor_credential_expiry TEXT NULL,
        capacity_other_pilot_role TEXT NULL,
        capacity_countersignature_status TEXT NULL,
        capacity_countersignature_signatory_name TEXT NULL,
        capacity_countersignature_signatory_credential_number TEXT NULL,
        capacity_countersignature_signatory_credential_expiry TEXT NULL,
        capacity_countersignature_signed_at INTEGER NULL,
        committed_at INTEGER NULL,
        tombstoned_at INTEGER NULL,
        import_batch_id TEXT NULL,
        PRIMARY KEY (id)
      )
    ''');
    db.execute(
      'INSERT INTO flights (id, aircraft_id, pre_planned_navigation, '
      'off_blocks, on_blocks, carrying_passengers, takeoffs_day_full_stop, '
      'takeoffs_day_touch_and_go, takeoffs_night_full_stop, '
      'takeoffs_night_touch_and_go, landings_day_full_stop, '
      'landings_day_touch_and_go, landings_night_full_stop, '
      'landings_night_touch_and_go, ifr_flight_plan_filed, '
      'actual_instrument_minutes, simulated_instrument_minutes, '
      'holding_procedures_count, tracking_performed, remarks, '
      'capacity_command_authority, capacity_sole_manipulator, '
      'capacity_sole_occupant, capacity_multi_pilot_operation, '
      'capacity_additional_crew_required_by_rule, '
      'capacity_acting_as_instructor, capacity_acting_as_examiner, '
      'capacity_picus_claimed, capacity_pic_intervention_not_required, '
      'committed_at) '
      'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, '
      '?, ?, ?, ?, ?, ?, ?, ?, ?)',
      [
        'flight-1',
        'aircraft-1',
        0,
        1000,
        2000,
        0,
        1,
        0,
        0,
        0,
        1,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        'a pre-existing committed flight',
        1,
        1,
        1,
        0,
        0,
        0,
        0,
        0,
        0,
        5000,
      ],
    );
    db.execute(_createMedicalCertificatesTableV2ThroughV11);
    db.execute(_createHeldRatingsTableV3);
    db.execute(
      'INSERT INTO medical_certificates '
      '(id, certificate_class, jurisdiction_id, issue_date) '
      'VALUES (?, ?, ?, ?)',
      ['medical-1', 'easaClass1', 'eu.easa.part-fcl', '2024-01-15'],
    );
    db.execute(_createFlightApproachesTableV1ThroughV12);
    db.execute(_createFlightRevisionsTable);
    db.execute(_createExportRecordsTableV8);
    db.execute(
      "INSERT INTO export_records VALUES ('export-1', 'AMC1 FCL.050', "
      "'1970-01-01', '1970-01-01', 6000)",
    );
    db.execute('PRAGMA user_version = 9');
  } finally {
    db.close();
  }
}

/// Undoes v27, for a test that makes an older database from today's schema.
/// [licences] is false for one that puts back an older licences table itself.
Future<void> _dropV27(AppDatabase db, {bool licences = true}) async {
  await db.customStatement(
    'ALTER TABLE aircraft DROP COLUMN usually_two_pilots',
  );
  for (final column in [
    'not_asked',
    'recorded_date',
    'recorded_total_minutes',
  ]) {
    await db.customStatement('ALTER TABLE flights DROP COLUMN $column');
  }
  if (!licences) return;
  await db.customStatement('ALTER TABLE licences DROP COLUMN held');
}

/// Undoes v26 and what came after it.
Future<void> _dropV26(AppDatabase db, {bool licences = true}) async {
  await _dropV27(db, licences: licences);
  await db.customStatement(
    'ALTER TABLE aircraft DROP COLUMN certificated_single_engine',
  );
}

/// Undoes v23 and what came after it, for a test that makes an older database from today's schema.
Future<void> _dropV23(AppDatabase db, {bool licences = true}) async {
  await _dropV26(db, licences: licences);
  for (final column in [
    'sailplane_tows',
    'banner_tows',
    'simulated_tows',
    'qualified_tow_pilot_aboard',
    'launch_method',
    'mountain_landings',
    'water_takeoffs',
    'water_landings',
  ]) {
    await db.customStatement('ALTER TABLE flights DROP COLUMN $column');
  }
  if (!licences) return;
  for (final column in ['issue_date', 'held_higher_licence']) {
    await db.customStatement('ALTER TABLE licences DROP COLUMN $column');
  }
}

void main() {
  late Directory tempDir;
  late File dbFile;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('database_migration_test');
    dbFile = File(p.join(tempDir.path, 'app.sqlite'));
  });

  tearDown(() => tempDir.delete(recursive: true));

  test(
    '#51: migrating a real v1 database to v2 preserves existing data and '
    'adds pilot_profile/medical_certificates, usable through their repositories',
    () async {
      _seedV1Database(dbFile.path);

      final db = await openWithBackup(dbFile, () async {
        final database = AppDatabase(NativeDatabase(dbFile));
        await database.customStatement('SELECT 1');
        return database;
      });
      addTearDown(db.close);

      final aircraftRows = await db.select(db.aircraftsTable).get();
      expect(aircraftRows, hasLength(1));
      expect(aircraftRows.single.registration, 'G-ABCD');

      final pilotProfiles = PilotProfileRepository(db);
      const profile = PilotProfile(dateOfBirth: CalendarDate(1990, 1, 1));
      await pilotProfiles.save(profile);
      expect(await pilotProfiles.find(), profile);

      final medicalCertificates = MedicalCertificateRepository(db);
      const certificate = MedicalCertificate(
        certificateClass: MedicalCertificateClass.easaClass2,
        jurisdictionId: 'eu.easa.part-fcl',
        issueDate: CalendarDate(2024, 1, 1),
      );
      final id = await medicalCertificates.upsert(certificate);
      expect(await medicalCertificates.find(id), certificate);
    },
  );

  test(
    '#52: migrating a real v2 database to v3 preserves existing pilot_profile '
    'data and adds held_ratings, without re-running the v1->v2 step',
    () async {
      _seedV2Database(dbFile.path);

      final db = await openWithBackup(dbFile, () async {
        final database = AppDatabase(NativeDatabase(dbFile));
        await database.customStatement('SELECT 1');
        return database;
      });
      addTearDown(db.close);

      final pilotProfiles = PilotProfileRepository(db);
      expect(
        await pilotProfiles.find(),
        const PilotProfile(dateOfBirth: CalendarDate(1990, 1, 1)),
      );

      final heldRatings = HeldRatingRepository(db);
      const rating = HeldRating(
        kind: HeldRatingKind.instrumentRating,
        designator: 'IR',
        jurisdictionId: 'eu.easa.part-fcl',
        issueDate: CalendarDate(2024, 1, 1),
        expiryDate: CalendarDate(2025, 1, 1),
      );
      final id = await heldRatings.upsert(rating);
      expect(await heldRatings.find(id), rating);
    },
  );

  test('#121: migrating a real v3 database to v4 preserves an existing flight '
      'and backfills alternativeComplianceEvents to empty', () async {
    _seedV3Database(dbFile.path);

    final db = await openWithBackup(dbFile, () async {
      final database = AppDatabase(NativeDatabase(dbFile));
      await database.customStatement('SELECT 1');
      return database;
    });
    addTearDown(db.close);

    final flightRows = await db.select(db.flightsTable).get();
    expect(flightRows, hasLength(1));
    expect(flightRows.single.id, 'flight-1');
    expect(flightRows.single.remarks, 'a pre-existing flight');
    expect(flightRows.single.alternativeComplianceEvents, isEmpty);
  });

  test('migrating a real v5 database to v6 preserves primaryJurisdictionId and '
      'backfills homeBaseIcao to null', () async {
    _seedV5Database(dbFile.path);

    final db = await openWithBackup(dbFile, () async {
      final database = AppDatabase(NativeDatabase(dbFile));
      await database.customStatement('SELECT 1');
      return database;
    });
    addTearDown(db.close);

    // v5's primary authority now lives in the licences table.
    expect(await LicenceRepository(db).findAll(), const [
      Licence(jurisdictionId: 'us.faa.part61'),
    ]);

    final pilotProfiles = PilotProfileRepository(db);
    expect(
      await pilotProfiles.find(),
      const PilotProfile(dateOfBirth: CalendarDate(1990, 1, 1)),
    );
  });

  group('v13 to v14 turns what was entered into licences', () {
    /// v13 is today's schema without the tables and columns added since.
    Future<AppDatabase> migrate(List<String> inserts) async {
      final current = AppDatabase(NativeDatabase(dbFile));
      await _dropV23(current, licences: false);
      await current.customStatement('DROP TABLE licences');
      await current.customStatement('DROP TABLE holder_addresses');
      await current.customStatement('DROP TABLE starting_total_figures');
      await current.customStatement('DROP TABLE starting_totals');
      await current.customStatement(
        'ALTER TABLE flights DROP COLUMN recorded_night_minutes',
      );
      await current.customStatement(
        'ALTER TABLE flights DROP COLUMN route_sectors',
      );
      await current.customStatement(
        'ALTER TABLE aircraft DROP COLUMN airworthiness_basis',
      );
      for (final sql in inserts) {
        await current.customStatement(sql);
      }
      await current.customStatement('PRAGMA user_version = 13');
      await current.close();

      final db = await openWithBackup(dbFile, () async {
        final database = AppDatabase(NativeDatabase(dbFile));
        await database.customStatement('SELECT 1');
        return database;
      });
      addTearDown(db.close);
      return db;
    }

    String profile(String primary, {String number = 'NULL'}) =>
        'INSERT INTO pilot_profile (id, date_of_birth, '
        'primary_jurisdiction_id, holder_name, primary_licence_number) '
        "VALUES ('singleton', '1990-01-01', '$primary', 'A Pilot', $number)";
    String rating(String id, String authority) =>
        'INSERT INTO held_ratings (id, kind, designator, jurisdiction_id, '
        "issue_date) VALUES ('$id', 'classRating', 'X', '$authority', "
        "'2024-01-01')";
    String medical(String authority) =>
        'INSERT INTO medical_certificates (id, certificate_class, '
        "jurisdiction_id, issue_date) VALUES ('m', 'faaThirdClass', "
        "'$authority', '2024-01-01')";

    test('the primary authority keeps its number and stays first', () async {
      final db = await migrate([
        profile('us.faa.part61', number: "'1234567'"),
        rating('r1', 'eu.easa.part-fcl'),
        rating('r2', 'us.faa.part61'),
      ]);
      expect(await LicenceRepository(db).findAll(), const [
        Licence(jurisdictionId: 'us.faa.part61', number: '1234567'),
        Licence(jurisdictionId: 'eu.easa.part-fcl'),
      ]);
      expect(
        await PilotProfileRepository(db).find(),
        const PilotProfile(
          dateOfBirth: CalendarDate(1990, 1, 1),
          holderName: 'A Pilot',
        ),
      );
      expect(await HeldRatingRepository(db).findAll(), hasLength(2));
    });

    test('a primary authority with nothing under it still counts, and so does '
        'a medical on its own', () async {
      final db = await migrate([
        profile('eu.easa.part-fcl', number: "'DE.FCL.12345'"),
        medical('us.faa.part61'),
      ]);
      expect(await LicenceRepository(db).findAll(), const [
        Licence(jurisdictionId: 'eu.easa.part-fcl', number: 'DE.FCL.12345'),
        Licence(jurisdictionId: 'us.faa.part61'),
      ]);
    });

    test('ratings entered without a profile are kept', () async {
      final db = await migrate([rating('r1', 'us.faa.part61')]);
      expect(await LicenceRepository(db).findAll(), const [
        Licence(jurisdictionId: 'us.faa.part61'),
      ]);
    });

    test(
      'an empty logbook gets no licence, address or starting totals',
      () async {
        final db = await migrate([]);
        expect(await StartingTotalsRepository(db).history(), isEmpty);
        expect(await HolderAddressRepository(db).findAllWithIds(), isEmpty);
        expect(await LicenceRepository(db).findAll(), isEmpty);
      },
    );
  });

  test('v16 to v20 adds the type of licence, left unanswered, the night time '
      'column of v17, and simulator sessions', () async {
    final current = AppDatabase(NativeDatabase(dbFile));
    const paper = StartingTotals(
      upTo: CalendarDate(2025, 1, 1),
      totalTime: FlightDuration(6000),
    );
    await StartingTotalsRepository(current).save(paper);
    await current.customStatement(
      'ALTER TABLE starting_totals DROP COLUMN simulator_minutes',
    );
    await current.customStatement('DROP TABLE simulators');
    await current.customStatement('DROP TABLE simulator_session_revisions');
    await current.customStatement('DROP TABLE simulator_sessions');
    await LicenceRepository(current).save(
      const Licence(jurisdictionId: 'eu.easa.part-fcl', number: 'IT.FCL.1'),
    );
    await _dropV23(current);
    await current.customStatement('ALTER TABLE licences DROP COLUMN level');
    await current.customStatement(
      'ALTER TABLE flights DROP COLUMN recorded_night_minutes',
    );
    await current.customStatement(
      'ALTER TABLE flights DROP COLUMN route_sectors',
    );
    await current.customStatement(
      'ALTER TABLE aircraft DROP COLUMN airworthiness_basis',
    );
    await current.customStatement('PRAGMA user_version = 16');
    await current.close();

    final db = await openWithBackup(dbFile, () async {
      final database = AppDatabase(NativeDatabase(dbFile));
      await database.customStatement('SELECT 1');
      return database;
    });
    addTearDown(db.close);
    const migrated = Licence(
      jurisdictionId: 'eu.easa.part-fcl',
      number: 'IT.FCL.1',
    );
    expect(await LicenceRepository(db).findAll(), const [migrated]);
    // Throws if the v17 step was skipped.
    await db.customSelect('SELECT recorded_night_minutes FROM flights').get();

    // Nobody was asked for the simulator time on paper.
    final totals = await StartingTotalsRepository(db).history();
    expect(totals.single.totals, paper);
    final sessions = DriftSimulatorSessionRepository(db);
    final id = await sessions.create(plainSession);
    expect((await sessions.find(id))!.session, plainSession);

    final answered = migrated.copyWith(level: LicenceLevel.ppl);
    await LicenceRepository(db).save(answered);
    expect(await LicenceRepository(db).findAll(), [answered]);
  });

  test(
    'v21 to v22 saves each simulator already used, as it last was',
    () async {
      final current = AppDatabase(NativeDatabase(dbFile));
      final before = DriftSimulatorSessionRepository(current);
      final moved = genericTrainer.copyWith(location: 'Milan');
      await before.create(
        plainSession.copyWith(
          date: const CalendarDate(2026, 4, 1),
          device: moved,
        ),
      );
      final older = await before.create(plainSession);
      await before.create(fullSession);
      await _dropV23(current);
      await current.customStatement('DROP TABLE simulators');
      await current.customStatement('PRAGMA user_version = 21');
      await current.close();

      final db = AppDatabase(NativeDatabase(dbFile));
      addTearDown(db.close);
      final sessions = DriftSimulatorSessionRepository(db);
      final saved = await SimulatorRepository(db, sessions).watchAll().first;
      expect([for (final s in saved) s.device], [moved, fullSession.device]);
      expect((await sessions.find(older))!.session, plainSession);
    },
  );

  test('v22 to v23 keeps the licences, and can then save a LAPL', () async {
    final current = AppDatabase(NativeDatabase(dbFile));
    const ppl = Licence(
      jurisdictionId: 'eu.easa.part-fcl',
      number: 'IT.FCL.1',
      level: LicenceLevel.ppl,
    );
    await LicenceRepository(current).save(ppl);
    await _dropV23(current);
    await current.customStatement('PRAGMA user_version = 22');
    await current.close();

    final db = AppDatabase(NativeDatabase(dbFile));
    addTearDown(db.close);
    expect(await LicenceRepository(db).findAll(), const [ppl]);
    final lapl = ppl.copyWith(
      level: LicenceLevel.lapl,
      issueDate: const CalendarDate(2026, 1, 2),
      heldHigherLicence: false,
    );
    await LicenceRepository(db).save(lapl);
    expect(await LicenceRepository(db).findAll(), [lapl]);
  });

  test('v23 to v24 adds the pilot\'s own goals and keeps the rest', () async {
    final current = AppDatabase(NativeDatabase(dbFile));
    const ppl = Licence(
      jurisdictionId: 'eu.easa.part-fcl',
      level: LicenceLevel.ppl,
    );
    await LicenceRepository(current).save(ppl);
    await current.customStatement('DROP TABLE custom_goals');
    await _dropV26(current);
    await current.customStatement('PRAGMA user_version = 23');
    await current.close();

    final db = AppDatabase(NativeDatabase(dbFile));
    addTearDown(db.close);
    expect(await LicenceRepository(db).findAll(), const [ppl]);
    const goal = CustomGoal(title: 'Hours', measure: 'total', target: 6000);
    await CustomGoalRepository(db).save(goal);
    final saved = await CustomGoalRepository(db).watchAll().first;
    expect(saved.single.goal, goal);
  });

  test('v25 to v26 keeps the aircraft, and does not guess how one is '
      'certificated', () async {
    final current = AppDatabase(NativeDatabase(dbFile));
    await AircraftRepository(current).upsert(testAircraft);
    await _dropV26(current);
    await current.customStatement('PRAGMA user_version = 25');
    await current.close();

    final db = AppDatabase(NativeDatabase(dbFile));
    addTearDown(db.close);
    final repository = AircraftRepository(db);
    final kept = (await repository.watchAll().first).single;
    expect(kept.aircraft, testAircraft);

    final hybrid = testAircraft.copyWith(
      engineType: EngineType.hybrid,
      certificatedSingleEngine: true,
    );
    await repository.upsert(hybrid, id: kept.id);
    expect((await repository.watchAll().first).single.aircraft, hybrid);
  });

  test('v26 to v27 keeps the licences as held, aircraft as flown by one '
      'pilot, and a corrected flight with its history', () async {
    final current = AppDatabase(NativeDatabase(dbFile));
    final aircraftId = await AircraftRepository(current).upsert(testAircraft);
    final flights = DriftFlightRepository(current);
    final exported = logbook.flight().flight.copyWith(
      aircraftRegistration: testAircraft.registration,
    );
    final corrected = exported.copyWith(remarks: 'Corrected');
    final id = await flights.createDraft(exported, aircraftId: aircraftId);
    await exportFlight(current, id);
    await flights.updateCommitted(id, corrected);
    await current.customStatement(
      "INSERT INTO licences (jurisdiction_id, position) "
      "VALUES ('eu.easa.part-fcl', 0)",
    );
    await _dropV27(current);
    await current.customStatement('PRAGMA user_version = 26');
    await current.close();

    final db = AppDatabase(NativeDatabase(dbFile));
    addTearDown(db.close);
    expect((await db.select(db.licencesTable).get()).single.held, isTrue);
    final history = await DriftFlightReadRepository(db).revisionHistory(id);
    expect(
      (history!.entries.first.before, history.entries.first.after),
      (exported, corrected),
    );
    final repository = AircraftRepository(db);
    final kept = (await repository.watchAll().first).single;
    expect(kept.aircraft, testAircraft);

    final twoPilots = testAircraft.copyWith(usuallyTwoPilots: true);
    await repository.upsert(twoPilots, id: kept.id);
    expect((await repository.watchAll().first).single.aircraft, twoPilots);
  });

  test('#61: migrating a real v6 database to v7 preserves an existing aircraft '
      'and backfills archived to false', () async {
    _seedV6Database(dbFile.path);

    final db = await openWithBackup(dbFile, () async {
      final database = AppDatabase(NativeDatabase(dbFile));
      await database.customStatement('SELECT 1');
      return database;
    });
    addTearDown(db.close);

    final aircraftRows = await db.select(db.aircraftsTable).get();
    expect(aircraftRows, hasLength(1));
    expect(aircraftRows.single.registration, 'G-ABCD');
    expect(aircraftRows.single.archived, isFalse);
    // v21's: a question nobody was asked about the aircraft.
    expect(aircraftRows.single.airworthinessBasis, isNull);
  });

  test('#83: migrating a real v9 database to v10 preserves an existing '
      'committed flight and backfills sealedByExportId/holderName/'
      'primaryLicenceNumber to null', () async {
    _seedV9Database(dbFile.path);

    final db = await openWithBackup(dbFile, () async {
      final database = AppDatabase(NativeDatabase(dbFile));
      await database.customStatement('SELECT 1');
      return database;
    });
    addTearDown(db.close);

    final flightRows = await db.select(db.flightsTable).get();
    expect(flightRows, hasLength(1));
    expect(flightRows.single.id, 'flight-1');
    expect(flightRows.single.committedAt, 5000);
    expect(flightRows.single.sealedByExportId, isNull);

    // v11's own step runs on the same upgrade.
    expect(await db.select(db.incompleteFlightsTable).get(), isEmpty);

    // So does v12's, which asks for facts nobody recorded at the time.
    expect(flightRows.single.ifrTimeMinutes, isNull);
    expect(flightRows.single.assessmentResult, isNull);
    expect(flightRows.single.assessedRating, isNull);
    expect(flightRows.single.capacityExaminerInPilotSeat, isNull);
    expect(flightRows.single.capacityStudentPilot, isNull);

    // And v13's: nobody said which of the old landings were full stops.
    expect(flightRows.single.landingTypesRecorded, isFalse);
    expect(flightRows.single.nightCurrencyLandings, isNull);
    expect(flightRows.single.ownPowerMovement, isNull);
    expect(flightRows.single.overflownPoints, '[]');
    expect(flightRows.single.capacityRatedForAircraft, isNull);

    // And v17's: the form used to discard a typed night time.
    expect(flightRows.single.recordedNightMinutes, isNull);

    // And v23's: nobody was asked about water, tows or mountain landings.
    expect(flightRows.single.waterLandings, isNull);
    expect(flightRows.single.sailplaneTows, isNull);
    expect(flightRows.single.mountainLandings, isNull);

    // And v19's: nobody said how long the cruise was.
    expect(flightRows.single.routeSectors, isNull);

    // And v25's: an upgrade never turns syncing on.
    expect(await db.select(db.syncBaseTable).get(), isEmpty);
    expect(await db.select(db.syncStateTable).get(), isEmpty);

    final pilotProfiles = PilotProfileRepository(db);
    final profile = await pilotProfiles.find();
    expect(profile?.holderName, isNull);

    // And v14's: the authority on the profile becomes a licence, with no
    // number, since none was ever entered.
    expect(await LicenceRepository(db).findAll(), const [
      Licence(jurisdictionId: 'eu.easa.part-fcl'),
    ]);

    expect(
      await MedicalCertificateRepository(db).find('medical-1'),
      const MedicalCertificate(
        certificateClass: MedicalCertificateClass.easaClass1,
        jurisdictionId: 'eu.easa.part-fcl',
        issueDate: CalendarDate(2024, 1, 15),
      ),
    );
  });
}
