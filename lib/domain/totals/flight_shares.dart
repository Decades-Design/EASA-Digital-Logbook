import '../model/flight_duration.dart';
import '../model/flight.dart';
import '../model/flight_times.dart';
import '../model/pilot_capacity.dart';
import '../projection/projection.dart';
import '../projection/projection_result.dart';
import '../repository/flight_read_repository.dart';
import 'totals_summary.dart';

/// What one flight adds to one total. A total and the list of flights behind
/// it (#85) are both read from these, so they cannot disagree.
class FlightShare<T> {
  const FlightShare(
    this.record,
    this.value, {
    this.notCounted,
    this.unsigned = false,
  });

  final FlightRecord record;
  final T value;

  /// Why [value] is left out of the total, for time that was flown but cannot
  /// be relied on yet, such as an unsigned PICUS. Null when it counts.
  final String? notCounted;

  /// Whether [value] counts although the instructor has not signed for it.
  final bool unsigned;

  bool get counted => notCounted == null;
}

List<FlightShare<FlightDuration>> blockTimeShares(
  Iterable<FlightRecord> flights,
) => [
  for (final record in flights) FlightShare(record, record.flight.blockTime),
];

/// Flights flown as sole occupant.
List<FlightShare<FlightDuration>> soloShares(Iterable<FlightRecord> flights) =>
    blockTimeShares(flights.where((r) => r.flight.capacity.soleOccupant));

/// Flights without a signature they should have, a raw fact and so the same
/// under every authority.
List<FlightShare<FlightDuration>> unsignedShares(
  Iterable<FlightRecord> flights,
) => blockTimeShares(
  flights.where((r) => awaitsCountersignature(r.flight.capacity)),
);

typedef ProjectedRecord = (FlightRecord, ProjectionResult);

/// Every flight read under one authority, once for all the totals drawn from
/// it: working out night time for a whole logbook is not cheap.
List<ProjectedRecord> projectRecords(
  Iterable<FlightRecord> flights,
  Projection projection,
) => [
  for (final record in flights)
    (record, projection.project(record.flight, record.aircraft)),
];

/// The flights with any of the quantity called [name].
List<FlightShare<FlightDuration>> quantityShares(
  Iterable<ProjectedRecord> projected,
  String name,
) => [
  for (final (record, result) in projected)
    if (result[name] case final quantity?
        when quantity.value != FlightDuration.zero)
      FlightShare(
        record,
        quantity.value,
        notCounted: quantity.creditable ? null : quantity.explanation,
        unsigned: quantity.unsigned,
      ),
];

/// Cross-country time on flights flown with command authority.
List<FlightShare<FlightDuration>> crossCountryPicShares(
  Iterable<ProjectedRecord> projected,
) => quantityShares(
  projected.where((p) => p.$1.flight.capacity.commandAuthority),
  'crossCountry',
);

/// Full stops, then touch-and-goes, which currency rules count differently.
typedef StopCounts = (int fullStop, int touchAndGo);

List<FlightShare<StopCounts>> stopShares(
  Iterable<FlightRecord> flights,
  StopCounts Function(FlightRecord record) countsOf,
) => [
  for (final record in flights)
    if (countsOf(record) case final counts when counts != (0, 0))
      FlightShare(record, counts),
];

StopCounts dayStops(CircuitCounts counts) =>
    (counts.dayFullStop, counts.dayTouchAndGo);

StopCounts nightStops(CircuitCounts counts) =>
    (counts.nightFullStop, counts.nightTouchAndGo);

List<FlightShare<int>> approachShares(Iterable<FlightRecord> flights) => [
  for (final record in flights)
    if (record.flight.approaches.fold(0, (n, a) => n + a.count) case final count
        when count > 0)
      FlightShare(record, count),
];

/// How many aerodromes each flight reached that no earlier one of [flights]
/// had, so that the shares add up to [aerodromesVisited].
List<FlightShare<int>> newAerodromeShares(Iterable<FlightRecord> flights) {
  final seen = <String>{};
  final byDate = [...flights]
    ..sort((a, b) => a.flight.offBlocks.compareTo(b.flight.offBlocks));
  return [
    for (final record in byDate)
      if (record.flight.route.where(seen.add).length case final added
          when added > 0)
        FlightShare(record, added),
  ];
}
