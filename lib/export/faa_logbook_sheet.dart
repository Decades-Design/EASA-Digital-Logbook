import '../domain/model/aircraft.dart';
import '../domain/model/calendar_date.dart';
import '../domain/model/flight.dart';
import '../domain/model/flight_duration.dart';
import '../domain/model/simulator_session.dart';
import '../domain/projection/projection.dart';
import '../domain/repository/export_record_repository.dart';
import '../domain/totals/starting_totals.dart';
import 'faa_logbook_row.dart';
import 'logbook_sheet.dart';

/// The printed FAA logbook (#82).
///
/// `§61.51(b)` prescribes what an entry must contain and no layout, so the
/// columns are the ones American logbooks conventionally have. What `§61.51`
/// asks for and no column holds goes in the remarks, see [faaFlightRow].
const faaLogbookSheet = FaaLogbookSheet();

class FaaLogbookSheet extends LogbookSheet<FaaLogbookRow, FaaFigures> {
  const FaaLogbookSheet();

  static const _jurisdictionId = 'us.faa.part61';

  @override
  String get formatLabel => faaLogbookExportFormatLabel;
  @override
  String get authority => 'FAA Part 61';
  @override
  String get fileNamePrefix => 'faa_logbook';
  @override
  String get holderNumberLabel => 'Certificate number';
  @override
  String get certificateName => 'certificate';
  @override
  String formatDate(CalendarDate date) => faaDate(date);

  /// American logbooks usually count in tenths of an hour, and in local dates.
  /// Tenths are not used because they would make the totals drift from the
  /// flights they add up.
  @override
  String get frontPageNote =>
      'Dates are in UTC, as month/day/year. Times are in hours and minutes.';
  @override
  bool get hasAddressPage => false;

  @override
  List<ColumnGroup> get pageOneGroups => const [
    ColumnGroup(null, [Leaf('DATE\n(mm/dd/yyyy)', 64)]),
    ColumnGroup(null, [
      Split('AIRCRAFT', [
        LeafSpec('MAKE AND MODEL', 112),
        LeafSpec('IDENT', 60),
      ]),
    ]),
    ColumnGroup(null, [
      Split('ROUTE OF FLIGHT', [
        LeafSpec('FROM', 42),
        LeafSpec('VIA', 66),
        LeafSpec('TO', 42),
      ]),
    ]),
    ColumnGroup(null, [Leaf('TOTAL\nFLIGHT TIME', 52)]),
    ColumnGroup(null, [
      Split('AIRCRAFT CATEGORY AND CLASS', [
        LeafSpec('AIRPLANE\nSEL', 46),
        LeafSpec('AIRPLANE\nMEL', 46),
        LeafSpec('AIRPLANE\nSES', 46),
        LeafSpec('AIRPLANE\nMES', 46),
        LeafSpec('HELI-\nCOPTER', 46, name: 'HELICOPTER'),
        LeafSpec('OTHER', 46),
      ]),
    ]),
    ColumnGroup(null, [
      Split('LANDINGS', [LeafSpec('DAY', 36), LeafSpec('NIGHT', 36)]),
    ]),
  ];

  @override
  List<ColumnGroup> get pageTwoGroups => const [
    ColumnGroup(null, [
      Split('CONDITIONS OF FLIGHT', [
        LeafSpec('NIGHT', 46),
        LeafSpec('ACTUAL\nINSTR.', 46),
        LeafSpec('SIMULATED\nINSTR.', 48),
      ]),
    ]),
    ColumnGroup(null, [Leaf('INSTRUMENT\nAPPROACHES', 50)]),
    ColumnGroup(null, [Leaf('CROSS-\nCOUNTRY', 48)]),
    ColumnGroup(null, [
      Split('TYPE OF PILOT TIME', [
        LeafSpec('SOLO', 46),
        LeafSpec('PIC', 46),
        LeafSpec('SIC', 46),
        LeafSpec('DUAL\nRECEIVED', 46),
        LeafSpec('AS\nINSTRUCTOR', 52),
      ]),
    ]),
    ColumnGroup(null, [Leaf('SIMULATOR,\nFTD OR ATD', 50)]),
    ColumnGroup(null, [Leaf('REMARKS AND ENDORSEMENTS', 280)]),
  ];

  /// DATE stays blank, and the labels take the aircraft and the route.
  @override
  ({int blank, int label}) get totalsLabelColumns => (blank: 1, label: 5);

  static const _pageOneFigures = [
    FaaFigure.flightTime,
    FaaFigure.singleEngineLand,
    FaaFigure.multiEngineLand,
    FaaFigure.singleEngineSea,
    FaaFigure.multiEngineSea,
    FaaFigure.helicopter,
    FaaFigure.otherAircraft,
    FaaFigure.landingsDay,
    FaaFigure.landingsNight,
  ];
  static const _pageTwoFigures = [
    FaaFigure.night,
    FaaFigure.actualInstrument,
    FaaFigure.simulatedInstrument,
    FaaFigure.approaches,
    FaaFigure.crossCountry,
    FaaFigure.solo,
    FaaFigure.pic,
    FaaFigure.sic,
    FaaFigure.dualReceived,
    FaaFigure.instructor,
    FaaFigure.simulator,
  ];

  /// Zero is blank on a flight, as a pilot would leave it, and printed in a
  /// total, where a blank would look like a column nobody added up.
  static String _text(FaaFigure figure, FaaFigures figures) => figure.isCount
      ? '${figures[figure]}'
      : FlightDuration(figures[figure]).toHoursMinutes();

  static List<String> _cells(List<FaaFigure> columns, FaaFigures figures) => [
    for (final figure in columns)
      figures[figure] == 0 ? '' : _text(figure, figures),
  ];

  static List<String> _totals(List<FaaFigure> columns, FaaFigures figures) => [
    for (final figure in columns) _text(figure, figures),
  ];

  @override
  List<String> pageOneCells(FaaLogbookRow row) => [
    row.date,
    row.makeAndModel,
    row.identification,
    row.from,
    row.via,
    row.to,
    ..._cells(_pageOneFigures, row.figures),
  ];
  @override
  List<String> pageTwoCells(FaaLogbookRow row) => [
    ..._cells(_pageTwoFigures, row.figures),
    row.remarks,
  ];
  @override
  List<String> pageOneTotals(FaaFigures totals) => [
    '', '', '', '', '', '', // date, aircraft, route
    ..._totals(_pageOneFigures, totals),
  ];
  @override
  List<String> pageTwoTotals(FaaFigures totals) =>
      _totals(_pageTwoFigures, totals);

  @override
  FaaFigures get zero => const FaaFigures({});
  @override
  FaaFigures sum(List<FaaLogbookRow> rows) =>
      rows.fold(zero, (sum, row) => sum + row.figures);
  @override
  FaaFigures add(FaaFigures a, FaaFigures b) => a + b;

  @override
  FaaLogbookRow flightRow(
    Flight flight,
    Aircraft aircraft,
    Projection projection, {
    List<int> corrections = const [],
  }) => faaFlightRow(flight, aircraft, projection, corrections: corrections);
  @override
  FaaLogbookRow sessionRow(
    SimulatorSession session, {
    List<int> corrections = const [],
  }) => faaSessionRow(session, corrections: corrections);

  static int? _startingFigure(StartingTotals starting, FaaFigure figure) =>
      switch (figure) {
        FaaFigure.flightTime => starting.totalTime.inMinutes,
        FaaFigure.landingsDay => starting.landingsDay,
        FaaFigure.landingsNight => starting.landingsNight,
        FaaFigure.approaches => starting.approaches,
        FaaFigure.solo => starting.solo?.inMinutes,
        FaaFigure.simulator => starting.simulatorTime?.inMinutes,
        _ => starting.figure(_jurisdictionId, figure.quantity!)?.inMinutes,
      };

  @override
  FaaFigures startingTotals(StartingTotals starting) => FaaFigures({
    for (final figure in FaaFigure.values)
      figure: ?_startingFigure(starting, figure),
  });

  @override
  List<String> missingStartingFigures(
    StartingTotals starting, {
    bool hasSessions = false,
  }) {
    final byClass = [
      for (final figure in FaaFigure.classes)
        _startingFigure(starting, figure) ?? 0,
    ].fold(0, (a, b) => a + b);
    return [
      // A class left blank is one never flown when the others add up to
      // everything, and most pilots have flown one or two.
      if (byClass < starting.totalTime.inMinutes) 'aircraft category and class',
      for (final MapEntry(key: figure, value: name) in const {
        FaaFigure.landingsDay: 'day landings',
        FaaFigure.landingsNight: 'night landings',
        FaaFigure.night: 'night',
        FaaFigure.actualInstrument: 'actual instrument',
        FaaFigure.simulatedInstrument: 'simulated instrument',
        FaaFigure.approaches: 'approaches',
        FaaFigure.crossCountry: 'cross-country',
        FaaFigure.solo: 'solo',
        FaaFigure.pic: 'PIC',
        FaaFigure.sic: 'SIC',
        FaaFigure.dualReceived: 'dual received',
        FaaFigure.instructor: 'instructor',
      }.entries)
        if (_startingFigure(starting, figure) == null) name,
      if (hasSessions && starting.simulatorTime == null) 'simulator time',
    ];
  }

  @override
  String startingTotalsNote(StartingTotals starting) =>
      'Totals brought forward from ${starting.source ?? 'an earlier logbook'}'
      ', up to and including ${faaDate(starting.upTo)}';
}

/// `mm/dd/yyyy`, the order an American reader expects, named in the heading.
String faaDate(CalendarDate date) =>
    '${date.month.toString().padLeft(2, '0')}/'
    '${date.day.toString().padLeft(2, '0')}/${date.year}';
