import 'dart:convert';

import '../database.dart';
import '../ulid.dart';
import 'logbook_records.dart';
import 'sync_server.dart';

/// Joins two versions of a flight or simulator session of which at least one
/// was exported.
///
/// An exported entry is never overwritten (CLAUDE.md rule 4), so the two
/// histories become one: the online one stays as it is, this device's changes
/// follow it, and a last change leads to the version the pilot chose. Both
/// versions stay in it whichever that is.
class ChangeHistory {
  ChangeHistory(this._db, this._records);

  final AppDatabase _db;
  final LogbookRecords _records;

  static bool covers(String kind) =>
      kind == 'flights' || kind == 'simulator_sessions';

  static bool isExported(RecordContent? content) =>
      content?['committed_at'] != null;

  static bool _isDeleted(RecordContent content) =>
      content['tombstoned_at'] != null;

  /// Whether the two say the same about the flight, however they came to it.
  bool sameFacts(SyncKey key, RecordContent a, RecordContent b) =>
      _isDeleted(a) == _isDeleted(b) &&
      _changes(
        {..._facts(key, a)}..remove('tombstonedAt'),
        {..._facts(key, b)}..remove('tombstonedAt'),
      ).isEmpty;

  /// The changes in [mine] that [online] doesn't have.
  List<RecordContent> newChanges(
    SyncKey key,
    RecordContent mine,
    RecordContent online,
  ) {
    final seen = {for (final r in _revisions(key, online)) r['id']};
    return [
      for (final r in _revisions(key, mine))
        if (!seen.contains(r['id'])) r,
    ];
  }

  /// The version chosen, on top of everything that happened to either. [base]
  /// is what the devices last agreed on, and null in [mine] or [online] stands
  /// for a deleted draft. At least one of the two was exported.
  RecordContent join(
    SyncKey key, {
    required RecordContent? base,
    required RecordContent? mine,
    required RecordContent? online,
    required bool keepMine,
    required int at,
    String? reason,
  }) {
    if (!isExported(online)) {
      final chain = _Chain(this, key, mine!, at: at);
      if (keepMine) return mine;
      return online == null
          ? chain.delete(reason)
          : chain.change(online, reason);
    }
    final chain = _Chain(this, key, online!, at: at);
    if (mine == null) return keepMine ? chain.delete(reason) : online;
    if (!isExported(mine)) {
      return keepMine ? chain.change(mine, reason) : online;
    }

    final added = newChanges(key, mine, online);
    // Deleting it here was not a vote against what was corrected elsewhere.
    if (keepMine &&
        base != null &&
        _isDeleted(mine) &&
        !_isDeleted(base) &&
        added.every((revision) => revision['kind'] != 'edit') &&
        sameFacts(key, base, {...mine}..remove('tombstoned_at'))) {
      final deletion = added.lastOrNull;
      return chain.delete(
        deletion?['reason'] as String? ?? reason,
        id: deletion?['id'] as String?,
      );
    }
    if (added.isEmpty) {
      chain.change(mine, reason);
    } else {
      chain.append(added, mine);
    }
    return keepMine ? chain.content : chain.change(online, reason);
  }

  // From here on, a version's facts are a flat map in the form that a
  // flight's revisions keep old values in.

  Map<String, Object?> _facts(SyncKey key, RecordContent content) {
    if (key.kind != 'flights') {
      return {
        'session': content['session'],
        'tombstonedAt': content['tombstoned_at'],
      };
    }
    final row = _db.flightsTable.map(_records.fullRow(key, content)).toJson()
      ..remove('committedAt')
      ..remove('sealedByExportId')
      ..remove('importBatchId');
    return {
      ...row,
      'route': [
        for (final leg in _rows(content, 'flight_route_legs'))
          leg['identifier'],
      ],
      'approaches': [
        for (final approach in _rows(content, 'flight_approaches'))
          {
            'type': approach['type'],
            'aerodromeIcao': approach['aerodrome_icao'],
            'runway': approach['runway'],
            'count': approach['count'],
            'flownOnInstruments': switch (approach['flown_on_instruments']) {
              final int answer => answer == 1,
              _ => null,
            },
          },
      ],
    };
  }

  /// The facts before [last], the latest changes that led to [content].
  Map<String, Object?> _factsBefore(
    SyncKey key,
    RecordContent content,
    Iterable<RecordContent> last,
  ) {
    final facts = _facts(key, content);
    for (final revision in last.toList().reversed) {
      if (key.kind == 'flights') {
        facts.addAll(parseContent(revision['changed_fields']! as String));
      } else {
        facts['session'] = revision['before'];
        // Never edited while deleted, so only these two change it.
        if (revision['kind'] == 'remove') facts['tombstonedAt'] = null;
        if (revision['kind'] == 'restore') {
          facts['tombstonedAt'] = revision['recorded_at'];
        }
      }
    }
    return facts;
  }

  /// The values in [before] that [after] replaces.
  static Map<String, Object?> _changes(
    Map<String, Object?> before,
    Map<String, Object?> after,
  ) => {
    for (final MapEntry(:key, :value) in before.entries)
      if (canonicalJson(value) != canonicalJson(after[key])) key: value,
  };

  static List<RecordContent> _rows(RecordContent content, String table) =>
      ((content[table] as List?) ?? const []).cast<RecordContent>();

  static String _table(SyncKey key) => key.kind == 'flights'
      ? 'flight_revisions'
      : 'simulator_session_revisions';

  static List<RecordContent> _revisions(SyncKey key, RecordContent content) =>
      _rows(content, _table(key));
}

/// An exported entry being changed, one kept revision at a time.
class _Chain {
  _Chain(this._history, this._key, this.content, {required this.at});

  final ChangeHistory _history;
  final SyncKey _key;
  final int at;
  RecordContent content;

  /// Strictly later than the last change: history is replayed by time.
  int _later(int time) {
    final revisions = ChangeHistory._revisions(_key, content);
    final last =
        (revisions.lastOrNull?['recorded_at'] ?? content['committed_at'])!
            as int;
    return time > last ? time : last + 1;
  }

  /// [version]'s facts, still sealed by the same export, with [revision] added.
  RecordContent _put(RecordContent version, RecordContent? revision) {
    final table = ChangeHistory._table(_key);
    final revisions = [...ChangeHistory._revisions(_key, content), ?revision];
    return content =
        {
          ...version,
          'committed_at': content['committed_at'],
          'sealed_by_export_id': content['sealed_by_export_id'],
          'import_batch_id': ?content['import_batch_id'],
          table: revisions,
        }..removeWhere(
          (name, value) => value == null || name == table && revisions.isEmpty,
        );
  }

  RecordContent change(RecordContent version, String? reason, {String? id}) {
    final before = _history._facts(_key, content);
    final after = _history._facts(_key, version);
    final time = _later(at);
    return _put(
      version,
      _revision(
        before,
        after,
        id: id ?? generateUlid(),
        at: time,
        reason: reason,
      ),
    );
  }

  RecordContent delete(String? reason, {String? id}) =>
      ChangeHistory._isDeleted(content)
      ? content
      : change({...content, 'tombstoned_at': _later(at)}, reason, id: id);

  /// Adds the changes another device made on its way to [version].
  void append(List<RecordContent> added, RecordContent version) {
    final facts = _history._facts(_key, content);
    var rest = added;
    if (version['sealed_by_export_id'] != content['sealed_by_export_id']) {
      // Each device made its own PDF, perhaps not of the same version. The one
      // these changes started from was asserted too, so it stays visible.
      final exported = _history._factsBefore(_key, version, added);
      _put(
        content,
        _revision(
          facts,
          exported,
          id: generateUlid(),
          at: _later(version['committed_at']! as int),
          reason: 'As exported on another device',
        ),
      );
    } else {
      // The first change replaces other values here than it did there.
      final first = added.first;
      rest = added.sublist(1);
      _put(
        content,
        _revision(
          facts,
          _history._factsBefore(_key, version, rest),
          id: first['id']! as String,
          at: _later(first['recorded_at']! as int),
          reason: first['reason'] as String?,
        ),
      );
    }
    for (final revision in rest) {
      _put(content, {
        ...revision,
        'recorded_at': _later(revision['recorded_at']! as int),
      });
    }
    _put(version, null);
  }

  /// Null if nothing changes.
  RecordContent? _revision(
    Map<String, Object?> before,
    Map<String, Object?> after, {
    required String id,
    required int at,
    required String? reason,
  }) {
    final changes = ChangeHistory._changes(before, after);
    if (changes.isEmpty) return null;
    final isFlight = _key.kind == 'flights';
    final (was, now) = (before['tombstonedAt'], after['tombstonedAt']);
    return {
      'id': id,
      'recorded_at': at,
      'kind': was == null && now != null
          ? (isFlight ? 'tombstone' : 'remove')
          : was != null && now == null
          ? 'restore'
          : 'edit',
      'reason': ?reason,
      if (isFlight)
        'changed_fields': jsonEncode(changes)
      else
        'before': before['session'],
    };
  }
}
