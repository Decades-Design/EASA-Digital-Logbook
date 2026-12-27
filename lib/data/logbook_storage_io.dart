import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

import 'crash_recovery_snapshot.dart';
import 'database.dart';
import 'database_backup.dart';
import 'database_files.dart';
import 'logbook_storage.dart';

/// The real on-device database file's name. Lives alongside the platform's
/// own app-support directory (`getApplicationSupportDirectory` — not the
/// documents directory, since this file is app-internal state the pilot
/// never browses directly, backups go through #37's explicit export
/// instead).
const _dbFileName = 'easa_digital_log.sqlite';

Future<LogbookStorage> openLogbookStorage() async {
  final directory = await getApplicationSupportDirectory();
  return FileLogbookStorage(File('${directory.path}/$_dbFileName'), directory);
}

/// The logbook in [dbFile], with its copies in [directory].
class FileLogbookStorage implements LogbookStorage {
  const FileLogbookStorage(this.dbFile, this.directory);

  final File dbFile;
  final Directory directory;

  @override
  Future<AppDatabase> open() => openAppDatabase(dbFile);

  @override
  Future<Uint8List> backUp(AppDatabase db) async {
    final copy = File('${directory.path}/backup_to_save.sqlite');
    try {
      await exportDatabaseBackup(db, copy);
      return await copy.readAsBytes();
    } finally {
      if (await copy.exists()) await copy.delete();
    }
  }

  @override
  Future<StagedLogbook> stage(Stream<List<int>> backup) async {
    final (:file, :contents) = await stageBackup(backup, directory);
    return _StagedFile(file, contents, dbFile);
  }

  @override
  bool get hasReplaced => replacedLogbookFile(directory).existsSync();

  @override
  Future<StagedLogbook> stageReplaced() =>
      stage(replacedLogbookFile(directory).openRead());

  @override
  Future<void> keepReplaced(AppDatabase db) =>
      keepReplacedLogbook(db, directory);

  @override
  DateTime? get snapshotTakenAt {
    final snapshot = crashRecoverySnapshotFile(directory);
    return snapshot.existsSync() ? snapshot.lastModifiedSync() : null;
  }

  @override
  Future<void> takeSnapshot(AppDatabase db) =>
      takeCrashRecoverySnapshot(db, directory);

  @override
  Future<StagedLogbook> stageSnapshot() =>
      stage(crashRecoverySnapshotFile(directory).openRead());

  @override
  Future<void> erase() => eraseLogbookFiles(dbFile, directory);
}

class _StagedFile implements StagedLogbook {
  const _StagedFile(this._file, this.contents, this._dbFile);

  final File _file;
  final File _dbFile;

  @override
  final LogbookContents contents;

  @override
  Future<void> putInPlace() async {
    await restoreDatabaseBackup(_file, _dbFile);
    await _file.delete();
  }

  @override
  Future<void> discard() => _file.delete();
}
