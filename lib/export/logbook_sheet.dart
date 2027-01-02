import 'dart:typed_data';

import '../domain/model/aircraft.dart';
import '../domain/model/calendar_date.dart';
import '../domain/model/flight.dart';
import '../domain/model/simulator_session.dart';
import '../domain/model/utc_instant.dart';
import '../domain/pilot_record/holder_address.dart';
import '../domain/projection/projection.dart';
import '../domain/repository/flight_read_repository.dart';
import '../domain/repository/simulator_session_repository.dart';
import '../domain/totals/starting_totals.dart';
import 'logbook_export_plan.dart';
import 'logbook_layout.dart';
import 'pilot_signature.dart';

/// One authority's printed logbook: its columns, and what goes in them. How the
/// pages are packed, totalled, signed and drawn is the same for all of them,
/// see `logbook_layout.dart`.
///
/// [R] is one printed row and [T] the sum of some. An instance has no state, so
/// that it can be handed to the isolate that draws the file.
abstract class LogbookSheet<R, T> {
  const LogbookSheet();

  /// What an `ExportRecord` calls it. Stored, so it must never change.
  String get formatLabel;

  /// For the foot of every page (CLAUDE.md rule 5).
  String get authority;

  /// How the PDF's file name starts.
  String get fileNamePrefix;

  /// Before the number on the front page.
  String get holderNumberLabel;

  /// What the pilot's number is the number of, in a sentence.
  String get certificateName;

  /// A date outside the columns, in the order the authority's readers expect.
  String formatDate(CalendarDate date);

  /// What a reader of the sheet has to know before reading it, if anything.
  String? get frontPageNote => null;

  /// Whether the sheet has a page for the holder's addresses.
  bool get hasAddressPage;

  /// The columns of the left-hand and the right-hand page. The last one on the
  /// right is always the remarks, whose foot holds the certification.
  List<ColumnGroup> get pageOneGroups;
  List<ColumnGroup> get pageTwoGroups;

  /// How many of the left-hand page's printed columns, counted from the left,
  /// stay blank beside the totals, and how many after those hold the labels
  /// of the totals.
  ({int blank, int label}) get totalsLabelColumns;

  /// One string per printed column.
  List<String> pageOneCells(R row);
  List<String> pageTwoCells(R row);

  /// As [pageOneCells]. [pageTwoTotals] leaves the remarks out.
  List<String> pageOneTotals(T totals);
  List<String> pageTwoTotals(T totals);

  T get zero;
  T sum(List<R> rows);
  T add(T a, T b);

  /// Takes every jurisdiction-dependent figure from [projection]. The remarks
  /// name the [corrections] to the entry, by number.
  R flightRow(
    Flight flight,
    Aircraft aircraft,
    Projection projection, {
    List<int> corrections = const [],
  });

  /// Adds nothing to any flight total.
  R sessionRow(SimulatorSession session, {List<int> corrections = const []});

  /// [row]'s cells by the name of their column, with the two halves of a
  /// duration put together.
  List<({String column, String value})> namedCells(R row) => [
    for (final (groups, cells) in [
      (pageOneGroups, pageOneCells(row)),
      (pageTwoGroups, pageTwoCells(row)),
    ])
      ..._namedCells(groups, cells),
  ];

  T startingTotals(StartingTotals starting);

  /// The columns [starting] has no figure for, in printed order. Simulator time
  /// is named only when the app [hasSessions]: most pilots have none, and would
  /// be warned about a column they never use.
  List<String> missingStartingFigures(
    StartingTotals starting, {
    bool hasSessions = false,
  });

  /// The line on the front page saying where the first page's "total from
  /// previous pages" comes from.
  String startingTotalsNote(StartingTotals starting);

  /// [buildExportPlan] for a caller that only knows it has some sheet. A method,
  /// because there the row's type is known to the sheet alone.
  Future<LogbookExportPlan<R, T>> plan({
    required FlightReadRepository flightReadRepository,
    required Projection projection,
    required CalendarDate from,
    required CalendarDate to,
    List<SimulatorSessionRecord> sessions = const [],
    List<CorrectedSession> correctedSessions = const [],
    StartingTotals? startingTotals,
  }) => buildExportPlan<R, T>(
    this,
    flightReadRepository: flightReadRepository,
    projection: projection,
    from: from,
    to: to,
    sessions: sessions,
    correctedSessions: correctedSessions,
    startingTotals: startingTotals,
  );

  /// [logbookPdf] of a [plan] this sheet made, as above.
  Future<Uint8List> pdf(
    LogbookExportPlan<R, T> plan, {
    required String holderName,
    required String holderLicenceNumber,
    StartingTotals? startingTotals,
    List<HolderAddress> addresses = const [],
    DatedSignature? signature,
    UtcInstant? exportedAt,
    bool isDraftPreview = false,
  }) => logbookPdf<R, T>(
    this,
    holderName: holderName,
    holderLicenceNumber: holderLicenceNumber,
    rows: plan.contentRows,
    corrections: plan.corrections,
    openingBalance: plan.openingBalance,
    openingBalanceNote: startingTotals == null
        ? null
        : startingTotalsNote(startingTotals),
    addresses: addresses,
    signature: signature,
    exportedAt: exportedAt,
    isDraftPreview: isDraftPreview,
  );
}

List<({String column, String value})> _namedCells(
  List<ColumnGroup> groups,
  List<String> cells,
) {
  final named = <({String column, String value})>[];
  var next = 0;
  for (final group in groups) {
    for (final cell in group.cells) {
      final leaves = switch (cell) {
        Leaf() => [LeafSpec('', cell.weight, isDuration: cell.isDuration)],
        Split() => cell.subLeaves,
      };
      for (final leaf in leaves) {
        final parts = cells.sublist(next, next += leaf.isDuration ? 2 : 1);
        named.add((
          column: [
            if (group.number != null) '${group.number}.',
            [
              _oneLine(cell.heading),
              if (leaf.label.isNotEmpty) leaf.name ?? _oneLine(leaf.label),
            ].join(', '),
          ].join(' '),
          value: parts.every((part) => part.isEmpty) ? '' : parts.join(':'),
        ));
      }
    }
  }
  return named;
}

/// A heading without the line breaks that fit it into its column.
String _oneLine(String heading) =>
    heading.replaceAll('-\n', '-').replaceAll('\n', ' ');

/// One printed column group: a heading, or several side by side under one
/// [number] on a sheet that numbers them.
class ColumnGroup {
  const ColumnGroup(this.number, this.cells);

  /// Null on every group of a sheet without numbers.
  final int? number;
  final List<HeaderCell> cells;
}

/// One value slot within a header cell: a plain single column ([weight]
/// its own printed width), or a duration that must print as two physical
/// columns — whole hours, then minutes, [isDuration] true — with no label
/// of its own on either half. The EASA template splits
/// every duration this way.
class LeafSpec {
  const LeafSpec(this.label, this.weight, {this.isDuration = false, this.name});

  final String label;

  /// [label] in running text, where a hyphen only breaks the line.
  final String? name;
  final double weight;
  final bool isDuration;
}

/// One printed header cell under a [ColumnGroup] — either
/// a single cell with no further split ([Leaf], vertically centred
/// across the full header height: `TOTAL TIME OF FLIGHT`, `NAME(S)
/// PIC`, ...), or one that splits into leaf sub-columns of its own
/// ([Split]: `DEPARTURE` into `PLACE`/`TIME`, and so on). A group has
/// more than one cell only for group 5, whose `SINGLE-PILOT TIME`/
/// `MULTI-PILOT TIME` sit side by side under the same bare number — see
/// [ColumnGroup].
sealed class HeaderCell {
  const HeaderCell(this.heading);

  final String heading;
}

class Leaf extends HeaderCell {
  const Leaf(super.heading, this.weight, {this.isDuration = false});

  final double weight;
  final bool isDuration;
}

class Split extends HeaderCell {
  const Split(super.heading, this.subLeaves);

  final List<LeafSpec> subLeaves;
}
