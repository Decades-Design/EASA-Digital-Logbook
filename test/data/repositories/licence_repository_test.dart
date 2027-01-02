import 'package:drift/native.dart';
import 'package:easa_digital_log/data/database.dart';
import 'package:easa_digital_log/data/repositories/held_rating_repository.dart';
import 'package:easa_digital_log/data/repositories/licence_repository.dart';
import 'package:easa_digital_log/data/repositories/medical_certificate_repository.dart';
import 'package:easa_digital_log/domain/model/calendar_date.dart';
import 'package:easa_digital_log/domain/pilot_record/held_rating.dart';
import 'package:easa_digital_log/domain/pilot_record/licence.dart';
import 'package:easa_digital_log/domain/pilot_record/medical_certificate.dart';
import 'package:flutter_test/flutter_test.dart';

const _easa = Licence(
  jurisdictionId: 'eu.easa.part-fcl',
  number: 'DE.FCL.12345',
);
const _faa = Licence(
  jurisdictionId: 'us.faa.part61',
  basedOnJurisdictionId: 'eu.easa.part-fcl',
);

void main() {
  late AppDatabase db;
  late LicenceRepository licences;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    licences = LicenceRepository(db);
  });

  tearDown(() => db.close());

  test('a new licence goes last, and editing one keeps its place', () async {
    await licences.save(_easa);
    await licences.save(_faa);
    expect(await licences.findAll(), [_easa, _faa]);

    final renumbered = _easa.copyWith(number: 'DE.FCL.99999');
    await licences.save(renumbered);
    expect(await licences.findAll(), [renumbered, _faa]);
  });

  test('a licence in training stays one until the pilot holds it', () async {
    const training = Licence(
      jurisdictionId: 'eu.easa.part-fcl',
      held: false,
      level: LicenceLevel.ppl,
    );
    await licences.save(training);
    expect(await licences.findAll(), [training]);
    await licences.save(training.copyWith(held: true));
    expect((await licences.findAll()).single.held, isTrue);
  });

  test('reorder decides which licence is first', () async {
    await licences.save(_easa);
    await licences.save(_faa);
    await licences.reorder([_faa.jurisdictionId, _easa.jurisdictionId]);
    expect(await licences.findAll(), [_faa, _easa]);
  });

  test('deleting a licence takes only what is held under it', () async {
    await licences.save(_easa);
    await licences.save(_faa);
    final ratings = HeldRatingRepository(db);
    final medicals = MedicalCertificateRepository(db);
    HeldRating rating(Licence licence) => HeldRating(
      kind: HeldRatingKind.instrumentRating,
      designator: 'IR',
      jurisdictionId: licence.jurisdictionId,
      issueDate: const CalendarDate(2024, 1, 1),
    );
    await ratings.upsert(rating(_easa));
    await ratings.upsert(rating(_faa));
    await medicals.upsert(
      MedicalCertificate(
        certificateClass: MedicalCertificateClass.easaClass2,
        jurisdictionId: _easa.jurisdictionId,
        issueDate: const CalendarDate(2024, 1, 1),
      ),
    );

    await licences.delete(_easa.jurisdictionId);

    // The FAA certificate no longer points at a licence that is not there.
    expect(await licences.findAll(), [
      _faa.copyWith(basedOnJurisdictionId: null),
    ]);
    expect(await ratings.findAll(), [rating(_faa)]);
    expect(await medicals.findAll(), isEmpty);

    // Added again, it takes the next free place rather than a clashing one.
    await licences.save(_easa);
    expect((await licences.findAll()).last, _easa);
  });
}
