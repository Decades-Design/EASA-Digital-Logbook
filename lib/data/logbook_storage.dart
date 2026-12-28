import 'dart:typed_data';

import 'database.dart';
import 'database_backup.dart';

/// Where the logbook is kept, with the copies of it that the app makes: files
/// on a phone (`logbook_storage_io.dart`), the browser's own storage on the web
/// (`logbook_storage_web.dart`).
abstract interface class LogbookStorage {
  /// Opens the logbook, creating an empty one the first time. When an upgrade
  /// from an older version fails, what was there before it is kept.
  Future<AppDatabase> open();

  /// The whole logbook as one file. [db] stays open and in use.
  Future<Uint8List> backUp(AppDatabase db);

  /// Makes a copy of [backup] ready to replace the logbook, and checks that it
  /// works. Throws [BackupRejected] when it cannot be used.
  Future<StagedLogbook> stage(Stream<List<int>> backup);

  /// Whether [stageReplaced] has something to go back to.
  bool get hasReplaced;

  /// The logbook the last restore replaced, for undoing it.
  Future<StagedLogbook> stageReplaced();

  /// Keeps [db] for [stageReplaced], before something replaces it.
  Future<void> keepReplaced(AppDatabase db);

  /// When [takeSnapshot] last worked, or null if there is no snapshot.
  DateTime? get snapshotTakenAt;

  /// Keeps a copy of a logbook known to be healthy, for the recovery screen.
  /// Never throws: a failed snapshot is no reason to block the app.
  Future<void> takeSnapshot(AppDatabase db);

  /// The copy from [takeSnapshot].
  Future<StagedLogbook> stageSnapshot();

  /// Deletes the logbook and every copy of it. It must be closed first.
  Future<void> erase();
}

/// A checked copy of a logbook, waiting for the pilot's go-ahead.
abstract interface class StagedLogbook {
  LogbookContents get contents;

  /// Replaces the logbook with this one. The logbook must be closed first.
  /// Stopped halfway, one whole logbook or the other is there, never neither.
  Future<void> putInPlace();

  Future<void> discard();
}

/// Why this device or browser cannot keep a logbook right now, in words for
/// the pilot. Nothing is wrong with the logbook itself.
class LogbookStorageUnavailable implements Exception {
  const LogbookStorageUnavailable(this.message);

  final String message;

  @override
  String toString() => message;
}
