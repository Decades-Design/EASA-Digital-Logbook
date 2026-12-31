import '../model/calendar_date.dart';
import '../model/flight_duration.dart';
import '../model/flight_times.dart';
import 'totals_period.dart';
import 'totals_summary.dart';

/// The total time of flight at the end of [date].
typedef RunningTotal = ({CalendarDate date, FlightDuration total});

/// One line of the figures behind the graph.
class RunningTotalRow {
  const RunningTotalRow({
    required this.period,
    required this.flown,
    required this.total,
  });

  /// The days [flown] is about. [total] is as of the last of them.
  final TotalsPeriod period;
  final FlightDuration flown;
  final FlightDuration total;
}

/// How total time of flight grew over a period (#87), up to the same figure
/// that heads the Totals screen.
///
/// Starting totals have no dates inside them, so where they count, the graph
/// starts from them on the day they end rather than from zero.
class TotalOverTime {
  const TotalOverTime._({
    required this.opening,
    required this.points,
    required this.last,
    required this.rows,
  });

  /// Null without a flight to draw.
  static TotalOverTime? of(
    TotalsBasis basis,
    TotalsPeriod period, {
    required CalendarDate today,
  }) {
    if (basis.added.isEmpty) return null;
    final byDate = <CalendarDate, FlightDuration>{};
    for (final record in basis.added) {
      final date = flightDate(record);
      byDate[date] =
          (byDate[date] ?? FlightDuration.zero) + record.flight.blockTime;
    }
    final dates = byDate.keys.toList()..sort();

    final starting = basis.starting;
    final opening = (
      date: starting?.upTo ?? (period.from ?? dates.first).addDays(-1),
      total: starting?.totalTime ?? FlightDuration.zero,
    );
    var total = opening.total;
    final points = [
      for (final date in dates) (date: date, total: total += byDate[date]!),
    ];

    final asked = period.to;
    var last = asked == null || asked > today ? today : asked;
    // One logged in the future is still in the total.
    if (dates.last > last) last = dates.last;

    final days = TotalsPeriod(from: opening.date.addDays(1), to: last);
    var running = opening.total;
    return TotalOverTime._(
      opening: opening,
      points: points,
      last: last,
      rows: [
        for (final bucket in bucketTotals(
          basis.added,
          granularityFor(last.differenceInDays(days.from!)),
          last,
          from: days.from,
          most: null,
        ))
          RunningTotalRow(
            period: bucket.period.within(days),
            flown: bucket.value,
            total: running += bucket.value,
          ),
      ],
    );
  }

  /// Before the first flight: nothing, or the starting totals.
  final RunningTotal opening;

  /// One per day flown, oldest first.
  final List<RunningTotal> points;

  /// The day the graph ends, which is seldom one that was flown.
  final CalendarDate last;

  /// The same growth by year, month or week, whichever suits its length.
  final List<RunningTotalRow> rows;

  FlightDuration get total => points.last.total;

  FlightDuration on(CalendarDate date) =>
      points.lastWhere((p) => p.date <= date, orElse: () => opening).total;
}
