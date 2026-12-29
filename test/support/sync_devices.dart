import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:easa_digital_log/data/database.dart';
import 'package:easa_digital_log/data/repositories/aircraft_repository.dart';
import 'package:easa_digital_log/data/repositories/flight_read_repository_drift.dart';
import 'package:easa_digital_log/data/repositories/flight_repository_drift.dart';
import 'package:easa_digital_log/data/repositories/simulator_session_repository_drift.dart';
import 'package:easa_digital_log/data/sync/logbook_records.dart';
import 'package:easa_digital_log/data/sync/sync_engine.dart';
import 'package:easa_digital_log/data/sync/sync_server.dart';
import 'package:flutter_test/flutter_test.dart';

class Offline implements Exception {}

/// The online copy, in memory.
class FakeSyncServer implements SyncServer {
  FakeSyncServer({this.account = 'account-1'});

  String account;
  String epoch = 'epoch-1';
  int sequence = 0;
  bool offline = false;

  /// Runs once, just before the next upload is looked at.
  Future<void> Function()? beforeUpload;

  /// Loses the answer to the next upload after storing it.
  bool loseAnswer = false;

  Map<SyncKey, ({int sequence, SyncChange change})> _records = {};

  Map<SyncKey, String> get contents => {
    for (final MapEntry(:key, :value) in _records.entries)
      if (value.change.content != null) key: value.change.content!,
  };

  @override
  Future<SyncDownload> download({required int after}) async {
    if (offline) throw Offline();
    return SyncDownload(
      account: account,
      epoch: epoch,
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
  }) async {
    if (offline) throw Offline();
    final hook = beforeUpload;
    beforeUpload = null;
    await hook?.call();
    if (expectedSequence != sequence) return null;
    for (final change in changes) {
      _records[change.key] = (sequence: ++sequence, change: change);
    }
    if (loseAnswer) {
      loseAnswer = false;
      throw Offline();
    }
    return sequence;
  }

  /// Takes a copy of the server that [restart] can go back to.
  ({int sequence, Map<SyncKey, ({int sequence, SyncChange change})> records})
  backUp() => (sequence: sequence, records: {..._records});

  void restart(
    ({int sequence, Map<SyncKey, ({int sequence, SyncChange change})> records})
    backup,
  ) {
    epoch = '$epoch again';
    sequence = backup.sequence;
    _records = backup.records;
  }
}

/// One device with the app on it.
class Device {
  Device(this.server, {Set<String> hidden = const {}, int batchSize = 500}) {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    addTearDown(db.close);
    updateApp(hidden: hidden, batchSize: batchSize);
  }

  final FakeSyncServer server;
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
  final online = devices.first.server.contents;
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
