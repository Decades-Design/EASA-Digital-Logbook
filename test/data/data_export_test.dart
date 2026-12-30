import 'dart:convert';

import 'package:drift/drift.dart' show Variable;
import 'package:drift/native.dart';
import 'package:easa_digital_log/data/data_export.dart';
import 'package:easa_digital_log/data/database.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/seed_sample_data.dart';

void main() {
  test('holds every table, with values other software can read', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await seedSampleData(db);
    final flight = await db
        .customSelect(
          'SELECT id, off_blocks FROM flights WHERE committed_at IS NOT NULL '
          'LIMIT 1',
        )
        .getSingle();
    final id = flight.read<String>('id');
    await db.customInsert(
      'INSERT INTO flight_revisions '
      '(id, flight_id, recorded_at, kind, changed_fields) '
      "VALUES ('r', ?, 0, 'edit', '{\"remarks\":\"before\"}')",
      variables: [Variable.withString(id)],
    );

    final json =
        jsonDecode(await exportAllData(db, at: DateTime.utc(2026, 12, 27)))
            as Map<String, dynamic>;
    expect(json['exportedAt'], '2026-12-27T00:00:00.000Z');
    final tables = json['tables'] as Map<String, dynamic>;

    // Asked of the database itself, so a table the schema walk missed shows.
    final inFile = await db
        .customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'table' "
          "AND name NOT LIKE 'sqlite_%' "
          // Syncing's own copies of the same records.
          "AND name NOT LIKE 'sync_%'",
        )
        .get();
    expect(tables.keys.toSet(), {
      for (final row in inFile) row.read<String>('name'),
    });
    for (final MapEntry(:key, :value) in tables.entries) {
      final count = await db
          .customSelect('SELECT COUNT(*) AS n FROM "$key"')
          .getSingle();
      expect(value, hasLength(count.read<int>('n')), reason: key);
    }

    final exported = (tables['flights'] as List)
        .cast<Map<String, dynamic>>()
        .singleWhere((row) => row['id'] == id);
    expect(
      DateTime.parse(exported['off_blocks'] as String).millisecondsSinceEpoch,
      flight.read<int>('off_blocks'),
    );
    expect(exported['off_blocks'], endsWith('Z'));
    expect(exported['committed_at'], endsWith('Z'));
    expect(exported['carrying_passengers'], isA<bool>());
    expect(exported['overflown_points'], isA<List<dynamic>>());
    final revision = (tables['flight_revisions'] as List).last as Map;
    expect(revision['changed_fields'], {'remarks': 'before'});
  });
}
