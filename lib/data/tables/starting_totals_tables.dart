import 'package:drift/drift.dart';

/// Mirrors `StartingTotals` (#81). Append-only: these figures are asserted to
/// an authority on every exported page, so a correction adds a row and the
/// earlier ones stay. The newest row is the one in force.
@DataClassName('StartingTotalsRow')
class StartingTotalsTable extends Table {
  @override
  String get tableName => 'starting_totals';

  TextColumn get id => text()();
  IntColumn get savedAt => integer()();

  /// Null, as is every figure, on the row that records their removal.
  TextColumn get upToDate => text().nullable()();
  TextColumn get source => text().nullable()();
  IntColumn get totalMinutes => integer().nullable()();
  IntColumn get soloMinutes => integer().nullable()();
  IntColumn get landingsDay => integer().nullable()();
  IntColumn get landingsNight => integer().nullable()();
  IntColumn get approaches => integer().nullable()();
  IntColumn get simulatorMinutes => integer().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// One figure that only means something under one authority.
@DataClassName('StartingTotalFigureRow')
class StartingTotalFiguresTable extends Table {
  @override
  String get tableName => 'starting_total_figures';

  TextColumn get startingTotalsId => text().references(
    StartingTotalsTable,
    #id,
    onDelete: KeyAction.cascade,
  )();
  TextColumn get jurisdictionId => text()();
  TextColumn get quantity => text()();
  IntColumn get minutes => integer()();

  @override
  Set<Column> get primaryKey => {startingTotalsId, jurisdictionId, quantity};
}
