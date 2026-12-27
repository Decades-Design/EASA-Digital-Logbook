import 'package:drift/native.dart';
import 'package:easa_digital_log/data/database.dart';
import 'package:easa_digital_log/data/repositories/holder_address_repository.dart';
import 'package:easa_digital_log/domain/model/calendar_date.dart';
import 'package:easa_digital_log/domain/pilot_record/holder_address.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late HolderAddressRepository addresses;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    addresses = HolderAddressRepository(db);
  });

  tearDown(() => db.close());

  const undated = HolderAddress(address: '1 First Street');
  const old = HolderAddress(
    address: '2 Second Street\nTown',
    from: CalendarDate(2015, 3, 1),
    to: CalendarDate(2019, 6, 30),
  );
  const current = HolderAddress(
    address: '3 Third Street',
    from: CalendarDate(2019, 7, 1),
  );

  Future<List<HolderAddress>> stored() async => [
    for (final row in await addresses.findAllWithIds()) row.record,
  ];

  test(
    'addresses come back oldest first, one with no dates before all',
    () async {
      for (final address in [current, old, undated]) {
        await addresses.upsert(address);
      }
      expect(await stored(), [undated, old, current]);
    },
  );

  test('an address can be corrected and removed', () async {
    final id = await addresses.upsert(current);
    final ended = current.copyWith(to: const CalendarDate(2024, 1, 1));
    await addresses.upsert(ended, id: id);
    expect(await stored(), [ended]);

    await addresses.delete(id);
    expect(await stored(), isEmpty);
  });

  test('more lines than the sheet has share the last one', () {
    expect(old.lines, ['2 Second Street', 'Town']);
    expect(
      const HolderAddress(address: 'Flat 1\n\n2 Road\nTown\nCountry').lines,
      ['Flat 1', '2 Road', 'Town, Country'],
    );
  });
}
