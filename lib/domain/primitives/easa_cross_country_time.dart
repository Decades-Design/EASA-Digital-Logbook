import '../model/aerodrome_directory.dart';
import '../model/aircraft.dart';
import '../model/flight.dart';
import '../model/flight_duration.dart';
import '../model/flight_question.dart';
import '../model/flight_times.dart';
import '../projection/derived_quantity.dart';
import 'cross_country_support.dart';

/// EASA `cross_country_rule` primitive.
///
/// `FCL.010` defines cross-country with no minimum distance: a flight
/// "between a point of departure and a point of arrival following a
/// pre-planned route, using standard navigation procedures". This gives
/// exactly one general quantity, `crossCountry`.
///
/// Pre-planned navigation is the whole test, so [Flight.prePlannedNavigation]
/// decides it. The points can be the same: a planned route flown out and back
/// counts. Landing elsewhere is not enough by itself, but it makes the flight
/// worth asking about, so it is reported as not creditable, not as zero.
///
/// [aircraft] is part of this primitive's signature ([CrossCountryRule])
/// but is not read — EASA's cross-country definition and its one qualifying
/// flight do not gate on aircraft category the way the FAA's do (#24).
///
/// A second, distinct quantity, `qualifyingCrossCountry`, answers the
/// licence-issue question `FCL.210.A(a)(2)` asks: a solo cross-country of at
/// least 270 km (150 NM), with full-stop landings at two aerodromes other
/// than the departure. This is a stricter, additional condition layered on
/// top of the general definition, not a replacement for it — a flight can
/// be `crossCountry` without being `qualifyingCrossCountry`, but not the
/// reverse.
Map<String, DerivedQuantity> easaCrossCountryTime(
  Flight flight,
  Aircraft aircraft,
  AerodromeDirectory aerodromes,
) {
  final blockTime = flight.blockTime;

  return {
    'crossCountry': _generalCrossCountry(flight, blockTime),
    'qualifyingCrossCountry': _qualifyingCrossCountry(
      flight,
      aerodromes,
      blockTime,
    ),
  };
}

const _unasked = 'you were not asked whether it followed a pre-planned route';

DerivedQuantity _generalCrossCountry(Flight flight, FlightDuration blockTime) {
  if (flight.prePlannedNavigation) {
    return DerivedQuantity.creditable(
      blockTime,
      "FCL.010 'cross-country': followed a pre-planned route, using standard "
      'navigation procedures',
    );
  }
  final asked = !flight.notAsked.contains(FlightQuestion.prePlannedRoute);
  if (landedAwayFromDeparture(flight)) {
    return DerivedQuantity.notCreditable(
      blockTime,
      "FCL.010 'cross-country': landed away from the departure aerodrome, but "
      '${asked ? 'not recorded as following a pre-planned route' : _unasked}',
    );
  }
  return DerivedQuantity.zero(
    "FCL.010 'cross-country': "
    '${asked ? 'not recorded as following a pre-planned route' : _unasked}',
  );
}

/// `FCL.210.A(a)(2)`: "at least 270 km (150 NM)". 270 km is 145.8 NM, so the
/// two figures disagree. The kilometres are the requirement; the miles in
/// brackets are its rounded conversion.
const _qualifyingDistanceKm = 270;
const _kmPerNm = 1.852;

DerivedQuantity _qualifyingCrossCountry(
  Flight flight,
  AerodromeDirectory aerodromes,
  FlightDuration blockTime,
) {
  final otherAerodromes = aerodromesVisitedOtherThanDeparture(flight);
  final totalDistanceNm = totalRouteDistanceNm(flight, aerodromes);

  if (totalDistanceNm == null) {
    return DerivedQuantity.notCreditable(
      FlightDuration.zero,
      "FCL.210.A(a)(2) qualifying cross-country flight: the route's distance "
      'could not be computed — fewer than two waypoints resolved to a '
      'position',
    );
  }

  final totalDistanceKm = totalDistanceNm * _kmPerNm;

  // The route records where the aircraft landed but not which landings were
  // full stops. The last one always is, so when the flight ended back at the
  // departure aerodrome one full stop is spent there.
  final fullStops = flight.landings.dayFullStop + flight.landings.nightFullStop;
  final endedAtDeparture = flight.route.first == flight.route.last;

  final missing = [
    if (!flight.capacity.soleOccupant) 'not flown solo',
    if (!flight.prePlannedNavigation) 'not recorded as a pre-planned route',
    if (totalDistanceKm < _qualifyingDistanceKm)
      '${totalDistanceKm.toStringAsFixed(1)} km total '
          '(needs at least 270 km)',
    if (otherAerodromes.length < 2)
      'landings at ${otherAerodromes.length} aerodrome(s) other than '
          'departure (needs at least 2)'
    else if (fullStops < (endedAtDeparture ? 3 : 2))
      'fewer than two of the landings away were full stops',
  ];
  if (missing.isNotEmpty) {
    return DerivedQuantity.zero(
      'FCL.210.A(a)(2) qualifying cross-country flight: '
      '${missing.join('; ')}',
    );
  }

  return DerivedQuantity.creditable(
    blockTime,
    'FCL.210.A(a)(2) qualifying cross-country flight: solo, '
    '${totalDistanceKm.toStringAsFixed(1)} km total, full-stop landings '
    'at ${otherAerodromes.length} aerodromes other than departure — '
    'requires at least 270 km and two',
  );
}
