import 'dart:convert';

import '../../domain/model/flight.dart';
import '../../domain/model/simulator_session.dart';
import '../database.dart';
import '../mappers/flight_mapper.dart';
import '../mappers/simulator_session_mapper.dart';
import 'logbook_records.dart';
import 'sync_engine.dart';
import 'sync_server.dart';

/// Reads the two versions of a [SyncConflict] for showing them to the pilot.
class ConflictEntries {
  ConflictEntries(this._db) : _records = LogbookRecords(_db);

  final AppDatabase _db;
  final LogbookRecords _records;

  late final Map<String, bool> _yesOrNo = {
    for (final kind in _records.kinds.values)
      for (final column in kind.table.$columns)
        '${kind.name}.${column.name}': column.type.toString().contains('bool'),
  };

  bool isYesOrNo(String kind, String column) =>
      _yesOrNo['$kind.$column'] ?? false;

  static bool isDeleted(RecordContent? content) =>
      content == null || content['tombstoned_at'] != null;

  /// [registration] is that of the aircraft in this version.
  Flight flight(
    SyncKey key,
    RecordContent content, {
    required String registration,
  }) {
    List<Map<String, dynamic>> rows(String table) => [
      for (final (index, row)
          in ((content[table] as List?) ?? const []).indexed)
        {'id': '$index', 'flight_id': key.id, ...(row as Map).cast()},
    ];
    return flightFromRow(
      _db.flightsTable.map(_records.fullRow(key, content)),
      [
        for (final row in rows('flight_route_legs'))
          _db.flightRouteLegsTable.map(row),
      ],
      [
        for (final row in rows('flight_approaches'))
          _db.flightApproachesTable.map(row),
      ],
      aircraftRegistration: registration,
    );
  }

  SimulatorSession session(RecordContent content) =>
      decodeSimulatorSession(content['session']! as String);

  /// The registration of every aircraft that a version may refer to.
  Future<Map<String, String>> registrations(
    Iterable<SyncConflict> conflicts,
  ) async => {
    // An aircraft that is itself in dispute, or was deleted here.
    for (final conflict in conflicts)
      if (conflict.key.kind == 'aircraft')
        for (final version in [conflict.online, conflict.mine])
          conflict.key.id: ?(version?['registration'] as String?),
    for (final aircraft in await _db.select(_db.aircraftsTable).get())
      aircraft.id: aircraft.registration,
  };

  /// An unfinished import, whose details are kept as one document.
  static Map<String, Object?> document(Object? text) =>
      switch (text is String ? jsonDecode(text) : null) {
        final Map<Object?, Object?> map => map.cast(),
        _ => const {},
      };
}
