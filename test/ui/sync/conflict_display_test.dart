import 'dart:math';

import 'package:easa_digital_log/data/sync/conflict_entries.dart';
import 'package:easa_digital_log/data/sync/sync_engine.dart';
import 'package:easa_digital_log/data/sync/sync_kinds.dart';
import 'package:easa_digital_log/data/sync/sync_server.dart';
import 'package:easa_digital_log/domain/model/aircraft.dart';
import 'package:easa_digital_log/ui/sync/conflict_display.dart';
import 'package:easa_digital_log/ui/widgets/date_format.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../tool/seed_dev_data.dart';
import '../../support/sample_fleet.dart';
import '../../support/sample_sessions.dart';
import '../../support/sync_devices.dart';

void main() {
  late Device device;
  late ConflictEntries entries;
  setUp(() {
    device = Device(FakeSyncServer());
    entries = ConflictEntries(device.db);
  });

  ConflictView show(
    String kind,
    Map<String, Object?>? mine,
    Map<String, Object?>? online, {
    Map<String, String> registrations = const {},
  }) => describeConflict(
    SyncConflict(key: (kind: kind, id: 'x'), mine: mine, online: online),
    entries,
    registrations: registrations,
    dateFormat: AppDateFormat.dayFirstDashes,
  );

  Future<Map<String, Object?>> aFlight() async {
    await seedDevFlights(
      device.db,
      flightCount: 1,
      years: 1,
      random: Random(1),
    );
    final row = await device.db.select(device.db.flightsTable).getSingle();
    return (await device.records.read((kind: 'flights', id: row.id)))!;
  }

  List<(String, String, String)> rows(ConflictView view) => [
    for (final d in view.differences) (d.label, d.before, d.after),
  ];

  test('every kind the pilot can be asked about has a name', () {
    expect(conflictKinds.keys.toSet(), {
      for (final kind in syncKindsOf(device.db))
        if (kind.clash == ClashRule.ask) kind.name,
    });
  });

  test('a flight, in the words of its history', () async {
    final mine = await aFlight();
    final view = show(
      'flights',
      mine,
      {...mine, 'aircraft_id': 'other', 'remarks': 'Bumpy'},
      registrations: {mine['aircraft_id']! as String: 'D-EABC'},
    );
    expect(view.kind, 'Flight');
    expect(view.name, contains(' → '));
    expect(rows(view), [
      ('Aircraft', 'D-EABC', 'not known'),
      ('Remarks', '—', 'Bumpy'),
    ]);
  });

  test('a flight that differs only in what its history leaves out', () async {
    final mine = await aFlight();
    final view = show('flights', mine, {...mine, 'series_group_id': 'a'});
    expect(rows(view), [('Series group id', 'As on this device', 'As online')]);
  });

  test('a deleted version has nothing to compare', () async {
    final mine = await aFlight();
    expect(show('flights', mine, null).differences, isEmpty);
    expect(show('flights', null, mine).name, contains(' → '));
    expect(
      show('flights', {...mine, 'tombstoned_at': 1}, mine).differences,
      isEmpty,
    );
  });

  test('a simulator session', () async {
    await device.sessions.create(fullSession);
    final key = (await device.records.readAll()).keys.singleWhere(
      (SyncKey key) => key.kind == 'simulator_sessions',
    );
    final mine = (await device.records.read(key))!;
    final view = show('simulator_sessions', mine, {
      ...mine,
      'session': (mine['session']! as String).replaceFirst(
        RegExp('"remarks":"[^"]*"'),
        '"remarks":"Other"',
      ),
    });
    expect(view.differences.single.after, 'Other');
  });

  test('anything else, by its columns', () async {
    final Aircraft first = sampleFleet.first;
    final id = await device.aircraft.upsert(first);
    final mine = (await device.records.read((kind: 'aircraft', id: id)))!;
    expect(
      rows(show('aircraft', mine, {...mine, 'archived': 1, 'model': 'New'})),
      unorderedEquals([
        ('Archived', 'No', 'Yes'),
        ('Model', first.model, 'New'),
      ]),
    );
    final medical = {
      'jurisdiction_id': 'eu.easa.part-fcl',
      'certificate_class': 'class2',
      'issue_date': '2026-03-04',
    };
    final view = show('medical_certificates', medical, {
      ...medical,
      'issue_date': '2026-03-05',
    });
    expect(view.name, 'EASA, 04-03-2026');
    expect(rows(view), [('Issue date', '04-03-2026', '05-03-2026')]);
    expect(
      rows(
        show(
          'starting_totals',
          {'total_minutes': 605},
          {
            'total_minutes': 600,
            'starting_total_figures': [
              {
                'jurisdiction_id': 'us.faa.part61',
                'quantity': 'actingPic',
                'minutes': 60,
              },
            ],
          },
        ),
      ),
      [
        ('Total time', '10:05', '10:00'),
        ('Time by authority', '—', 'FAA Acting pic 1:00'),
      ],
    );
  });

  test('a draft kept as one document', () {
    final view = show(
      'incomplete_flights',
      {'entry': '{"remarks":"a","times":{"off":"1"}}'},
      {'entry': '{"remarks":"b","times":{"off":"2"}}'},
    );
    expect(rows(view), [('Remarks', 'a', 'b'), ('Times: Off', '1', '2')]);
  });
}
