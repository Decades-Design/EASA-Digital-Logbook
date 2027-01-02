import '../model/aerodrome_directory.dart';
import '../model/aircraft.dart';
import '../model/flight.dart';
import '../model/flight_duration.dart';
import '../model/flight_question.dart';
import '../projection/derived_quantity.dart';
import 'cross_country_support.dart';
import 'faa_flight_time.dart';

/// FAA `cross_country_rule` primitive. `§61.1(b)` "Cross-country time" is seven
/// sub-paragraphs, not one threshold — see
/// `docs/jurisdiction-matrix.md` §"Cross-country, expanded". (i) is the
/// general logging definition, no minimum distance; (ii)-(vii) are
/// purpose-specific *credit* tests at 50, 25 or 15 nm depending on the
/// certificate/rating being credited and, for two of them, on
/// [Aircraft.category].
///
/// Every sub-test is computed for every flight, independently — a flight
/// can pass one and fail another, and this primitive has no notion of which
/// certificate the pilot actually holds (that is a later, M2+ concern), so
/// it answers all six "would this count toward..." questions at once rather
/// than picking one.
///
/// Distance, for the tests that need a landing, is [furthestLandingDistanceFromDepartureNm]: the greatest
/// straight-line distance from the *original* departure to any landing
/// point, not a leg-by-leg or final-destination figure — #24's explicit
/// acceptance criterion, since a flight that ranges out and returns to
/// land back at departure went that far from departure regardless of where
/// it ended up.
Map<String, DerivedQuantity> faaCrossCountryTime(
  Flight flight,
  Aircraft aircraft,
  AerodromeDirectory aerodromes,
) {
  final blockTime = flight.faaFlightTime;
  final furthestFlownNm = furthestPointReachedFromDepartureNm(
    flight,
    aerodromes,
  );
  final generalCrossCountry = landedAwayFromDeparture(flight);
  final furthestNm = furthestLandingDistanceFromDepartureNm(flight, aerodromes);
  final isRotorcraft = aircraft.category == AircraftCategory.helicopter;
  final isPoweredParachute =
      aircraft.category == AircraftCategory.poweredParachute;

  final unasked = flight.notAsked.contains(FlightQuestion.overflownPoints)
      ? ' — you were not asked about places flown over without landing'
      : '';
  final exclusion = faaAircraftExclusion(flight);
  if (exclusion != null) {
    final nothing = DerivedQuantity.zero(exclusion);
    return {
      for (final name in const [
        'crossCountry',
        'crossCountryPrivateCommercialInstrument',
        'crossCountrySportPilot',
        'crossCountryPoweredParachute',
        'crossCountryRotorcraft',
        'crossCountryAirlineTransportPilot',
        'crossCountryMilitary',
      ])
        name: nothing,
    };
  }

  return {
    'crossCountry': _general(generalCrossCountry, blockTime),
    'crossCountryPrivateCommercialInstrument': _creditTest(
      citation:
          '§61.1(b) "Cross-country time" (ii) private/commercial/instrument rating/'
          'recreational (except rotorcraft, except powered-parachute)',
      applies: !isPoweredParachute && !isRotorcraft,
      exclusionReason: isRotorcraft
          ? 'aircraft category is rotorcraft — see crossCountryRotorcraft '
                'instead'
          : 'aircraft category is powered parachute — see '
                'crossCountryPoweredParachute instead',
      generalCrossCountry: generalCrossCountry,
      furthestNm: furthestNm,
      thresholdNm: 50,
      blockTime: blockTime,
    ),
    'crossCountrySportPilot': _creditTest(
      citation:
          '§61.1(b) "Cross-country time" (iii) sport pilot (except powered-parachute)',
      applies: !isPoweredParachute,
      exclusionReason:
          'aircraft category is powered parachute — see '
          'crossCountryPoweredParachute instead',
      generalCrossCountry: generalCrossCountry,
      furthestNm: furthestNm,
      thresholdNm: 25,
      blockTime: blockTime,
    ),
    'crossCountryPoweredParachute': _creditTest(
      citation:
          '§61.1(b) "Cross-country time" (iv) sport pilot with powered-parachute '
          'privileges, or private pilot with powered-parachute category '
          'rating',
      applies: isPoweredParachute,
      exclusionReason: 'aircraft category is not powered parachute',
      generalCrossCountry: generalCrossCountry,
      furthestNm: furthestNm,
      thresholdNm: 15,
      blockTime: blockTime,
    ),
    'crossCountryRotorcraft': _creditTest(
      citation:
          '§61.1(b) "Cross-country time" (v) rotorcraft category rating, instrument-'
          'helicopter rating, or recreational privileges in a rotorcraft',
      applies: isRotorcraft,
      exclusionReason: 'aircraft category is not rotorcraft',
      generalCrossCountry: generalCrossCountry,
      furthestNm: furthestNm,
      thresholdNm: 25,
      blockTime: blockTime,
    ),
    'crossCountryAirlineTransportPilot': _creditTest(
      citation:
          '§61.1(b) "Cross-country time" (vi) airline transport pilot (except '
          'rotorcraft)',
      applies: !isRotorcraft,
      exclusionReason: 'aircraft category is rotorcraft',
      landingRequired: false,
      generalCrossCountry: generalCrossCountry,
      furthestNm: furthestFlownNm,
      thresholdNm: 50,
      blockTime: blockTime,
      unasked: unasked,
    ),
    'crossCountryMilitary': _creditTest(
      citation:
          '§61.1(b) "Cross-country time" (vii) military pilot qualifying for a '
          'commercial certificate under §61.73 (except rotorcraft)',
      applies: !isRotorcraft,
      exclusionReason: 'aircraft category is rotorcraft',
      landingRequired: false,
      generalCrossCountry: generalCrossCountry,
      furthestNm: furthestFlownNm,
      thresholdNm: 50,
      blockTime: blockTime,
      unasked: unasked,
    ),
  };
}

DerivedQuantity _general(bool generalCrossCountry, FlightDuration blockTime) {
  if (!generalCrossCountry) {
    return DerivedQuantity.zero(
      '§61.1(b) "Cross-country time" (i): no landing at a point other '
      'than the point of departure',
    );
  }
  return DerivedQuantity.creditable(
    blockTime,
    '§61.1(b) "Cross-country time" (i): included a landing at a point '
    'other than the point of departure, navigated to by dead reckoning, '
    'pilotage, or a navigation system',
  );
}

/// One of the six purpose-specific credit tests, (ii)-(vii). Each requires,
/// in order: [applies] (the aircraft category this test is written for),
/// [generalCrossCountry] (the flight is cross-country at all, per (i) —
/// (ii)-(v) presuppose this), and finally [furthestNm] exceeding
/// [thresholdNm].
///
/// (vi) and (vii) drop the landing: they ask for a flight "at least a
/// straight-line distance of more than 50 nautical miles from the original
/// point of departure" and say nothing of landing there. [landingRequired] is
/// false for those two, and [furthestNm] then includes points overflown.
DerivedQuantity _creditTest({
  required String citation,
  required bool applies,
  required String exclusionReason,
  bool landingRequired = true,
  required bool generalCrossCountry,
  required double? furthestNm,
  required double thresholdNm,
  required FlightDuration blockTime,
  String unasked = '',
}) {
  if (!applies) {
    return DerivedQuantity.zero('$citation: does not apply — $exclusionReason');
  }
  if (landingRequired && !generalCrossCountry) {
    return DerivedQuantity.zero(
      '$citation: no landing away from the point of departure, so this is '
      'not cross-country time at all',
    );
  }
  if (furthestNm == null) {
    return DerivedQuantity.notCreditable(
      FlightDuration.zero,
      '$citation: distance from the point of departure could not be '
      'computed — no other waypoint resolved to a position',
    );
  }
  final furthest = landingRequired ? 'furthest landing' : 'furthest point';
  if (furthestNm > thresholdNm) {
    return DerivedQuantity.creditable(
      blockTime,
      '$citation: $furthest ${furthestNm.toStringAsFixed(1)} NM '
      'from the point of departure, more than $thresholdNm NM required',
    );
  }
  return DerivedQuantity.zero(
    '$citation: $furthest ${furthestNm.toStringAsFixed(1)} NM from '
    'the point of departure, needs more than $thresholdNm NM$unasked',
  );
}
