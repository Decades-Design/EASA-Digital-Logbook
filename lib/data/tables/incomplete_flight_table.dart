import 'package:drift/drift.dart';

import 'import_batch_table.dart';

/// Imported entries still missing a fact every flight must have (see
/// `IncompleteFlight`). A waiting area, not part of the record: a row is
/// deleted in the same transaction that creates the completed draft.
///
/// The entry itself is one JSON document because nothing queries inside it,
/// and because `flights`' own NOT NULL columns are exactly what these rows
/// cannot satisfy.
@DataClassName('IncompleteFlightRow')
class IncompleteFlightsTable extends Table {
  @override
  String get tableName => 'incomplete_flights';

  TextColumn get id => text()();
  TextColumn get importBatchId =>
      text().nullable().references(ImportBatchesTable, #id)();
  TextColumn get entry => text()();

  @override
  Set<Column> get primaryKey => {id};
}
