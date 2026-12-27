import 'package:drift/native.dart';
import 'package:easa_digital_log/data/database.dart';
import 'package:easa_digital_log/data/repositories/aircraft_repository.dart';
import 'package:easa_digital_log/data/repositories/held_rating_repository.dart';
import 'package:easa_digital_log/data/repositories/licence_repository.dart';
import 'package:easa_digital_log/data/repositories/pilot_profile_repository.dart';
import 'package:easa_digital_log/domain/model/aircraft.dart';
import 'package:easa_digital_log/domain/model/calendar_date.dart';
import 'package:easa_digital_log/domain/model/flight.dart';
import 'package:easa_digital_log/domain/pilot_record/held_rating.dart';
import 'package:easa_digital_log/domain/pilot_record/licence.dart';
import 'package:easa_digital_log/domain/pilot_record/pilot_profile.dart';
import 'package:flutter_test/flutter_test.dart';

/// Saving a record again without an optional answer has to remove the answer.
/// A drift row passed straight to `insertOnConflictUpdate` keeps the old one.
void main() {
  late AppDatabase db;
  setUp(() => db = AppDatabase(NativeDatabase.memory()));
  tearDown(() => db.close());

  test('an aircraft', () async {
    const aircraft = Aircraft(
      registration: 'D-MABC',
      manufacturer: 'Ikarus',
      model: 'C42',
      category: AircraftCategory.aeroplane,
      engineType: EngineType.piston,
      engineCount: 1,
      operatingSurface: OperatingSurface.land,
      requiresMultiCrew: false,
    );
    final repository = AircraftRepository(db);
    final id = await repository.upsert(
      aircraft.copyWith(
        icaoTypeDesignator: 'IK42',
        airworthinessBasis: AirworthinessBasis.notQualifying,
      ),
    );
    await repository.upsert(aircraft, id: id);
    expect(await repository.find(id), aircraft);
  });

  test('a rating', () async {
    const rating = HeldRating(
      kind: HeldRatingKind.classRating,
      designator: 'SEP(land)',
      jurisdictionId: 'eu.easa.part-fcl',
      issueDate: CalendarDate(2024, 1, 1),
    );
    final repository = HeldRatingRepository(db);
    final id = await repository.upsert(
      rating.copyWith(expiryDate: const CalendarDate(2026, 1, 1)),
    );
    await repository.upsert(rating, id: id);
    expect(await repository.find(id), rating);
  });

  test('a licence', () async {
    const licence = Licence(jurisdictionId: 'us.faa.part61');
    final repository = LicenceRepository(db);
    await repository.save(const Licence(jurisdictionId: 'eu.easa.part-fcl'));
    await repository.save(
      licence.copyWith(number: '1', basedOnJurisdictionId: 'eu.easa.part-fcl'),
    );
    await repository.save(licence);
    expect((await repository.findAll()).last, licence);
  });

  test('the pilot', () async {
    const pilot = PilotProfile(dateOfBirth: CalendarDate(1990, 1, 1));
    final repository = PilotProfileRepository(db);
    await repository.save(pilot.copyWith(homeBaseIcao: 'EGKA'));
    await repository.save(pilot);
    expect(await repository.find(), pilot);
  });
}
