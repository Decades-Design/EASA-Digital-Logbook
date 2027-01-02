import '../../domain/model/aircraft.dart' as domain;
import '../../domain/model/flight.dart' as domain;
import '../database.dart';

AircraftRow aircraftToRow(domain.Aircraft aircraft, {required String id}) {
  return AircraftRow(
    id: id,
    registration: aircraft.registration,
    manufacturer: aircraft.manufacturer,
    model: aircraft.model,
    icaoTypeDesignator: aircraft.icaoTypeDesignator,
    category: aircraft.category.name,
    engineType: aircraft.engineType.name,
    engineCount: aircraft.engineCount,
    certificatedSingleEngine: aircraft.certificatedSingleEngine,
    operatingSurface: aircraft.operatingSurface.name,
    requiresMultiCrew: aircraft.requiresMultiCrew,
    usuallyTwoPilots: aircraft.usuallyTwoPilots,
    typeRatingDesignator: aircraft.typeRatingDesignator,
    airworthinessBasis: aircraft.airworthinessBasis?.name,
    archived: aircraft.archived,
  );
}

domain.Aircraft aircraftFromRow(
  AircraftRow row,
  Map<String, Set<domain.AircraftQualification>> requiredQualifications,
) {
  return domain.Aircraft(
    registration: row.registration,
    manufacturer: row.manufacturer,
    model: row.model,
    icaoTypeDesignator: row.icaoTypeDesignator,
    category: domain.AircraftCategory.values.byName(row.category),
    engineType: domain.EngineType.values.byName(row.engineType),
    engineCount: row.engineCount,
    certificatedSingleEngine: row.certificatedSingleEngine,
    operatingSurface: domain.OperatingSurface.values.byName(
      row.operatingSurface,
    ),
    requiresMultiCrew: row.requiresMultiCrew,
    usuallyTwoPilots: row.usuallyTwoPilots,
    typeRatingDesignator: row.typeRatingDesignator,
    requiredQualifications: requiredQualifications,
    airworthinessBasis: row.airworthinessBasis == null
        ? null
        : domain.AirworthinessBasis.values.byName(row.airworthinessBasis!),
    archived: row.archived,
  );
}
