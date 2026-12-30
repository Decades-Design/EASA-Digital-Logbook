import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:easa_digital_log/data/database.dart';
import 'package:easa_digital_log/data/repositories/aircraft_repository.dart';
import 'package:easa_digital_log/data/repositories/flight_read_repository_drift.dart';
import 'package:easa_digital_log/data/repositories/flight_repository_drift.dart';
import 'package:easa_digital_log/data/repositories/simulator_session_repository_drift.dart';
import 'package:easa_digital_log/data/sync/crypto/account_keys.dart';
import 'package:easa_digital_log/data/sync/crypto/locked_sync_server.dart';
import 'package:easa_digital_log/data/sync/logbook_records.dart';
import 'package:easa_digital_log/data/sync/sync_engine.dart';
import 'package:easa_digital_log/data/sync/sync_server.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sodium/sodium_sumo.dart';

class Offline implements Exception {}

typedef _Record = ({int sequence, SyncChange change, LockedRecord? box});

/// The online copy, in memory.
class FakeSyncServer implements SyncServer {
  FakeSyncServer({this.account = 'account-1', this.locks});

  /// If given, everything goes through a [LockedSyncServer], and devices get
  /// only what comes out of the locked records again.
  final ({SodiumSumo sodium, AccountKeys keys})? locks;

  String account;
  String epoch = 'epoch-1';
  int sequence = 0;
  bool offline = false;

  /// Runs once, just before the next upload is looked at.
  Future<void> Function()? beforeUpload;

  /// Loses the answer to the next upload after storing it.
  bool loseAnswer = false;

  Map<SyncKey, _Record> _records = {};

  Map<SyncKey, String> get contents => {
    for (final MapEntry(:key, :value) in _records.entries)
      if (value.change.content != null) key: value.change.content!,
  };

  /// What a real server would hold, to look at or tamper with.
  List<LockedRecord> get boxes => [
    for (final record in _records.values) record.box!,
  ];

  @override
  Future<SyncDownload> download({required int after, String? epoch}) async {
    if (offline) throw Offline();
    if (locks case (:final sodium, :final keys)) {
      return LockedSyncServer(
        _Wire(this),
        sodium,
        keys,
      ).download(after: after, epoch: epoch);
    }
    return SyncDownload(
      account: account,
      epoch: this.epoch,
      sequence: sequence,
      changes: [
        for (final record in _records.values)
          if (record.sequence > after) record.change,
      ],
    );
  }

  @override
  Future<int?> upload({
    required int expectedSequence,
    required List<SyncChange> changes,
  }) {
    if (locks case (:final sodium, :final keys)) {
      return LockedSyncServer(
        _Wire(this, changes),
        sodium,
        keys,
      ).upload(expectedSequence: expectedSequence, changes: changes);
    }
    return _store(expectedSequence, changes, null);
  }

  Future<int?> _store(
    int expectedSequence,
    List<SyncChange> changes,
    List<LockedRecord>? boxes,
  ) async {
    if (offline) throw Offline();
    final hook = beforeUpload;
    beforeUpload = null;
    await hook?.call();
    if (expectedSequence != sequence) return null;
    for (final (i, change) in changes.indexed) {
      _records[change.key] = (
        sequence: ++sequence,
        change: change,
        box: boxes?[i],
      );
    }
    if (loseAnswer) {
      loseAnswer = false;
      throw Offline();
    }
    return sequence;
  }

  /// Takes a copy of the server that [restart] can go back to.
  ({int sequence, Map<SyncKey, _Record> records}) backUp() =>
      (sequence: sequence, records: {..._records});

  void restart(({int sequence, Map<SyncKey, _Record> records}) backup) {
    epoch = '$epoch again';
    sequence = backup.sequence;
    _records = backup.records;
  }
}

/// [FakeSyncServer] as the app would reach a real one: locked records only.
class _Wire implements LockedServer {
  _Wire(this._server, [this._changes = const []]);

  final FakeSyncServer _server;

  /// The same changes unlocked, for the test to compare with.
  final List<SyncChange> _changes;

  @override
  Future<LockedDownload> download({required int after}) async => (
    account: _server.account,
    epoch: _server.epoch,
    sequence: _server.sequence,
    records: [
      for (final record in _server._records.values)
        if (record.sequence > after) record.box!,
    ],
  );

  @override
  Future<int?> upload({
    required int expectedSequence,
    required List<LockedRecord> records,
  }) => _server._store(expectedSequence, _changes, records);
}

/// One device with the app on it.
class Device {
  Device(this.server, {Set<String> hidden = const {}, int batchSize = 500}) {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    addTearDown(db.close);
    updateApp(hidden: hidden, batchSize: batchSize);
  }

  final SyncServer server;
  late final db = AppDatabase(NativeDatabase.memory());
  late SyncEngine engine;
  late LogbookRecords records;

  /// What this device's clock says.
  DateTime now = DateTime.utc(2026, 12, 30, 12);

  late final flights = DriftFlightRepository(db);
  late final flightReads = DriftFlightReadRepository(db);
  late final aircraft = AircraftRepository(db);
  late final sessions = DriftSimulatorSessionRepository(db);

  /// Changes to an app that knows everything but [hidden].
  void updateApp({Set<String> hidden = const {}, int batchSize = 500}) {
    records = LogbookRecords(db, hidden: hidden);
    engine = SyncEngine(
      db,
      now: () => now,
      records: records,
      batchSize: batchSize,
    );
  }

  Future<SyncResult> sync() => engine.sync(server);

  Future<SyncResult> join([JoinChoice choice = JoinChoice.combine]) =>
      engine.join(server, choice);
}

/// Syncs until everything has reached everyone.
Future<void> syncAll(List<Device> devices) async {
  for (var round = 0; round < 2; round++) {
    for (final device in devices) {
      await device.sync();
    }
  }
}

/// Fails unless the devices and the online copy hold the same logbook, and
/// nothing is left to send.
Future<void> expectSame(List<Device> devices) async {
  final online = switch (devices.first.server) {
    final FakeSyncServer server => server.contents,
    _ => await devices.first.records.readAll(),
  };
  for (final device in devices) {
    expect(await device.records.readAll(), online);
    final status = await device.engine.status();
    expect((status.waiting, status.conflicts), (0, 0));
    expect(
      await device.db.customSelect('PRAGMA foreign_key_check').get(),
      isEmpty,
    );
  }
}
