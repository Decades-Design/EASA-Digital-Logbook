import '../model/aerodrome_directory.dart';
import '../model/flight.dart';
import '../model/flight_duration.dart';
import '../projection/derived_quantity.dart';
import 'faa_flight_time.dart';
import 'night_time_support.dart';

/// FAA `night_rule` primitive. `§1.1` defines night, for *logging* flight
/// time, identically to EASA's `FCL.010` — the period between the end of
/// evening civil twilight and the beginning of morning civil twilight — so
/// this reuses the same [civilTwilightNightPortion] the EASA primitive
/// (#21) does, under a different key and citation.
///
/// `§61.57(b)` night *takeoff and landing currency* uses a second, distinct
/// window: one hour after sunset to one hour before sunrise, always later-
/// starting and earlier-ending than the twilight window — a landing can be
/// night for logging but not yet night for currency, and vice versa,
/// `docs/jurisdiction-matrix.md` line 88. This primitive does not compute
/// that window: `Flight.nightCurrencyLandings` and `nightCurrencyTakeoffs`
/// record it as raw, pilot-entered facts per CLAUDE.md rule 2, separate from
/// the civil-twilight night counts on `Flight.landings`. Rule 5 is why the two are kept under different names rather than
/// one "night" quantity meaning two different things depending on which
/// part of the app reads it.
///
/// `§91.209`'s position-lights window (sunset to sunrise, a third definition)
/// is deliberately not implemented — nothing in this app advises on
/// position lights.
Map<String, DerivedQuantity> faaNightTime(
  Flight flight,
  AerodromeDirectory aerodromes,
) {
  final exclusion = faaAircraftExclusion(flight);
  if (exclusion != null) {
    return {'nightFlightTime': DerivedQuantity.zero(exclusion)};
  }
  final night = civilTwilightNightPortion(flight, aerodromes);

  if (night == null) {
    return {
      'nightFlightTime': DerivedQuantity.notCreditable(
        FlightDuration.zero,
        "§1.1 'night': neither the departure nor the destination in this "
        "flight's route could be resolved to a position, so night flight "
        'time cannot be computed',
      ),
    };
  }

  // #27: a caller must never present a block-time-substituted reading as
  // indistinguishable from one measured against real airborne instants.
  final caveat = night.airborneTimesUsed
      ? ''
      : ' — takeoff/landing were not recorded, so off-blocks/on-blocks '
            'were used instead; this may overstate night flight time by '
            'including ground time';

  return {
    'nightFlightTime': DerivedQuantity.creditable(
      night.value,
      "§1.1 'night': end of evening civil twilight to beginning of "
      "morning civil twilight, along the flight's route — logging only; "
      "§61.57(b) night takeoff/landing currency is a separate, later-"
      'starting window recorded separately, not this '
      'quantity$caveat',
    ),
  };
}
