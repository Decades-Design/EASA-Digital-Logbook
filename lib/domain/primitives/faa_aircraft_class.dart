import '../model/aircraft.dart';

/// §61.5(b)(1) has no motor-glider category: a touring motor glider is a
/// glider.
AircraftCategory faaCategory(Aircraft aircraft) =>
    aircraft.category == AircraftCategory.touringMotorGlider
    ? AircraftCategory.glider
    : aircraft.category;

/// `§61.58(a)`: "type certificated for more than one required pilot flight
/// crewmember or is turbojet-powered". A turbofan is a turbojet to the FAA.
bool faaNeedsPicProficiencyCheck(Aircraft aircraft) =>
    aircraft.requiresMultiCrew ||
    aircraft.engineType == EngineType.turbojet ||
    aircraft.engineType == EngineType.turbofan;

/// The FAA category and class of [aircraft] (§61.5(b)), as the designator used
/// on a certificate (`ASEL`) where there is one. Two aircraft are in the same
/// class when these overlap.
///
/// Only aeroplanes split by number of engines and by land or sea, and never by
/// engine type or by how many more than one.
///
/// An amphibian is in both the land and the sea class. Which one a flight used
/// is for the flight to say, see `SpecialOperations.waterLandings`.
Set<String> faaClasses(Aircraft aircraft) {
  if (faaCategory(aircraft) != AircraftCategory.aeroplane) {
    return {_faaCategoryName(faaCategory(aircraft))};
  }
  final prefix = aircraft.engineCount > 1 ? 'AME' : 'ASE';
  return {
    if (aircraft.operatingSurface != OperatingSurface.sea) '${prefix}L',
    if (aircraft.operatingSurface != OperatingSurface.land) '${prefix}S',
  };
}

String _faaCategoryName(AircraftCategory category) => switch (category) {
  AircraftCategory.aeroplane => 'Airplane',
  AircraftCategory.helicopter => 'Helicopter',
  AircraftCategory.poweredLift => 'Powered-lift',
  AircraftCategory.glider || AircraftCategory.touringMotorGlider => 'Glider',
  AircraftCategory.airship => 'Airship',
  AircraftCategory.balloon => 'Balloon',
  AircraftCategory.poweredParachute => 'Powered parachute',
};
