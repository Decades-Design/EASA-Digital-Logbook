import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';

import '../domain/model/calendar_date.dart';
import '../domain/model/utc_instant.dart';
import 'database.dart';

/// #37: user-facing backup/restore of the whole logbook. Distinct from
/// `open_with_backup.dart`, which is an internal, migration-scoped safety
/// net with no restore UI and no retention story (see ADR-0010) — that one
/// protects a single `openAppDatabase` call; this one is what a pilot
/// invokes deliberately, from `BackupScreen`.
///
/// **Format decision (see `docs/adr/0011-backup-format.md`): the backup
/// *is* an ordinary SQLite file, produced by `VACUUM INTO`.** The live
/// database already is the complete legal record — every flight, every
/// `flight_revisions` row, every draft/committed/tombstoned state, all
/// reference data — so no separate export format is needed to satisfy "full
/// export including revision history and entry states." Versioning is free
/// too: SQLite's own `user_version` pragma is drift's `schemaVersion`, so an
/// old backup restored years from now runs through the exact migration
/// framework (#36) that already exists to open an old on-device database.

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

/// What a logbook file holds, for telling two of them apart.
typedef LogbookContents = ({int flightCount, CalendarDate? lastFlight});

/// Counts the flights in [db], leaving out deleted ones.
Future<LogbookContents> readLogbookContents(AppDatabase db) async {
  final row = await db
      .customSelect(
        'SELECT COUNT(*) AS flights, MAX(off_blocks) AS latest FROM flights '
        'WHERE tombstoned_at IS NULL',
      )
      .getSingle();
  final latest = row.read<int?>('latest');
  return (
    flightCount: row.read<int>('flights'),
    lastFlight: latest == null
        ? null
        : CalendarDate.fromUtcInstant(
            UtcInstant.fromDateTime(
              DateTime.fromMillisecondsSinceEpoch(latest, isUtc: true),
            ),
          ),
  );
}

/// Why a file cannot be restored, in words for the pilot.
class BackupRejected implements Exception {
  const BackupRejected(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Copies [backupFile] into [directory] and opens the copy the way the app
/// will, bringing an older backup up to date. What comes back is known to work
/// before the live logbook is touched. Throws [BackupRejected] otherwise.
Future<({File file, LogbookContents contents})> stageBackup(
  File backupFile,
  Directory directory,
) async {
  final version = await _schemaVersionOf(backupFile);
  final staged = File('${directory.path}/restore_candidate.sqlite');
  await _deleteSidecars(staged);
  await backupFile.copy(staged.path);

  // Drift warns about a second database because two on one file can clash.
  // This one is on a file of its own.
  final warned = driftRuntimeOptions.dontWarnAboutMultipleDatabases;
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  final db = AppDatabase(NativeDatabase(staged));
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = warned;
  var usable = false;
  try {
    // Opening it anyway would relabel it with this build's version, and the
    // next newer build would then fail to open it.
    if (version > db.schemaVersion) {
      throw const BackupRejected(
        'This backup was made by a newer version of the app. Update the app, '
        'then try again.',
      );
    }
    try {
      final contents = await readLogbookContents(db);
      if (!await isDatabaseHealthy(db)) throw _notABackup;
      usable = true;
      return (file: staged, contents: contents);
    } catch (_) {
      throw _notABackup;
    }
  } finally {
    await db.close();
    if (!usable) {
      await _deleteSidecars(staged);
      await staged.delete();
    }
  }
}

const _notABackup = BackupRejected(
  'This file is not a logbook backup, or it is damaged.',
);

/// The schema version in [file]'s SQLite header (file format §1.3: the
/// "user version" is the 4-byte big-endian integer at offset 60). Read from
/// the bytes because opening the file would already migrate it, and would
/// turn an empty database into an empty logbook.
Future<int> _schemaVersionOf(File file) async {
  final Uint8List header;
  try {
    final reader = await file.open();
    try {
      header = await reader.read(100);
    } finally {
      await reader.close();
    }
  } on FileSystemException {
    throw const BackupRejected('This file could not be read.');
  }
  const magic = 'SQLite format 3\x00';
  if (header.length < 100 ||
      String.fromCharCodes(header, 0, magic.length) != magic) {
    throw _notABackup;
  }
  final version = ByteData.sublistView(header).getUint32(60);
  if (version == 0) throw _notABackup;
  return version;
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

/// Whether a backup reminder should be shown, given the last successful
/// backup time ([lastBackupAt], `null` if none has ever been taken) and the
/// current time.
///
/// Pure decision logic only: `BackupReminder` shows it, and
/// `backupTimesProvider` remembers when.
bool isBackupOverdue(
  DateTime? lastBackupAt,
  DateTime now, {
  Duration interval = const Duration(days: 30),
}) {
  if (lastBackupAt == null) {
    return true;
  }
  return now.difference(lastBackupAt) >= interval;
}
