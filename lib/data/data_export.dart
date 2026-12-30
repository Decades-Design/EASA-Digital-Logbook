import 'dart:convert';

import 'package:drift/drift.dart';

import 'database.dart';

/// Columns that hold a JSON document, written out as JSON rather than as text
/// with JSON inside it.
const _jsonColumns = {
  'before',
  'changed_fields',
  'column_by_field',
  'device',
  'entry',
  'overflown_points',
  'session',
};

/// Instants, stored as milliseconds since 1970. So are all columns ending in
/// `_at`.
const _instantColumns = {'off_blocks', 'on_blocks', 'takeoff', 'landing'};

/// Everything in [db] as one JSON document that other software can read
/// (GDPR Art. 20 asks for a "structured, commonly used and machine-readable
/// format"). Unlike a backup it cannot be restored.
///
/// Leaves out what syncing keeps for itself, which repeats the other tables.
///
/// Walks the schema instead of listing the tables, so that a table added later
/// cannot be left out by mistake.
Future<String> exportAllData(AppDatabase db, {required DateTime at}) =>
    db.transaction(() async {
      final tables = <String, List<Map<String, Object?>>>{};
      for (final table in db.allTables) {
        if (table == db.syncBaseTable || table == db.syncStateTable) continue;
        final rows = await db
            .customSelect('SELECT * FROM "${table.actualTableName}"')
            .get();
        tables[table.actualTableName] = [
          for (final row in rows)
            {
              for (final column in table.$columns)
                column.name: _readable(column, row.data[column.name]),
            },
        ];
      }
      return const JsonEncoder.withIndent('  ').convert({
        'format': 'digilog-data-export',
        'formatVersion': 1,
        'schemaVersion': db.schemaVersion,
        'exportedAt': at.toUtc().toIso8601String(),
        'notes':
            'Every record in the app, one list per table, including deleted '
            'flights and the history of changes. Times are UTC. Columns '
            'ending in _minutes are durations in minutes. PIC, night and '
            'other calculated times are not stored, so they are not here.',
        'tables': tables,
      });
    });

Object? _readable(GeneratedColumn<Object> column, Object? value) {
  if (value == null) return null;
  final name = column.name;
  if (column.type == DriftSqlType.bool) return value == 1;
  if (value is int &&
      (name.endsWith('_at') || _instantColumns.contains(name))) {
    return DateTime.fromMillisecondsSinceEpoch(
      value,
      isUtc: true,
    ).toIso8601String();
  }
  if (value is String && _jsonColumns.contains(name)) {
    try {
      return jsonDecode(value);
    } on FormatException {
      return value;
    }
  }
  return value;
}
