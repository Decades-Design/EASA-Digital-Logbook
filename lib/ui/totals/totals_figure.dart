import '../../domain/model/flight_duration.dart';
import '../../domain/model/simulator_session.dart';
import '../../domain/repository/flight_read_repository.dart';
import '../../domain/totals/flight_shares.dart';
import '../../domain/totals/starting_totals.dart';
import '../../domain/totals/totals_period.dart';
import '../widgets/date_format.dart';
import '../widgets/duration_text.dart';

/// How a kind of figure adds up and reads.
class FigureUnit<T> {
  const FigureUnit({required this.zero, required this.add, required this.text});

  final T zero;
  final T Function(T a, T b) add;
  final String Function(T value) text;

  T sum(Iterable<FlightShare<T>> shares) => [
    for (final share in shares)
      if (share.counted) share.value,
  ].fold(zero, add);

  /// The part of [sum] without the instructor's signature, or null if it is all
  /// signed.
  String? unsigned(Iterable<FlightShare<T>> shares) {
    final unsigned = shares.where((s) => s.counted && s.unsigned);
    return unsigned.isEmpty ? null : text(sum(unsigned));
  }
}

final timeUnit = FigureUnit<FlightDuration>(
  zero: FlightDuration.zero,
  add: (a, b) => a + b,
  text: (value) => value.text,
);

final numberUnit = FigureUnit<int>(
  zero: 0,
  add: (a, b) => a + b,
  text: (value) => '$value',
);

final stopsUnit = FigureUnit<StopCounts>(
  zero: (0, 0),
  add: (a, b) => (a.$1 + b.$1, a.$2 + b.$2),
  text: (value) => '${value.$1} / ${value.$2}',
);

/// How a figure stands to the starting totals (#81).
enum StartingPart {
  /// Adds the starting figure, or says that none was entered.
  added,

  /// Leaves out the flights that the starting totals include, but has no
  /// starting figure to add: they are not split that way.
  notSplit,

  /// Only counts what is in the app, and every flight of it, because it is
  /// about when something was flown.
  ignored,
}

/// A part of a figure that no list of its flights adds up to, because it counts
/// only up to a limit.
class FigureExtra<T> {
  const FigureExtra({
    required this.title,
    required this.detail,
    required this.value,
  });

  final String title;
  final String detail;
  final T value;
}

/// One number on Totals, with what it takes to list the flights behind it.
class TotalsFigure<T> {
  const TotalsFigure({
    required this.title,
    required this.unit,
    required this.shares,
    this.jurisdictionId,
    this.startingPart = StartingPart.added,
    this.starting,
    this.note,
    this.extras,
  });

  final String title;
  final FigureUnit<T> unit;

  /// Worked out afresh from the flights as they are now, since one may be
  /// edited or deleted from the list this figure opens.
  final List<FlightShare<T>> Function(List<FlightRecord> flights) shares;

  /// The authority whose rules give this figure, or null for one that is the
  /// same under all of them (CLAUDE.md rule 5).
  final String? jurisdictionId;

  final StartingPart startingPart;

  /// The starting figure, for [StartingPart.added]. Null for one the pilot
  /// never entered.
  final T? Function(StartingTotals starting)? starting;

  /// How to read the number beside each flight, where it is not plain.
  final String? note;

  /// What to add besides [shares], from the same flights and from simulators.
  final List<FigureExtra<T>> Function(
    List<FlightRecord> flights,
    List<SimulatorSession> sessions,
  )?
  extras;

  List<FlightRecord> flightsOf(TotalsBasis basis) =>
      startingPart == StartingPart.ignored ? basis.flights : basis.added;

  /// The figure over [basis], leaving out any [extras].
  T totalOf(TotalsBasis basis) {
    final fromFlights = unit.sum(shares(flightsOf(basis)));
    final carried = startingPart == StartingPart.added && basis.starting != null
        ? starting?.call(basis.starting!)
        : null;
    return carried == null ? fromFlights : unit.add(fromFlights, carried);
  }
}

/// [period] in the pilot's own date format.
String periodDates(TotalsPeriod period, AppDateFormat format) => switch ((
  period.from,
  period.to,
)) {
  (null, null) => 'All time',
  (final from?, null) => 'From ${format.format(from)}',
  (null, final to?) => 'Up to ${format.format(to)}',
  (final from?, final to?) when from == to => format.format(from),
  (final from?, final to?) => '${format.format(from)} to ${format.format(to)}',
};

String alreadyInStartingTotals(int count, String upTo) => count == 1
    ? '1 flight up to $upTo is already in your starting totals, so it is '
          'not added again.'
    : '$count flights up to $upTo are already in your starting totals, so '
          'they are not added again.';

String startingTotalsLeftOut(String upTo) =>
    'Your starting totals, up to $upTo, have no dates inside them, so they '
    'are not in this period. Flights that are only in your old logbook are '
    'missing here.';
