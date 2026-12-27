import '../model/aircraft.dart';

/// The Part-FCL class ratings that cover [aircraft], as the designators used
/// on a licence (`SEP(land)`, `MEP(sea)`, `TMG`). Empty for an aircraft flown
/// on a type rating instead, and for one these attributes cannot place.
///
/// `FCL.010` puts piston, electric and hybrid single-engine aeroplanes in one
/// SEP class, so the engine is not compared directly. An amphibian belongs to
/// both the land and the sea class: which one a landing used is not recorded.
Set<String> easaClassRatings(Aircraft aircraft) {
  if (aircraft.typeRatingDesignator != null) return const {};
  if (aircraft.category == AircraftCategory.touringMotorGlider) {
    return const {'TMG'};
  }
  if (aircraft.category != AircraftCategory.aeroplane ||
      aircraft.requiresMultiCrew) {
    return const {};
  }

  final prefix = switch ((aircraft.engineType, aircraft.engineCount)) {
    (EngineType.piston || EngineType.electric, 1) => 'SEP',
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
