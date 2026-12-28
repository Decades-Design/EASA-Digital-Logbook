import '../model/aircraft.dart';
import '../model/flight.dart';
import '../primitives/easa_aircraft_class.dart';
import '../primitives/faa_aircraft_class.dart';

/// The class or type an aircraft belongs to, for a requirement that asks for
/// all of its time in one. More than one for an amphibian, none for an aircraft
/// that needs a type rating nobody recorded.
typedef AircraftGrouping = Set<String> Function(Aircraft aircraft);

/// By the name a goal's `in_one` uses.
final Map<String, AircraftGrouping> aircraftGroupings = {
  'easa.class_or_type': (aircraft) => switch (aircraft.typeRatingDesignator) {
    final type? => {type},
    null => easaClassRatings(aircraft),
  },
  'faa.class': faaClasses,
};

/// The one group [flight] was flown in, or null if the records do not settle
/// it. An amphibian is a landplane on a flight with no water landings and a
/// seaplane on one with nothing else.
String? groupOf(AircraftGrouping grouping, Flight flight, Aircraft aircraft) {
  if (aircraft.operatingSurface == OperatingSurface.amphibian) {
    final landings = flight.landings;
    final all =
        landings.dayFullStop +
        landings.dayTouchAndGo +
        landings.nightFullStop +
        landings.nightTouchAndGo;
    final surface = switch (flight.special.waterLandings) {
      0 => OperatingSurface.land,
      final water? when all > 0 && water >= all => OperatingSurface.sea,
      _ => null,
    };
    if (surface != null) {
      aircraft = aircraft.copyWith(operatingSurface: surface);
    }
  }
  final groups = grouping(aircraft);
  return groups.length == 1 ? groups.single : null;
}
