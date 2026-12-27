import 'package:drift/drift.dart';

import '../../domain/model/fstd.dart';
import '../../domain/repository/simulator_session_repository.dart';
import '../database.dart';
import '../mappers/simulator_session_mapper.dart';
import '../ulid.dart';
import 'record_uses.dart';

class SimulatorRecord {
  const SimulatorRecord({
    required this.id,
    required this.device,
    this.archived = false,
  });

  final String id;
  final Fstd device;
  final bool archived;
}

/// The simulators a new session can choose from.
class SimulatorRepository {
  SimulatorRepository(this._db, this._sessions);

  final AppDatabase _db;
  final SimulatorSessionRepository _sessions;

  /// Active and archived alike, by name.
  Stream<List<SimulatorRecord>> watchAll() => _db
      .select(_db.simulatorsTable)
      .watch()
      .map(
        (rows) => [
          for (final row in rows)
            SimulatorRecord(
              id: row.id,
              device: decodeFstd(row.device),
              archived: row.archived,
            ),
        ]..sort((a, b) => a.device.name.compareTo(b.device.name)),
      );

  Future<String> create(Fstd device) async {
    final id = generateUlid();
    await _db
        .into(_db.simulatorsTable)
        .insert(
          SimulatorRow(id: id, device: encodeFstd(device), archived: false),
        );
    return id;
  }

  /// Also describes [alsoInSessions] with [device], for a correction rather
  /// than a change to the simulator itself. An exported one keeps its earlier
  /// version, as after any edit.
  Future<void> update(
    String id,
    Fstd device, {
    List<String> alsoInSessions = const [],
  }) => _db.transaction(() async {
    await (_db.update(_db.simulatorsTable)..where((t) => t.id.equals(id)))
        .write(SimulatorsTableCompanion(device: Value(encodeFstd(device))));
    for (final sessionId in alsoInSessions) {
      final stored = await _sessions.find(sessionId);
      if (stored == null) continue;
      await _sessions.update(
        sessionId,
        stored.session.copyWith(device: device),
        reason: 'Simulator details corrected',
      );
    }
  });

  Future<void> setArchived(String id, bool archived) =>
      (_db.update(_db.simulatorsTable)..where((t) => t.id.equals(id))).write(
        SimulatorsTableCompanion(archived: Value(archived)),
      );

  /// The sessions logged in the simulator. Each holds its own copy of the
  /// device, so they are matched by name: a copy differs once the simulator is
  /// changed and earlier sessions are left as they were. A session in exactly
  /// another saved simulator belongs to that one, so one entered twice by
  /// mistake can still be deleted.
  Future<RecordUses> findUses(String id) => _db.transaction(() async {
    final simulators = {
      for (final row in await _db.select(_db.simulatorsTable).get())
        row.id: decodeFstd(row.device),
    };
    final device = simulators.remove(id);
    if (device == null) return const RecordUses();
    var active = 0;
    var deleted = 0;
    for (final row in await _db.select(_db.simulatorSessionsTable).get()) {
      final flown = decodeSimulatorSession(row.session).device;
      if (_normalized(flown.name) != _normalized(device.name) ||
          simulators.containsValue(flown)) {
        continue;
      }
      row.tombstonedAt == null ? active++ : deleted++;
    }
    return RecordUses(active: active, deleted: deleted);
  });

  static String _normalized(String name) => name.trim().toUpperCase();

  /// Deletes the simulator if no session uses it, and otherwise leaves it
  /// alone. Returns the uses found.
  Future<RecordUses> deleteIfUnused(String id) => _db.transaction(() async {
    final uses = await findUses(id);
    if (uses.isEmpty) {
      await (_db.delete(
        _db.simulatorsTable,
      )..where((t) => t.id.equals(id))).go();
    }
    return uses;
  });
}
