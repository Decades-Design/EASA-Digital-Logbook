import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:easa_digital_log/data/database.dart';
import 'package:easa_digital_log/data/sync/logbook_records.dart';
import 'package:easa_digital_log/data/sync/sync_kinds.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/sync_devices.dart';

/// Tables that are never synced, each with the reason.
const _notSynced = {
  'sync_base': "This device's own memory of the last sync",
  'sync_state': "This device's own memory of the last sync",
};

void main() {
  late AppDatabase db;
  late List<SyncKind> kinds;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    kinds = syncKindsOf(db);
  });

  test('every table has a syncing rule', () {
    final covered = [
      ..._notSynced.keys,
      for (final kind in kinds) ...[
        kind.name,
        for (final child in kind.children) child.table.actualTableName,
      ],
    ];
    expect(
      covered.toSet(),
      {for (final table in db.allTables) table.actualTableName},
      reason:
          'A table was added or removed. Say how it syncs in syncKindsOf, '
          'or here why it does not.',
    );
    expect(covered.toSet().length, covered.length);
  });

  test('every link between tables is declared, targets first', () {
    final names = [for (final kind in kinds) kind.name];
    for (final kind in kinds) {
      final declared = {for (final r in kind.references) r.column};
      for (final column in kind.table.$columns) {
        // Drift keeps the target only in the SQL it writes.
        final sql = GenerationContext.fromDb(db);
        column.writeColumnDefinition(sql);
        final target = RegExp(r'REFERENCES "?(\w+)').firstMatch(sql.sql);
        if (target == null) continue;
        expect(declared, contains(column.name), reason: kind.name);
        expect(names.indexOf(target[1]!), lessThan(names.indexOf(kind.name)));
      }
    }
  });

  test('every column of every table reaches another device', () async {
    final server = FakeSyncServer();
    final a = Device(server);
    final b = Device(server);
    await a.db.customStatement('PRAGMA foreign_keys = OFF');
    var number = 1;
    final rows = <String, Map<String, Object?>>{};

    Future<void> fill(
      TableInfo<Table, Object?> table,
      Map<String, Object?> given,
    ) async {
      final values = {
        for (final column in table.$columns)
          column.name:
              given[column.name] ??
              switch (column.type) {
                DriftSqlType.bool => 1,
                DriftSqlType.int => ++number,
                DriftSqlType.double => ++number + 0.5,
                _ => 'text ${++number}',
              },
      };
      rows[table.actualTableName] = values;
      await a.db.customInsert(
        'INSERT INTO ${table.actualTableName} (${values.keys.join(', ')}) '
        'VALUES (${values.keys.map((_) => '?').join(', ')})',
        variables: [for (final v in values.values) Variable<Object>(v)],
      );
    }

    for (final kind in syncKindsOf(a.db)) {
      await fill(kind.table, {
        kind.id: 'the-${kind.name}',
        for (final r in kind.references) r.column: 'the-${r.target}',
        if (kind.name == 'licences') 'position': 0,
        if (kind.name == 'pilot_profile')
          'primary_jurisdiction_id': 'eu.easa.part-fcl',
      });
      for (final child in kind.children) {
        await fill(child.table, {child.parent: 'the-${kind.name}'});
      }
    }
    await a.join();
    await b.join();

    for (final MapEntry(key: table, value: row) in rows.entries) {
      final copied = await b.db
          .customSelect('SELECT * FROM $table')
          .getSingle();
      final own = {...row};
      if (table == 'flight_route_legs' || table == 'flight_approaches') {
        own['id'] = copied.data['id'];
      }
      expect(copied.data, own, reason: table);
    }
    await expectSame([a, b]);
  });

  test('a column at its default is left out, so an update of the app does '
      'not make every record look changed', () async {
    await db.customStatement(
      "INSERT INTO aircraft (id, registration, manufacturer, model, category, "
      'engine_type, engine_count, operating_surface, requires_multi_crew) '
      "VALUES ('x', 'SP-ABC', 'Cessna', '152', 'aeroplane', 'piston', 1, "
      "'land', 0)",
    );
    final content = await LogbookRecords(db).read((kind: 'aircraft', id: 'x'));
    expect(content, isNot(contains('archived')));
    expect(content, isNot(contains('icao_type_designator')));
    expect(content, containsPair('requires_multi_crew', 0));
  });

  test('canonical JSON is the same for the same values', () {
    expect(
      canonicalJson({
        'b': 45.0,
        'a': null,
        'c': [1.5],
      }),
      '{"b":45,"c":[1.5]}',
    );
    expect(
      canonicalJson({
        'c': [1.5],
        'b': 45,
      }),
      '{"b":45,"c":[1.5]}',
    );
  });
}
