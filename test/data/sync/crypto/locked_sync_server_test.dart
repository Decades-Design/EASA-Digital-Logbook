import 'dart:convert';
import 'dart:typed_data';

import 'package:easa_digital_log/data/sync/crypto/account_keys.dart';
import 'package:easa_digital_log/data/sync/crypto/locked_sync_server.dart';
import 'package:easa_digital_log/data/sync/sync_server.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sodium/sodium_sumo.dart';

/// Hands back exactly what the test puts in it.
class _Server implements LockedServer {
  String account = 'account-1';
  String epoch = 'epoch-1';
  int sequence = 0;
  List<LockedRecord> records = [];

  @override
  Future<LockedDownload> download({required int after}) async =>
      (account: account, epoch: epoch, sequence: sequence, records: records);

  @override
  Future<int?> upload({
    required int expectedSequence,
    required List<LockedRecord> records,
  }) async {
    this.records = records;
    return sequence = expectedSequence + records.length;
  }
}

SyncChange _change(
  String? content, {
  String kind = 'flights',
  String id = '01JGABCDEFGHJKMNPQRSTVWXYZ',
}) =>
    SyncChange(key: (kind: kind, id: id), content: content, changedAt: 1234567);

void main() {
  late SodiumSumo sodium;
  late AccountKeys keys;
  late _Server server;
  late LockedSyncServer locked;

  setUpAll(() async => sodium = await SodiumSumoInit.init());
  setUp(() {
    keys = AccountKeys.create(sodium, 'account-1');
    server = _Server();
    locked = LockedSyncServer(server, sodium, keys);
  });

  Future<List<LockedRecord>> upload(
    List<SyncChange> changes, {
    int expected = 0,
  }) async {
    await locked.upload(expectedSequence: expected, changes: changes);
    return server.records;
  }

  final tampered = throwsA(isA<SyncTampered>());

  test('gives back what was sent', () async {
    await upload([
      _change('{"remarks":"Żuraw ✈"}'),
      _change(null, kind: 'aircrafts'),
    ]);
    final download = await locked.download(after: 0);
    expect(download.sequence, 2);
    final [flight, aircraft] = download.changes;
    expect(flight.key, _change('').key);
    expect(flight.content, '{"remarks":"Żuraw ✈"}');
    expect((flight.changedAt, flight.format), (1234567, syncFormat));
    expect(aircraft.key.kind, 'aircrafts');
    expect(aircraft.content, isNull);
  });

  test('the server sees no kind, id, content or deletion, nor an exact '
      'length', () async {
    final records = await upload([
      _change('{"remarks":"secret"}'),
      _change('{"remarks":""}', kind: 'aircrafts'),
      _change(null, id: '01JGABCDEFGHJKMNPQRSTVWXY0'),
    ]);
    for (final record in records) {
      final seen = record.id + latin1.decode(record.box);
      for (final word in ['flights', 'aircrafts', '01JG', 'secret', 'null']) {
        expect(seen, isNot(contains(word)));
      }
    }
    expect({for (final record in records) record.box.length}, hasLength(1));
    expect({for (final record in records) record.id}, hasLength(3));
  });

  test('a record keeps its name, and another account has another', () async {
    final [first] = await upload([_change('a')]);
    final [second] = await upload([_change('b')], expected: 1);
    expect(second.id, first.id);
    final other = AccountKeys.create(sodium, 'account-1');
    expect(other.recordId('flights', _change('').key.id), isNot(first.id));
  });

  test('refuses a record that was changed, renamed or renumbered', () async {
    final [a, b] = await upload([_change('a'), _change('b', id: 'other')]);
    for (final record in [
      LockedRecord(
        id: a.id,
        after: a.after,
        box: Uint8List.fromList(a.box)..last ^= 1,
      ),
      LockedRecord(id: a.id, after: a.after, box: b.box),
      LockedRecord(id: a.id, after: a.after + 1, box: a.box),
      LockedRecord(id: a.id, after: a.after, box: Uint8List(0)),
      LockedRecord(id: a.id, after: a.after, box: Uint8List(1)..[0] = 1),
    ]) {
      server.records = [record];
      await expectLater(locked.download(after: 0), tampered);
    }
  });

  test('refuses an old version sent again as new, and a server gone '
      'back', () async {
    final old = await upload([_change('a')]);
    await upload([_change('b')], expected: 1);
    server
      ..records = old
      ..sequence = 3;
    await expectLater(locked.download(after: 2, epoch: 'epoch-1'), tampered);
    server
      ..records = []
      ..sequence = 1;
    await expectLater(locked.download(after: 2, epoch: 'epoch-1'), tampered);
  });

  test('a restored server is not tampering: it is asked again', () async {
    await upload([_change('a')], expected: 5);
    server.epoch = 'epoch-2';
    final download = await locked.download(after: 9, epoch: 'epoch-1');
    expect(download.epoch, 'epoch-2');
    expect(download.changes, isEmpty);
    expect((await locked.download(after: 0)).changes, hasLength(1));
  });

  test('refuses the online copy of another account', () async {
    await upload([_change('a')]);
    server.account = 'account-2';
    await expectLater(locked.download(after: 0), tampered);
  });

  test('a record locked in a way of the future asks for an update', () async {
    final [record] = await upload([_change('a')]);
    server.records = [
      LockedRecord(id: record.id, after: 0, box: record.box..[0] = 2),
    ];
    final [change] = (await locked.download(after: 0)).changes;
    expect(change.format, greaterThan(syncFormat));
  });
}
