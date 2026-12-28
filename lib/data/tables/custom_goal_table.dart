import 'package:drift/drift.dart';

/// Mirrors `CustomGoal` (#86): the pilot's own reference data, edited and
/// deleted freely. No record is ever asserted from it.
@DataClassName('CustomGoalRow')
class CustomGoalsTable extends Table {
  @override
  String get tableName => 'custom_goals';

  TextColumn get id => text()();
  TextColumn get title => text()();
  TextColumn get measure => text()();
  TextColumn get jurisdictionId => text().nullable()();
  IntColumn get target => integer()();
  TextColumn get aircraftType => text().nullable()();
  TextColumn get fromDate => text().nullable()();
  TextColumn get byDate => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}
