import '../../domain/model/aircraft.dart';

String aircraftCategoryLabel(AircraftCategory category) => switch (category) {
  AircraftCategory.aeroplane => 'Aeroplane',
  AircraftCategory.helicopter => 'Helicopter',
  AircraftCategory.poweredLift => 'Powered lift',
  AircraftCategory.glider => 'Glider',
  AircraftCategory.touringMotorGlider => 'Touring motor glider',
  AircraftCategory.airship => 'Airship',
  AircraftCategory.balloon => 'Balloon',
  AircraftCategory.poweredParachute => 'Powered parachute',
};

String engineTypeLabel(EngineType type) => switch (type) {
  EngineType.none => 'None',
  EngineType.piston => 'Piston',
  EngineType.turboprop => 'Turboprop',
  EngineType.turbojet => 'Turbojet',
  EngineType.turbofan => 'Turbofan',
  EngineType.electric => 'Electric',
  EngineType.hybrid => 'Hybrid (piston and electric)',
};

/// Asked only where `easaAsksCertificatedSingleEngine` says so.
const certificatedSingleEngineQuestion =
    'Is it certificated as a single-engine aeroplane? (EASA)';

/// Article 2(8c) and its GM1.
const certificatedSingleEngineHint =
    'Yes if all its engines drive one propeller on the centreline through one '
    'thrust control, and its type certificate treats it as single-engine. It '
    'then belongs to the SEP class. Otherwise it has no class rating here.';

String operatingSurfaceLabel(OperatingSurface surface) => switch (surface) {
  OperatingSurface.land => 'Land',
  OperatingSurface.sea => 'Sea',
  OperatingSurface.amphibian => 'Amphibian',
};
