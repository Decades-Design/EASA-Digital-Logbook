import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:drift/drift.dart';
import 'package:drift/wasm.dart';
import 'package:flutter/foundation.dart';
import 'package:sqlite3/wasm.dart';
import 'package:web/web.dart' as web;

import 'database.dart';
import 'database_backup.dart';
import 'logbook_storage.dart';

/// SQLite itself, built for the browser. `web/sqlite3.wasm` comes from the
/// release of the `sqlite3` package that pubspec.lock names, and has to be
/// replaced when that version changes (see README.md).
final _sqliteUri = Uri.parse('sqlite3.wasm');

/// The IndexedDB database that holds the app's files, and its only store.
const _databaseName = 'digilog';
const _storeName = 'files';

/// Held by the tab that has the logbook open.
const _lockName = 'digilog';

const _live = '/easa_digital_log.sqlite';
const _copy = '/copy.sqlite';
const _replaced = '/before_restore.sqlite';
const _snapshot = '/crash_recovery_backup.sqlite';
const _snapshotTime = '/crash_recovery_backup.taken';

/// Everything that can be in IndexedDB.
const _savedFiles = {_live, _replaced, _snapshot, _snapshotTime};

Future<BrowserLogbookStorage>? _opened;

/// One for the life of the page, because the page keeps its tab lock and
/// everything read from the browser's storage.
Future<LogbookStorage> openLogbookStorage() async {
  try {
    return await (_opened ??= BrowserLogbookStorage._create());
  } catch (_) {
    _opened = null;
    rethrow;
  }
}

/// The logbook as a SQLite file in the browser's IndexedDB.
///
/// SQLite works on the file in memory. Each time it commits, [_Files] puts the
/// whole file in IndexedDB as one IndexedDB transaction, so a page closed at
/// any moment leaves the logbook from before a change or after it, and a save
/// that failed is made good by the next. A logbook is a few megabytes, which
/// takes milliseconds. This takes the place of the phone's WAL and
/// `synchronous = FULL` (ADR-0013), which do nothing here.
class BrowserLogbookStorage implements LogbookStorage {
  BrowserLogbookStorage._(this._files);

  _Files _files;

  static Future<BrowserLogbookStorage> _create() async {
    // Two tabs would each write their own copy over the other's.
    await _lockThisTab();
    unawaited(_askToKeepStorage());
    return BrowserLogbookStorage._(await _loadFiles());
  }

  static Future<_Files> _loadFiles() async {
    try {
      return await _Files.load();
    } catch (error) {
      debugPrint('opening the browser storage failed: $error');
      throw const LogbookStorageUnavailable(
        'This browser did not let the app store a logbook. A private window '
        'or a browser that blocks site data can cause this.',
      );
    }
  }

  @override
  Future<AppDatabase> open() async {
    final header = _files.read(_live);
    final db = AppDatabase(_files.openLive());
    try {
      if (header != null && schemaVersionOf(header) > db.schemaVersion) {
        throw const LogbookStorageUnavailable(
          'This logbook was last used with a newer version of the app. Open '
          'it with that version.',
        );
      }
      // An upgrade is many commits, so it is only kept once it is complete.
      _files.savesCommits = false;
      await db.customStatement('SELECT 1');
      _files.savesCommits = true;
      await _files.save({_live});
      return db;
    } catch (_) {
      // Forgets what a failed upgrade did, by going back to what IndexedDB has.
      _files = await _loadFiles();
      rethrow;
    }
  }

  @override
  Future<Uint8List> backUp(AppDatabase db) async {
    try {
      await _copyInto(_copy, db);
      return _files.read(_copy)!;
    } finally {
      _files.delete(_copy);
    }
  }

  /// See `exportDatabaseBackup`, the same thing on a phone. The copy is only
  /// in memory until it is saved.
  Future<void> _copyInto(String name, AppDatabase db) async {
    _files.delete(name);
    await db.customStatement('VACUUM INTO ?', [name]);
  }

  @override
  Future<StagedLogbook> stage(Stream<List<int>> backup) async {
    final bytes = BytesBuilder();
    await checkedBackup(backup).forEach(bytes.add);
    return _stageBytes(bytes.takeBytes());
  }

  Future<StagedLogbook> _stageBytes(Uint8List backup) async {
    final version = schemaVersionOf(backup);
    final trial = _files.openTrial(backup);
    final contents = await checkBackupCopy(trial.executor, version: version);
    return _StagedBytes(this, trial.read(), contents);
  }

  @override
  bool get hasReplaced => _files.has(_replaced);

  @override
  Future<StagedLogbook> stageReplaced() => _stageBytes(_files.read(_replaced)!);

  @override
  Future<void> keepReplaced(AppDatabase db) async {
    await _copyInto(_replaced, db);
    await _files.save({_replaced});
  }

  @override
  DateTime? get snapshotTakenAt {
    final time = _files.read(_snapshotTime);
    return time == null || !_files.has(_snapshot)
        ? null
        : DateTime.parse(utf8.decode(time));
  }

  @override
  Future<void> takeSnapshot(AppDatabase db) async {
    try {
      await _copyInto(_snapshot, db);
      _files.write(
        _snapshotTime,
        utf8.encode(DateTime.now().toUtc().toIso8601String()),
      );
      await _files.save({_snapshot, _snapshotTime});
    } catch (error) {
      debugPrint('takeSnapshot failed (non-fatal): $error');
    }
  }

  @override
  Future<StagedLogbook> stageSnapshot() => _stageBytes(_files.read(_snapshot)!);

  @override
  Future<void> erase() async {
    _savedFiles.forEach(_files.delete);
    await _files.save(_savedFiles);
  }
}

class _StagedBytes implements StagedLogbook {
  const _StagedBytes(this._storage, this._bytes, this.contents);

  final BrowserLogbookStorage _storage;
  final Uint8List _bytes;

  @override
  final LogbookContents contents;

  @override
  Future<void> putInPlace() async {
    _storage._files.write(_live, _bytes);
    await _storage._files.save({_live});
  }

  @override
  Future<void> discard() async {}
}

/// The app's files, in memory for SQLite and saved to IndexedDB.
final class _Files extends BaseVirtualFileSystem {
  _Files._(this._sqlite, this._store) : super(name: 'digilog');

  static Future<_Files> load() async {
    final sqlite = await WasmSqlite3.loadFromUrl(_sqliteUri);
    final store = await _openStore();
    final files = _Files._(sqlite, store);
    final saved = store.transaction(_storeName.toJS).objectStore(_storeName);
    await Future.wait([
      for (final name in _savedFiles)
        _completed(saved.get(name.toJS)).then((bytes) {
          if (bytes != null) files.write(name, (bytes as JSUint8Array).toDart);
        }),
    ]);
    sqlite.registerVirtualFileSystem(files, makeDefault: true);
    return files;
  }

  static Future<web.IDBDatabase> _openStore() async {
    final request = web.window.indexedDB.open(_databaseName, 1);
    request.onupgradeneeded = (web.Event _) {
      (request.result as web.IDBDatabase).createObjectStore(_storeName);
    }.toJS;
    return await _completed(request) as web.IDBDatabase;
  }

  static Future<JSAny?> _completed(web.IDBRequest request) {
    final completer = Completer<JSAny?>();
    request
      ..onsuccess = ((web.Event _) => completer.complete(request.result)).toJS
      ..onerror = ((web.Event _) => completer.completeError(
        StateError('IndexedDB: ${request.error?.message}'),
      )).toJS;
    return completer.future;
  }

  final WasmSqlite3 _sqlite;
  final web.IDBDatabase _store;
  final _memory = InMemoryFileSystem();
  var _trials = 0;

  /// Whether a commit to the logbook is saved at once.
  bool savesCommits = true;

  /// The last save that a commit started.
  Future<void> _lastCommit = Future.value();

  /// Completes when IndexedDB has every commit made so far.
  Future<void> commitsSaved() => _lastCommit;

  /// Saves [names] as they are now, all or none of them. One that does not
  /// exist is deleted from IndexedDB too.
  Future<void> save(Set<String> names) {
    // "strict" waits for the disk instead of the operating system's cache.
    // IndexedDB runs these in the order they were made.
    final transaction = _store.transaction(
      _storeName.toJS,
      'readwrite',
      web.IDBTransactionOptions(durability: 'strict'),
    );
    final completer = Completer<void>();
    void failed(web.Event _) {
      if (completer.isCompleted) return;
      completer.completeError(
        StateError('The browser did not save: ${transaction.error?.message}'),
      );
    }

    transaction
      ..oncomplete = ((web.Event _) => completer.complete()).toJS
      ..onerror = failed.toJS
      ..onabort = failed.toJS;
    final files = transaction.objectStore(_storeName);
    for (final name in names) {
      if (read(name) case final bytes?) {
        files.put(bytes.toJS, name.toJS);
      } else {
        files.delete(name.toJS);
      }
    }
    return completer.future;
  }

  bool has(String name) => _memory.xAccess(name, 0) != 0;

  Uint8List? read(String name) => has(name) ? _readFrom(_memory, name) : null;

  void write(String name, Uint8List bytes) {
    delete(name);
    _writeTo(_memory, name, bytes);
  }

  void delete(String name) {
    for (final file in [name, '$name-journal']) {
      if (has(file)) _memory.xDelete(file, 0);
    }
  }

  QueryExecutor openLive() => WasmDatabase.opened(
    _sqlite.open(_live),
  ).interceptWith(_WaitForSaves(this));

  /// Opens [bytes] as a database of its own, in memory only. `read` returns
  /// what it holds once it is closed.
  ({QueryExecutor executor, Uint8List Function() read}) openTrial(
    Uint8List bytes,
  ) {
    const name = '/trial.sqlite';
    final memory = InMemoryFileSystem(name: 'trial${_trials++}');
    _sqlite.registerVirtualFileSystem(memory);
    _writeTo(memory, name, bytes);
    return (
      executor: WasmDatabase.opened(_sqlite.open(name, vfs: memory.name)),
      read: () => _readFrom(memory, name),
    );
  }

  @override
  int xAccess(String path, int flags) => _memory.xAccess(path, flags);

  /// Deleting the journal is how SQLite commits (atomic commit §3.11): the
  /// logbook in memory is complete at this moment, whatever else is waiting.
  @override
  void xDelete(String path, int syncDir) {
    _memory.xDelete(path, syncDir);
    if (path == '$_live-journal' && savesCommits) {
      _lastCommit = save({_live})..ignore();
    }
  }

  @override
  String xFullPathName(String path) => _memory.xFullPathName(path);

  @override
  XOpenResult xOpen(Sqlite3Filename path, int flags) =>
      _memory.xOpen(path, flags);

  @override
  void xSleep(Duration duration) {}
}

Uint8List _readFrom(VirtualFileSystem files, String name) {
  final file = files.xOpen(Sqlite3Filename(name), 0).file;
  final bytes = Uint8List(file.xFileSize());
  file
    ..xRead(bytes, 0)
    ..xClose();
  return bytes;
}

void _writeTo(VirtualFileSystem files, String name, Uint8List bytes) {
  files.xOpen(Sqlite3Filename(name), SqlFlag.SQLITE_OPEN_CREATE).file
    ..xWrite(bytes, 0)
    ..xClose();
}

/// Holds back each answer until the browser has saved what it changed, and
/// turns a failed save into a failed statement.
class _WaitForSaves extends QueryInterceptor {
  _WaitForSaves(this._files);

  final _Files _files;

  Future<T> _then<T>(Future<T> work) async {
    final result = await work;
    await _files.commitsSaved();
    return result;
  }

  @override
  Future<void> commitTransaction(TransactionExecutor inner) =>
      _then(super.commitTransaction(inner));

  @override
  Future<void> rollbackTransaction(TransactionExecutor inner) =>
      _then(super.rollbackTransaction(inner));

  @override
  Future<void> runBatched(
    QueryExecutor executor,
    BatchedStatements statements,
  ) => _then(super.runBatched(executor, statements));

  @override
  Future<void> runCustom(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) => _then(super.runCustom(executor, statement, args));

  @override
  Future<int> runInsert(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) => _then(super.runInsert(executor, statement, args));

  @override
  Future<int> runDelete(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) => _then(super.runDelete(executor, statement, args));

  @override
  Future<int> runUpdate(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) => _then(super.runUpdate(executor, statement, args));

  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) => _then(super.runSelect(executor, statement, args));

  @override
  Future<void> close(QueryExecutor inner) => _then(super.close(inner));
}

/// Holds a lock until the page closes, so that only one tab uses the logbook.
Future<void> _lockThisTab() async {
  if (!web.window.isSecureContext) {
    // Browsers have no locks outside of one.
    throw const LogbookStorageUnavailable(
      'The app has to be opened at an address that starts with https:// or '
      'http://localhost.',
    );
  }
  // A page being reloaded can hold on to its lock for a moment.
  for (var attempt = 0; attempt < 10; attempt++) {
    if (await _tryLock()) return;
    await Future<void>.delayed(const Duration(milliseconds: 200));
  }
  throw const LogbookStorageUnavailable(
    'The app is already open in another tab or window of this browser. Close '
    'it there, then try again.',
  );
}

Future<bool> _tryLock() {
  final locked = Completer<bool>();
  JSPromise<JSAny?>? onLock(web.Lock? lock) {
    locked.complete(lock != null);
    // The lock lasts for as long as this promise is open.
    return lock == null ? null : Completer<JSAny?>().future.toJS;
  }

  web.window.navigator.locks.request(
    _lockName,
    web.LockOptions(ifAvailable: true),
    onLock.toJS,
  );
  return locked.future;
}

/// Asks the browser not to clear the logbook when the disk runs low.
Future<void> _askToKeepStorage() async {
  try {
    final kept = await web.window.navigator.storage.persist().toDart;
    debugPrint('browser storage protected: ${kept.toDart}');
  } catch (error) {
    debugPrint('asking for lasting storage failed: $error');
  }
}
