import 'package:drift/native.dart';
import 'package:easa_digital_log/data/database.dart';
import 'package:easa_digital_log/data/repositories/starting_totals_repository.dart';
import 'package:easa_digital_log/domain/model/calendar_date.dart';
import 'package:easa_digital_log/domain/model/flight_duration.dart';
import 'package:easa_digital_log/domain/totals/starting_totals.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late StartingTotalsRepository starting;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    starting = StartingTotalsRepository(db);
  });

  tearDown(() => db.close());

  const first = StartingTotals(
    upTo: CalendarDate(2020, 6, 30),
    source: 'Paper logbooks 1 to 3',
    totalTime: FlightDuration(72030),
    solo: FlightDuration(600),
    landingsDay: 900,
    approaches: 0,
    byJurisdiction: {
      'eu.easa.part-fcl': {'crossCountry': FlightDuration(30000)},
      'us.faa.part61': {'crossCountry': FlightDuration(20000)},
    },
  );

  Future<List<StartingTotals?>> history() async => [
    for (final version in await starting.history()) version.totals,
  ];

  test('every figure comes back, each under its own authority, and one not '
      'entered is not zero', () async {
    await starting.save(first);
    expect(await history(), [first]);
    final stored = (await history()).single!;
    expect(stored.approaches, 0);
    expect(stored.landingsNight, isNull);
  });

  test('a correction and a removal keep what was there before', () async {
    final corrected = first.copyWith(totalTime: const FlightDuration(72090));
    await starting.save(first);
    await starting.save(corrected);
    await starting.save(null);
    expect(await history(), [null, corrected, first]);
  });

  test('saving with nothing changed adds no version', () async {
    await starting.save(null);
    expect(await history(), isEmpty);
    await starting.save(first);
    await starting.save(first);
    expect(await history(), [first]);
  });
}
