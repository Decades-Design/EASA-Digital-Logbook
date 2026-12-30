import 'package:drift/drift.dart';

import '../database.dart';

/// What happens when the same record changed on two devices.
enum ClashRule { ask, newestWins }

/// Rows of another table that belong to a record and travel inside it.
class SyncChildren {
  const SyncChildren(
    this.table, {
    required this.parent,
    required this.orderBy,
    this.generatedId = false,
  });

  final TableInfo<Table, Object?> table;

  /// The column with the record's id.
  final String parent;
  final String orderBy;

  /// Whether `id` is made anew each time the rows are written, so that it says
  /// nothing about whether they changed.
  final bool generatedId;
}

/// A column with the id of another record.
class SyncReference {
  const SyncReference(this.column, this.target);

  final String column;
  final String target;
}

/// How the rows of one table are synced.
class SyncKind {
  const SyncKind(
    this.table, {
    this.id = 'id',
    this.clash = ClashRule.ask,
    this.children = const [],
    this.references = const [],
    this.notSynced = const {},
    this.matchIdentical = false,
  });

  final TableInfo<Table, Object?> table;
  final String id;
  final ClashRule clash;
  final List<SyncChildren> children;
  final List<SyncReference> references;

  /// Columns left out, with the value a new row gets.
  final Map<String, Object> notSynced;

  /// Whether two devices that each entered the very same thing mean one
  /// record. Not for what other records refer to.
  final bool matchIdentical;

  String get name => table.actualTableName;
}

/// The order of the licences, as one record: `{"order": [authority, …]}`.
/// A position per licence would let two devices both have a first one.
const licenceOrderKind = 'licence_order';

/// Every table's rule, each after the ones it refers to.
/// `test/data/sync/sync_kinds_test.dart` fails if a table or column has none.
List<SyncKind> syncKindsOf(AppDatabase db) => [
  SyncKind(
    db.licencesTable,
    id: 'jurisdiction_id',
    // See [licenceOrderKind]. A new licence goes last until then.
    notSynced: const {'position': 1 << 20},
  ),
  SyncKind(
    db.pilotProfileTable,
    // No longer read: the licences took their place.
    notSynced: const {'primary_jurisdiction_id': 'eu.easa.part-fcl'},
  ),
  SyncKind(db.holderAddressesTable, matchIdentical: true),
  SyncKind(
    db.medicalCertificatesTable,
    references: const [SyncReference('jurisdiction_id', 'licences')],
    matchIdentical: true,
  ),
  SyncKind(
    db.heldAircraftQualificationsTable,
    references: const [SyncReference('jurisdiction_id', 'licences')],
    matchIdentical: true,
  ),
  SyncKind(
    db.heldRatingsTable,
    references: const [SyncReference('jurisdiction_id', 'licences')],
    matchIdentical: true,
  ),
  SyncKind(db.customAerodromesTable, matchIdentical: true),
  SyncKind(
    db.aircraftsTable,
    children: [
      SyncChildren(
        db.aircraftQualificationJurisdictionsTable,
        parent: 'aircraft_id',
        orderBy: 'jurisdiction_id',
      ),
      SyncChildren(
        db.aircraftRequiredQualificationsTable,
        parent: 'aircraft_id',
        orderBy: 'jurisdiction_id, qualification',
      ),
    ],
  ),
  SyncKind(db.simulatorsTable, matchIdentical: true),
  SyncKind(db.importBatchesTable, clash: ClashRule.newestWins),
  SyncKind(db.exportRecordsTable, clash: ClashRule.newestWins),
  SyncKind(
    db.incompleteFlightsTable,
    references: const [SyncReference('import_batch_id', 'import_batches')],
    matchIdentical: true,
  ),
  SyncKind(
    db.startingTotalsTable,
    children: [
      SyncChildren(
        db.startingTotalFiguresTable,
        parent: 'starting_totals_id',
        orderBy: 'jurisdiction_id, quantity',
      ),
    ],
    matchIdentical: true,
  ),
  SyncKind(
    db.csvMappingProfilesTable,
    clash: ClashRule.newestWins,
    matchIdentical: true,
  ),
  SyncKind(
    db.customGoalsTable,
    clash: ClashRule.newestWins,
    matchIdentical: true,
  ),
  SyncKind(
    db.simulatorSessionsTable,
    children: [
      SyncChildren(
        db.simulatorSessionRevisionsTable,
        parent: 'session_id',
        orderBy: 'rowid',
      ),
    ],
    references: const [SyncReference('sealed_by_export_id', 'export_records')],
    matchIdentical: true,
  ),
  SyncKind(
    db.flightsTable,
    children: [
      SyncChildren(
        db.flightRouteLegsTable,
        parent: 'flight_id',
        orderBy: 'sequence',
        generatedId: true,
      ),
      SyncChildren(
        db.flightApproachesTable,
        parent: 'flight_id',
        orderBy: 'rowid',
        generatedId: true,
      ),
      SyncChildren(
        db.flightRevisionsTable,
        parent: 'flight_id',
        orderBy: 'recorded_at',
      ),
    ],
    references: const [
      SyncReference('aircraft_id', 'aircraft'),
      SyncReference('sealed_by_export_id', 'export_records'),
      SyncReference('import_batch_id', 'import_batches'),
    ],
    matchIdentical: true,
  ),
];
