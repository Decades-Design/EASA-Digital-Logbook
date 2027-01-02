import '../model/flight.dart';
import '../model/flight_duration.dart';
import '../model/flight_question.dart';
import '../projection/derived_quantity.dart';

/// EASA `instrument_rule` primitive: `AMC1 FCL.050` column 9 ("operational
/// condition time") holds IFR time, which `FCL.010` defines as the time
/// "during which the aircraft is being operated under the Instrument Flight
/// Rules" -- [Flight.ifrTime], not the whole of a flight that filed a plan.
///
/// This is the operational condition, not the meteorological one:
/// `docs/jurisdiction-matrix.md` §3 is explicit that "an IFR flight entirely
/// in VMC = full EASA IFR time, zero FAA instrument time" — see
/// [faaInstrumentTime] for the other half of that divergence. EASA has no
/// separate simulated-instrument column.
///
/// `instrument` is `FCL.010` "instrument flight time": controlling the aircraft
/// "solely by reference to instruments", in cloud or under a hood. The logbook
/// has no column for it, but licences ask for it (`FCL.510.A(b)(4)`).
Map<String, DerivedQuantity> easaInstrumentTime(
  Flight flight,
  FlightDuration blockTime,
) {
  final ifrTime = flight.ifrTime;
  final byInstruments =
      flight.actualInstrumentTime + flight.simulatedInstrumentTime;
  return {
    'instrument': byInstruments > blockTime
        ? DerivedQuantity.notCreditable(
            byInstruments,
            'FCL.010: the instrument time recorded is longer than the flight',
          )
        : byInstruments == FlightDuration.zero &&
              flight.notAsked.contains(FlightQuestion.instrumentTime)
        ? DerivedQuantity.zero(
            "FCL.010 'instrument flight time': you were not asked about it",
          )
        : DerivedQuantity.creditable(
            byInstruments,
            "FCL.010 'instrument flight time': solely by reference to "
            'instruments',
          ),
    'ifr': switch (ifrTime) {
      null when flight.ifrFlightPlanFiled => DerivedQuantity.notCreditable(
        FlightDuration.zero,
        'FCL.010: an IFR flight plan was filed, but not how much of the '
        'flight was under IFR',
      ),
      null when flight.notAsked.contains(FlightQuestion.ifr) =>
        DerivedQuantity.zero(
          'FCL.010: you were not asked how much of the flight was under IFR',
        ),
      null || FlightDuration.zero => DerivedQuantity.zero(
        'FCL.010: no time under IFR recorded',
      ),
      _ when ifrTime > blockTime => DerivedQuantity.notCreditable(
        ifrTime,
        'FCL.010: the IFR time recorded is longer than the flight',
      ),
      _ => DerivedQuantity.creditable(
        ifrTime,
        'AMC1 FCL.050 column 9: time operated under IFR',
      ),
    },
  };
}
