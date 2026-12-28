import '../model/calendar_date.dart';
import '../repository/flight_read_repository.dart';
import 'starting_totals.dart';
import 'totals_summary.dart';

/// The days a total covers, both ends included. A null end is open: no [from]
/// reaches back to the first flight, no [to] takes in the latest one.
class TotalsPeriod {
  const TotalsPeriod({this.from, this.to});

  static const allTime = TotalsPeriod();

  final CalendarDate? from;
  final CalendarDate? to;

  bool get isAllTime => from == null && to == null;

  bool includes(CalendarDate date) =>
      (from == null || date >= from!) && (to == null || date <= to!);

  /// The days in both.
  TotalsPeriod within(TotalsPeriod other) => TotalsPeriod(
    from: switch ((from, other.from)) {
      (final a?, final b?) => a > b ? a : b,
      (final a, final b) => a ?? b,
    },
    to: switch ((to, other.to)) {
      (final a?, final b?) => a < b ? a : b,
      (final a, final b) => a ?? b,
    },
  );

  @override
  bool operator ==(Object other) =>
      other is TotalsPeriod && other.from == from && other.to == to;

  @override
  int get hashCode => Object.hash(from, to);

  @override
  String toString() => 'TotalsPeriod($from to $to)';
}

/// The periods offered ready-made (#85).
enum PeriodPreset {
  allTime,
  last28Days,
  last90Days,
  last12Months,
  thisYear,
  lastYear;

  /// The "last" ones start on the day that many days or months before [today],
  /// as currency's rolling windows do (`RuleWindow.startFor`), so a total and
  /// a currency rule over the same days count the same flights.
  TotalsPeriod on(CalendarDate today) => switch (this) {
    allTime => TotalsPeriod.allTime,
    last28Days => TotalsPeriod(from: today.addDays(-28), to: today),
    last90Days => TotalsPeriod(from: today.addDays(-90), to: today),
    last12Months => TotalsPeriod(from: today.addMonths(-12), to: today),
    thisYear => TotalsPeriod(from: CalendarDate(today.year, 1, 1), to: today),
    lastYear => TotalsPeriod(
      from: CalendarDate(today.year - 1, 1, 1),
      to: CalendarDate(today.year - 1, 12, 31),
    ),
  };
}

/// What the totals of a [TotalsPeriod] are made of.
///
/// Starting totals are one sum with no dates inside it, so they join a period
/// only when all of them fall in it. They are never split.
class TotalsBasis {
  factory TotalsBasis({
    required List<FlightRecord> flights,
    required StartingTotals? starting,
    required TotalsPeriod period,
  }) {
    final inPeriod = [
      for (final record in flights)
        if (period.includes(flightDate(record))) record,
    ];
    final whole =
        starting != null &&
        period.from == null &&
        (period.to == null || period.to! >= starting.upTo);
    return TotalsBasis._(
      flights: inPeriod,
      added: whole ? flightsToAdd(inPeriod, starting) : inPeriod,
      starting: whole ? starting : null,
      startingLeftOut:
          starting != null &&
              !whole &&
              (period.from == null || period.from! <= starting.upTo)
          ? starting
          : null,
    );
  }

  const TotalsBasis._({
    required this.flights,
    required this.added,
    required this.starting,
    required this.startingLeftOut,
  });

  /// Every flight in the period.
  final List<FlightRecord> flights;

  /// The part of [flights] that [starting] does not already include.
  final List<FlightRecord> added;

  /// The starting totals to add to [added], or null when there are none or
  /// they do not belong in this period.
  final StartingTotals? starting;

  /// Starting totals that cover some of the period without fitting in it. A
  /// screen has to say so: flights in the old logbook alone are missing from
  /// this period, and nothing can tell how many.
  final StartingTotals? startingLeftOut;
}
