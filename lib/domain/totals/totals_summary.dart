import '../model/aircraft.dart';
import '../model/aerodrome_directory.dart';
import '../model/calendar_date.dart';
import '../model/flight.dart';
import '../model/flight_duration.dart';
import '../model/flight_logbook_date.dart';
import '../model/flight_times.dart';
import '../primitives/easa_aircraft_class.dart';
import '../primitives/easa_multi_pilot_time.dart';
import '../repository/flight_read_repository.dart';
import 'starting_totals.dart';
import 'totals_period.dart';

/// Pure aggregation over a flight set for the Totals screen — mirrors
/// `currency_dashboard.dart`'s shape (no Flutter import, unit-tested,
/// deterministic). Every figure here is either jurisdiction-agnostic (total
/// time of flight, aircraft hours, take-off/landing counts — CLAUDE.md rule
/// 5) or a raw-fact sum straight off [Flight]/`PilotCapacity`; anything
/// genuinely jurisdiction-dependent (PIC/dual/night/instrument/...) goes
/// through a projection instead. The figures a pilot can open to see their
/// flights are in `flight_shares.dart`.

/// The flights to add on top of [starting]: those it does not already include.
List<FlightRecord> flightsToAdd(
  List<FlightRecord> flights,
  StartingTotals? starting,
) => starting == null
    ? flights
    : [
        for (final record in flights)
          if (!starting.covers(record.flight)) record,
      ];

// ---- Time tab.

enum Granularity { year, month, week, day }

class TimeBucket {
  const TimeBucket({
    required this.label,
    required this.period,
    required this.value,
    required this.isCurrent,
  });

  final String label;
  final TotalsPeriod period;
  final FlightDuration value;

  /// Whether today falls in it.
  final bool isCurrent;
}

/// The coarsest one that still splits up a period of [days].
Granularity granularityFor(int days) {
  if (days <= 92) return Granularity.week;
  return days <= 366 ? Granularity.month : Granularity.year;
}

/// The most bars a chart of a chosen period has: 90 days in weeks, or 12 months
/// that start partway through one.
const _mostBuckets = 13;

/// Buckets total time of flight into periods ending with the one [asOf] falls
/// in, oldest first: [count] of them, or as many as it takes to reach back to
/// [from], up to [most] unless that is null.
///
/// [Granularity.week] is rolling 7-day windows ending at [asOf], not ISO
/// calendar weeks — a deliberate simplification for a chart axis label, not
/// a figure anything else depends on.
///
/// [today] is [asOf] unless the chart ends in the past.
List<TimeBucket> bucketTotals(
  List<FlightRecord> flights,
  Granularity granularity,
  CalendarDate asOf, {
  int count = 8,
  CalendarDate? from,
  CalendarDate? today,
  int? most = _mostBuckets,
}) {
  final now = today ?? asOf;
  final needed = from == null
      ? count
      : _bucketsBack(granularity, asOf, from) + 1;
  final periods = [
    for (var back = needed.clamp(1, most ?? needed) - 1; back >= 0; back--)
      _bucketPeriod(granularity, asOf, back),
  ];
  final totals = List.filled(periods.length, FlightDuration.zero);
  for (final record in flights) {
    final back = _bucketsBack(granularity, asOf, flightDate(record));
    // Before the chart begins, or logged in the future.
    if (back < 0 || back >= periods.length) continue;
    totals[periods.length - 1 - back] += record.flight.blockTime;
  }
  return [
    for (final (i, period) in periods.indexed)
      TimeBucket(
        label: _bucketLabel(granularity, period.to!, asOf, now),
        period: period,
        value: totals[i],
        isCurrent: period.includes(now),
      ),
  ];
}

/// How many buckets before the one holding [asOf] the one holding [date] is.
/// Negative for a later one.
int _bucketsBack(
  Granularity granularity,
  CalendarDate asOf,
  CalendarDate date,
) => switch (granularity) {
  Granularity.year => asOf.year - date.year,
  Granularity.month => (asOf.year - date.year) * 12 + asOf.month - date.month,
  // Floored, so that tomorrow is not in this week.
  Granularity.week => (asOf.differenceInDays(date) / 7).floor(),
  Granularity.day => asOf.differenceInDays(date),
};

TotalsPeriod _bucketPeriod(
  Granularity granularity,
  CalendarDate asOf,
  int back,
) {
  switch (granularity) {
    case Granularity.year:
      final year = asOf.year - back;
      return TotalsPeriod(
        from: CalendarDate(year, 1, 1),
        to: CalendarDate(year, 12, 31),
      );
    case Granularity.month:
      final first = CalendarDate(asOf.year, asOf.month, 1).addMonths(-back);
      return TotalsPeriod(from: first, to: first.addMonths(1).addDays(-1));
    case Granularity.week:
      final last = asOf.addDays(-7 * back);
      return TotalsPeriod(from: last.addDays(-6), to: last);
    case Granularity.day:
      final day = asOf.addDays(-back);
      return TotalsPeriod(from: day, to: day);
  }
}

String _bucketLabel(
  Granularity granularity,
  CalendarDate last,
  CalendarDate asOf,
  CalendarDate today,
) {
  switch (granularity) {
    case Granularity.year:
      return '${last.year}';
    case Granularity.month:
      return monthAbbreviations[last.month - 1];
    case Granularity.week:
      if (asOf != today) {
        return '${last.day} ${monthAbbreviations[last.month - 1]}';
      }
      return last == today ? 'now' : '-${today.differenceInDays(last)}d';
    case Granularity.day:
      return '${last.day}';
  }
}

const monthAbbreviations = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// The day a flight belongs to: the UTC date it went off blocks.
CalendarDate flightDate(FlightRecord record) => record.flight.logbookDate;

// ---- Aircraft tab.

/// "SEP (land)" / "MEP (land)" / "TMG" from an aircraft's own facts — pure
/// formatting, not regulatory logic, so it lives here rather than as a
/// primitive. Turboprop/turbofan/turbojet aircraft (typically type-rated,
/// not class-rated) fall back to their own type label, which
/// [groupByAircraft] then collapses a class down to a single row for —
/// there is no separate "class" concept above a jet's own type the way
/// there is for a piston single or twin.
String aircraftClassLabel(Aircraft aircraft) {
  if (aircraft.category == AircraftCategory.touringMotorGlider) {
    return 'TMG';
  }
  if (aircraft.category == AircraftCategory.aeroplane &&
      (aircraft.engineType == EngineType.piston ||
          easaClassRatings(aircraft).any((name) => name.startsWith('SEP')))) {
    final surface = switch (aircraft.operatingSurface) {
      OperatingSurface.land => 'land',
      OperatingSurface.sea => 'sea',
      OperatingSurface.amphibian => 'amphibian',
    };
    final prefix = easaIsSingleEngine(aircraft) ? 'SEP' : 'MEP';
    return '$prefix ($surface)';
  }
  return aircraftTypeLabel(aircraft);
}

/// The specific type an aircraft resolves to for grouping — the same
/// fallback chain `Aircraft.typeRatingDesignator`'s own dartdoc describes
/// for joining two registrations of one type into a single held rating.
String aircraftTypeLabel(Aircraft aircraft) =>
    aircraft.typeRatingDesignator ??
    aircraft.icaoTypeDesignator ??
    '${aircraft.manufacturer} ${aircraft.model}'.trim();

bool isMultiPilot(FlightRecord record) =>
    easaIsMultiPilot(record.flight, record.aircraft);

class AircraftTypeTotal {
  const AircraftTypeTotal({required this.typeLabel, required this.total});
  final String typeLabel;
  final FlightDuration total;
}

class AircraftClassTotal {
  const AircraftClassTotal({
    required this.classLabel,
    required this.total,
    required this.types,
  });
  final String classLabel;
  final FlightDuration total;
  final List<AircraftTypeTotal> types;

  /// True when this class has exactly one type sharing its own label (the
  /// jet case [aircraftClassLabel] describes) — the row this collapses to a
  /// single line for, rather than a class header repeating its only child.
  bool get isSingleType =>
      types.length == 1 && types.single.typeLabel == classLabel;
}

class AircraftGroupTotal {
  const AircraftGroupTotal({
    required this.multiPilot,
    required this.total,
    required this.classes,
  });
  final bool multiPilot;
  final FlightDuration total;
  final List<AircraftClassTotal> classes;
}

/// Single-pilot/multi-pilot ([isMultiPilot]) → class
/// (`aircraftClassLabel`) → specific type (`aircraftTypeLabel`), each level
/// carrying its own summed block time. Single-pilot sorts before
/// multi-pilot always (there are only ever the two); classes and types
/// within a group sort by descending total.
List<AircraftGroupTotal> groupByAircraft(List<FlightRecord> flights) {
  final byMultiPilot = <bool, Map<String, Map<String, FlightDuration>>>{};

  for (final record in flights) {
    final multiPilot = isMultiPilot(record);
    final classLabel = aircraftClassLabel(record.aircraft);
    final typeLabel = aircraftTypeLabel(record.aircraft);
    final classes = byMultiPilot.putIfAbsent(multiPilot, () => {});
    final types = classes.putIfAbsent(classLabel, () => {});
    types[typeLabel] =
        (types[typeLabel] ?? FlightDuration.zero) + record.flight.blockTime;
  }

  final groups = <AircraftGroupTotal>[];
  for (final multiPilot in [false, true]) {
    final classes = byMultiPilot[multiPilot];
    if (classes == null || classes.isEmpty) continue;

    final classTotals = [
      for (final entry in classes.entries)
        AircraftClassTotal(
          classLabel: entry.key,
          total: FlightDuration.sum(entry.value.values),
          types: [
            for (final typeEntry in entry.value.entries)
              AircraftTypeTotal(
                typeLabel: typeEntry.key,
                total: typeEntry.value,
              ),
          ]..sort((a, b) => b.total.compareTo(a.total)),
        ),
    ]..sort((a, b) => b.total.compareTo(a.total));

    groups.add(
      AircraftGroupTotal(
        multiPilot: multiPilot,
        total: FlightDuration.sum(classTotals.map((c) => c.total)),
        classes: classTotals,
      ),
    );
  }
  return groups;
}

/// Distinct aircraft (by registration) flown across [flights].
int distinctAircraftFlown(List<FlightRecord> flights) =>
    {for (final record in flights) record.aircraft.registration}.length;

// ---- Conditions tab.

/// The first of them, if several are as long.
FlightRecord? longestFlight(List<FlightRecord> flights) => flights.isEmpty
    ? null
    : flights.reduce((a, b) => b.flight.blockTime > a.flight.blockTime ? b : a);

// ---- Ops tab.

/// Aerodromes visited across every route leg, resolved for country via
/// [directory] — the Ops tab's "Aerodromes visited" row. An identifier the
/// directory doesn't recognise (a private strip, an unlicensed field —
/// `Flight.route`'s own dartdoc) still counts toward [aerodromes] but not
/// toward [countries], since there is nothing to resolve it to.
///
/// Deliberately does not compute a "furthest" distance — that needs a home
/// base reference point that doesn't exist anywhere in the domain yet.
({int aerodromes, int countries}) aerodromesVisited(
  List<FlightRecord> flights,
  AerodromeDirectory directory,
) {
  final icaoCodes = <String>{};
  for (final record in flights) {
    icaoCodes.addAll(record.flight.route);
  }
  final countries = <String>{
    for (final code in icaoCodes)
      if (directory.byIcao(code)?.isoCountry != null)
        directory.byIcao(code)!.isoCountry!,
  };
  return (aerodromes: icaoCodes.length, countries: countries.length);
}
