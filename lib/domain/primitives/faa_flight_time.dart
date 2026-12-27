import '../model/flight.dart';
import '../model/flight_duration.dart';

/// `§1.1` "flight time": from when an aircraft "moves under its own power for
/// the purpose of flight" until it comes to rest after landing. Starts later
/// than block time after a pushback or tow, which `FCL.010` includes.
///
/// `§1.1` has no separate rule for rotorcraft; the same definition applies.
extension FaaFlightTime on Flight {
  FlightDuration get faaFlightTime => FlightDuration(
    onBlocks.difference(ownPowerMovement ?? offBlocks).inMinutes,
  );
}

/// Why `§61.51(j)` lets none of [flight] be logged, or null when it does not
/// stand in the way.
///
/// An unrecorded basis is not treated as disqualifying: any aircraft with a
/// U.S. or an ICAO member state's airworthiness certificate qualifies, which
/// is every ordinary one.
String? faaAircraftExclusion(Flight flight) =>
    flight.airworthinessBasis == AirworthinessBasis.notQualifying
    ? '§61.51(j): the aircraft held none of the airworthiness bases that '
          'allow its time to be logged'
    : null;
