import 'dart:convert';
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';

import '../sync_server.dart';
import 'account_keys.dart';

/// Everything a server gets to know about one record: that it exists, about
/// how long it is, and when it changed. Not even what kind of record it is, or
/// that it was deleted.
class LockedRecord {
  const LockedRecord({
    required this.id,
    required this.after,
    required this.box,
  });

  final String id;

  /// The `expectedSequence` it was uploaded with. Bound into [box].
  final int after;
  final Uint8List box;
}

typedef LockedDownload = ({
  String account,
  String epoch,
  int sequence,
  List<LockedRecord> records,
});

/// What a real server has to offer. As in [SyncServer], whose rules about
/// sequences and refusing apply here, but with nothing it could read.
abstract interface class LockedServer {
  Future<LockedDownload> download({required int after});

  Future<int?> upload({
    required int expectedSequence,
    required List<LockedRecord> records,
  });
}

/// The online copy has something in it that none of the pilot's devices put
/// there like that. Nothing of the download is used.
class SyncTampered implements Exception {}

/// Locks everything before it goes to [_server], and unlocks what comes back.
class LockedSyncServer implements SyncServer {
  LockedSyncServer(this._server, this._sodium, this._keys);

  final LockedServer _server;
  final Sodium _sodium;
  final AccountKeys _keys;

  /// The first byte of a record: how the rest is to be read.
  static const _version = 1;

  /// Lengths are rounded up to a multiple of this, or they would tell a flight
  /// from an aircraft, and one with remarks from one without.
  static const _padding = 256;

  @override
  Future<SyncDownload> download({required int after, String? epoch}) async {
    final download = await _server.download(after: after);
    if (download.account != _keys.account) throw SyncTampered();
    // Numbers from before a restore of the server prove nothing about records
    // stored after it.
    final sameCount = epoch == null || epoch == download.epoch;
    if (sameCount && download.sequence < after) throw SyncTampered();
    return SyncDownload(
      account: download.account,
      epoch: download.epoch,
      sequence: download.sequence,
      changes: [
        if (sameCount)
          for (final record in download.records) _unlock(record, after: after),
      ],
    );
  }

  @override
  Future<int?> upload({
    required int expectedSequence,
    required List<SyncChange> changes,
  }) => _server.upload(
    expectedSequence: expectedSequence,
    records: lock(changes, expectedSequence),
  );

  /// Locks [changes] for an upload that expects [expectedSequence].
  List<LockedRecord> lock(List<SyncChange> changes, int expectedSequence) => [
    for (final change in changes) _lock(change, expectedSequence),
  ];

  LockedRecord _lock(SyncChange change, int after) {
    final id = _keys.recordId(change.key.kind, change.key.id);
    final content = utf8.encode(
      jsonEncode({
        'kind': change.key.kind,
        'id': change.key.id,
        'content': change.content,
        'changedAt': change.changedAt,
        'format': change.format,
      }),
    );
    final box = _keys.seal(_sodium.pad(content, _padding), [
      _version,
      id,
      after,
    ]);
    return LockedRecord(
      id: id,
      after: after,
      box: Uint8List.fromList([_version, ...box]),
    );
  }

  SyncChange _unlock(LockedRecord record, {required int after}) {
    if (record.box.isEmpty) throw SyncTampered();
    if (record.box.first > _version) return _fromNewerApp;
    // Whoever changed the record had seen at least what this device has. An
    // older version of it, sent again as if it were new, had not.
    if (record.after < after) throw SyncTampered();
    final Uint8List padded;
    try {
      padded = _keys.unseal(Uint8List.sublistView(record.box, 1), [
        _version,
        record.id,
        record.after,
      ]);
    } on WrongSecret {
      throw SyncTampered();
    }
    final json =
        jsonDecode(utf8.decode(_sodium.unpad(padded, _padding)))
            as Map<String, Object?>;
    return SyncChange(
      key: (kind: json['kind']! as String, id: json['id']! as String),
      content: json['content'] as String?,
      changedAt: json['changedAt']! as int,
      format: json['format']! as int,
    );
  }

  /// Makes the engine say that the app needs an update.
  static const _fromNewerApp = SyncChange(
    key: (kind: '', id: ''),
    content: null,
    changedAt: 0,
    format: syncFormat + 1,
  );
}
