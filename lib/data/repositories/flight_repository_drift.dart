import 'dart:convert';

import 'package:drift/drift.dart';

import '../../domain/model/flight.dart';
import '../../domain/model/flight_question.dart';
import '../../domain/model/fstd.dart';
import '../../domain/model/incomplete_flight.dart';
import '../../domain/model/simulator_session.dart';
import '../../domain/model/utc_instant.dart';
import '../../domain/repository/flight_repository.dart';
import '../database.dart';
import '../mappers/flight_mapper.dart';
import '../mappers/incomplete_flight_mapper.dart';
import '../mappers/simulator_session_mapper.dart';
import '../ulid.dart';
import '../unexported_flights.dart';
import 'aircraft_repository.dart';
import 'simulator_session_repository_drift.dart';

class DriftFlightRepository implements FlightRepository {
  DriftFlightRepository(this._db);

  final AppDatabase _db;

  @override
  Future<String> createDraft(
    Flight flight, {
    required String aircraftId,
    String? importBatchId,
  }) => _createDraft(
    generateUlid(),
    flight,
    aircraftId: aircraftId,
    importBatchId: importBatchId,
  );

  Future<String> _createDraft(
    String id,
    Flight flight, {
    required String aircraftId,
    String? importBatchId,
  }) {
    return _db.transaction(() async {
      await _db
          .into(_db.flightsTable)
          .insert(
            flightToRow(
              flight,
              id: id,
              aircraftId: aircraftId,
              importBatchId: importBatchId,
            ),
          );
      await _writeChildren(id, flight);
      return id;
    });
  }

  @override
  Future<void> updateDraft(
    String flightId,
    Flight flight, {
    String? aircraftId,
  }) {
    return _db.transaction(() async {
      final current = await _requireRow(flightId);
      if (current.committedAt != null) {
        throw StateError(
          'updateDraft called on committed flight $flightId — use '
          'updateCommitted instead',
        );
      }

      await (_db.update(
        _db.flightsTable,
      )..where((t) => t.id.equals(flightId))).write(
        _editedRow(
          current,
          flight,
        ).copyWith(aircraftId: aircraftId).toCompanion(false),
      );
      await _replaceChildren(flightId, flight);
    });
  }

  @override
  Future<void> deleteDraft(String flightId) async {
    final current = await _requireRow(flightId);
    if (current.committedAt != null) {
      throw StateError(
        'deleteDraft called on committed flight $flightId — committed '
        'flights are tombstoned, never deleted',
      );
    }
    await (_db.delete(
      _db.flightsTable,
    )..where((t) => t.id.equals(flightId))).go();
  }

  Future<FlightRow> _requireRow(String flightId) async {
    final row = await (_db.select(
      _db.flightsTable,
    )..where((t) => t.id.equals(flightId))).getSingleOrNull();
    if (row == null) {
      throw StateError('No flight with id $flightId');
    }
    return row;
  }

  Future<void> _writeChildren(String flightId, Flight flight) async {
    for (final leg in flightRouteLegRows(flightId, flight)) {
      await _db.into(_db.flightRouteLegsTable).insert(leg);
    }
    for (final approach in flightApproachRows(flightId, flight)) {
      await _db.into(_db.flightApproachesTable).insert(approach);
    }
  }

  Future<void> _replaceChildren(String flightId, Flight flight) async {
    await (_db.delete(
      _db.flightRouteLegsTable,
    )..where((t) => t.flightId.equals(flightId))).go();
    await (_db.delete(
      _db.flightApproachesTable,
    )..where((t) => t.flightId.equals(flightId))).go();
    await _writeChildren(flightId, flight);
  }

  @override
  Future<void> commit(String flightId) async {
    final current = await _requireRow(flightId);
    if (current.committedAt != null) {
      throw StateError('Flight $flightId is already committed');
    }
    await (_db.update(
      _db.flightsTable,
    )..where((t) => t.id.equals(flightId))).write(
      FlightsTableCompanion(
        committedAt: Value(DateTime.now().toUtc().millisecondsSinceEpoch),
      ),
    );
  }

  @override
  Future<void> sealForExport({
    required List<String> flightIds,
    required String exportRecordId,
  }) async {
    await _db.transaction(() async {
      for (final flightId in flightIds) {
        final current = await _requireRow(flightId);
        if (current.committedAt != null) {
          continue; // already committed, untouched.
        }
        await (_db.update(
          _db.flightsTable,
        )..where((t) => t.id.equals(flightId))).write(
          FlightsTableCompanion(
            committedAt: Value(DateTime.now().toUtc().millisecondsSinceEpoch),
            sealedByExportId: Value(exportRecordId),
          ),
        );
      }
    });
  }

  @override
  Future<void> updateCommitted(
    String flightId,
    Flight flight, {
    String? reason,
  }) {
    return _db.transaction(() async {
      final current = await _requireRow(flightId);
      if (current.committedAt == null) {
        throw StateError(
          'updateCommitted called on draft flight $flightId — use '
          'updateDraft instead',
        );
      }
      if (current.tombstonedAt != null) {
        throw StateError(
          'updateCommitted called on tombstoned flight $flightId — restore '
          'it first',
        );
      }

      final newRow = _editedRow(current, flight);
      final changed = _diffRows(current, newRow);
      changed.addAll(await _diffChildren(flightId, flight));

      if (changed.isNotEmpty) {
        await _recordEdit(current, changed, reason);
      }

      await (_db.update(
        _db.flightsTable,
      )..where((t) => t.id.equals(flightId))).write(newRow.toCompanion(false));
      await _replaceChildren(flightId, flight);
    });
  }

  @override
  Future<void> changeFlights(
    List<({String id, Flight from, Flight to})> changes, {
    String? reason,
  }) => _db.transaction(() async {
    for (final (:id, :from, :to) in changes) {
      final current = await _requireRow(id);
      if (_diffRows(current, _editedRow(current, from)).isNotEmpty ||
          (await _diffChildren(id, from)).isNotEmpty) {
        throw StateError('Flight $id was changed since');
      }
      current.committedAt == null
          ? await updateDraft(id, to)
          : await updateCommitted(id, to, reason: reason);
    }
  });

  Future<void> _recordEdit(
    FlightRow current,
    Map<String, Object?> changed,
    String? reason,
  ) async {
    await _db
        .into(_db.flightRevisionsTable)
        .insert(
          FlightRevisionRow(
            id: generateUlid(),
            flightId: current.id,
            recordedAt: await _nextRevisionTimestamp(
              current.id,
              current.committedAt!,
            ),
            kind: 'edit',
            reason: reason,
            changedFields: jsonEncode(changed),
          ),
        );
  }

  @override
  Future<List<({String id, bool exported})>> importedAsNotPrePlanned(
    Iterable<String> flightIds,
  ) => _db.transaction(() async {
    final wanted = flightIds.toSet();
    final rows =
        await (_db.select(_db.flightsTable)..where(
              (t) =>
                  t.importBatchId.isNotNull() &
                  t.tombstonedAt.isNull() &
                  t.prePlannedNavigation.equals(false),
            ))
            .get();
    final answered = {
      for (final revision in await _db.select(_db.flightRevisionsTable).get())
        if ((jsonDecode(revision.changedFields) as Map).containsKey(
          _prePlannedKey,
        ))
          revision.flightId,
    };
    return [
      for (final row in rows)
        if (wanted.contains(row.id) && !answered.contains(row.id))
          (id: row.id, exported: row.committedAt != null),
    ];
  });

  @override
  Future<void> setPrePlannedNavigation(
    List<String> flightIds, {
    required bool value,
    String? reason,
  }) => _db.transaction(() async {
    for (final id in flightIds) {
      final current = await _requireRow(id);
      if (current.tombstonedAt != null) {
        throw StateError('Flight $id is tombstoned — restore it first');
      }
      if (current.prePlannedNavigation == value) {
        throw StateError('Flight $id was changed since');
      }
      if (current.committedAt != null) {
        await _recordEdit(current, {
          _prePlannedKey: current.prePlannedNavigation,
        }, reason);
      }
      await (_db.update(_db.flightsTable)..where((t) => t.id.equals(id))).write(
        FlightsTableCompanion(prePlannedNavigation: Value(value)),
      );
    }
  });

  /// [current] with its facts replaced by [flight]'s, and everything that is
  /// not a fact about the flight kept.
  ///
  /// Written as `toCompanion(false)`: `write` leaves a column alone when a row
  /// has null there, so a fact the pilot cleared would otherwise stay.
  FlightRow _editedRow(FlightRow current, Flight flight) => flightToRow(
    flight,
    id: current.id,
    aircraftId: current.aircraftId,
    committedAt: current.committedAt,
    tombstonedAt: current.tombstonedAt,
    importBatchId: current.importBatchId,
  ).copyWith(sealedByExportId: Value(current.sealedByExportId));

  /// Route legs and approaches live in child tables, not on [FlightRow]
  /// itself, so `_diffRows` (which only compares [FlightsTable] columns)
  /// never sees them change — `updateCommitted` used to silently drop a
  /// route or approach edit from history entirely (nothing else consumed
  /// this data, so nothing failed, but a pilot's revision history would
  /// have omitted a real change). Returns the *old* route/approaches under
  /// `'route'`/`'approaches'` keys, matching `_diffRows`' "old value under
  /// the changed key" shape, only when they actually differ from
  /// [newFlight]'s.
  Future<Map<String, Object?>> _diffChildren(
    String flightId,
    Flight newFlight,
  ) async {
    final changed = <String, Object?>{};

    final oldLegs = await (_db.select(
      _db.flightRouteLegsTable,
    )..where((t) => t.flightId.equals(flightId))).get();
    oldLegs.sort((a, b) => a.sequence.compareTo(b.sequence));
    final oldRoute = [for (final leg in oldLegs) leg.identifier];
    if (!_listEquals(oldRoute, newFlight.route)) {
      changed['route'] = oldRoute;
    }

    final oldApproachRows = await (_db.select(
      _db.flightApproachesTable,
    )..where((t) => t.flightId.equals(flightId))).get();
    final oldApproaches = [
      for (final row in oldApproachRows)
        Approach(
          type: ApproachType.values.byName(row.type),
          aerodromeIcao: row.aerodromeIcao,
          runway: row.runway,
          count: row.count,
          flownOnInstruments: row.flownOnInstruments,
        ),
    ];
    if (!_listEquals(oldApproaches, newFlight.approaches)) {
      changed['approaches'] = [
        for (final approach in oldApproaches)
          {
            'type': approach.type.name,
            'aerodromeIcao': approach.aerodromeIcao,
            'runway': approach.runway,
            'count': approach.count,
            'flownOnInstruments': approach.flownOnInstruments,
          },
      ];
    }

    return changed;
  }

  @override
  Future<void> tombstone(String flightId, {String? reason}) {
    return _db.transaction(() async {
      final current = await _requireRow(flightId);
      if (current.committedAt == null) {
        throw StateError(
          'Cannot tombstone draft flight $flightId — delete it instead',
        );
      }
      if (current.tombstonedAt != null) {
        throw StateError('Flight $flightId is already tombstoned');
      }

      final recordedAt = await _nextRevisionTimestamp(
        flightId,
        current.committedAt!,
      );
      await _db
          .into(_db.flightRevisionsTable)
          .insert(
            FlightRevisionRow(
              id: generateUlid(),
              flightId: flightId,
              recordedAt: recordedAt,
              kind: 'tombstone',
              reason: reason,
              changedFields: jsonEncode(<String, Object?>{
                'tombstonedAt': null,
              }),
            ),
          );
      await (_db.update(_db.flightsTable)..where((t) => t.id.equals(flightId)))
          .write(FlightsTableCompanion(tombstonedAt: Value(recordedAt)));
    });
  }

  @override
  Future<void> restore(String flightId, {String? reason}) {
    return _db.transaction(() async {
      final current = await _requireRow(flightId);
      if (current.tombstonedAt == null) {
        throw StateError('Flight $flightId is not tombstoned');
      }

      await _db
          .into(_db.flightRevisionsTable)
          .insert(
            FlightRevisionRow(
              id: generateUlid(),
              flightId: flightId,
              recordedAt: await _nextRevisionTimestamp(
                flightId,
                current.committedAt!,
              ),
              kind: 'restore',
              reason: reason,
              changedFields: jsonEncode(<String, Object?>{
                'tombstonedAt': current.tombstonedAt,
              }),
            ),
          );
      await (_db.update(_db.flightsTable)..where((t) => t.id.equals(flightId)))
          .write(const FlightsTableCompanion(tombstonedAt: Value(null)));
      await reopenUnexportedFlights(_db);
    });
  }

  @override
  Future<String> applyImportBatch({
    required String sourceLabel,
    required List<ImportBatchFlight> flights,
    List<IncompleteFlight> incomplete = const [],
    Map<String, SimulatorSession> sessions = const {},
  }) {
    final batchId = generateUlid();
    return _db.transaction(() async {
      await _db
          .into(_db.importBatchesTable)
          .insert(
            ImportBatchRow(
              id: batchId,
              sourceLabel: sourceLabel,
              importedAt: DateTime.now().toUtc().millisecondsSinceEpoch,
            ),
          );
      for (final entry in flights) {
        await createDraft(
          entry.flight,
          aircraftId: entry.aircraftId,
          importBatchId: batchId,
        );
      }
      for (final flight in incomplete) {
        await _db
            .into(_db.incompleteFlightsTable)
            .insert(
              IncompleteFlightRow(
                id: generateUlid(),
                importBatchId: batchId,
                entry: encodeIncompleteFlight(flight),
              ),
            );
      }
      await _importSessions(sessions);
      return batchId;
    });
  }

  Future<void> _importSessions(Map<String, SimulatorSession> sessions) async {
    if (sessions.isEmpty) return;
    String normalized(String name) => name.trim().toUpperCase();
    final saved = <String, Fstd>{
      for (final row in await _db.select(_db.simulatorsTable).get())
        normalized(decodeFstd(row.device).name): decodeFstd(row.device),
    };
    for (final MapEntry(key: id, value: session) in sessions.entries) {
      final name = normalized(session.device.name);
      var device = saved[name];
      if (device == null) {
        device = saved[name] = session.device;
        await _db
            .into(_db.simulatorsTable)
            .insert(
              SimulatorRow(
                id: generateUlid(),
                device: encodeFstd(device),
                archived: false,
              ),
            );
      }
      await _db
          .into(_db.simulatorSessionsTable)
          .insert(
            SimulatorSessionRow(
              id: id,
              session: encodeSimulatorSession(session.copyWith(device: device)),
            ),
          );
    }
  }

  @override
  Future<String> completeIncomplete(
    String incompleteId,
    Flight flight, {
    required String aircraftId,
  }) {
    return _db.transaction(() async {
      final row = await _requireIncomplete(incompleteId);
      // Keeps the entry's id: completed on two devices, it is still one flight
      // when they sync.
      final flightId = await _createDraft(
        incompleteId,
        flight,
        aircraftId: aircraftId,
        importBatchId: row.importBatchId,
      );
      await deleteIncomplete(incompleteId);
      return flightId;
    });
  }

  Future<IncompleteFlightRow> _requireIncomplete(String id) async {
    final row = await (_db.select(
      _db.incompleteFlightsTable,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
    if (row == null) throw StateError('No incomplete flight with id $id');
    return row;
  }

  @override
  Future<List<AppliedIncompleteUpdate>> updateIncomplete(
    List<IncompleteUpdate> updates, {
    Set<FlightQuestion>? asked,
  }) => _db.transaction(() async {
    final applied = <AppliedIncompleteUpdate>[];
    for (final update in updates) {
      final row = await _requireIncomplete(update.id);
      final complete = update.flight.toFlight();
      final aircraftId = update.aircraftId;
      ({String id, Flight flight})? draft;
      if (complete != null && aircraftId != null) {
        final flight = asked == null ? complete : markNotAsked(complete, asked);
        draft = (
          id: await completeIncomplete(
            update.id,
            flight,
            aircraftId: aircraftId,
          ),
          flight: flight,
        );
      } else {
        await _db
            .update(_db.incompleteFlightsTable)
            .replace(
              row.copyWith(entry: encodeIncompleteFlight(update.flight)),
            );
      }
      applied.add((
        update: update,
        before: decodeIncompleteFlight(row.entry),
        importBatchId: row.importBatchId,
        draft: draft,
      ));
    }
    return applied;
  });

  @override
  Future<void> undoIncompleteUpdates(List<AppliedIncompleteUpdate> applied) =>
      _db.transaction(() async {
        for (final (:update, :before, :importBatchId, :draft) in applied) {
          final restored = IncompleteFlightRow(
            id: update.id,
            importBatchId: importBatchId,
            entry: encodeIncompleteFlight(before),
          );
          if (draft == null) {
            final row = await _requireIncomplete(update.id);
            if (decodeIncompleteFlight(row.entry) != update.flight) {
              throw StateError('Entry ${update.id} was changed since');
            }
            await _db.update(_db.incompleteFlightsTable).replace(restored);
            continue;
          }
          final asWritten = flightToRow(
            draft.flight,
            id: draft.id,
            aircraftId: update.aircraftId!,
            importBatchId: importBatchId,
          );
          if (await _requireRow(draft.id) != asWritten) {
            throw StateError('Flight ${draft.id} was changed since');
          }
          await deleteDraft(draft.id);
          await _db.into(_db.incompleteFlightsTable).insert(restored);
        }
      });

  @override
  Future<void> deleteIncomplete(String incompleteId) => (_db.delete(
    _db.incompleteFlightsTable,
  )..where((t) => t.id.equals(incompleteId))).go();

  @override
  Future<List<ImportBatchSummary>> listImportBatches() async {
    final batchRows = await (_db.select(
      _db.importBatchesTable,
    )..orderBy([(t) => OrderingTerm.desc(t.importedAt)])).get();

    final summaries = <ImportBatchSummary>[];
    for (final batch in batchRows) {
      final flightCount = await (_db.select(
        _db.flightsTable,
      )..where((t) => t.importBatchId.equals(batch.id))).get();
      final incomplete = await (_db.select(
        _db.incompleteFlightsTable,
      )..where((t) => t.importBatchId.equals(batch.id))).get();
      summaries.add(
        ImportBatchSummary(
          id: batch.id,
          sourceLabel: batch.sourceLabel,
          importedAt: _fromEpoch(batch.importedAt),
          flightCount: flightCount.length + incomplete.length,
          undoneAt: batch.undoneAt == null ? null : _fromEpoch(batch.undoneAt!),
        ),
      );
    }
    return summaries;
  }

  @override
  Future<ImportUndoResult> undoImportBatch(
    String batchId, {
    String? reason,
    Iterable<String> sessionIds = const [],
    Iterable<String> aircraftIds = const [],
  }) {
    return _db.transaction(() async {
      final batch = await (_db.select(
        _db.importBatchesTable,
      )..where((t) => t.id.equals(batchId))).getSingleOrNull();
      if (batch == null) {
        throw StateError('No import batch with id $batchId');
      }
      if (batch.undoneAt != null) {
        throw StateError('Import batch $batchId is already undone');
      }

      final batchFlights = await (_db.select(
        _db.flightsTable,
      )..where((t) => t.importBatchId.equals(batchId))).get();

      var deletedDrafts = await (_db.delete(
        _db.incompleteFlightsTable,
      )..where((t) => t.importBatchId.equals(batchId))).go();
      var tombstonedCommitted = 0;
      for (final flight in batchFlights) {
        if (flight.committedAt == null) {
          await deleteDraft(flight.id);
          deletedDrafts++;
        } else if (flight.tombstonedAt == null) {
          await tombstone(
            flight.id,
            reason: reason ?? 'Import batch $batchId undone',
          );
          tombstonedCommitted++;
        }
        // A flight already tombstoned independently before this undo ran
        // is left exactly as it is — it isn't this undo's to report.
      }
      final sessions = DriftSimulatorSessionRepository(_db);
      for (final id in sessionIds) {
        final stored = await sessions.find(id);
        if (stored == null || stored.removedAt != null) continue;
        await sessions.remove(
          id,
          reason: reason ?? 'Import batch $batchId undone',
        );
        stored.isDraft ? deletedDrafts++ : tombstonedCommitted++;
      }
      // Last, once the flights above no longer use them.
      for (final id in aircraftIds) {
        await AircraftRepository(_db).deleteIfUnused(id);
      }

      await (_db.update(
        _db.importBatchesTable,
      )..where((t) => t.id.equals(batchId))).write(
        ImportBatchesTableCompanion(
          undoneAt: Value(DateTime.now().toUtc().millisecondsSinceEpoch),
        ),
      );

      return ImportUndoResult(
        deletedDraftCount: deletedDrafts,
        tombstonedCommittedCount: tombstonedCommitted,
      );
    });
  }

  UtcInstant _fromEpoch(int epochMs) => UtcInstant.fromDateTime(
    DateTime.fromMillisecondsSinceEpoch(epochMs, isUtc: true),
  );

  /// Guarantees each flight's revision chain has strictly increasing
  /// `recordedAt` values, regardless of wall-clock resolution — two edits
  /// landing in the same millisecond (plausible: an in-memory test database
  /// has no real I/O latency between them, and even on-device two rapid
  /// saves aren't impossible) would otherwise tie, and `reconstructRowAsOf`
  /// depends on strict `>` ordering to tell revisions apart. Floors the
  /// current wall-clock time at one millisecond past whichever is later:
  /// [committedAt] or the flight's own latest revision.
  Future<int> _nextRevisionTimestamp(String flightId, int committedAt) async {
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    final latest =
        await (_db.select(_db.flightRevisionsTable)
              ..where((t) => t.flightId.equals(flightId))
              ..orderBy([(t) => OrderingTerm.desc(t.recordedAt)])
              ..limit(1))
            .getSingleOrNull();
    final floor = latest == null ? committedAt : latest.recordedAt;
    return now > floor ? now : floor + 1;
  }
}

/// [FlightRow.prePlannedNavigation] in a revision's `changedFields`.
const _prePlannedKey = 'prePlannedNavigation';

bool _listEquals<T>(List<T> a, List<T> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// Every column in [newRow] that differs from [oldRow], keyed by the Dart
/// field name (matching [FlightRow.toJson]'s default key casing), mapped to
/// [oldRow]'s value. `id` is never included — it cannot change.
Map<String, Object?> _diffRows(FlightRow oldRow, FlightRow newRow) {
  final oldJson = oldRow.toJson();
  final newJson = newRow.toJson();
  final changed = <String, Object?>{};
  for (final key in oldJson.keys) {
    if (key == 'id') {
      continue;
    }
    if (oldJson[key] != newJson[key]) {
      changed[key] = oldJson[key];
    }
  }
  return changed;
}
