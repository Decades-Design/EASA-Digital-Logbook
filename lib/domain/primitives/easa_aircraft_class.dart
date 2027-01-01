import '../model/aircraft.dart';

/// Whether the rating for [aircraft] is revalidated under `FCL.740.A(a)`,
/// which counts route sectors: a multi-engine class or a type rating.
bool easaCountsRouteSectors(Aircraft aircraft) =>
    aircraft.category == AircraftCategory.aeroplane &&
    (aircraft.typeRatingDesignator != null ||
        easaClassRatings(aircraft).any((name) => name.startsWith('MEP')));

/// The Part-FCL class ratings that cover [aircraft], as the designators used
/// on a licence (`SEP(land)`, `MEP(sea)`, `TMG`). Empty for an aircraft flown
/// on a type rating instead, and for one these attributes cannot place.
///
/// Article 2(8c) of Regulation (EU) No 1178/2011 puts piston, electric and
/// hybrid single-engine aeroplanes in one SEP class, so the engine is not
/// compared directly. Several electric engines, or a hybrid system, need the
/// aeroplane to be certificated that way: without a recorded yes there is no
/// class, and never MEP, which is for piston engines (`GM1 FCL.700`). An amphibian belongs to
/// both the land and the sea class. Which one a flight used is for the flight to
/// say, see `SpecialOperations.waterLandings`.
Set<String> easaClassRatings(Aircraft aircraft) {
  if (aircraft.typeRatingDesignator != null) return const {};
  if (aircraft.category == AircraftCategory.touringMotorGlider) {
    return const {'TMG'};
  }
  if (aircraft.category != AircraftCategory.aeroplane ||
      aircraft.requiresMultiCrew) {
    return const {};
  }

  final certificatedSingle =
      _certificationDecides(aircraft.engineType, aircraft.engineCount) &&
      (aircraft.certificatedSingleEngine ?? false);
  final prefix = switch ((aircraft.engineType, aircraft.engineCount)) {
    (EngineType.piston || EngineType.electric, 1) => 'SEP',
    _ when certificatedSingle => 'SEP',
    (EngineType.turboprop, 1) => 'SET',
    (EngineType.piston, > 1) => 'MEP',
    _ => null,
  };
  if (prefix == null) return const {};
  return {
    if (aircraft.operatingSurface != OperatingSurface.sea) '$prefix(land)',
    if (aircraft.operatingSurface != OperatingSurface.land) '$prefix(sea)',
  };
}

bool _certificationDecides(EngineType engineType, int engineCount) =>
    engineType == EngineType.hybrid ||
    (engineType == EngineType.electric && engineCount > 1);

/// Whether the class of such an aircraft turns on
/// [Aircraft.certificatedSingleEngine], so that it has to be asked. A single
/// electric engine is in the SEP class without it (Article 2(8c)(b)).
bool easaAsksCertificatedSingleEngine({
  required AircraftCategory category,
  required EngineType? engineType,
  required int? engineCount,
  required bool? requiresMultiCrew,
  required bool hasTypeRating,
}) =>
    category == AircraftCategory.aeroplane &&
    engineType != null &&
    _certificationDecides(engineType, engineCount ?? 1) &&
    !(requiresMultiCrew ?? false) &&
    !hasTypeRating;

/// Whether `AMC1 FCL.050` column 5 counts [aircraft] as single-engine. `GM1
/// Article 2(8c)`: several engines on one propeller "for the purpose of flight
/// crew licensing can be treated as a single-engine aeroplane".
bool easaIsSingleEngine(Aircraft aircraft) =>
    aircraft.engineCount <= 1 || (aircraft.certificatedSingleEngine ?? false);
