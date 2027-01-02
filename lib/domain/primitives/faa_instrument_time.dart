import '../model/flight.dart';
import '../model/flight_duration.dart';
import '../model/flight_question.dart';
import '../projection/derived_quantity.dart';
import 'faa_flight_time.dart';

/// FAA `instrument_rule` primitive: `§61.51(g)(1)` actual instrument time and
/// `§61.51(b)(3)(iii)` simulated instrument time, kept as two independent
/// figures — unlike [easaInstrumentTime]'s single IFR column, the FAA has no
/// concept of "flew under an IFR flight plan" as a loggable quantity at all,
/// so [Flight.ifrFlightPlanFiled] is never read here.
///
/// `instrument` is the two together, which is what §61.65(d)(2) and
/// §61.159(a)(4) ask for.
///
/// Both figures are stored, not derived from [blockTime]: `Flight.dart`
/// already carries [Flight.actualInstrumentTime] and
/// [Flight.simulatedInstrumentTime] as raw pilot-entered facts (rule 2 —
/// nobody can reconstruct after the fact how much of a flight was flown
/// solely by reference to instruments), so this primitive's job is only to
/// carry them into a [DerivedQuantity], not to compute them.
Map<String, DerivedQuantity> faaInstrumentTime(
  Flight flight,
  FlightDuration blockTime,
) {
  final exclusion = faaAircraftExclusion(flight);
  if (exclusion != null) {
    final nothing = DerivedQuantity.zero(exclusion);
    return {
      'instrument': nothing,
      'actualInstrument': nothing,
      'simulatedInstrument': nothing,
    };
  }
  if (flight.notAsked.contains(FlightQuestion.instrumentTime)) {
    final unasked = DerivedQuantity.zero(
      '§61.51(g)(1): you were not asked about time by sole reference to '
      'instruments',
    );
    return {
      'instrument': unasked,
      'actualInstrument': unasked,
      'simulatedInstrument': unasked,
    };
  }
  final both = flight.actualInstrumentTime + flight.simulatedInstrumentTime;
  return {
    'instrument': both > flight.faaFlightTime
        ? DerivedQuantity.notCreditable(
            both,
            '§61.51(g)(1): the instrument time recorded is longer than the '
            'flight',
          )
        : DerivedQuantity.creditable(
            both,
            '§61.51(g)(1): time by sole reference to instruments, actual or '
            'simulated',
          ),
    'actualInstrument': DerivedQuantity.creditable(
      flight.actualInstrumentTime,
      '§61.51(g)(1): time by sole reference to instruments, actual '
      'conditions',
    ),
    'simulatedInstrument': DerivedQuantity.creditable(
      flight.simulatedInstrumentTime,
      '§61.51(b)(3)(iii): time by sole reference to instruments, simulated',
    ),
  };
}
