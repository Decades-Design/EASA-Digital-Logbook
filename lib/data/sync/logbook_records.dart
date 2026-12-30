import 'dart:convert';

import 'package:drift/drift.dart';

import '../database.dart';
import '../ulid.dart';
import 'sync_kinds.dart';
import 'sync_server.dart';

/// A record's columns by SQL name, plus its child rows as a list per table.
/// Empty columns and those at their default are left out, so that a column
/// added in an update doesn't make every record look changed.
typedef RecordContent = Map<String, Object?>;

/// The logbook as records that can be compared and sent, and back.
class LogbookRecords {
  /// [hidden] makes this behave as an older app that lacks those tables or
  /// `table.column`s. For tests only.
  LogbookRecords(this._db, {Set<String> hidden = const {}}) {
    for (final kind in syncKindsOf(_db)) {
      if (hidden.contains(kind.name)) continue;
      kinds[kind.name] = kind;
      _columns[kind.name] = [
        for (final column in kind.table.$columns)
          if (column.name != kind.id &&
              !kind.notSynced.containsKey(column.name) &&
              !hidden.contains('${kind.name}.${column.name}'))
            column,
      ];
      for (final child in kind.children) {
        final table = child.table.actualTableName;
        _columns[table] = [
          for (final column in child.table.$columns)
            if (column.name != child.parent &&
                !(child.generatedId && column.name == 'id') &&
                !hidden.contains('$table.${column.name}'))
              column,
        ];
      }
    }
  }

  final AppDatabase _db;
  final Map<String, SyncKind> kinds = {};
  final Map<String, List<GeneratedColumn<Object>>> _columns = {};

  bool knows(String kind) =>
      kind == licenceOrderKind || kinds.containsKey(kind);

  /// In the order records have to be written, each after what it refers to.
  late final List<String> order = [...kinds.keys, licenceOrderKind];

  /// The tables and columns this app knows.
  late final Set<String> fields = {
    for (final MapEntry(key: table, value: columns) in _columns.entries) ...[
      table,
      for (final column in columns) '$table.${column.name}',
    ],
  };

  Future<Map<SyncKey, String>> readAll() async {
    final result = <SyncKey, String>{};
    for (final kind in kinds.values) {
      final records = await _read(kind);
      for (final MapEntry(key: id, value: content) in records.entries) {
        result[(kind: kind.name, id: id)] = canonicalJson(content);
      }
    }
    final licences = await _licenceOrder();
    if (licences.isNotEmpty) {
      result[_licenceOrderKey] = canonicalJson({'order': licences});
    }
    return result;
  }

  Future<RecordContent?> read(SyncKey key) async {
    if (key.kind == licenceOrderKind) {
      final licences = await _licenceOrder();
      return licences.isEmpty ? null : {'order': licences};
    }
    return (await _read(kinds[key.kind]!, id: key.id))[key.id];
  }

  Future<Map<String, RecordContent>> _read(SyncKind kind, {String? id}) async {
    final records = {
      for (final row in await _select(kind.name, kind.id, id, kind.id))
        row[kind.id]! as String: _present(kind.name, row),
    };
    for (final child in kind.children) {
      final table = child.table.actualTableName;
      final order = '${child.parent}, ${child.orderBy}';
      for (final row in await _select(table, child.parent, id, order)) {
        final record = records[row[child.parent]];
        ((record?[table] ??= <RecordContent>[]) as List?)?.add(
          _present(table, row),
        );
      }
    }
    return records;
  }

  Future<List<Map<String, Object?>>> _select(
    String table,
    String idColumn,
    String? id,
    String order,
  ) async => [
    for (final row
        in await _db
            .customSelect(
              'SELECT * FROM $table '
              '${id == null ? '' : 'WHERE $idColumn = ? '}ORDER BY $order',
              variables: [if (id != null) Variable.withString(id)],
            )
            .get())
      row.data,
  ];

  RecordContent _present(String table, Map<String, Object?> row) => {
    for (final column in _columns[table]!)
      if (row[column.name] case final value? when value != _default(column))
        column.name: value,
  };

  /// A column's default as SQLite stores it.
  static Object? _default(GeneratedColumn<Object> column) =>
      switch (column.defaultValue) {
        Constant(value: final bool value) => value ? 1 : 0,
        Constant(:final value) => value,
        _ => null,
      };

  /// The whole row [content] stands for, as SQLite would give it.
  Map<String, Object?> fullRow(SyncKey key, RecordContent content) => {
    kinds[key.kind]!.id: key.id,
    for (final column in kinds[key.kind]!.table.$columns)
      if (column.name != kinds[key.kind]!.id)
        column.name: content[column.name] ?? _default(column),
  };

  /// Creates or replaces a record. Details this app doesn't know are ignored.
  Future<void> write(SyncKey key, RecordContent content) async {
    if (key.kind == licenceOrderKind) {
      return _writeLicenceOrder((content['order']! as List).cast<String>());
    }
    final kind = kinds[key.kind]!;
    final values = {
      kind.id: key.id,
      for (final column in _columns[kind.name]!)
        column.name: content[column.name] ?? _default(column),
    };
    await _insert(
      kind.table,
      {...values, ...kind.notSynced},
      // Not INSERT OR REPLACE, which deletes the row and what hangs off it.
      onConflict:
          'ON CONFLICT (${kind.id}) DO UPDATE SET '
          '${[for (final name in values.keys) '$name = excluded.$name'].join(', ')}',
    );
    for (final child in kind.children) {
      await _deleteFrom(child.table, child.parent, key.id);
      final table = child.table.actualTableName;
      for (final row in (content[table] as List?) ?? const []) {
        await _insert(child.table, {
          if (child.generatedId) 'id': generateUlid(),
          child.parent: key.id,
          for (final column in _columns[table]!)
            column.name: (row as Map)[column.name] ?? _default(column),
        });
      }
    }
  }

  Future<void> _insert(
    TableInfo<Table, Object?> table,
    Map<String, Object?> values, {
    String onConflict = '',
  }) => _db.customInsert(
    'INSERT INTO ${table.actualTableName} (${values.keys.join(', ')}) '
    'VALUES (${List.filled(values.length, '?').join(', ')}) $onConflict',
    variables: [for (final value in values.values) Variable<Object>(value)],
    updates: {table},
  );

  Future<void> delete(SyncKey key) async {
    // Goes with the last licence.
    if (key.kind == licenceOrderKind) return;
    final kind = kinds[key.kind]!;
    for (final child in kind.children) {
      await _deleteFrom(child.table, child.parent, key.id);
    }
    await _deleteFrom(kind.table, kind.id, key.id);
  }

  Future<void> _deleteFrom(
    TableInfo<Table, Object?> table,
    String column,
    String id,
  ) => _db.customUpdate(
    'DELETE FROM ${table.actualTableName} WHERE $column = ?',
    variables: [Variable.withString(id)],
    updates: {table},
    updateKind: UpdateKind.delete,
  );

  static const _licenceOrderKey = (kind: licenceOrderKind, id: 'singleton');

  Future<List<String>> _licenceOrder() async => [
    for (final row
        in await (_db.select(_db.licencesTable)..orderBy([
              (t) => OrderingTerm.asc(t.position),
              (t) => OrderingTerm.asc(t.jurisdictionId),
            ]))
            .get())
      row.jurisdictionId,
  ];

  /// Licences not in [wanted] keep their order after those that are.
  Future<void> _writeLicenceOrder(List<String> wanted) async {
    final held = await _licenceOrder();
    final ordered = [
      ...wanted.where(held.contains),
      ...held.where((id) => !wanted.contains(id)),
    ];
    for (final (position, id) in ordered.indexed) {
      await (_db.update(_db.licencesTable)
            ..where((t) => t.jurisdictionId.equals(id)))
          .write(LicencesTableCompanion(position: Value(position)));
    }
  }

  /// Closes the gaps that added and deleted licences leave in the order.
  Future<void> tidyLicenceOrder() async =>
      _writeLicenceOrder(await _licenceOrder());

  /// [content] without what this app doesn't know, or doesn't yet when only
  /// [among] counts as known.
  RecordContent known(
    String kind,
    RecordContent content, {
    Set<String>? among,
  }) {
    if (kind == licenceOrderKind) return content;
    final fields = among ?? this.fields;
    final children = _childTables(kind);
    return {
      for (final MapEntry(:key, :value) in content.entries)
        if (children.contains(key))
          key: [
            for (final row in value! as List)
              {
                for (final MapEntry(key: column, value: cell)
                    in (row as Map).cast<String, Object?>().entries)
                  if (fields.contains('$key.$column')) column: cell,
              },
          ]
        else if (fields.contains('$kind.$key'))
          key: value,
    };
  }

  Set<String> _childTables(String kind) => {
    for (final child in kinds[kind]!.children) child.table.actualTableName,
  };

  /// [mine] with the details of [full] that this app doesn't know, so that
  /// sending it doesn't lose them for a newer app. Those of a child row are
  /// kept as long as the rest of the row stays the same.
  RecordContent withUnknown(
    String kind,
    RecordContent mine,
    RecordContent full,
  ) {
    if (kind == licenceOrderKind) return mine;
    final children = _childTables(kind);
    final result = {...mine};
    for (final MapEntry(:key, :value) in full.entries) {
      if (children.contains(key)) {
        final rows = {
          for (final row in (value! as List).cast<RecordContent>())
            canonicalJson({
              for (final cell in row.entries)
                if (fields.contains('$key.${cell.key}')) cell.key: cell.value,
            }): row,
        };
        if (mine[key] case final List<Object?> own) {
          result[key] = [
            for (final row in own) rows[canonicalJson(row)] ?? row,
          ];
        }
      } else if (!fields.contains('$kind.$key')) {
        result[key] = value;
      }
    }
    return result;
  }
}

/// [value] as JSON that is the same whenever the value is: keys sorted, no
/// nulls in objects, and whole numbers without a fraction, as a browser writes
/// them.
String canonicalJson(Object? value) => jsonEncode(_canonical(value));

Object? _canonical(Object? value) => switch (value) {
  final Map<Object?, Object?> map => {
    for (final key in map.keys.cast<String>().toList()..sort())
      if (map[key] != null) key: _canonical(map[key]),
  },
  final List<Object?> list => [for (final item in list) _canonical(item)],
  final double number when number == number.truncateToDouble() =>
    number.toInt(),
  _ => value,
};

RecordContent parseContent(String json) =>
    (jsonDecode(json) as Map).cast<String, Object?>();
