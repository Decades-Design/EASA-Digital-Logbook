import 'dart:convert';

import 'package:drift/drift.dart';

import '../database.dart';
import 'change_history.dart';
import 'logbook_records.dart';
import 'sync_kinds.dart';
import 'sync_server.dart';

/// This device doesn't belong to the online copy yet, or that is another one
/// than before. The pilot has to say what to do: [SyncEngine.join].
class SyncJoinNeeded implements Exception {}

/// Another device has a newer app whose records this one could misread.
class SyncUpdateNeeded implements Exception {}

/// Other devices kept changing the online copy meanwhile. Trying later helps.
class SyncBusy implements Exception {}

/// What to do with a logbook on this device and one online that were never
/// synced with each other, or no longer are because a backup was restored.
enum JoinChoice {
  /// Everything of both, asking where they disagree.
  combine,

  /// This device's logbook replaces the online one on every device. Exported
  /// flights that are only online are marked deleted, not removed.
  keepDevice,

  /// The online logbook replaces the one on this device.
  keepOnline,

  /// The online logbook, plus what is only on this device.
  addMissing,
}

/// How many records of each kind either side holds, by `SyncKind.name`.
typedef SyncPreview = ({
  Map<String, int> onDevice,
  Map<String, int> online,

  /// Flights that left the blocks at the same minute as another one on the
  /// other side, without being the same record. Combining would count those
  /// twice unless they are identical.
  int flightsOnBoth,
});

typedef SyncStatus = ({int waiting, int conflicts, DateTime? lastSyncedAt});

typedef SyncResult = ({int received, int sent, int conflicts});

/// A record that changed both here and online, waiting for the pilot. Until
/// they choose, this device keeps [mine] and the others have [online].
class SyncConflict {
  const SyncConflict({
    required this.key,
    required this.mine,
    required this.online,
  });

  final SyncKey key;

  /// Null where that side deleted the record.
  final RecordContent? mine;
  final RecordContent? online;

  /// Whether a logbook PDF was made from it on either side, so that choosing
  /// the other version is a correction that needs a reason.
  bool get exported =>
      ChangeHistory.isExported(mine) || ChangeHistory.isExported(online);
}

/// Keeps the logbook the same as an online copy that other devices use too.
///
/// Works by comparison: `sync_base` has each record as it last was on both
/// sides, so what differs from it here was changed here, and what differs from
/// it online was changed elsewhere. Only what both changed needs a decision.
class SyncEngine {
  SyncEngine(
    this._db, {
    this._now = DateTime.now,
    LogbookRecords? records,
    this.batchSize = 500,
  }) : _records = records ?? LogbookRecords(_db);

  final AppDatabase _db;
  final LogbookRecords _records;
  final DateTime Function() _now;

  /// How many records go into one upload.
  final int batchSize;

  late final ChangeHistory _history = ChangeHistory(_db, _records);

  int get _millis => _now().toUtc().millisecondsSinceEpoch;

  /// Receives what other devices changed, then sends what changed here.
  Future<SyncResult> sync(SyncServer server) async {
    await _noteChanges();
    var received = 0;
    for (var attempt = 0; attempt < 5; attempt++) {
      final state = await _state();
      if (state == null) throw SyncJoinNeeded();
      var download = await server.download(
        after: state.sequence,
        epoch: state.epoch,
      );
      if (download.account != state.account) throw SyncJoinNeeded();
      final restarted = download.epoch != state.epoch;
      if (restarted) download = await server.download(after: 0);
      _checkFormat(download);
      received += await _receive(download, restarted: restarted);
      if (await _send(server, download.sequence) case final sent?) {
        final status = await this.status();
        return (received: received, sent: sent, conflicts: status.conflicts);
      }
    }
    throw SyncBusy();
  }

  /// Whether other devices changed nothing since the last [sync]. Unlike that,
  /// it doesn't read the whole logbook, so it is no bother to ask often. It
  /// doesn't notice what changed here.
  Future<bool> nothingNew(SyncServer server) async {
    final state = await _state();
    if (state == null) throw SyncJoinNeeded();
    final download = await server.download(
      after: state.sequence,
      epoch: state.epoch,
    );
    if (download.account != state.account) throw SyncJoinNeeded();
    if (download.epoch != state.epoch || download.changes.isNotEmpty) {
      return false;
    }
    await _db
        .update(_db.syncStateTable)
        .write(SyncStateTableCompanion(lastSyncedAt: Value(_millis)));
    return true;
  }

  /// What the pilot has to see before choosing how to [join].
  Future<SyncPreview> preview(SyncServer server) async {
    final download = await server.download(after: 0);
    _checkFormat(download);
    Map<String, int> count(Iterable<SyncKey> keys) {
      final counts = <String, int>{};
      for (final key in keys) {
        if (_records.kinds.containsKey(key.kind)) {
          counts[key.kind] = (counts[key.kind] ?? 0) + 1;
        }
      }
      return counts;
    }

    final mine = await _records.readAll();
    final online = {
      for (final change in download.changes)
        if (change.content != null) change.key: change.content!,
    };
    Object departure(String flight) {
      final row = parseContent(flight);
      return switch (row['off_blocks']) {
        final int off => off ~/ 60000,
        // Logged by its total. Without a time of day, two flights of the same
        // length on one day look alike, which is fine for a rough count.
        _ => (row['recorded_date'], row['recorded_total_minutes']),
      };
    }

    final departures = {
      for (final MapEntry(:key, :value) in mine.entries)
        if (key.kind == 'flights' && !online.containsKey(key)) departure(value),
    };
    return (
      onDevice: count(mine.keys),
      online: count(online.keys),
      flightsOnBoth: online.entries
          .where(
            (e) =>
                e.key.kind == 'flights' &&
                !mine.containsKey(e.key) &&
                departures.contains(departure(e.value)),
          )
          .length,
    );
  }

  /// Connects this device to the online copy, whatever it was connected to.
  /// Make a backup first: [JoinChoice.keepOnline] discards what is here.
  Future<SyncResult> join(SyncServer server, JoinChoice choice) async {
    final download = await server.download(after: 0);
    _checkFormat(download);
    if (choice == JoinChoice.keepOnline &&
        !download.changes.any((change) => change.content != null)) {
      throw StateError('There is no logbook online to keep');
    }
    final received = await _db.transaction(() async {
      await leave();
      return _receive(download, choice: choice);
    });
    final sent = await _send(server, download.sequence);
    // Another device was faster. This one has joined, so it can just sync.
    if (sent == null) return sync(server);
    final status = await this.status();
    return (received: received, sent: sent, conflicts: status.conflicts);
  }

  /// Forgets the online copy. Leaves both logbooks as they are.
  Future<void> leave() => _db.transaction(() async {
    await _db.delete(_db.syncBaseTable).go();
    await _db.delete(_db.syncStateTable).go();
  });

  Future<SyncStatus> status() => _db.transaction(() async {
    final state = await _state();
    if (state == null) return (waiting: 0, conflicts: 0, lastSyncedAt: null);
    final bases = await _bases();
    return (
      waiting: (await _changesToSend(bases)).length,
      conflicts: bases.values.where((row) => row.inConflict).length,
      lastSyncedAt: DateTime.fromMillisecondsSinceEpoch(
        state.lastSyncedAt,
        isUtc: true,
      ),
    );
  });

  Future<List<SyncConflict>> conflicts() => _db.transaction(() async {
    return [
      for (final MapEntry(:key, value: row) in (await _bases()).entries)
        if (row.inConflict)
          SyncConflict(
            key: key,
            mine: await _records.read(key),
            online: _known(key, row.onlineContent),
          ),
    ];
  });

  /// Settles a conflict with this device's version or the online one. The
  /// choice reaches the other devices with the next [sync].
  ///
  /// Where the entry was exported, both versions stay in its history and
  /// [reason] is kept with the change.
  Future<void> resolve(SyncKey key, {required bool keepMine, String? reason}) =>
      _write(() async {
        final row = (await _bases())[key];
        if (row == null || !row.inConflict) {
          throw StateError('Nothing to choose for ${key.kind} ${key.id}');
        }
        final mine = await _records.read(key);
        final online = _known(key, row.onlineContent);
        final RecordContent? chosen;
        if (ChangeHistory.covers(key.kind) &&
            (ChangeHistory.isExported(mine) ||
                ChangeHistory.isExported(online))) {
          chosen = _history.join(
            key,
            base: _known(key, row.content),
            mine: mine,
            online: online,
            keepMine: keepMine,
            at: _millis,
            reason: reason,
          );
        } else {
          chosen = keepMine ? mine : online;
        }
        await _agree(key, row.onlineContent);
        if (chosen == null) {
          // Deleted here already, unless it was the online side that did.
          if (mine != null) await _deleteUnlessUsed([key]);
        } else {
          if (key.kind == 'aircraft') await _matchAircraft({key: chosen});
          await _records.write(key, chosen);
        }
        await _restoreMissing(await _bases());
      });

  // ---- Receiving

  /// Runs [action] so that records can be written in any order: what refers to
  /// what is checked when it is done.
  Future<T> _write<T>(Future<T> Function() action) => _db.transaction(() async {
    await _db.customStatement('PRAGMA defer_foreign_keys = ON');
    return action();
  });

  Future<int> _receive(
    SyncDownload download, {
    JoinChoice? choice,
    bool restarted = false,
  }) => _write(() async {
    await _adoptNewFields();
    if (download.changes.isEmpty && !restarted) {
      await _saveState(download);
      return 0;
    }
    final incoming = {
      for (final change in download.changes) change.key: change,
    };
    var bases = await _bases();
    if (restarted) {
      // What the server lost is sent again as if it were new.
      for (final MapEntry(:key, value: row) in bases.entries) {
        if (row.content != null && !incoming.containsKey(key)) {
          await _agree(key, null);
        }
      }
      bases = await _bases();
    }

    final moved = await _matchAircraft({
      for (final row in bases.entries)
        if (row.key.kind == 'aircraft' && row.value.inConflict)
          row.key: ?_known(row.key, row.value.onlineContent),
      for (final change in incoming.values)
        if (change.key.kind == 'aircraft')
          change.key: ?_known(change.key, change.content),
    });
    String? remap(String? content) => content == null
        ? null
        : moved.entries.fold<String>(
            content,
            (text, id) => text.replaceAll(id.key, id.value),
          );

    final mine = await _records.readAll();
    await _dropIdentical(incoming, mine, bases, remap);

    final writes = <SyncKey, RecordContent>{};
    final deletes = <SyncKey>[];
    var received = 0;
    for (final MapEntry(:key, value: change) in incoming.entries) {
      final row = bases[key];
      final online = change.content;
      if (!_records.knows(key.kind)) {
        // From a newer app. Kept for when this one is updated.
        await _agree(key, online);
        continue;
      }
      final own = mine[key];
      final onlineKnown = _knownText(key, remap(online));
      if (own == onlineKnown) {
        await _agree(key, online);
        continue;
      }
      final base = _knownText(key, remap(row?.content));
      final joining = choice != null;
      if (restarted && row?.content != null && row!.content == online) continue;
      if (restarted && !joining && own == base) {
        // The server went back in time, so its version may be the older one.
        if (_newestWins(key)) {
          await _agree(key, online);
          continue;
        }
        await _dispute(key, null, online);
        continue;
      }
      if (!joining && own != base && onlineKnown == base) {
        // Only this device changed it. If that clashed with an online
        // version before, the version is gone again.
        await _agree(key, online);
        continue;
      }
      received++;
      final decision = joining && choice != JoinChoice.combine
          ? choice != JoinChoice.keepDevice
          : own == base || own == null && row == null
          ? true
          : _decide(key, row, base, own, onlineKnown, change.changedAt);
      switch (decision) {
        case true when online == null || onlineKnown == null:
          if (own != null &&
              ChangeHistory.covers(key.kind) &&
              ChangeHistory.isExported(parseContent(own))) {
            // Never removed, so the deletion can't be meant for this one.
            await _agree(key, null);
          } else if (own != null && joining) {
            await _agree(key, null);
          } else {
            deletes.add(key);
          }
        case true:
          await _agree(key, online);
          // What was exported from a backup is not to be overwritten either.
          final joined = choice == JoinChoice.addMissing
              ? _joinedHistory(key, null, own, onlineKnown, keepMine: false)
              : null;
          writes[key] = joined ?? parseContent(onlineKnown!);
        case false:
          await _agree(key, online);
          final joined = _joinedHistory(key, base, own, onlineKnown);
          if (joined != null) writes[key] = joined;
        case null:
          await _dispute(key, row?.content, online);
      }
    }
    if (choice == JoinChoice.keepOnline) {
      deletes.addAll(mine.keys.where((key) => incoming[key]?.content == null));
    }

    // Two aircraft may have swapped registrations, which are unique.
    for (final key in writes.keys.where((key) => key.kind == 'aircraft')) {
      await _db.customUpdate(
        "UPDATE aircraft SET registration = 'syncing ' || id WHERE id = ?",
        variables: [Variable.withString(key.id)],
      );
    }
    for (final kind in _records.order) {
      for (final MapEntry(:key, value: content) in writes.entries) {
        if (key.kind == kind) await _records.write(key, content);
      }
    }
    await _deleteUnlessUsed(deletes, always: choice == JoinChoice.keepOnline);
    await _restoreMissing(await _bases());
    await _records.tidyLicenceOrder();
    await _saveState(download);
    return received;
  });

  bool _newestWins(SyncKey key) =>
      key.kind == licenceOrderKind ||
      _records.kinds[key.kind]?.clash == ClashRule.newestWins;

  /// Both sides changed the record: true to take the online version, false to
  /// keep this device's, null to ask the pilot.
  bool? _decide(
    SyncKey key,
    SyncBaseRow? row,
    String? base,
    String? own,
    String? online,
    int changedAt,
  ) {
    if (_newestWins(key)) {
      final ownChange = row?.changedContent == (own ?? 'null')
          ? row!.changedAt ?? 0
          : 0;
      return changedAt >= ownChange;
    }
    if (own == null || online == null || !ChangeHistory.covers(key.kind)) {
      return null;
    }
    final (mine, theirs) = (parseContent(own), parseContent(online));
    if (!_history.sameFacts(key, mine, theirs)) return null;
    // Same flight, but only one was exported or their histories differ.
    if (!ChangeHistory.isExported(mine)) return true;
    return ChangeHistory.isExported(theirs) &&
        _history.newChanges(key, mine, theirs).isEmpty;
  }

  /// What this device has to have when a version is chosen without asking, or
  /// null if that is just the version. Only an exported entry has a history to
  /// mind, and only if the online copy lacks some of it when it is chosen.
  RecordContent? _joinedHistory(
    SyncKey key,
    String? base,
    String? own,
    String? online, {
    bool keepMine = true,
  }) {
    if (!ChangeHistory.covers(key.kind) || online == null) return null;
    final theirs = parseContent(online);
    final mine = own == null ? null : parseContent(own);
    final exported = ChangeHistory.isExported(theirs);
    if (keepMine
        ? !exported
        : mine == null ||
              !ChangeHistory.isExported(mine) ||
              exported && _history.newChanges(key, mine, theirs).isEmpty) {
      return null;
    }
    return _history.join(
      key,
      base: base == null ? null : parseContent(base),
      mine: mine,
      online: theirs,
      keepMine: keepMine,
      at: _millis,
    );
  }

  /// Makes an aircraft entered on two devices one. [online] are those on the
  /// other side, by registration; the ones here with the same registration
  /// take their ids. Returns the ids replaced.
  Future<Map<String, String>> _matchAircraft(
    Map<SyncKey, RecordContent> online,
  ) async {
    String normalized(Object? registration) =>
        (registration! as String).trim().toUpperCase();
    final moved = <String, String>{};
    for (final MapEntry(:key, value: content) in online.entries) {
      final registration = normalized(content['registration']);
      final here = await _db.select(_db.aircraftsTable).get();
      for (final row in here) {
        if (row.id == key.id || normalized(row.registration) != registration) {
          continue;
        }
        final renamed = online[(kind: 'aircraft', id: row.id)];
        if (renamed != null &&
            normalized(renamed['registration']) != registration) {
          continue;
        }
        moved[row.id] = key.id;
        final exists = here.any((other) => other.id == key.id);
        for (final (table, column) in [
          ('flights', 'aircraft_id'),
          if (!exists) ...[
            ('aircraft_qualification_jurisdictions', 'aircraft_id'),
            ('aircraft_required_qualifications', 'aircraft_id'),
            ('aircraft', 'id'),
          ],
        ]) {
          // The registration stays the same, so an exported flight still says
          // what it said and this is no correction.
          await _db.customUpdate(
            'UPDATE $table SET $column = ? WHERE $column = ?',
            variables: [
              Variable.withString(key.id),
              Variable.withString(row.id),
            ],
            updates: {_db.flightsTable, _db.aircraftsTable},
          );
        }
        await _db.customUpdate(
          'UPDATE flight_revisions '
          'SET changed_fields = replace(changed_fields, ?, ?)',
          variables: [Variable.withString(row.id), Variable.withString(key.id)],
          updates: {_db.flightRevisionsTable},
        );
        if (exists) await _records.delete((kind: 'aircraft', id: row.id));
      }
    }
    return moved;
  }

  /// Drops records entered here that are also new online, word for word, so
  /// that they aren't there twice.
  Future<void> _dropIdentical(
    Map<SyncKey, SyncChange> incoming,
    Map<SyncKey, String> mine,
    Map<SyncKey, SyncBaseRow> bases,
    String? Function(String?) remap,
  ) async {
    String signature(String kind, String content) {
      // The same file imported on two devices makes a batch on each.
      final parsed = parseContent(content)..remove('import_batch_id');
      return '$kind ${canonicalJson(parsed)}';
    }

    bool matches(SyncKey key, String content) =>
        (_records.kinds[key.kind]?.matchIdentical ?? false) &&
        !(ChangeHistory.covers(key.kind) &&
            ChangeHistory.isExported(parseContent(content)));

    final fresh = <String, List<SyncKey>>{};
    for (final MapEntry(:key, value: content) in mine.entries) {
      if (!incoming.containsKey(key) &&
          bases[key]?.content == null &&
          matches(key, content)) {
        (fresh[signature(key.kind, content)] ??= []).add(key);
      }
    }
    if (fresh.isEmpty) return;
    for (final MapEntry(:key, value: change) in incoming.entries) {
      final content = remap(change.content);
      if (content == null || mine.containsKey(key) || bases.containsKey(key)) {
        continue;
      }
      if (!_records.knows(key.kind)) continue;
      final known = _knownText(key, content)!;
      if (!matches(key, known)) continue;
      final same = fresh[signature(key.kind, known)];
      if (same == null || same.isEmpty) continue;
      final own = same.removeLast();
      await _records.delete(own);
      await _forget(own);
      mine.remove(own);
    }
  }

  /// Deletes [keys], each after what refers to it. One that something here
  /// still refers to stays, and goes back online.
  Future<void> _deleteUnlessUsed(
    List<SyncKey> keys, {
    bool always = false,
  }) async {
    for (final kind in _records.order.reversed) {
      for (final key in keys.where((key) => key.kind == kind)) {
        await _forget(key);
        if (always || !await _isUsed(key)) await _records.delete(key);
      }
    }
  }

  Future<bool> _isUsed(SyncKey key) async {
    for (final kind in _records.kinds.values) {
      for (final reference in kind.references) {
        if (reference.target != key.kind) continue;
        final rows = await _db
            .customSelect(
              'SELECT 1 FROM ${kind.name} '
              'WHERE ${reference.column} = ? LIMIT 1',
              variables: [Variable.withString(key.id)],
            )
            .get();
        if (rows.isNotEmpty) return true;
      }
    }
    return false;
  }

  /// Brings back what was deleted here while another device started using it.
  Future<void> _restoreMissing(Map<SyncKey, SyncBaseRow> bases) async {
    for (final kind in _records.kinds.values) {
      for (final SyncReference(:column, :target) in kind.references) {
        final targetKind = _records.kinds[target];
        if (targetKind == null) continue;
        final missing = await _db
            .customSelect(
              'SELECT DISTINCT $column AS id FROM ${kind.name} '
              'WHERE $column IS NOT NULL AND $column NOT IN '
              '(SELECT ${targetKind.id} FROM $target)',
            )
            .get();
        for (final row in missing) {
          final key = (kind: target, id: row.read<String>('id'));
          final content = bases[key]?.onlineContent ?? bases[key]?.content;
          if (content == null) continue;
          final known = _known(key, content)!;
          // An aircraft deleted and entered again is still that aircraft, with
          // its newer details.
          final again =
              target == 'aircraft' &&
              (await _matchAircraft({key: known})).isNotEmpty;
          if (!again) await _records.write(key, known);
          await _agree(key, content);
        }
      }
    }
  }

  // ---- Sending

  /// Sends what changed here. Null if the online copy moved on meanwhile.
  Future<int?> _send(SyncServer server, int sequence) async {
    final changes = await _db.transaction(() async {
      final bases = await _bases();
      for (final MapEntry(:key, value: row) in bases.entries) {
        if (!row.inConflict) continue;
        if (row.onlineContent == null) {
          // Deleted online, but something here uses it, so that is settled.
          if (await _isUsed(key)) await _forget(key);
          continue;
        }
        // The pilot can also settle it by hand, by making this device's
        // version the same as the online one.
        final own = await _records.read(key);
        if (own != null &&
            canonicalJson(own) == _knownText(key, row.onlineContent)) {
          await _agree(key, row.onlineContent);
        }
      }
      return _changesToSend(await _bases());
    });
    var at = sequence;
    for (var i = 0; i < changes.length; i += batchSize) {
      final batch = changes.sublist(
        i,
        i + batchSize < changes.length ? i + batchSize : changes.length,
      );
      final next = await server.upload(expectedSequence: at, changes: batch);
      if (next == null) return null;
      at = next;
      await _db.transaction(() async {
        for (final change in batch) {
          await _agree(change.key, change.content);
        }
        await (_db.update(
          _db.syncStateTable,
        )).write(SyncStateTableCompanion(sequence: Value(at)));
      });
    }
    return changes.length;
  }

  /// Everything that differs from what both sides last had. New and changed
  /// records come first, each after what it refers to, and deleted ones last
  /// in the opposite order, so that an upload cut short is still consistent.
  Future<List<SyncChange>> _changesToSend(
    Map<SyncKey, SyncBaseRow> bases,
  ) async {
    final mine = await _records.readAll();
    final disputed = [
      for (final row in bases.values)
        if (row.inConflict && row.onlineContent != null) row.onlineContent!,
    ];
    final result = <SyncChange>[];
    void add(SyncKey key, String? content) => result.add(
      SyncChange(
        key: key,
        content: content,
        changedAt: bases[key]?.changedAt ?? _millis,
      ),
    );
    for (final MapEntry(:key, value: own) in mine.entries) {
      final row = bases[key];
      final base = row?.content;
      if ((row?.inConflict ?? false) || base == own) continue;
      if (base == null) {
        add(key, own);
      } else if (_knownText(key, base) != own) {
        add(
          key,
          canonicalJson(
            _records.withUnknown(
              key.kind,
              parseContent(own),
              parseContent(base),
            ),
          ),
        );
      }
    }
    final deleted = [
      for (final MapEntry(:key, value: row) in bases.entries)
        if (row.content != null &&
            !row.inConflict &&
            _records.knows(key.kind) &&
            !mine.containsKey(key) &&
            // The pilot may still choose a version that needs it.
            !disputed.any((content) => content.contains(key.id)))
          key,
    ];
    for (final kind in _records.order.reversed) {
      for (final key in deleted.where((key) => key.kind == kind)) {
        add(key, null);
      }
    }
    return result;
  }

  /// Remembers when each change was first seen, where the newest one wins.
  Future<void> _noteChanges() => _db.transaction(() async {
    final bases = await _bases();
    final mine = await _records.readAll();
    for (final key in {...mine.keys, ...bases.keys}) {
      if (!_newestWins(key)) continue;
      final row = bases[key];
      final own = mine[key] ?? 'null';
      if (own == (_knownText(key, row?.content) ?? 'null') ||
          own == row?.changedContent) {
        continue;
      }
      await _db
          .into(_db.syncBaseTable)
          .insertOnConflictUpdate(
            SyncBaseTableCompanion.insert(
              kind: key.kind,
              recordId: key.id,
              changedAt: Value(_millis),
              changedContent: Value(own),
            ),
          );
    }
  });

  // ---- What is remembered between syncs

  Future<Map<SyncKey, SyncBaseRow>> _bases() async => {
    for (final row in await _db.select(_db.syncBaseTable).get())
      (kind: row.kind, id: row.recordId): row,
  };

  Future<SyncStateRow?> _state() =>
      _db.select(_db.syncStateTable).getSingleOrNull();

  Future<void> _saveState(SyncDownload download) => _db
      .into(_db.syncStateTable)
      .insertOnConflictUpdate(
        SyncStateRow(
          id: 'singleton',
          account: download.account,
          epoch: download.epoch,
          sequence: download.sequence,
          lastSyncedAt: _millis,
          knownFields: jsonEncode(_records.fields.toList()),
        ),
      );

  /// The online copy has [content] and this device goes on from there.
  Future<void> _agree(SyncKey key, String? content) => content == null
      ? _forget(key)
      : _db
            .into(_db.syncBaseTable)
            .insertOnConflictUpdate(
              SyncBaseRow(
                kind: key.kind,
                recordId: key.id,
                content: content,
                inConflict: false,
              ).toCompanion(false),
            );

  Future<void> _dispute(SyncKey key, String? base, String? online) => _db
      .into(_db.syncBaseTable)
      .insertOnConflictUpdate(
        SyncBaseRow(
          kind: key.kind,
          recordId: key.id,
          content: base,
          inConflict: true,
          onlineContent: online,
        ).toCompanion(false),
      );

  Future<void> _forget(SyncKey key) => (_db.delete(
    _db.syncBaseTable,
  )..where((t) => t.kind.equals(key.kind) & t.recordId.equals(key.id))).go();

  /// After an update of the app, fills in what it now has a place for and a
  /// newer app on another device already sent.
  Future<void> _adoptNewFields() async {
    final state = await _state();
    if (state == null) return;
    final before = (jsonDecode(state.knownFields) as List)
        .cast<String>()
        .toSet();
    final added = _records.fields.difference(before);
    if (added.isEmpty) return;
    final mine = await _records.readAll();
    for (final MapEntry(:key, value: row) in (await _bases()).entries) {
      final text = row.inConflict ? null : row.content;
      if (text == null || !_records.knows(key.kind)) continue;
      final content = _known(key, text)!;
      if (added.contains(key.kind)) {
        await _records.write(key, content);
        continue;
      }
      final own = mine[key];
      if (own == null) continue;
      final current = parseContent(own);
      RecordContent old(RecordContent of) =>
          _records.known(key.kind, of, among: before);
      final (ownOld, contentOld) = (old(current), old(content));
      final filled = {
        ...current,
        for (final MapEntry(key: name, :value) in content.entries)
          if (added.contains('${key.kind}.$name')
              ? !current.containsKey(name)
              : value is List &&
                    canonicalJson(ownOld[name]) ==
                        canonicalJson(contentOld[name]))
            name: value,
      };
      if (canonicalJson(filled) != own) await _records.write(key, filled);
    }
  }

  void _checkFormat(SyncDownload download) {
    if (download.changes.any((change) => change.format > syncFormat)) {
      throw SyncUpdateNeeded();
    }
  }

  RecordContent? _known(SyncKey key, String? content) =>
      content == null ? null : _records.known(key.kind, parseContent(content));

  String? _knownText(SyncKey key, String? content) =>
      content == null ? null : canonicalJson(_known(key, content));
}
