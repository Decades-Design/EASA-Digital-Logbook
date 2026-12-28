import 'package:drift/native.dart';
import 'package:easa_digital_log/data/database.dart';
import 'package:easa_digital_log/data/repositories/custom_goal_repository.dart';
import 'package:easa_digital_log/domain/experience/custom_goal.dart';
import 'package:easa_digital_log/domain/model/calendar_date.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late CustomGoalRepository goals;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    goals = CustomGoalRepository(db);
  });
  tearDown(() => db.close());

  const full = CustomGoal(
    title: 'Insurance',
    measure: 'pic',
    jurisdictionId: 'eu.easa.part-fcl',
    target: 6000,
    aircraftType: 'DA42',
    from: CalendarDate(2026, 1, 1),
    by: CalendarDate(2027, 1, 1),
  );

  test('keeps every field', () async {
    await goals.save(full);
    expect((await goals.watchAll().first).single.goal, full);
  });

  test('an edit can clear what is optional', () async {
    await goals.save(full);
    final id = (await goals.watchAll().first).single.id;
    const plain = CustomGoal(title: 'Total', measure: 'total', target: 60);
    await goals.save(plain, id: id);
    expect(await goals.watchAll().first, [(id: id, goal: plain)]);
  });

  test('deletes only the one asked for', () async {
    await goals.save(full);
    await goals.save(full.copyWith(title: 'Other'));
    final all = await goals.watchAll().first;
    await goals.delete(all.first.id);
    expect(await goals.watchAll().first, [all.last]);
  });
}
