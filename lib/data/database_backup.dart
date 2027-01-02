import 'dart:async';
import 'dart:typed_data';

import 'package:drift/drift.dart' show QueryExecutor, driftRuntimeOptions;

import '../domain/model/calendar_date.dart';
import '../domain/model/utc_instant.dart';
import 'database.dart';

/// #37: user-facing backup/restore of the whole logbook. Distinct from
/// `open_with_backup.dart`, which is an internal, migration-scoped safety
/// net with no restore UI and no retention story (see ADR-0010) — that one
/// protects a single `openAppDatabase` call; this one is what a pilot
/// invokes deliberately, from `BackupScreen`. What works on files is in
/// `database_files.dart`.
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

/// What a logbook file holds, for telling two of them apart.
typedef LogbookContents = ({
  int flightCount,
  CalendarDate? lastFlight,

  /// Imported flights that still need information.
  int incompleteCount,
  int sessionCount,
});

/// Counts the entries in [db], leaving out deleted ones.
Future<LogbookContents> readLogbookContents(AppDatabase db) async {
  final row = await db
      .customSelect(
        'SELECT COUNT(*) AS flights, MAX(off_blocks) AS latest, '
        '(SELECT COUNT(*) FROM incomplete_flights) AS incomplete, '
        '(SELECT COUNT(*) FROM simulator_sessions '
        'WHERE tombstoned_at IS NULL) AS sessions '
        'FROM flights WHERE tombstoned_at IS NULL',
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
    incompleteCount: row.read<int>('incomplete'),
    sessionCount: row.read<int>('sessions'),
  );
}

/// Why a file cannot be restored, in words for the pilot.
class BackupRejected implements Exception {
  const BackupRejected(this.message);

  final String message;

  @override
  String toString() => message;
}

const _notABackup = BackupRejected(
  'This file is not a logbook backup, or it is damaged.',
);

/// Passes on the bytes of [backup] once its first ones show that it is a
/// database, so that a video chosen by mistake is never read to the end.
/// Throws [BackupRejected] otherwise.
Stream<List<int>> checkedBackup(Stream<List<int>> backup) async* {
  final readable = backup.handleError(
    (Object _) => throw const BackupRejected('This file could not be read.'),
  );
  final start = BytesBuilder();
  var checked = false;
  await for (final chunk in readable) {
    if (checked) {
      yield chunk;
      continue;
    }
    start.add(chunk);
    if (start.length < _headerLength) continue;
    schemaVersionOf(start.toBytes());
    checked = true;
    yield start.takeBytes();
  }
  if (!checked) throw _notABackup;
}

const _headerLength = 100;

/// The schema version in a logbook file's SQLite header (file format §1.3: the
/// "user version" is the 4-byte big-endian integer at offset 60). Read from
/// the bytes because opening the file would already migrate it, and would
/// turn an empty database into an empty logbook.
int schemaVersionOf(Uint8List header) {
  const magic = 'SQLite format 3\x00';
  if (header.length < _headerLength ||
      String.fromCharCodes(header, 0, magic.length) != magic) {
    throw _notABackup;
  }
  final version = ByteData.sublistView(header).getUint32(60);
  if (version == 0) throw _notABackup;
  return version;
}

/// Opens a copy of a backup the way the app will, bringing an older one up to
/// date, and closes it again. What passes is known to work before the live
/// logbook is touched. Throws [BackupRejected] otherwise.
Future<LogbookContents> checkBackupCopy(
  QueryExecutor copy, {
  required int version,
}) async {
  final db = openSecondDatabase(copy);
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
      return contents;
    } catch (_) {
      throw _notABackup;
    }
  } finally {
    await db.close();
  }
}

/// Drift warns about a second database because two on one file can clash.
/// This is for one on a file of its own.
AppDatabase openSecondDatabase(QueryExecutor executor) {
  final warned = driftRuntimeOptions.dontWarnAboutMultipleDatabases;
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  try {
    return AppDatabase(executor);
  } finally {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = warned;
  }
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
