import 'package:drift/drift.dart' show Value;
import 'package:easa_digital_log/data/database.dart';
import 'package:easa_digital_log/data/repositories/custom_goal_repository.dart';
import 'package:easa_digital_log/data/repositories/licence_repository.dart';
import 'package:easa_digital_log/data/repositories/held_rating_repository.dart';
import 'package:easa_digital_log/data/repositories/starting_totals_repository.dart';
import 'package:easa_digital_log/data/sync/sync_engine.dart';
import 'package:easa_digital_log/data/sync/sync_server.dart';
import 'package:easa_digital_log/domain/experience/custom_goal.dart';
import 'package:easa_digital_log/domain/model/aircraft.dart';
import 'package:easa_digital_log/domain/model/calendar_date.dart';
import 'package:easa_digital_log/domain/model/flight.dart';
import 'package:easa_digital_log/domain/model/flight_duration.dart';
import 'package:easa_digital_log/domain/model/pilot_capacity.dart';
import 'package:easa_digital_log/domain/model/utc_instant.dart';
import 'package:easa_digital_log/domain/pilot_record/held_rating.dart';
import 'package:easa_digital_log/domain/pilot_record/licence.dart';
import 'package:easa_digital_log/domain/repository/simulator_session_repository.dart';
import 'package:easa_digital_log/domain/totals/starting_totals.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/export_flight.dart';
import '../../support/sample_sessions.dart';
import '../../support/sync_devices.dart';

const _cessna = Aircraft(
  registration: 'SP-ABC',
  manufacturer: 'Cessna',
  model: '152',
  category: AircraftCategory.aeroplane,
  engineType: EngineType.piston,
  engineCount: 1,
  operatingSurface: OperatingSurface.land,
  requiresMultiCrew: false,
);

Flight _flight({
  String remarks = '',
  int day = 1,
  List<String> route = const ['EPWA', 'EPKK'],
}) => Flight(
  aircraftRegistration: 'SP-ABC',
  route: route,
  prePlannedNavigation: false,
  offBlocks: UtcInstant.utc(2026, 6, day, 10),
  onBlocks: UtcInstant.utc(2026, 6, day, 11),
  capacity: const PilotCapacity(
    commandAuthority: true,
    soleManipulator: true,
    soleOccupant: true,
    multiPilotOperation: false,
    additionalCrewRequiredByRule: false,
    actingAsInstructor: false,
    actingAsExaminer: false,
    picusClaimed: false,
    picInterventionNotRequired: false,
  ),
  carryingPassengers: false,
  takeoffs: const CircuitCounts(dayFullStop: 1),
  landings: const CircuitCounts(dayFullStop: 1),
  ifrFlightPlanFiled: false,
  actualInstrumentTime: FlightDuration.zero,
  simulatedInstrumentTime: FlightDuration.zero,
  approaches: const [],
  holdingProceduresCount: 0,
  trackingPerformed: false,
  remarks: remarks,
);

extension on Device {
  Future<FlightRow?> row(String id) => (db.select(
    db.flightsTable,
  )..where((t) => t.id.equals(id))).getSingleOrNull();

  Future<String?> remarks(String id) async => (await row(id))?.remarks;

  /// Remarks, deletion and reason after each step of a flight's history,
  /// oldest first.
  Future<List<(String, String, String?)>> history(String id) async => [
    for (final entry in (await flightReads.revisionHistory(
      id,
    ))!.entries.reversed)
      (entry.kind.name, entry.after.remarks, entry.reason),
  ];

  Future<int> count(String table) async =>
      (await db.customSelect('SELECT count(*) AS n FROM $table').getSingle())
          .read<int>('n');
}

SyncKey _flightKey(String id) => (kind: 'flights', id: id);

void main() {
  late FakeSyncServer server;
  late Device phone;
  late Device computer;
  late String aircraftId;
  late String flightId;

  setUp(() async {
    server = FakeSyncServer();
    phone = Device(server);
    computer = Device(server);
    aircraftId = await phone.aircraft.upsert(_cessna);
    flightId = await phone.flights.createDraft(
      _flight(remarks: 'first'),
      aircraftId: aircraftId,
    );
    await phone.join();
    await computer.join();
  });

  Future<void> exportOnPhone() async {
    await exportFlight(phone.db, flightId);
    await syncAll([phone, computer]);
  }

  group('without a clash', () {
    test('a second device gets the logbook', () async {
      expect(await computer.remarks(flightId), 'first');
      await expectSame([phone, computer]);
    });

    test('nothing is sent when nothing changed', () async {
      final before = server.sequence;
      expect(await phone.sync(), (received: 0, sent: 0, conflicts: 0));
      expect(server.sequence, before);
    });

    test('different flights changed on two devices both arrive', () async {
      final other = await computer.flights.createDraft(
        _flight(day: 2, remarks: 'second'),
        aircraftId: aircraftId,
      );
      await phone.flights.updateDraft(flightId, _flight(remarks: 'changed'));
      await syncAll([phone, computer]);
      expect(await phone.remarks(other), 'second');
      expect(await computer.remarks(flightId), 'changed');
      await expectSame([phone, computer]);
    });

    test('a route changed alone arrives', () async {
      await phone.flights.updateDraft(
        flightId,
        _flight(remarks: 'first', route: const ['EPWA', 'EPGD', 'EPKK']),
      );
      await syncAll([phone, computer]);
      expect(
        [
          for (final leg
              in await computer.db
                  .select(computer.db.flightRouteLegsTable)
                  .get())
            leg.identifier,
        ],
        const ['EPWA', 'EPGD', 'EPKK'],
      );
    });

    test('a draft deleted on one device goes from the other', () async {
      await phone.flights.deleteDraft(flightId);
      await syncAll([phone, computer]);
      expect(await computer.row(flightId), isNull);
      await expectSame([phone, computer]);
    });

    test('both devices making the same change ask nothing', () async {
      for (final device in [phone, computer]) {
        await device.flights.updateDraft(flightId, _flight(remarks: 'same'));
      }
      await syncAll([phone, computer]);
      await expectSame([phone, computer]);
    });
  });

  group('without signal', () {
    test(
      'changes wait, and the last sync and their number are known',
      () async {
        server.offline = true;
        final synced = phone.now;
        phone.now = phone.now.add(const Duration(hours: 5));
        await phone.flights.updateDraft(flightId, _flight(remarks: 'offline'));
        await expectLater(phone.sync(), throwsA(isA<Offline>()));
        expect(await phone.engine.status(), (
          waiting: 1,
          conflicts: 0,
          lastSyncedAt: synced,
        ));
        server.offline = false;
        await syncAll([phone, computer]);
        expect(await computer.remarks(flightId), 'offline');
      },
    );

    test('losing the answer to an upload sends nothing twice', () async {
      await phone.flights.updateDraft(flightId, _flight(remarks: 'sent'));
      server.loseAnswer = true;
      await expectLater(phone.sync(), throwsA(isA<Offline>()));
      await syncAll([phone, computer]);
      expect(await computer.remarks(flightId), 'sent');
      await expectSame([phone, computer]);
    });

    test('an upload cut short leaves a logbook that others can use', () async {
      final slow = Device(server, batchSize: 1);
      final id = await slow.aircraft.upsert(
        _cessna.copyWith(registration: 'SP-NEW'),
      );
      for (var day = 3; day < 6; day++) {
        await slow.flights.createDraft(_flight(day: day), aircraftId: id);
      }
      var uploads = 0;
      Future<void> cut() async {
        if (++uploads == 3) {
          server.offline = true;
          throw Offline();
        }
        server.beforeUpload = cut;
      }

      server.beforeUpload = cut;
      await expectLater(slow.join(), throwsA(isA<Offline>()));
      server.offline = false;
      await computer.sync();
      expect(await computer.count('flights'), 2);
      await syncAll([slow, phone, computer]);
      expect(await computer.count('flights'), 4);
      await expectSame([slow, phone, computer]);
    });

    test('a device that was overtaken catches up first', () async {
      await phone.flights.updateDraft(flightId, _flight(remarks: 'phone'));
      final other = await computer.flights.createDraft(
        _flight(day: 2),
        aircraftId: aircraftId,
      );
      server.beforeUpload = () async => computer.sync();
      await phone.sync();
      expect(await phone.row(other), isNotNull);
      await syncAll([phone, computer]);
      await expectSame([phone, computer]);
    });
  });

  group('a draft changed on both', () {
    setUp(() async {
      await computer.flights.updateDraft(flightId, _flight(remarks: 'theirs'));
      await phone.flights.updateDraft(flightId, _flight(remarks: 'mine'));
      await computer.sync();
    });

    test('is asked about, and the rest keeps syncing', () async {
      final other = await phone.flights.createDraft(
        _flight(day: 2),
        aircraftId: aircraftId,
      );
      expect((await phone.sync()).conflicts, 1);
      await computer.sync();
      expect(await computer.row(other), isNotNull);
      expect(await phone.remarks(flightId), 'mine');
      expect(await computer.remarks(flightId), 'theirs');
      final conflict = (await phone.engine.conflicts()).single;
      expect(conflict.key, _flightKey(flightId));
      expect(conflict.mine!['remarks'], 'mine');
      expect(conflict.online!['remarks'], 'theirs');
      expect(conflict.exported, isFalse);
    });

    for (final (keepMine, kept) in [(true, 'mine'), (false, 'theirs')]) {
      test('and the choice of $kept reaches both', () async {
        await phone.sync();
        await phone.engine.resolve(_flightKey(flightId), keepMine: keepMine);
        await syncAll([phone, computer]);
        expect(await phone.remarks(flightId), kept);
        await expectSame([phone, computer]);
      });
    }

    test('stays asked, with the newest version, until answered', () async {
      await phone.sync();
      await computer.flights.updateDraft(flightId, _flight(remarks: 'later'));
      await computer.sync();
      await phone.sync();
      final conflict = (await phone.engine.conflicts()).single;
      expect(conflict.online!['remarks'], 'later');
      expect(await phone.remarks(flightId), 'mine');
    });

    test('is settled when the pilot makes them the same by hand', () async {
      await phone.sync();
      await phone.flights.updateDraft(flightId, _flight(remarks: 'theirs'));
      await syncAll([phone, computer]);
      await expectSame([phone, computer]);
    });
  });

  group('a draft deleted on one and changed on the other', () {
    for (final deletedOnPhone in [true, false]) {
      for (final keepMine in [true, false]) {
        test('deleted ${deletedOnPhone ? 'here' : 'online'}, keeping '
            '${keepMine ? 'mine' : 'theirs'}', () async {
          final (deleting, editing) = deletedOnPhone
              ? (phone, computer)
              : (computer, phone);
          await deleting.flights.deleteDraft(flightId);
          await editing.flights.updateDraft(flightId, _flight(remarks: 'kept'));
          await computer.sync();
          await phone.sync();
          // Until it is answered, the flight is still on the other device.
          expect(await editing.remarks(flightId), 'kept');
          final conflict = (await phone.engine.conflicts()).single;
          expect(conflict.mine == null, deletedOnPhone);
          expect(conflict.online == null, !deletedOnPhone);

          await phone.engine.resolve(_flightKey(flightId), keepMine: keepMine);
          await syncAll([phone, computer]);
          expect(
            await computer.remarks(flightId),
            deletedOnPhone == keepMine ? null : 'kept',
          );
          await expectSame([phone, computer]);
        });
      }
    }
  });

  group('an exported flight', () {
    test('arrives with its export and its history', () async {
      await exportFlight(phone.db, flightId);
      await phone.flights.updateCommitted(
        flightId,
        _flight(remarks: 'corrected'),
        reason: 'typo',
      );
      await syncAll([phone, computer]);
      expect(await computer.history(flightId), [
        ('commit', 'first', null),
        ('edit', 'corrected', 'typo'),
      ]);
      expect(await computer.count('export_records'), 1);
      await expectSame([phone, computer]);
    });

    for (final (keepMine, kept) in [(true, 'mine'), (false, 'theirs')]) {
      test('corrected on both keeps both in its history, with $kept in '
          'force', () async {
        await exportOnPhone();
        await computer.flights.updateCommitted(
          flightId,
          _flight(remarks: 'theirs'),
          reason: 'theirs',
        );
        await phone.flights.updateCommitted(
          flightId,
          _flight(remarks: 'mine 1', route: const ['EPWA', 'EPGD']),
          reason: 'mine',
        );
        await phone.flights.updateCommitted(
          flightId,
          _flight(remarks: 'mine', route: const ['EPWA', 'EPGD']),
          reason: 'mine again',
        );
        await computer.sync();
        await phone.sync();
        expect((await phone.engine.conflicts()).single.exported, isTrue);

        await phone.engine.resolve(
          _flightKey(flightId),
          keepMine: keepMine,
          reason: 'chosen',
        );
        await syncAll([phone, computer]);
        final expected = [
          ('commit', 'first', null),
          ('edit', 'theirs', 'theirs'),
          ('edit', 'mine 1', 'mine'),
          ('edit', 'mine', 'mine again'),
          if (!keepMine) ('edit', 'theirs', 'chosen'),
        ];
        for (final device in [phone, computer]) {
          expect(await device.history(flightId), expected);
          expect(await device.remarks(flightId), kept);
        }
        final entries = (await computer.flightReads.revisionHistory(
          flightId,
        ))!.entries.reversed.toList();
        expect(entries[1].after.route, const ['EPWA', 'EPKK']);
        expect(entries[2].before!.route, const ['EPWA', 'EPKK']);
        expect(entries[2].after.route, const ['EPWA', 'EPGD']);
        await expectSame([phone, computer]);
      });
    }

    test('deleted is marked deleted everywhere, never removed', () async {
      await exportOnPhone();
      await phone.flights.tombstone(flightId, reason: 'not mine');
      await syncAll([phone, computer]);
      expect((await computer.row(flightId))!.tombstonedAt, isNotNull);
      expect(await computer.history(flightId), hasLength(2));
      await expectSame([phone, computer]);
    });

    test('deleted here and corrected online keeps the correction in its '
        'history either way', () async {
      await exportOnPhone();
      await computer.flights.updateCommitted(
        flightId,
        _flight(remarks: 'theirs'),
      );
      await phone.flights.tombstone(flightId, reason: 'not mine');
      await computer.sync();
      await phone.sync();
      await phone.engine.resolve(_flightKey(flightId), keepMine: true);
      await syncAll([phone, computer]);
      expect(await computer.history(flightId), [
        ('commit', 'first', null),
        ('edit', 'theirs', null),
        ('tombstone', 'theirs', 'not mine'),
      ]);
      await expectSame([phone, computer]);
    });

    test('deleted on both keeps corrections that were taken back', () async {
      await exportOnPhone();
      await computer.flights.tombstone(flightId);
      for (final remarks in ['wrong', 'first']) {
        await phone.flights.updateCommitted(
          flightId,
          _flight(remarks: remarks),
        );
      }
      await phone.flights.tombstone(flightId);
      await computer.sync();
      await syncAll([phone, computer]);
      expect([
        for (final (_, remarks, _) in await computer.history(flightId)) remarks,
      ], contains('wrong'));
      await expectSame([phone, computer]);
    });

    test('exported on both in different versions keeps both', () async {
      await computer.flights.updateDraft(flightId, _flight(remarks: 'theirs'));
      await exportFlight(computer.db, flightId);
      await exportFlight(phone.db, flightId);
      await phone.flights.updateCommitted(flightId, _flight(remarks: 'mine'));
      await computer.sync();
      await phone.sync();
      await phone.engine.resolve(_flightKey(flightId), keepMine: true);
      await syncAll([phone, computer]);
      expect(await computer.history(flightId), [
        ('commit', 'theirs', null),
        ('edit', 'first', 'As exported on another device'),
        ('edit', 'mine', null),
      ]);
      await expectSame([phone, computer]);
    });

    test('the same correction on both asks nothing', () async {
      await exportOnPhone();
      for (final device in [phone, computer]) {
        await device.flights.updateCommitted(
          flightId,
          _flight(remarks: 'same'),
        );
      }
      await syncAll([phone, computer]);
      expect(await phone.history(flightId), hasLength(2));
      await expectSame([phone, computer]);
    });

    test('is never removed because the other side lost it', () async {
      await exportOnPhone();
      await server.upload(
        expectedSequence: server.sequence,
        changes: [
          SyncChange(key: _flightKey(flightId), content: null, changedAt: 0),
        ],
      );
      await syncAll([phone, computer]);
      expect(await phone.row(flightId), isNotNull);
      expect(await computer.row(flightId), isNotNull);
      await expectSame([phone, computer]);
    });
  });

  group('exported on one while changed on the other', () {
    for (final exportedOnPhone in [true, false]) {
      for (final keepEdit in [true, false]) {
        test('exported ${exportedOnPhone ? 'here' : 'online'}, '
            '${keepEdit ? 'making' : 'dropping'} the correction', () async {
          final (exporting, editing) = exportedOnPhone
              ? (phone, computer)
              : (computer, phone);
          await exportFlight(exporting.db, flightId);
          await editing.flights.updateDraft(flightId, _flight(remarks: 'edit'));
          await computer.sync();
          await phone.sync();
          expect((await phone.engine.conflicts()).single.exported, isTrue);
          await phone.engine.resolve(
            _flightKey(flightId),
            keepMine: keepEdit != exportedOnPhone,
            reason: 'was wrong',
          );
          await syncAll([phone, computer]);
          for (final device in [phone, computer]) {
            expect((await device.row(flightId))!.sealedByExportId, isNotNull);
            expect(await device.history(flightId), [
              ('commit', 'first', null),
              if (keepEdit) ('edit', 'edit', 'was wrong'),
            ]);
          }
          await expectSame([phone, computer]);
        });
      }
    }

    test('exported on both without other changes asks nothing', () async {
      await exportFlight(phone.db, flightId);
      await exportFlight(computer.db, flightId);
      await syncAll([phone, computer]);
      expect(await phone.count('export_records'), 2);
      await expectSame([phone, computer]);
    });

    test('exported here and deleted online can be kept or marked '
        'deleted', () async {
      await computer.flights.deleteDraft(flightId);
      await exportFlight(phone.db, flightId);
      await computer.sync();
      await phone.sync();
      await phone.engine.resolve(
        _flightKey(flightId),
        keepMine: false,
        reason: 'never flown',
      );
      await syncAll([phone, computer]);
      expect(await computer.history(flightId), [
        ('commit', 'first', null),
        ('tombstone', 'first', 'never flown'),
      ]);
      await expectSame([phone, computer]);
    });
  });

  group('simulator sessions', () {
    late String id;

    setUp(() async {
      id = await phone.sessions.create(plainSession);
      await syncAll([phone, computer]);
    });

    test('changed on both are asked about', () async {
      await computer.sessions.update(
        id,
        plainSession.copyWith(remarks: 'theirs'),
      );
      await phone.sessions.update(id, plainSession.copyWith(remarks: 'mine'));
      await computer.sync();
      expect((await phone.sync()).conflicts, 1);
      await phone.engine.resolve((
        kind: 'simulator_sessions',
        id: id,
      ), keepMine: true);
      await syncAll([phone, computer]);
      expect((await computer.sessions.find(id))!.session.remarks, 'mine');
      await expectSame([phone, computer]);
    });

    test('corrected on both after an export keep both versions', () async {
      final export = await phone.db
          .into(phone.db.exportRecordsTable)
          .insertReturning(
            const ExportRecordRow(
              id: 'export',
              format: 'x',
              rangeFrom: '2026-01-01',
              rangeTo: '2026-12-31',
              exportedAt: 1,
            ),
          );
      await phone.sessions.sealForExport(ids: [id], exportRecordId: export.id);
      await syncAll([phone, computer]);
      await computer.sessions.update(
        id,
        plainSession.copyWith(remarks: 'theirs'),
      );
      await phone.sessions.update(id, plainSession.copyWith(remarks: 'mine 1'));
      await phone.sessions.update(id, plainSession.copyWith(remarks: 'mine 2'));
      await computer.sync();
      await phone.sync();
      await phone.engine.resolve(
        (kind: 'simulator_sessions', id: id),
        keepMine: false,
        reason: 'chosen',
      );
      await syncAll([phone, computer]);
      final revisions = await computer.sessions.revisions(id);
      expect(
        [for (final r in revisions) (r.kind, r.before.remarks)],
        [
          (SessionRevisionKind.edit, 'mine 2'),
          (SessionRevisionKind.edit, 'mine 1'),
          (SessionRevisionKind.edit, 'theirs'),
          (SessionRevisionKind.edit, plainSession.remarks),
        ],
      );
      expect((await phone.sessions.find(id))!.session.remarks, 'theirs');
      await expectSame([phone, computer]);
    });
  });

  group('the same aircraft added on both', () {
    final other = _cessna.copyWith(registration: 'SP-XYZ');

    test('becomes one, with the flights of both', () async {
      final theirs = await computer.aircraft.upsert(other);
      final mine = await phone.aircraft.upsert(other);
      await computer.flights.createDraft(_flight(day: 2), aircraftId: theirs);
      final flown = await phone.flights.createDraft(
        _flight(day: 3),
        aircraftId: mine,
      );
      await exportFlight(phone.db, flown);
      await phone.flights.updateCommitted(flown, _flight(day: 3, remarks: 'x'));
      await computer.sync();
      await syncAll([phone, computer]);
      expect(await phone.count('aircraft'), 2);
      expect((await phone.row(flown))!.aircraftId, theirs);
      expect(await phone.history(flown), hasLength(2));
      await expectSame([phone, computer]);
    });

    test('is asked about if the details differ', () async {
      final theirs = await computer.aircraft.upsert(other);
      final mine = await phone.aircraft.upsert(
        other.copyWith(registration: 'sp-xyz ', model: '152 II'),
      );
      final flown = await phone.flights.createDraft(
        _flight(day: 3),
        aircraftId: mine,
      );
      await computer.sync();
      expect((await phone.sync()).conflicts, 1);
      expect((await phone.aircraft.find(theirs))!.model, '152 II');
      await phone.engine.resolve((
        kind: 'aircraft',
        id: theirs,
      ), keepMine: false);
      await syncAll([phone, computer]);
      expect((await phone.aircraft.find(theirs))!.model, '152');
      expect(await computer.row(flown), isNotNull);
      await expectSame([phone, computer]);
    });

    test('and used here stays when it is deleted online before that is '
        'answered', () async {
      final theirs = await computer.aircraft.upsert(other);
      final mine = await phone.aircraft.upsert(other.copyWith(model: '152 II'));
      final flown = await phone.flights.createDraft(
        _flight(day: 3),
        aircraftId: mine,
      );
      await computer.sync();
      server.beforeUpload = () async {
        await computer.aircraft.deleteIfUnused(theirs);
        await computer.sync();
      };
      await syncAll([phone, computer]);
      expect(await computer.row(flown), isNotNull);
      expect((await computer.aircraft.find(theirs))!.model, '152 II');
      await expectSame([phone, computer]);
    });

    test('also when one was renamed to it', () async {
      await computer.aircraft.upsert(other);
      await phone.aircraft.upsert(other, id: aircraftId);
      await computer.sync();
      await syncAll([phone, computer]);
      expect(await computer.count('aircraft'), 1);
      expect(await computer.count('flights'), 1);
      await expectSame([phone, computer]);
    });

    test('and two that swap registrations stay two', () async {
      final second = await phone.aircraft.upsert(other);
      await syncAll([phone, computer]);
      await phone.aircraft.upsert(
        other.copyWith(registration: 'temp'),
        id: second,
      );
      await phone.aircraft.upsert(other, id: aircraftId);
      await phone.aircraft.upsert(_cessna, id: second);
      await syncAll([phone, computer]);
      expect(
        (await computer.aircraft.find(aircraftId))!.registration,
        'SP-XYZ',
      );
      await expectSame([phone, computer]);
    });
  });

  group('something deleted on one that the other started using', () {
    late String second;

    setUp(() async {
      second = await phone.aircraft.upsert(
        _cessna.copyWith(registration: 'SP-XYZ'),
      );
      await syncAll([phone, computer]);
    });

    for (final deletedFirst in [true, false]) {
      test('stays, ${deletedFirst ? 'deletion' : 'flight'} synced '
          'first', () async {
        await computer.aircraft.deleteIfUnused(second);
        final flown = await phone.flights.createDraft(
          _flight(day: 2),
          aircraftId: second,
        );
        await syncAll(deletedFirst ? [computer, phone] : [phone, computer]);
        expect(await computer.row(flown), isNotNull);
        expect(await computer.aircraft.find(second), isNotNull);
        await expectSame([phone, computer]);
      });
    }

    test('stays while an open question needs it', () async {
      await computer.db
          .update(computer.db.flightsTable)
          .write(FlightsTableCompanion(aircraftId: Value(second)));
      await phone.flights.updateDraft(flightId, _flight(remarks: 'mine'));
      await computer.sync();
      await phone.sync();
      await phone.aircraft.deleteIfUnused(second);
      await syncAll([phone, computer]);
      await phone.engine.resolve(_flightKey(flightId), keepMine: false);
      await syncAll([phone, computer]);
      expect((await phone.row(flightId))!.aircraftId, second);
      await expectSame([phone, computer]);
    });

    test('stays when it was changed here too', () async {
      await computer.aircraft.deleteIfUnused(second);
      await phone.aircraft.upsert(
        _cessna.copyWith(registration: 'SP-XYZ', model: '152 II'),
        id: second,
      );
      await phone.flights.createDraft(_flight(day: 2), aircraftId: second);
      await syncAll([computer, phone]);
      await computer.sync();
      expect((await computer.aircraft.find(second))!.model, '152 II');
      await expectSame([phone, computer]);
    });

    test('a licence stays with a rating added to it', () async {
      const licence = Licence(jurisdictionId: 'us.faa.part61');
      await LicenceRepository(phone.db).save(licence);
      await syncAll([phone, computer]);
      await LicenceRepository(computer.db).delete('us.faa.part61');
      await HeldRatingRepository(phone.db).upsert(
        const HeldRating(
          kind: HeldRatingKind.classRating,
          designator: 'ASEL',
          jurisdictionId: 'us.faa.part61',
          issueDate: CalendarDate(2026, 1, 1),
        ),
      );
      await syncAll([computer, phone]);
      expect(await LicenceRepository(computer.db).findAll(), [licence]);
      await expectSame([phone, computer]);
    });
  });

  group('where the newest wins', () {
    late String goalId;
    CustomGoal goal(int target) =>
        CustomGoal(title: 'Hours', measure: 'totalTime', target: target);

    setUp(() async {
      goalId = 'goal';
      await CustomGoalRepository(phone.db).save(goal(1), id: goalId);
      await syncAll([phone, computer]);
    });

    for (final phoneIsNewer in [true, false]) {
      test('a goal changed on both, ${phoneIsNewer ? 'here' : 'online'} last, '
          'whichever syncs first', () async {
        final (older, newer) = phoneIsNewer
            ? (computer, phone)
            : (phone, computer);
        // Both notice their change without signal.
        server.offline = true;
        await CustomGoalRepository(older.db).save(goal(2), id: goalId);
        await CustomGoalRepository(newer.db).save(goal(3), id: goalId);
        newer.now = newer.now.add(const Duration(hours: 1));
        for (final device in [older, newer]) {
          await expectLater(device.sync(), throwsA(isA<Offline>()));
        }
        older.now = older.now.add(const Duration(days: 1));
        server.offline = false;
        await syncAll([computer, phone]);
        for (final device in [phone, computer]) {
          final row = await device.db
              .select(device.db.customGoalsTable)
              .getSingle();
          expect(row.target, 3);
        }
        await expectSame([phone, computer]);
      });
    }

    test('licences added on both are all held, in one order', () async {
      await LicenceRepository(
        phone.db,
      ).save(const Licence(jurisdictionId: 'eu.easa.part-fcl'));
      await LicenceRepository(
        computer.db,
      ).save(const Licence(jurisdictionId: 'us.faa.part61'));
      await syncAll([phone, computer]);
      final order = [
        for (final l in await LicenceRepository(phone.db).findAll())
          l.jurisdictionId,
      ];
      expect(order, hasLength(2));
      await LicenceRepository(phone.db).reorder(order.reversed.toList());
      await syncAll([phone, computer]);
      expect([
        for (final l in await LicenceRepository(computer.db).findAll())
          l.jurisdictionId,
      ], order.reversed);
      await expectSame([phone, computer]);
    });

    test('the starting totals saved last are in force on both', () async {
      StartingTotals totals(int hours) => StartingTotals(
        upTo: const CalendarDate(2020, 1, 1),
        totalTime: FlightDuration(hours * 60),
      );
      await StartingTotalsRepository(phone.db).save(totals(1));
      await Future<void>.delayed(const Duration(milliseconds: 5));
      await StartingTotalsRepository(computer.db).save(totals(2));
      await syncAll([computer, phone]);
      for (final device in [phone, computer]) {
        final history = await StartingTotalsRepository(device.db).history();
        expect([for (final v in history) v.totals], [totals(2), totals(1)]);
      }
    });
  });

  group('joining two separate logbooks', () {
    late Device tablet;

    setUp(() async {
      tablet = Device(server);
      final own = await tablet.aircraft.upsert(_cessna);
      // The same flight, entered again, and one the others don't have.
      await tablet.flights.createDraft(
        _flight(remarks: 'first'),
        aircraftId: own,
      );
      await tablet.flights.createDraft(_flight(day: 9), aircraftId: own);
    });

    test('has to be chosen', () async {
      await expectLater(tablet.sync(), throwsA(isA<SyncJoinNeeded>()));
      final preview = await tablet.engine.preview(server);
      expect(preview.onDevice['flights'], 2);
      expect(preview.online['flights'], 1);
      expect(preview.flightsOnBoth, 1);
      expect(await tablet.count('flights'), 2);
    });

    test('combined, a flight entered on both is there once', () async {
      await tablet.join();
      await syncAll([phone, computer]);
      expect(await computer.count('flights'), 2);
      expect(await computer.count('aircraft'), 1);
      await expectSame([phone, computer, tablet]);
    });

    test("keeping this device's replaces the other, but only marks exported "
        'flights deleted', () async {
      await exportOnPhone();
      final draft = await phone.flights.createDraft(
        _flight(day: 4),
        aircraftId: aircraftId,
      );
      await phone.sync();
      await tablet.join(JoinChoice.keepDevice);
      await syncAll([phone, computer]);
      expect(await phone.row(draft), isNull);
      expect((await phone.row(flightId))!.tombstonedAt, isNotNull);
      expect(await phone.count('flights'), 3);
      await expectSame([phone, computer, tablet]);
    });

    test('keeping the online one replaces this one', () async {
      await tablet.join(JoinChoice.keepOnline);
      await expectSame([phone, computer, tablet]);
      expect(await tablet.count('flights'), 1);
    });

    test('never keeps an online one that is empty', () async {
      await expectLater(
        tablet.engine.join(FakeSyncServer(), JoinChoice.keepOnline),
        throwsStateError,
      );
      expect(await tablet.count('flights'), 2);
    });
  });

  group('restoring an old backup', () {
    late Device restored;
    late String added;

    setUp(() async {
      await exportOnPhone();
      // The backup: the logbook as it was now.
      restored = Device(server);
      await restored.join();
      await restored.engine.leave();
      added = await restored.flights.createDraft(
        _flight(day: 8, remarks: 'only in the backup'),
        aircraftId: aircraftId,
      );
      // What happened since.
      await phone.flights.updateCommitted(
        flightId,
        _flight(remarks: 'corrected since'),
        reason: 'typo',
      );
      await phone.flights.createDraft(_flight(day: 7), aircraftId: aircraftId);
      await syncAll([phone, computer]);
    });

    test('replacing everywhere goes back, and keeps the corrections of '
        'exported flights in their history', () async {
      await restored.join(JoinChoice.keepDevice);
      await syncAll([phone, computer]);
      expect(await phone.count('flights'), 2);
      expect(await phone.history(flightId), [
        ('commit', 'first', null),
        ('edit', 'corrected since', 'typo'),
        ('edit', 'first', null),
      ]);
      await expectSame([phone, computer, restored]);
    });

    test('adding only what is missing keeps what is online', () async {
      await restored.join(JoinChoice.addMissing);
      await syncAll([phone, computer]);
      expect(await phone.remarks(added), 'only in the backup');
      expect(await phone.remarks(flightId), 'corrected since');
      expect(await phone.count('flights'), 3);
      await expectSame([phone, computer, restored]);
    });
  });

  test('adding what is missing from a backup never overwrites a flight '
      'exported in it', () async {
    final restored = Device(server);
    await restored.join();
    await exportFlight(restored.db, flightId);
    await restored.engine.leave();
    await phone.flights.updateDraft(flightId, _flight(remarks: 'newer'));
    await phone.sync();
    await restored.join(JoinChoice.addMissing);
    await syncAll([phone, computer]);
    expect(await phone.history(flightId), [
      ('commit', 'first', null),
      ('edit', 'newer', null),
    ]);
    await expectSame([phone, computer, restored]);
  });

  group('erasing', () {
    test('a device leaves the online copy alone, and can come back', () async {
      final erased = Device(server);
      await expectLater(erased.sync(), throwsA(isA<SyncJoinNeeded>()));
      expect(server.contents, contains(_flightKey(flightId)));
      await erased.join();
      await expectSame([phone, computer, erased]);
    });

    test('the online copy leaves the devices alone', () async {
      server
        ..account = 'account-2'
        ..restart((sequence: 0, records: {}));
      await expectLater(phone.sync(), throwsA(isA<SyncJoinNeeded>()));
      expect(await phone.remarks(flightId), 'first');
    });
  });

  test('a server put back to an earlier state loses nothing', () async {
    final backup = server.backUp();
    final later = await phone.flights.createDraft(
      _flight(day: 2),
      aircraftId: aircraftId,
    );
    await phone.flights.updateDraft(flightId, _flight(remarks: 'newer'));
    await syncAll([phone, computer]);
    server.restart(backup);

    await phone.sync();
    expect(await phone.row(later), isNotNull);
    expect(server.contents, contains(_flightKey(later)));
    // The server's version may be the older one, so the pilot is asked.
    expect(await phone.remarks(flightId), 'newer');
    await phone.engine.resolve(_flightKey(flightId), keepMine: true);
    await phone.sync();
    await computer.sync();
    await expectSame([phone, computer]);
  });

  group('apps of different versions', () {
    const hidden = {
      'flights.sailplane_tows',
      'flight_approaches.flown_on_instruments',
      'custom_goals',
    };
    late Device old;

    setUp(() async {
      old = Device(server, hidden: hidden);
      await phone.db
          .update(phone.db.flightsTable)
          .write(const FlightsTableCompanion(sailplaneTows: Value(4)));
      await phone.db
          .into(phone.db.flightApproachesTable)
          .insert(
            FlightApproachRow(
              id: 'approach',
              flightId: flightId,
              type: 'ils',
              aerodromeIcao: 'EPKK',
              runway: '25',
              count: 1,
              flownOnInstruments: true,
            ),
          );
      await CustomGoalRepository(phone.db).save(
        const CustomGoal(title: 'Hours', measure: 'totalTime', target: 1),
        id: 'goal',
      );
      await phone.sync();
      await old.join();
    });

    test('the older one sends back what it does not know', () async {
      expect((await old.row(flightId))!.sailplaneTows, isNull);
      await old.db
          .update(old.db.flightsTable)
          .write(const FlightsTableCompanion(remarks: Value('from old')));
      await old.sync();
      await syncAll([phone, computer]);
      final row = (await phone.row(flightId))!;
      expect((row.remarks, row.sailplaneTows), ('from old', 4));
      final approach = await phone.db
          .select(phone.db.flightApproachesTable)
          .getSingle();
      expect(approach.flownOnInstruments, isTrue);
      expect(await phone.count('custom_goals'), 1);
      await expectSame([phone, computer]);
    });

    test('and fills it in once it is updated', () async {
      old.updateApp();
      await old.sync();
      expect((await old.row(flightId))!.sailplaneTows, 4);
      expect(await old.count('custom_goals'), 1);
      await syncAll([phone, computer]);
      await expectSame([phone, computer, old]);
    });

    test('and stops when it could misread something', () async {
      final before = await old.records.readAll();
      await server.upload(
        expectedSequence: server.sequence,
        changes: [
          SyncChange(
            key: _flightKey(flightId),
            content: null,
            changedAt: 0,
            format: syncFormat + 1,
          ),
        ],
      );
      await expectLater(old.sync(), throwsA(isA<SyncUpdateNeeded>()));
      expect(await old.records.readAll(), before);
    });
  });
}
