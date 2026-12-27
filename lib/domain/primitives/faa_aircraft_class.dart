import '../model/aircraft.dart';

/// §61.5(b)(1) has no motor-glider category: a touring motor glider is a
/// glider.
AircraftCategory faaCategory(Aircraft aircraft) =>
    aircraft.category == AircraftCategory.touringMotorGlider
    ? AircraftCategory.glider
    : aircraft.category;

/// The FAA category and class of [aircraft] (§61.5(b)), as the designator used
/// on a certificate (`ASEL`) where there is one. Two aircraft are in the same
/// class exactly when this is equal.
///
/// Only aeroplanes split by number of engines and by land or sea, and never by
/// engine type or by how many more than one.
///
/// An amphibian is its own class here. It is flown in either class depending
/// on where it lands, and the app does not record that, so counting it towards
/// one would be a guess.
String faaClass(Aircraft aircraft) => switch (faaCategory(aircraft)) {
  AircraftCategory.aeroplane => switch ((
    aircraft.engineCount > 1,
    aircraft.operatingSurface,
  )) {
    (false, OperatingSurface.land) => 'ASEL',
    (false, OperatingSurface.sea) => 'ASES',
    (false, OperatingSurface.amphibian) => 'Single-engine amphibian',
    (true, OperatingSurface.land) => 'AMEL',
    (true, OperatingSurface.sea) => 'AMES',
    (true, OperatingSurface.amphibian) => 'Multi-engine amphibian',
  },
  AircraftCategory.helicopter => 'Helicopter',
  AircraftCategory.poweredLift => 'Powered-lift',
  AircraftCategory.glider || AircraftCategory.touringMotorGlider => 'Glider',
  AircraftCategory.airship => 'Airship',
  AircraftCategory.balloon => 'Balloon',
  AircraftCategory.poweredParachute => 'Powered parachute',
};
