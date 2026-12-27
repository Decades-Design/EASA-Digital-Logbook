import '../model/flight_duration.dart';
import 'command_time_divergence.dart';
import 'projection_result.dart';

/// The quantities two authorities both have, under each one's own name.
/// Command time is not here: [commandAuthorityTime] already compares it.
/// Instrument time is not either, since EASA logs IFR time and FAA logs time by
/// reference to instruments, which are different things rather than two answers
/// to one question.
const _sharedQuantities = {
  'eu.easa.part-fcl': {
    'dual': 'dual',
    'second in command': 'copilot',
    'night': 'night',
    'cross-country': 'crossCountry',
  },
  'us.faa.part61': {
    'dual': 'dualReceived',
    'second in command': 'sic',
    'night': 'nightFlightTime',
    'cross-country': 'crossCountry',
  },
};

/// How many of the quantities [a] and [b] both have come out at a different
/// time for the same flight.
int countDifferences(ProjectionResult a, ProjectionResult b) {
  FlightDuration timeOf(ProjectionResult result, String concept) {
    final name = _sharedQuantities[result.jurisdictionId]?[concept];
    final quantity = name == null ? null : result[name];
    return quantity != null && quantity.creditable
        ? quantity.value
        : FlightDuration.zero;
  }

  final concepts = {
    ...?_sharedQuantities[a.jurisdictionId]?.keys,
  }.intersection({...?_sharedQuantities[b.jurisdictionId]?.keys});
  return [
    commandAuthorityTime(a) != commandAuthorityTime(b),
    for (final concept in concepts) timeOf(a, concept) != timeOf(b, concept),
  ].where((differs) => differs).length;
}
