import 'package:drift/drift.dart';

import '../../domain/model/fstd.dart';
import '../../domain/repository/simulator_session_repository.dart';
import '../database.dart';
import '../mappers/simulator_session_mapper.dart';
import '../ulid.dart';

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
}
