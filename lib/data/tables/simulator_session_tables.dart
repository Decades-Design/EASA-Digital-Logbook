import 'package:drift/drift.dart';

import 'export_record_table.dart';

/// The simulators the pilot uses, for a new session to choose from. Reference
/// data like `aircraft`, except that a session keeps its own copy of the
/// device: a requalification must not change what an earlier one was flown in.
@DataClassName('SimulatorRow')
class SimulatorsTable extends Table {
  @override
  String get tableName => 'simulators';

  TextColumn get id => text()();

  /// As the `device` part of [SimulatorSessionsTable.session].
  TextColumn get device => text()();
  BoolColumn get archived => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

/// Simulator sessions, current state only. Apart from `flights` so that no
/// query for flight time can pick one up.
///
/// The session is one JSON document, as in `incomplete_flights`: nothing
/// queries inside it, and a revision can then keep the whole earlier version.
@DataClassName('SimulatorSessionRow')
class SimulatorSessionsTable extends Table {
  @override
  String get tableName => 'simulator_sessions';

  TextColumn get id => text()();
  TextColumn get session => text()();
  IntColumn get committedAt => integer().nullable()();
  IntColumn get tombstonedAt => integer().nullable()();

  /// As `flights.sealed_by_export_id`.
  TextColumn get sealedByExportId =>
      text().nullable().references(ExportRecordsTable, #id)();

  @override
  Set<Column> get primaryKey => {id};
}

/// One row per change to a committed session. Append-only.
@DataClassName('SimulatorSessionRevisionRow')
class SimulatorSessionRevisionsTable extends Table {
  @override
  String get tableName => 'simulator_session_revisions';

  TextColumn get id => text()();
  TextColumn get sessionId => text().references(SimulatorSessionsTable, #id)();
  IntColumn get recordedAt => integer()();
  TextColumn get kind => text()();
  TextColumn get reason => text().nullable()();

  /// The session as it was before the change.
  TextColumn get before => text()();

  @override
  Set<Column> get primaryKey => {id};
}
