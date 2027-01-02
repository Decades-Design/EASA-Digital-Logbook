import '../model/aerodrome_directory.dart';
import '../model/flight.dart';
import '../model/flight_duration.dart';
import '../model/flight_times.dart';
import '../model/geo_coordinate.dart';
import '../model/solar_position.dart';
import '../model/utc_instant.dart';
import '../projection/derived_quantity.dart';

/// Shared by the EASA (#21) and FAA (#22) night-time primitives: both
/// define night, for *logging* purposes, identically — the period the sun
/// is more than 6 degrees below the horizon (civil twilight) —
/// `docs/jurisdiction-matrix.md` line 87. Only the [DerivedQuantity] name
/// and the cited rule differ per jurisdiction; the position/time
/// computation itself does not, so it lives in exactly one place.
///
/// Position during the flight is approximated per
/// `docs/adr/0008-night-time-position-interpolation.md` — a straight
/// great-circle line between the first and last resolvable route waypoints,
/// walked in step with elapsed time from off-blocks to on-blocks.
///
/// Block times, not take-off and landing: both authorities count flight time
/// from first moving for the purpose of flight until coming to rest
/// (`FCL.010`, `§1.1`), and night time is flight time at night. Taxiing out
/// in the dark is therefore night time under both.
///
/// [start] replaces off-blocks where an authority's flight time begins later:
/// `§1.1` excludes a pushback that `FCL.010` includes.
///
/// Returns `null` if the flight has no block times, or if neither the
/// departure nor the destination in its route resolved to a position: see
/// [whyNightIsUnknown].
FlightDuration? civilTwilightNightPortion(
  Flight flight,
  AerodromeDirectory aerodromes, {
  UtcInstant? start,
}) {
  final departure = _resolvePosition(_firstOrNull(flight.route), aerodromes);
  final destination = _resolvePosition(_lastOrNull(flight.route), aerodromes);

  final times = flight.blockTimes;
  if (times == null || departure == null && destination == null) {
    return null;
  }

  final from = departure ?? destination!;
  final to = destination ?? departure!;

  return _nightPortion(
    start: start ?? times.off,
    end: times.on,
    positionAtFraction: (fraction) =>
        interpolateGreatCircle(from, to, fraction),
  );
}

/// Why [civilTwilightNightPortion] has no answer for [flight].
String whyNightIsUnknown(Flight flight) => flight.blockTimes == null
    ? 'the flight was logged without its times, so night time cannot be '
          'computed. You can type it in the flight'
    : "neither the departure nor the destination in this flight's route could "
          'be resolved to a position, so night time cannot be computed';

/// Whether the take-off and the landing of [flight] were at night, or null when
/// that cannot be told: an aerodrome the app does not know, or a flight without
/// any times, or one without wheel times whose first or last minutes on blocks run into night or out of
/// it, where it depends on how long the taxi took.
({bool takeoff, bool landing})? nightAtTakeoffAndLanding(
  Flight flight,
  AerodromeDirectory aerodromes,
) {
  const longTaxi = Duration(minutes: 20);
  final departure = _resolvePosition(_firstOrNull(flight.route), aerodromes);
  final destination = _resolvePosition(_lastOrNull(flight.route), aerodromes);
  final takeoff = flight.takeoff ?? flight.offBlocks;
  final landing = flight.landing ?? flight.onBlocks;
  if (departure == null ||
      destination == null ||
      takeoff == null ||
      landing == null) {
    return null;
  }

  final takeoffAtNight = isNight(takeoff, departure);
  final landingAtNight = isNight(landing, destination);
  if (flight.takeoff == null &&
          isNight(takeoff.add(longTaxi), departure) != takeoffAtNight ||
      flight.landing == null &&
          isNight(landing.add(-longTaxi), destination) != landingAtNight) {
    return null;
  }
  return (takeoff: takeoffAtNight, landing: landingAtNight);
}

/// The night quantity for a flight whose pilot recorded one, or null when it
/// is to be worked out. [flightTime] is the authority's own flight time and
/// [citation] its definition of night.
///
/// Night time is flight time at night, so a figure longer than block time is a
/// mistake and is not credited. One that only exceeds [flightTime] is not:
/// `§1.1` leaves out a pushback the pilot may have counted for `FCL.010`, and
/// the excess is dropped.
DerivedQuantity? recordedNightQuantity(
  Flight flight, {
  required FlightDuration flightTime,
  required String citation,
}) {
  final recorded = flight.recordedNight;
  if (recorded == null) return null;
  if (recorded > flight.blockTime) {
    return DerivedQuantity.notCreditable(
      recorded,
      '$citation: the night time recorded is longer than the flight',
    );
  }
  return DerivedQuantity.creditable(
    recorded > flightTime ? flightTime : recorded,
    '$citation: night time as the pilot recorded it',
  );
}

String? _firstOrNull(List<String> route) => route.isEmpty ? null : route.first;

String? _lastOrNull(List<String> route) => route.isEmpty ? null : route.last;

GeoCoordinate? _resolvePosition(
  String? identifier,
  AerodromeDirectory aerodromes,
) => identifier == null ? null : aerodromes.byIcao(identifier)?.position;

/// The portion of [start] to [end] during which the sun is more than 6
/// degrees below the horizon at the aircraft's position, sampled once per
/// whole minute — [FlightDuration]'s own granularity, so this never needs
/// sub-minute precision.
///
/// Each minute is classified atomically, day or night, from the sun's
/// elevation at that minute's midpoint — accurate enough given the position
/// approximation ([positionAtFraction]) is itself only a straight line
/// between two waypoints, and simpler than bisecting a twilight-crossing
/// instant to sub-minute precision only to immediately truncate it back to
/// whole minutes.
FlightDuration _nightPortion({
  required UtcInstant start,
  required UtcInstant end,
  required GeoCoordinate Function(double fraction) positionAtFraction,
}) {
  final totalMinutes = end.minutesSince(start);
  if (totalMinutes <= 0) {
    return FlightDuration.zero;
  }

  var nightMinutes = 0;
  for (var minute = 0; minute < totalMinutes; minute++) {
    final midpoint = start.toMinute.add(Duration(minutes: minute, seconds: 30));
    final fraction = (minute + 0.5) / totalMinutes;
    if (isNight(midpoint, positionAtFraction(fraction))) {
      nightMinutes++;
    }
  }
  return FlightDuration(nightMinutes);
}
