import 'package:easa_digital_log/data/database.dart';
import 'package:easa_digital_log/data/repositories/aircraft_repository.dart';
import 'package:easa_digital_log/domain/model/aircraft.dart';

/// Five aircraft of deliberately different shapes, stored as if a pilot had
/// added them. N456BD is the one needing a qualification (FAA high
/// performance).
const sampleFleet = [
  Aircraft(
    registration: 'G-ARRW',
    manufacturer: 'Piper',
    model: 'PA-28-161 Warrior',
    icaoTypeDesignator: 'P28A',
    category: AircraftCategory.aeroplane,
    engineType: EngineType.piston,
    engineCount: 1,
    operatingSurface: OperatingSurface.land,
    requiresMultiCrew: false,
  ),
  Aircraft(
    registration: 'G-ABCD',
    manufacturer: 'Cessna',
    model: '152',
    icaoTypeDesignator: 'C152',
    category: AircraftCategory.aeroplane,
    engineType: EngineType.piston,
    engineCount: 1,
    operatingSurface: OperatingSurface.land,
    requiresMultiCrew: false,
  ),
  Aircraft(
    registration: 'N456BD',
    manufacturer: 'Cirrus',
    model: 'SR22',
    icaoTypeDesignator: 'SR22',
    category: AircraftCategory.aeroplane,
    engineType: EngineType.piston,
    engineCount: 1,
    operatingSurface: OperatingSurface.land,
    requiresMultiCrew: false,
    requiredQualifications: {
      'us.faa.part61': {AircraftQualification.faaHighPerformance},
    },
  ),
  Aircraft(
    registration: 'G-VMPS',
    manufacturer: 'Airbus',
    model: 'A320-214',
    icaoTypeDesignator: 'A320',
    category: AircraftCategory.aeroplane,
    engineType: EngineType.turbofan,
    engineCount: 2,
    operatingSurface: OperatingSurface.land,
    requiresMultiCrew: true,
    typeRatingDesignator: 'A320',
  ),
  Aircraft(
    registration: 'G-HELI',
    manufacturer: 'Airbus',
    model: 'EC135 T2+',
    icaoTypeDesignator: 'EC35',
    category: AircraftCategory.helicopter,
    engineType: EngineType.turboprop,
    engineCount: 2,
    operatingSurface: OperatingSurface.land,
    requiresMultiCrew: false,
  ),
];

Future<void> seedSampleFleet(AppDatabase db) async {
  for (final aircraft in sampleFleet) {
    await AircraftRepository(db).upsert(aircraft);
  }
}
