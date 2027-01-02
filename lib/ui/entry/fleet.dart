import '../../data/repositories/aircraft_repository.dart';
import '../../domain/model/aircraft.dart';
import '../../domain/primitives/easa_aircraft_class.dart';
import '../aircraft/aircraft_qualification_display.dart';

/// Looks up one of the pilot's stored aircraft by registration, whatever its
/// hyphens and capitals. `null` when nothing matches — an unresolved aircraft,
/// never guessed (CLAUDE.md: "never guess a missing discriminator").
Aircraft? findFleetAircraft(List<AircraftRecord> fleet, String registration) {
  final typed = registration.trim().toUpperCase();
  final key = registrationKey(typed);
  if (key.isEmpty) return null;
  Aircraft? found;
  for (final Aircraft aircraft in fleet.map((record) => record.aircraft)) {
    // A logbook from before these were matched can hold both spellings.
    if (aircraft.registration.toUpperCase() == typed) return aircraft;
    if (registrationKey(aircraft.registration) == key) found ??= aircraft;
  }
  return found;
}

String aircraftTypeLabel(Aircraft aircraft) =>
    '${aircraft.manufacturer} ${aircraft.model}'.trim();

/// Short tags shown under a picked registration, e.g. `P28A`, `SEP land`,
/// `SP`. Display only, read off the stored aircraft record.
List<String> aircraftChips(Aircraft aircraft) => [
  ?aircraft.icaoTypeDesignator,
  ?_easaClassLabel(aircraft),
  if (aircraft.typeRatingDesignator case final rating?) '$rating type rating',
  aircraft.requiresMultiCrew ? 'MP' : 'SP',
  ...{
    for (final set in aircraft.requiredQualifications.values)
      for (final qualification in set) qualificationInfo[qualification]!.label,
  },
];

/// The EASA class an aeroplane falls in (`docs/ratings-and-endorsements.md`
/// §2), or null where there is none: type-rated aircraft, multi-engine
/// turboprops, jets and everything that is not an aeroplane. An amphibian is
/// left unlabelled, since it belongs to neither (land) nor (sea) alone.
String? _easaClassLabel(Aircraft aircraft) {
  if (aircraft.category != AircraftCategory.aeroplane) return null;
  final classes = easaClassRatings(aircraft);
  // `SEP(land)` is how a licence writes it.
  return classes.length != 1
      ? null
      : classes.single.replaceAll('(', ' ').replaceAll(')', '');
}

/// Whether the aircraft routinely starts with a pushback, which is when the
/// EASA-first-movement versus FAA-own-power note matters
/// (docs/entry-form.md §2). Only decides whether that note is shown.
bool usesPushback(Aircraft aircraft) =>
    aircraft.requiresMultiCrew &&
    (aircraft.engineType == EngineType.turbofan ||
        aircraft.engineType == EngineType.turbojet);
