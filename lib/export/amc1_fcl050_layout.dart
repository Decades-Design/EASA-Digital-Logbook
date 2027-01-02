import '../domain/model/aircraft.dart';
import '../domain/model/calendar_date.dart';
import '../domain/model/flight.dart';
import '../domain/model/flight_duration.dart';
import '../domain/model/simulator_session.dart';
import '../domain/projection/projection.dart';
import '../domain/repository/export_record_repository.dart';
import '../domain/totals/starting_totals.dart';
import 'amc1_fcl050_row.dart';
import 'amc1_fcl050_row_mapper.dart';
import 'amc1_fcl050_totals.dart';
import 'logbook_layout.dart';
import 'logbook_sheet.dart';
import 'row_text.dart';

/// The printed EASA logbook, `AMC1 FCL.050`.
const amc1Fcl050Sheet = Amc1Fcl050Sheet();

class Amc1Fcl050Sheet extends LogbookSheet<Amc1Fcl050Row, Amc1Fcl050Totals> {
  const Amc1Fcl050Sheet();

  @override
  String get formatLabel => amc1Fcl050ExportFormatLabel;
  @override
  String get authority => 'EASA Part-FCL';
  @override
  String get fileNamePrefix => 'amc1_fcl050';
  @override
  String get holderNumberLabel => "Holder's licence number";
  @override
  String get certificateName => 'licence';
  @override
  String formatDate(CalendarDate date) => dayFirstDate(date);
  @override
  bool get hasAddressPage => true;
  @override
  List<ColumnGroup> get pageOneGroups => _pageOneGroups;
  @override
  List<ColumnGroup> get pageTwoGroups => _pageTwoGroups;

  /// DATE, DEPARTURE's PLACE and TIME and ARRIVAL's PLACE stay blank, and the
  /// labels sit in ARRIVAL's TIME and the two AIRCRAFT columns, matching
  /// `docs/amc1-fcl050-layout.md` §3's "rendered in the time columns" rather
  /// than starting at DATE.
  @override
  ({int blank, int label}) get totalsLabelColumns => (blank: 4, label: 3);

  @override
  List<String> pageOneCells(Amc1Fcl050Row row) =>
      amc1Fcl050PageOneCellValues(row);
  @override
  List<String> pageTwoCells(Amc1Fcl050Row row) =>
      amc1Fcl050PageTwoCellValues(row);
  @override
  List<String> pageOneTotals(Amc1Fcl050Totals totals) =>
      amc1Fcl050PageOneTotalsValues(totals);
  @override
  List<String> pageTwoTotals(Amc1Fcl050Totals totals) =>
      amc1Fcl050PageTwoTotalsValues(totals);

  @override
  Amc1Fcl050Totals get zero => Amc1Fcl050Totals.zero;
  @override
  Amc1Fcl050Totals sum(List<Amc1Fcl050Row> rows) =>
      Amc1Fcl050Totals.fromRows(rows);
  @override
  Amc1Fcl050Totals add(Amc1Fcl050Totals a, Amc1Fcl050Totals b) => a + b;

  @override
  Amc1Fcl050Row flightRow(
    Flight flight,
    Aircraft aircraft,
    Projection projection, {
    List<int> corrections = const [],
  }) => buildAmc1Fcl050Row(
    flight: flight,
    aircraft: aircraft,
    easaProjection: projection,
    corrections: corrections,
  );
  @override
  Amc1Fcl050Row sessionRow(
    SimulatorSession session, {
    List<int> corrections = const [],
  }) => buildAmc1Fcl050SessionRow(session, corrections: corrections);

  @override
  Amc1Fcl050Totals startingTotals(StartingTotals starting) =>
      amc1Fcl050StartingTotals(starting);
  @override
  List<String> missingStartingFigures(
    StartingTotals starting, {
    bool hasSessions = false,
  }) => amc1Fcl050MissingStartingFigures(starting, hasSessions: hasSessions);
  @override
  String startingTotalsNote(StartingTotals starting) =>
      amc1Fcl050StartingTotalsNote(starting);
}

/// `AMC1 FCL.050`'s twelve numbered column groups, transcribed
/// verbatim from `docs/amc1-fcl050-layout.md` §2 and cross-checked
/// against a reference transcript of the real published template during
/// #76's review — the authority for every heading, column weight and
/// duration-split decision here.
///
/// [ColumnGroup.cells] is a list of one, except group 5: the printed sheet gives
/// `SINGLE-PILOT TIME` (split `SE`/`ME`) and `MULTI-PILOT TIME`
/// (unsplit) side by side under the single bare number `5`, not one
/// combined heading spanning three leaves.
///
/// The real template splits the twelve groups across a landscape
/// **two-page spread** — groups 1–8 on the left page, 9–12 on the
/// right — not one page with all twenty-four leaves crammed onto it.
/// [_pageOneGroups] and [_pageTwoGroups] are that split. Every leaf's
/// [LeafSpec.weight]/[Leaf.weight] is the exact reference proportion,
/// scaled once per page against that page's own content width — the two
/// pages' weights each sum to 1020 independently, matching the reference
/// exactly.
const List<ColumnGroup> _pageOneGroups = [
  ColumnGroup(1, [Leaf('DATE\n(dd/mm/yy)', 80)]),
  ColumnGroup(2, [
    Split('DEPARTURE', [LeafSpec('PLACE', 50), LeafSpec('TIME', 50)]),
  ]),
  ColumnGroup(3, [
    Split('ARRIVAL', [LeafSpec('PLACE', 50), LeafSpec('TIME', 50)]),
  ]),
  ColumnGroup(4, [
    Split('AIRCRAFT', [
      LeafSpec('MAKE, MODEL,\nVARIANT', 100),
      LeafSpec('REGISTRATION', 100),
    ]),
  ]),
  ColumnGroup(5, [
    Split('SINGLE-PILOT\nTIME', [LeafSpec('SE', 40), LeafSpec('ME', 40)]),
    Leaf('MULTI-PILOT\nTIME', 80, isDuration: true),
  ]),
  ColumnGroup(6, [Leaf('TOTAL TIME\nOF FLIGHT', 80, isDuration: true)]),
  ColumnGroup(7, [Leaf('NAME(S) PIC', 200)]),
  ColumnGroup(8, [
    Split('LANDINGS', [LeafSpec('DAY', 50), LeafSpec('NIGHT', 50)]),
  ]),
];

const List<ColumnGroup> _pageTwoGroups = [
  ColumnGroup(9, [
    Split('OPERATIONAL\nCONDITION TIME', [
      LeafSpec('NIGHT', 90, isDuration: true),
      LeafSpec('IFR', 90, isDuration: true),
    ]),
  ]),
  ColumnGroup(10, [
    Split('PILOT FUNCTION TIME', [
      LeafSpec('PIC', 90, isDuration: true),
      LeafSpec('CO-PILOT', 90, isDuration: true),
      LeafSpec('DUAL', 90, isDuration: true),
      LeafSpec('INSTRUCTOR', 90, isDuration: true),
    ]),
  ]),
  ColumnGroup(11, [
    Split('FSTD SESSION', [
      LeafSpec('DATE\n(dd/mm/yy)', 80),
      LeafSpec('TYPE', 60),
      LeafSpec('TOTAL TIME\nOF SESSION', 100, isDuration: true),
    ]),
  ]),
  ColumnGroup(12, [Leaf('REMARKS AND\nENDORSEMENTS', 240)]),
];

const List<ColumnGroup> _allGroups = [..._pageOneGroups, ..._pageTwoGroups];

/// The twelve group headings, in `AMC1 FCL.050` order, as one string each
/// (group 5's two cells joined the same way `docs/amc1-fcl050-layout.md`
/// §2 itself writes them) — public so a test can assert this file's
/// citation matches the source doc exactly, without parsing rendered PDF
/// bytes back out.
List<String> amc1Fcl050ColumnGroupHeadings() => [
  for (final group in _allGroups)
    group.cells.map((cell) => cell.heading.replaceAll('\n', ' ')).join(' / '),
];

/// Total printed leaf (sub-)columns across all twelve groups — 24 as
/// currently transcribed (a duration counts once here regardless of its
/// two printed hour/minute columns; see [amc1Fcl050PhysicalColumnCount]
/// for that count). Exposed for the same reason as
/// [amc1Fcl050ColumnGroupHeadings]: a test can catch an accidental leaf
/// miscount without rendering a page.
int amc1Fcl050LeafColumnCount() => _allGroups.fold(0, (sum, group) {
  return sum +
      group.cells.fold(0, (s, cell) {
        if (cell is Leaf) return s + 1;
        return s + (cell as Split).subLeaves.length;
      });
});

/// Total physical (printed) grid columns for [groups] — 16 for page one,
/// 17 for page two, once every duration leaf's hour/minute split is
/// counted. Exposed alongside [amc1Fcl050LeafColumnCount] so a test can
/// pin both counts independently.
int amc1Fcl050PhysicalColumnCount(bool pageOne) =>
    physicalColumnCount(pageOne ? _pageOneGroups : _pageTwoGroups);

/// `HH:MM`, or blank for a zero duration — the printed sheet leaves a
/// column empty when nothing applies, matching how a paper logbook is
/// actually filled in (a pilot writes `1:30`, not `0:00`, for the
/// columns that don't apply to a given flight).
String _duration(FlightDuration value) =>
    value.inMinutes == 0 ? '' : value.toHoursMinutes();

/// The hours and minutes halves of [value]'s printed `HH:MM`, as the two
/// physical columns a duration leaf always splits into — `['', '']` for
/// a zero duration, matching [_duration]'s own "blank, not `0:00`" rule.
List<String> _durationParts(FlightDuration value) {
  final formatted = _duration(value);
  if (formatted.isEmpty) return ['', ''];
  final parts = formatted.split(':');
  return [parts[0], parts[1]];
}

/// Group 5's `SE`/`ME` sub-columns mark *which* applies rather than
/// repeating a duration already shown in full under `TOTAL TIME OF
/// FLIGHT` — the real published template ticks one of the two, exactly
/// as `MULTI-PILOT TIME` (which has no such duplicate elsewhere) still
/// prints its own duration. `X`, not the Unicode check mark: the default
/// Helvetica/Type1 font this document uses has no Unicode glyphs (it is
/// WinAnsi-encoded, 0-255 only — see the "has no Unicode support" note
/// `package:pdf` itself prints), so `✓` would render as a missing glyph
/// rather than a tick.
String _tick(FlightDuration value) => value.inMinutes == 0 ? '' : 'X';

/// Group 12's printed text: [row]'s own remarks, then
/// [Amc1Fcl050Row.countersignature] (#78) and [Amc1Fcl050Row.corrections], each
/// on its own line when present — sharing the one free-text cell rather than a
/// separate structural space, per `docs/amc1-fcl050-layout.md` §5.
String _remarksCellText(Amc1Fcl050Row row) => [
  if (row.remarks.isNotEmpty) row.remarks,
  ?row.countersignature,
  ?row.corrections,
].join('\n');

/// Groups 1–8's sixteen physical columns for one flight [row], as plain
/// strings in print order — public so a test can assert the field-to-
/// column mapping directly, without parsing rendered PDF content back
/// out. `SE`/`ME` are ticks ([_tick]); `MULTI-PILOT TIME` and `TOTAL TIME
/// OF FLIGHT` each split into two entries, hours then minutes
/// ([_durationParts]).
List<String> amc1Fcl050PageOneCellValues(Amc1Fcl050Row row) => [
  row.date,
  row.departurePlace,
  row.departureTime,
  row.arrivalPlace,
  row.arrivalTime,
  row.aircraftMakeModelVariant,
  row.aircraftRegistration,
  _tick(row.singlePilotSingleEngine),
  _tick(row.singlePilotMultiEngine),
  ..._durationParts(row.multiPilotTime),
  ..._durationParts(row.totalTimeOfFlight),
  row.namesPic,
  row.landingsDay == 0 ? '' : row.landingsDay.toString(),
  row.landingsNight == 0 ? '' : row.landingsNight.toString(),
];

/// Groups 9–12's seventeen physical columns for one flight [row], as
/// plain strings — see [amc1Fcl050PageOneCellValues].
List<String> amc1Fcl050PageTwoCellValues(Amc1Fcl050Row row) => [
  ..._durationParts(row.operationalNight),
  ..._durationParts(row.operationalIfr),
  ..._durationParts(row.pilotFunctionPic),
  ..._durationParts(row.pilotFunctionCoPilot),
  ..._durationParts(row.pilotFunctionDual),
  ..._durationParts(row.pilotFunctionInstructor),
  row.fstdDate,
  row.fstdType,
  ..._durationParts(row.fstdTime),
  _remarksCellText(row),
];
