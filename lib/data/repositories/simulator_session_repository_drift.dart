import 'package:drift/drift.dart';

import '../../domain/model/simulator_session.dart';
import '../../domain/model/utc_instant.dart';
import '../../domain/repository/simulator_session_repository.dart';
import '../database.dart';
import '../mappers/simulator_session_mapper.dart';
import '../ulid.dart';

class DriftSimulatorSessionRepository implements SimulatorSessionRepository {
  DriftSimulatorSessionRepository(this._db);

  final AppDatabase _db;

  @override
  Stream<List<SimulatorSessionRecord>> watchAll() =>
      (_db.select(
        _db.simulatorSessionsTable,
      )..where((t) => t.tombstonedAt.isNull())).watch().map(
        (rows) => [for (final row in rows) _fromRow(row)]
          ..sort((a, b) {
            final byDate = b.session.date.compareTo(a.session.date);
            return byDate != 0 ? byDate : b.id.compareTo(a.id);
          }),
      );

  @override
  Stream<List<SimulatorSessionRecord>> watchRemoved() =>
      (_db.select(_db.simulatorSessionsTable)
            ..where((t) => t.tombstonedAt.isNotNull())
            ..orderBy([(t) => OrderingTerm.desc(t.tombstonedAt)]))
          .watch()
          .map((rows) => [for (final row in rows) _fromRow(row)]);

  @override
  Future<SimulatorSessionRecord?> find(String id) async {
    final row = await _select(id).getSingleOrNull();
    return row == null ? null : _fromRow(row);
  }

  @override
  Future<String> create(SimulatorSession session) async {
    final id = generateUlid();
    await _db
        .into(_db.simulatorSessionsTable)
        .insert(
          SimulatorSessionRow(id: id, session: encodeSimulatorSession(session)),
        );
    return id;
  }

  @override
  Future<void> update(String id, SimulatorSession session, {String? reason}) =>
      _db.transaction(() async {
        final row = await _require(id);
        if (row.tombstonedAt != null) {
          throw StateError('Session $id was removed. Restore it first.');
        }
        if (decodeSimulatorSession(row.session) == session) return;
        if (row.committedAt != null) {
          await _keep(row, SessionRevisionKind.edit, reason);
        }
        await _db
            .update(_db.simulatorSessionsTable)
            .replace(row.copyWith(session: encodeSimulatorSession(session)));
      });

  @override
  Future<void> remove(String id, {String? reason}) => _db.transaction(() async {
    final row = await _require(id);
    if (row.committedAt == null) {
      await (_db.delete(
        _db.simulatorSessionsTable,
      )..where((t) => t.id.equals(id))).go();
      return;
    }
    if (row.tombstonedAt != null) {
      throw StateError('Session $id is already removed');
    }
    final at = await _keep(row, SessionRevisionKind.remove, reason);
    await _db
        .update(_db.simulatorSessionsTable)
        .replace(row.copyWith(tombstonedAt: Value(at)));
  });

  @override
  Future<void> restore(String id, {String? reason}) =>
      _db.transaction(() async {
        final row = await _require(id);
        if (row.tombstonedAt == null) {
          throw StateError('Session $id is not removed');
        }
        await _keep(row, SessionRevisionKind.restore, reason);
        await _db
            .update(_db.simulatorSessionsTable)
            .replace(row.copyWith(tombstonedAt: const Value(null)));
      });

  @override
  Future<List<SessionRevision>> revisions(String id) async => [
    for (final row in await _revisionRows(id)) _revision(row),
  ];

  static SessionRevision _revision(SimulatorSessionRevisionRow row) =>
      SessionRevision(
        kind: SessionRevisionKind.values.byName(row.kind),
        recordedAt: _instant(row.recordedAt),
        before: decodeSimulatorSession(row.before),
        reason: row.reason,
      );

  @override
  Future<List<CorrectedSession>> correctedSessions() async {
    final changes = <String, List<SessionRevision>>{};
    final revisions = await (_db.select(
      _db.simulatorSessionRevisionsTable,
    )..orderBy([(t) => OrderingTerm.asc(t.rowId)])).get();
    for (final row in revisions) {
      (changes[row.sessionId] ??= []).add(_revision(row));
    }
    return [
      if (changes.isNotEmpty)
        for (final row in await _db.select(_db.simulatorSessionsTable).get())
          if (changes[row.id] case final changes?)
            CorrectedSession(record: _fromRow(row), changes: changes),
    ];
  }

  @override
  Future<void> sealForExport({
    required List<String> ids,
    required String exportRecordId,
  }) => _db.transaction(() async {
    for (final id in ids) {
      final row = await _require(id);
      if (row.committedAt != null) continue;
      await _db
          .update(_db.simulatorSessionsTable)
          .replace(
            row.copyWith(
              committedAt: Value(_now()),
              sealedByExportId: Value(exportRecordId),
            ),
          );
    }
  });

  SimpleSelectStatement<$SimulatorSessionsTableTable, SimulatorSessionRow>
  _select(String id) =>
      _db.select(_db.simulatorSessionsTable)..where((t) => t.id.equals(id));

  Future<SimulatorSessionRow> _require(String id) async {
    final row = await _select(id).getSingleOrNull();
    if (row == null) throw StateError('No simulator session with id $id');
    return row;
  }

  /// Newest first, by insertion: two changes can share a millisecond.
  Future<List<SimulatorSessionRevisionRow>> _revisionRows(String id) =>
      (_db.select(_db.simulatorSessionRevisionsTable)
            ..where((t) => t.sessionId.equals(id))
            ..orderBy([(t) => OrderingTerm.desc(t.rowId)]))
          .get();

  /// Records [row] as it is now, before a change to it. Returns the time given
  /// to the change.
  Future<int> _keep(
    SimulatorSessionRow row,
    SessionRevisionKind kind,
    String? reason,
  ) async {
    final at = _now();
    await _db
        .into(_db.simulatorSessionRevisionsTable)
        .insert(
          SimulatorSessionRevisionRow(
            id: generateUlid(),
            sessionId: row.id,
            recordedAt: at,
            kind: kind.name,
            reason: reason,
            before: row.session,
          ),
        );
    return at;
  }

  static int _now() => DateTime.now().toUtc().millisecondsSinceEpoch;

  static UtcInstant _instant(int epoch) => UtcInstant.fromDateTime(
    DateTime.fromMillisecondsSinceEpoch(epoch, isUtc: true),
  );

  static SimulatorSessionRecord _fromRow(
    SimulatorSessionRow row,
  ) => SimulatorSessionRecord(
    id: row.id,
    session: decodeSimulatorSession(row.session),
    committedAt: row.committedAt == null ? null : _instant(row.committedAt!),
    removedAt: row.tombstonedAt == null ? null : _instant(row.tombstonedAt!),
  );
}
