import '../../domain/experience/custom_goal.dart';
import '../../domain/model/flight_duration.dart';
import '../../domain/projection/projection.dart';
import '../../domain/repository/flight_read_repository.dart';
import '../../domain/totals/flight_shares.dart';
import '../../domain/totals/starting_totals.dart';
import '../../domain/totals/totals_period.dart';
import '../../domain/totals/totals_summary.dart';
import '../jurisdiction_display.dart';
import '../totals/totals_figure.dart';

/// What a goal of the pilot's own can count that is the same under every
/// authority, by the name it is stored under.
const customGoalMeasures = {
  'total': 'Total time of flight',
  'solo': 'Solo time',
  'landings': 'Landings',
  'nightLandings': 'Landings at night',
  'approaches': 'Instrument approaches',
  'aerodromes': 'Aerodromes visited',
};

const _numbers = {'landings', 'nightLandings', 'approaches', 'aerodromes'};

/// And what it can count under one authority's rules: the figures of Totals.
Map<String, String> customGoalQuantities(String jurisdictionId) => {
  for (final (name, label) in [
    ...?functionRowsByJurisdiction[jurisdictionId],
    ...?conditionRowsByJurisdiction[jurisdictionId],
    (crossCountryPicQuantity, 'Cross-country, of which PIC'),
  ])
    name: label,
};

/// Whether [measure] is hours rather than a number of something.
bool measuresTime(String measure) => !_numbers.contains(measure);

extension CustomGoalDisplay on CustomGoal {
  String get measureLabel => switch (jurisdictionId) {
    null => customGoalMeasures[measure] ?? measure,
    final id => customGoalQuantities(id)[measure] ?? measure,
  };

  TotalsPeriod get period => TotalsPeriod(from: from, to: by);

  List<FlightRecord> _wanted(Iterable<FlightRecord> flights) => [
    for (final record in flights)
      if (aircraftType == null ||
          aircraftTypeLabel(record.aircraft) == aircraftType)
        record,
  ];

  TotalsFigure<T> _figure<T>(
    FigureUnit<T> unit,
    List<FlightShare<T>> Function(List<FlightRecord> flights) shares, [
    T? Function(StartingTotals starting)? starting,
  ]) => TotalsFigure(
    title: title,
    unit: unit,
    jurisdictionId: jurisdictionId,
    shares: (flights) => shares(_wanted(flights)),
    // Starting totals are not split by type, so a goal in one counts the
    // flights in the app, all of them.
    startingPart: aircraftType == null && starting != null
        ? StartingPart.added
        : StartingPart.ignored,
    starting: starting,
  );

  /// For a goal in hours. The same shares as Totals, so that the two agree.
  /// [projection] is that of the goal's own authority, null if it has none.
  TotalsFigure<FlightDuration> timeFigure(Projection? projection) {
    final jurisdictionId = this.jurisdictionId;
    if (jurisdictionId != null) {
      return _figure(timeUnit, (flights) {
        final projected = projectRecords(flights, projection!);
        return measure == crossCountryPicQuantity
            ? crossCountryPicShares(projected)
            : quantityShares(projected, measure);
      }, (starting) => starting.figure(jurisdictionId, measure));
    }
    return measure == 'solo'
        ? _figure(timeUnit, soloShares, (starting) => starting.solo)
        : _figure(timeUnit, blockTimeShares, (starting) => starting.totalTime);
  }

  /// For a goal that is a number of something.
  TotalsFigure<int> countFigure() => switch (measure) {
    'nightLandings' => _figure(
      numberUnit,
      (flights) => _landings(flights, day: false),
      (starting) => starting.landingsNight,
    ),
    'approaches' => _figure(
      numberUnit,
      approachShares,
      (starting) => starting.approaches,
    ),
    'aerodromes' => _figure(numberUnit, newAerodromeShares),
    _ => _figure(
      numberUnit,
      (flights) => _landings(flights, day: true),
      (starting) => switch ((starting.landingsDay, starting.landingsNight)) {
        (final day?, final night?) => day + night,
        _ => null,
      },
    ),
  };
}

List<FlightShare<int>> _landings(
  List<FlightRecord> flights, {
  required bool day,
}) => [
  for (final (record, landings) in flights.map((r) => (r, r.flight.landings)))
    if (landings.nightFullStop +
            landings.nightTouchAndGo +
            (day ? landings.dayFullStop + landings.dayTouchAndGo : 0)
        case final count when count > 0)
      FlightShare(record, count),
];
