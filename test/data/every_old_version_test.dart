import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:easa_digital_log/data/database.dart';
import 'package:easa_digital_log/data/database_backup.dart';
import 'package:easa_digital_log/data/repositories/flight_read_repository_drift.dart';
import 'package:easa_digital_log/domain/model/flight.dart';
import 'package:easa_digital_log/domain/repository/flight_read_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite3;

import '../support/seed_sample_data.dart';

/// A backup can be years old. One of every version there has been, built from
/// its committed schema and filled with a logbook, must open with the tables of
/// a new one and every flight in it. `database_migration_test.dart` covers what
/// each step does to the data.
void main() {
  List<String> createStatements(int version) {
    final schema =
        jsonDecode(
              File(
                'drift_schemas/drift_schema_v$version.json',
              ).readAsStringSync(),
            )
            as Map<String, Object?>;
    return [
      for (final entity in schema['fixed_sql']! as List)
        for (final statement in (entity as Map)['sql'] as List)
          (statement as Map)['sql'] as String,
    ];
  }

  /// Every column of every table, as SQLite describes it.
  Future<Map<String, Set<String>>> tables(AppDatabase db) async => {
    for (final table in db.allTables)
      table.actualTableName: {
        for (final column
            in await db
                .customSelect(
                  "SELECT * FROM pragma_table_info('${table.actualTableName}')",
                )
                .get())
          '${column.data['name']} ${column.data['type']} '
              'notnull=${column.data['notnull']} pk=${column.data['pk']} '
              'default=${column.data['dflt_value']}',
      },
  };

  /// Drafts, because a flight in no export is opened as one.
  Future<List<FlightRecord>> flights(AppDatabase db) async {
    await db.customStatement('UPDATE flights SET committed_at = NULL');
    final all = await DriftFlightReadRepository(db).watchDrafts().first;
    return [...all]..sort((a, b) => a.id.compareTo(b.id));
  }

  /// What every version has stored: the rest was asked for later.
  List<Object?> lasting(Flight flight) => [
    flight.aircraftRegistration,
    flight.route,
    flight.offBlocks,
    flight.onBlocks,
    flight.capacity.commandAuthority,
    flight.capacity.soleManipulator,
    flight.capacity.instructor?.name,
    flight.carryingPassengers,
    flight.takeoffs,
    flight.landings,
    flight.approaches.length,
    flight.remarks,
  ];

  final latest = Directory('drift_schemas').listSync().length;
  late AppDatabase now;
  setUpAll(() async {
    now = AppDatabase(NativeDatabase.memory());
    expect(now.schemaVersion, latest);
    await seedSampleData(now);
  });
  tearDownAll(() => now.close());

  for (var version = 1; version < latest; version++) {
    test('version $version', () async {
      final old = sqlite3.sqlite3.openInMemory();
      createStatements(version).forEach(old.execute);
      for (final table in now.allTables) {
        final name = table.actualTableName;
        final columns = old.select("SELECT * FROM pragma_table_info('$name')");
        if (columns.isEmpty) continue;
        for (final row in await now.customSelect('SELECT * FROM $name').get()) {
          final values = {
            for (final column in columns)
              if (row.data.containsKey(column['name']))
                column['name'] as String: row.data[column['name']]
              else if (column['notnull'] == 1 && column['dflt_value'] == null)
                column['name'] as String: '',
          };
          old.execute(
            'INSERT INTO $name (${values.keys.join(', ')}) '
            'VALUES (${values.keys.map((_) => '?').join(', ')})',
            values.values.toList(),
          );
        }
      }
      old.userVersion = version;

      final db = openSecondDatabase(NativeDatabase.opened(old));
      addTearDown(db.close);
      expect(await tables(db), await tables(now));
      expect(await isDatabaseHealthy(db), isTrue);
      final (before, after) = (await flights(now), await flights(db));
      expect(before, isNotEmpty);
      expect(
        [for (final record in after) lasting(record.flight)],
        [for (final record in before) lasting(record.flight)],
      );
    });
  }
}
