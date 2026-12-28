import '../model/flight.dart';
import '../model/flight_times.dart';
import '../projection/derived_quantity.dart';

/// EASA `flight_time_rule` primitive. `FCL.010`: from when an aeroplane first
/// moves for the purpose of taking off until it finally comes to rest.
Map<String, DerivedQuantity> easaFlightTime(Flight flight) => {
  'flightTime': DerivedQuantity.creditable(
    flight.blockTime,
    "FCL.010 'flight time'",
  ),
};
