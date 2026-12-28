import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';

import 'database.dart';
import 'database_backup.dart';
import 'open_with_backup.dart';

/// Opens [dbFile] as an [AppDatabase], guarded by [openWithBackup]. Querying
/// once (`SELECT 1`) forces drift's open-and-migrate sequence to run and
/// surface any error here, rather than lazily on whatever query a caller
/// happens to run first.
Future<AppDatabase> openAppDatabase(File dbFile) {
  return openWithBackup(dbFile, () async {
    final db = AppDatabase(NativeDatabase(dbFile));
    await db.customStatement('SELECT 1');
    return db;
  });
}

/// Writes a complete, consistent snapshot of [db] to [destination] using
/// SQLite's `VACUUM INTO`. Safe to call while [db] is open and in normal
/// use — `VACUUM INTO` reads a transactionally consistent view without
/// requiring exclusive access or a prior checkpoint, unlike a raw file copy
/// while a connection is live.
///
/// Overwrites [destination] if it already exists.
Future<void> exportDatabaseBackup(AppDatabase db, File destination) async {
  if (await destination.exists()) {
    await destination.delete();
  }
  await destination.parent.create(recursive: true);
  await db.customStatement('VACUUM INTO ?', [destination.path]);
}

/// Replaces [liveDbFile] with [backupFile]'s content.
///
/// The caller must have closed any open connection to [liveDbFile] first —
/// this operates purely on files, matching `openWithBackup`'s contract —
/// and must have already warned the user that this discards whatever is
/// currently there; this function does not ask. A file the pilot chose goes
/// through [stageBackup] first. Reopen [liveDbFile] afterwards via
/// `openAppDatabase`.
///
/// The backup is copied next to the live file and then renamed over it, so an
/// app killed halfway leaves one whole logbook or the other, never neither.
///
/// Throws [ArgumentError] if [backupFile] does not exist.
Future<void> restoreDatabaseBackup(File backupFile, File liveDbFile) async {
  if (!await backupFile.exists()) {
    throw ArgumentError.value(backupFile.path, 'backupFile', 'does not exist');
  }

  await liveDbFile.parent.create(recursive: true);
  final incoming = await backupFile.copy('${liveDbFile.path}.incoming');

  // A rollback-journal (`-journal`) or, since #90 turned on WAL mode,
  // write-ahead-log (`-wal`/`-shm`) sidecar can survive an app crash
  // mid-write. VACUUM INTO's output never has any of these, but leaving a
  // stale one next to the live file it replaces would make SQLite think a
  // crashed transaction needs recovering against data that was never
  // actually mid-write.
  await _deleteSidecars(liveDbFile);
  await incoming.rename(liveDbFile.path);
}

Future<void> _deleteSidecars(File dbFile) async {
  for (final suffix in ['-journal', '-wal', '-shm']) {
    final sidecar = File('${dbFile.path}$suffix');
    if (await sidecar.exists()) await sidecar.delete();
  }
}

/// Copies [backup] into [directory] and checks the copy with
/// [checkBackupCopy]. Throws [BackupRejected] when it cannot be used.
Future<({File file, LogbookContents contents})> stageBackup(
  Stream<List<int>> backup,
  Directory directory,
) async {
  final staged = File('${directory.path}/restore_candidate.sqlite');
  await _deleteSidecars(staged);
  var usable = false;
  try {
    final header = BytesBuilder();
    final writer = await staged.open(mode: FileMode.write);
    try {
      await for (final chunk in checkedBackup(backup)) {
        if (header.isEmpty) header.add(chunk);
        await writer.writeFrom(chunk);
      }
    } finally {
      await writer.close();
    }
    final contents = await checkBackupCopy(
      NativeDatabase(staged),
      version: schemaVersionOf(header.takeBytes()),
    );
    usable = true;
    return (file: staged, contents: contents);
  } finally {
    if (!usable) {
      await _deleteSidecars(staged);
      if (await staged.exists()) await staged.delete();
    }
  }
}

/// The logbook the last restore replaced, kept so that it can be undone.
File replacedLogbookFile(Directory directory) =>
    File('${directory.path}/before_restore.sqlite');

/// Keeps [db] as [replacedLogbookFile], replacing the one before it only once
/// the new copy is complete.
Future<void> keepReplacedLogbook(AppDatabase db, Directory directory) async {
  final incoming = File('${directory.path}/before_restore.incoming.sqlite');
  await exportDatabaseBackup(db, incoming);
  await incoming.rename(replacedLogbookFile(directory).path);
}

/// Deletes the logbook in [liveDbFile] and every copy of it the app keeps in
/// [directory], for a pilot who asked for all their data to be erased.
///
/// Not the tombstone of a deleted flight: rule 4's append-only history is for
/// changes to a record that is kept, and here the whole record goes, revisions
/// included. The connection must be closed first.
///
/// The live file goes last. Stopped halfway, the app still opens on the
/// logbook, which shows the pilot that it has to be done again.
Future<void> eraseLogbookFiles(File liveDbFile, Directory directory) async {
  final liveName = liveDbFile.uri.pathSegments.last;
  final copies = [
    await for (final entry in directory.list())
      // Every file made of a logbook, sidecars included, has this in its name.
      if (entry is File)
        if (entry.uri.pathSegments.last case final name
            when name.contains('.sqlite') && name != liveName)
          entry,
  ];
  for (final copy in copies) {
    await copy.delete();
  }
  if (await liveDbFile.exists()) await liveDbFile.delete();
}
