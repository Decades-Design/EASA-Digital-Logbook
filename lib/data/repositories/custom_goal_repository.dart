import 'package:drift/drift.dart';

import '../../domain/experience/custom_goal.dart';
import '../../domain/model/calendar_date.dart';
import '../database.dart';
import '../ulid.dart';

typedef CustomGoalRecord = ({String id, CustomGoal goal});

class CustomGoalRepository {
  CustomGoalRepository(this._db);

  final AppDatabase _db;

  /// Oldest first: an id starts with the time it was made.
  Stream<List<CustomGoalRecord>> watchAll() =>
      (_db.select(
        _db.customGoalsTable,
      )..orderBy([(t) => OrderingTerm.asc(t.id)])).watch().map(
        (rows) => [for (final row in rows) (id: row.id, goal: _fromRow(row))],
      );

  static CustomGoal _fromRow(CustomGoalRow row) => CustomGoal(
    title: row.title,
    measure: row.measure,
    jurisdictionId: row.jurisdictionId,
    target: row.target,
    aircraftType: row.aircraftType,
    from: row.fromDate == null ? null : CalendarDate.parse(row.fromDate!),
    by: row.byDate == null ? null : CalendarDate.parse(row.byDate!),
  );

  /// Adds [goal], or replaces the one called [id].
  Future<void> save(CustomGoal goal, {String? id}) => _db
      .into(_db.customGoalsTable)
      .insertOnConflictUpdate(
        CustomGoalRow(
          id: id ?? generateUlid(),
          title: goal.title,
          measure: goal.measure,
          jurisdictionId: goal.jurisdictionId,
          target: goal.target,
          aircraftType: goal.aircraftType,
          fromDate: goal.from?.toString(),
          byDate: goal.by?.toString(),
          // Without this an edit cannot clear what is optional.
        ).toCompanion(false),
      );

  Future<void> delete(String id) =>
      (_db.delete(_db.customGoalsTable)..where((t) => t.id.equals(id))).go();
}
