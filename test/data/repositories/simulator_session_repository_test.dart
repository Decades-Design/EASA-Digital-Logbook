import 'package:drift/native.dart';
import 'package:easa_digital_log/data/database.dart';
import 'package:easa_digital_log/data/mappers/simulator_session_mapper.dart';
import 'package:easa_digital_log/data/repositories/export_record_repository_drift.dart';
import 'package:easa_digital_log/data/repositories/simulator_session_repository_drift.dart';
import 'package:easa_digital_log/domain/model/calendar_date.dart';
import 'package:easa_digital_log/domain/model/flight_duration.dart';
import 'package:easa_digital_log/domain/model/fstd.dart';
import 'package:easa_digital_log/domain/repository/simulator_session_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/sample_sessions.dart';

void main() {
  late AppDatabase db;
  late DriftSimulatorSessionRepository sessions;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    sessions = DriftSimulatorSessionRepository(db);
  });

  tearDown(() => db.close());

  Future<String> export() => DriftExportRecordRepository(db).recordExport(
    format: 'test',
    from: const CalendarDate(2026, 1, 1),
    to: const CalendarDate(2026, 12, 31),
  );

  Future<String> committed() async {
    final id = await sessions.create(plainSession);
    await sessions.sealForExport(ids: [id], exportRecordId: await export());
    return id;
  }

  final edited = plainSession.copyWith(totalTime: const FlightDuration(75));

  test('every fact survives storage, and so does not having one', () {
    for (final session in [plainSession, fullSession]) {
      expect(decodeSimulatorSession(encodeSimulatorSession(session)), session);
    }
  });

  test('sessions come back newest first', () async {
    await sessions.create(plainSession);
    await sessions.create(fullSession);
    final stored = await sessions.watchAll().first;
    expect([for (final r in stored) r.session], [fullSession, plainSession]);
    expect(stored.every((r) => r.isDraft), isTrue);
  });

  test('a draft is changed in place and deleted for good', () async {
    final id = await sessions.create(plainSession);
    await sessions.update(id, edited);
    expect((await sessions.find(id))!.session, edited);
    expect(await sessions.revisions(id), isEmpty);

    await sessions.remove(id);
    expect(await sessions.find(id), isNull);
  });

  test('a committed session keeps what every change replaced', () async {
    final id = await committed();
    await sessions.update(id, edited, reason: 'Wrong time');
    await sessions.remove(id, reason: 'Duplicate');
    expect(await sessions.watchAll().first, isEmpty);
    expect((await sessions.find(id))!.removedAt, isNotNull);
    expect(() => sessions.update(id, plainSession), throwsStateError);
    expect(() => sessions.remove(id), throwsStateError);

    await sessions.restore(id);
    expect((await sessions.watchAll().first).single.session, edited);
    expect(() => sessions.restore(id), throwsStateError);

    expect(
      [
        for (final r in await sessions.revisions(id))
          (r.kind, r.before, r.reason),
      ],
      [
        (SessionRevisionKind.restore, edited, null),
        (SessionRevisionKind.remove, edited, 'Duplicate'),
        (SessionRevisionKind.edit, plainSession, 'Wrong time'),
      ],
    );
  });

  test('saving a committed session unchanged records nothing', () async {
    final id = await committed();
    await sessions.update(id, plainSession);
    expect(await sessions.revisions(id), isEmpty);
  });

  test('sealing commits all of them or none, and only once', () async {
    final id = await sessions.create(plainSession);
    final exportId = await export();
    await expectLater(
      sessions.sealForExport(ids: [id, 'missing'], exportRecordId: exportId),
      throwsStateError,
    );
    expect((await sessions.find(id))!.isDraft, isTrue);

    await sessions.sealForExport(ids: [id], exportRecordId: exportId);
    final first = (await sessions.find(id))!.committedAt;
    await sessions.sealForExport(ids: [id], exportRecordId: await export());
    expect((await sessions.find(id))!.committedAt, first);
  });

  test('lists a removed session on its own until it is restored', () async {
    final id = await sessions.create(plainSession);
    await db
        .into(db.exportRecordsTable)
        .insert(
          ExportRecordRow(
            id: 'export-2',
            format: 'AMC1 FCL.050',
            rangeFrom: '2026-01-01',
            rangeTo: '2026-12-31',
            exportedAt: 0,
          ),
        );
    await sessions.sealForExport(ids: [id], exportRecordId: 'export-2');
    expect(await sessions.watchRemoved().first, isEmpty);
    await sessions.remove(id);
    expect((await sessions.watchRemoved().first).single.id, id);
    expect(await sessions.watchAll().first, isEmpty);
    await sessions.restore(id);
    expect(await sessions.watchRemoved().first, isEmpty);
  });

  test(
    'keeps "not qualified" apart from "not sure" and "never asked"',
    () async {
      final session = plainSession.copyWith(
        device: genericTrainer.copyWith(
          qualifications: const {
            'eu.easa.part-fcl': FstdQualification(qualified: false),
            'us.faa.part61': FstdQualification(),
          },
        ),
      );
      final id = await sessions.create(session);
      expect((await sessions.find(id))!.session, session);
    },
  );
}
