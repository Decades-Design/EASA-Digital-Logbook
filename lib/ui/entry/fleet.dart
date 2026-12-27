import '../../data/repositories/aircraft_repository.dart';
import '../../domain/model/aircraft.dart';
import '../aircraft/aircraft_qualification_display.dart';

/// Looks up one of the pilot's stored aircraft by registration,
/// case-insensitively. `null` when nothing matches — an unresolved aircraft,
/// never guessed (CLAUDE.md: "never guess a missing discriminator").
Aircraft? findFleetAircraft(List<AircraftRecord> fleet, String registration) {
  final needle = registration.trim().toUpperCase();
  if (needle.isEmpty) return null;
  for (final record in fleet) {
    if (record.aircraft.registration.toUpperCase() == needle) {
      return record.aircraft;
    }
  }
  return null;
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
  if (aircraft.category != AircraftCategory.aeroplane ||
      aircraft.typeRatingDesignator != null ||
      aircraft.operatingSurface == OperatingSurface.amphibian) {
    return null;
  }
  final prefix = switch ((aircraft.engineType, aircraft.engineCount)) {
    (EngineType.piston, 1) => 'SEP',
    (EngineType.piston, > 1) => 'MEP',
    (EngineType.turboprop, 1) => 'SET',
    _ => null,
  };
  return prefix == null ? null : '$prefix ${aircraft.operatingSurface.name}';
}

/// Whether the aircraft routinely starts with a pushback, which is when the
/// EASA-first-movement versus FAA-own-power note matters
/// (docs/entry-form.md §2). Only decides whether that note is shown.
bool usesPushback(Aircraft aircraft) =>
    aircraft.requiresMultiCrew &&
    (aircraft.engineType == EngineType.turbofan ||
        aircraft.engineType == EngineType.turbojet);
