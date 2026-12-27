import 'package:easa_digital_log/domain/model/calendar_date.dart';
import 'package:easa_digital_log/data/repositories/licence_repository.dart';
import 'package:easa_digital_log/domain/model/utc_instant.dart';
import 'package:easa_digital_log/domain/pilot_record/held_rating.dart';
import 'sample_currency_data.dart' show sampleLicences, samplePilotProfile;
import 'sample_totals_data.dart' show sampleTotalsFlights;
import 'package:easa_digital_log/data/database.dart';
import 'package:easa_digital_log/data/repositories/aircraft_repository.dart';
import 'package:easa_digital_log/data/repositories/flight_repository_drift.dart';
import 'package:easa_digital_log/data/repositories/held_rating_repository.dart';
import 'package:easa_digital_log/data/repositories/pilot_profile_repository.dart';

/// Fills an empty test database with a pilot profile, two ratings and three
/// years of committed flights. Test-only: the app itself starts empty.
Future<void> seedSampleData(AppDatabase db) async {
  final pilotProfileRepository = PilotProfileRepository(db);
  await pilotProfileRepository.save(samplePilotProfile);

  for (final licence in sampleLicences) {
    await LicenceRepository(db).save(licence);
  }

  final heldRatingRepository = HeldRatingRepository(db);
  final issueDate = CalendarDate(
    samplePilotProfile.dateOfBirth.year + 18,
    samplePilotProfile.dateOfBirth.month,
    samplePilotProfile.dateOfBirth.day,
  );
  for (final rating in [
    HeldRating(
      kind: HeldRatingKind.classRating,
      designator: 'SEP(land)',
      jurisdictionId: 'eu.easa.part-fcl',
      issueDate: issueDate,
    ),
    HeldRating(
      kind: HeldRatingKind.classRating,
      designator: 'ASEL',
      jurisdictionId: 'us.faa.part61',
      issueDate: issueDate,
    ),
  ]) {
    await heldRatingRepository.upsert(rating);
  }

  final aircraftRepository = AircraftRepository(db);
  final flightRepository = DriftFlightRepository(db);
  final today = CalendarDate.fromUtcInstant(
    UtcInstant.fromDateTime(DateTime.now().toUtc()),
  );

  final aircraftIds = <String, String>{};
  for (final record in sampleTotalsFlights(today)) {
    final registration = record.aircraft.registration;
    aircraftIds[registration] ??= await aircraftRepository.upsert(
      record.aircraft,
    );

    final flightId = await flightRepository.createDraft(
      record.flight,
      aircraftId: aircraftIds[registration]!,
    );
    await flightRepository.commit(flightId);
  }
}
