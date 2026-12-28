import '../model/flight.dart';
import '../projection/derived_quantity.dart';

/// A named, jurisdiction-specific rule for how long a flight was, as the
/// quantity `flightTime`. It is the whole that every other quantity is a part
/// of, whoever on board may log it.
typedef FlightTimeRule = Map<String, DerivedQuantity> Function(Flight flight);
