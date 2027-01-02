/// What syncing needs from the place the online copy is kept: `online/` has the
/// real one, behind the lock in `crypto/`.
///
/// The server orders every change of one pilot by a single number. An upload
/// says up to which number the device is informed and is refused if there is
/// anything newer, so no device can overwrite what it hasn't seen.
abstract interface class SyncServer {
  /// Every record changed after [after], each once, as it is now. Deleted ones
  /// are included, without content. 0 gives everything.
  ///
  /// [after] was counted in [epoch]. If the online copy is in another one by
  /// now, the changes mean nothing: ask again from 0.
  Future<SyncDownload> download({required int after, String? epoch});

  /// Stores all of [changes], or none and returns null if the online copy has
  /// moved past [expectedSequence]. Otherwise returns its new sequence.
  Future<int?> upload({
    required int expectedSequence,
    required List<SyncChange> changes,
  });
}

class SyncDownload {
  const SyncDownload({
    required this.account,
    required this.epoch,
    required this.sequence,
    required this.changes,
  });

  /// Identifies the online copy. Another one means another logbook.
  final String account;

  /// Changes when the server itself was put back to an earlier state, after
  /// which sequence numbers say nothing about what a device has seen.
  final String epoch;

  final int sequence;
  final List<SyncChange> changes;
}

/// One record of the logbook, with its kind and id.
typedef SyncKey = ({String kind, String id});

/// One record as a device sent it. The kind, id and content are for other
/// devices only: they are to be encrypted before they reach a server.
class SyncChange {
  const SyncChange({
    required this.key,
    required this.content,
    required this.changedAt,
    this.format = syncFormat,
  });

  final SyncKey key;

  /// Canonical JSON, or null if the record was deleted.
  final String? content;

  /// When the device noticed the change, in milliseconds since 1970 UTC.
  final int changedAt;

  /// The [syncFormat] a device needs to read this.
  final int format;
}

/// Raised only when an older app could misread what this one sends. A new
/// column or table needs no raise: an older app keeps those it doesn't know
/// and sends them back. A new value in an existing column does, and so does a
/// new field inside a JSON column, which an older app would drop on editing.
///
/// 2: `EngineType.hybrid`, and `certificatedSingleEngine` in a simulator.
/// 3: a licence in training, which an older app would take as held.
const int syncFormat = 3;
