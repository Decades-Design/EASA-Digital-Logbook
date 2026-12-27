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
};

String operatingSurfaceLabel(OperatingSurface surface) => switch (surface) {
  OperatingSurface.land => 'Land',
  OperatingSurface.sea => 'Sea',
  OperatingSurface.amphibian => 'Amphibian',
};
