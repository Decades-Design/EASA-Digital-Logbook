import '../domain/model/calendar_date.dart';
import '../domain/model/utc_instant.dart';
import '../domain/projection/projection.dart';
import '../domain/repository/flight_read_repository.dart';
import '../domain/repository/simulator_session_repository.dart';
import '../domain/totals/starting_totals.dart';
import 'amc1_fcl050_row.dart';
import 'amc1_fcl050_row_mapper.dart';
import 'amc1_fcl050_totals.dart';

/// Everything the AMC1 FCL.050 export needs to read before it can render
/// or seal anything (#83) — shared by preview and the real, sealing
/// export, so what a pilot previews is exactly what sealing would
/// produce. Read-only: never writes anything.
class Amc1Fcl050ExportPlan {
  const Amc1Fcl050ExportPlan({
    required this.contentRows,
    required this.openingBalance,
    required this.draftFlightIds,
    this.draftSessionIds = const [],
    this.sessionCount = 0,
  });

  /// Every committed-or-about-to-be-committed flight and simulator session in
  /// the requested range, in date order — what the PDF prints.
  final List<Amc1Fcl050Row> contentRows;

  /// The starting totals from an earlier logbook, if any (#81), plus
  /// the sum of every committed, non-tombstoned flight before the range
  /// — seeds [buildAmc1Fcl050Logbook]'s openingBalance so running totals
  /// continue across separate export runs.
  final Amc1Fcl050Totals openingBalance;

  /// Ids of the flights in range still draft — what
  /// [FlightRepository.sealForExport] must be called with to actually
  /// seal this export, and what the confirmation dialog counts.
  final List<String> draftFlightIds;

  /// As [draftFlightIds], for simulator sessions.
  final List<String> draftSessionIds;

  /// How many of [contentRows] are simulator sessions.
  final int sessionCount;

  int get flightCount => contentRows.length - sessionCount;

  int get draftCount => draftFlightIds.length + draftSessionIds.length;
}

/// The first and last days with a flight or simulator session on them, committed
/// or draft: what "all dates" exports. Null when there is nothing to export. Leaves out what
/// [startingTotals] already includes, as [buildAmc1Fcl050ExportPlan] does.
Future<({CalendarDate from, CalendarDate to})?> flightDateSpan({
  required FlightReadRepository flightReadRepository,
  required Projection projection,
  List<SimulatorSessionRecord> sessions = const [],
  StartingTotals? startingTotals,
}) async {
  final committed = await flightReadRepository
      .watchFlights(projection: projection)
      .first;
  final drafts = await flightReadRepository.watchDrafts().first;
  final days = [
    for (final projected in committed)
      if (!(startingTotals?.covers(projected.record.flight) ?? false))
        CalendarDate.fromUtcInstant(projected.record.flight.offBlocks),
    for (final draft in drafts)
      if (!(startingTotals?.covers(draft.flight) ?? false))
        CalendarDate.fromUtcInstant(draft.flight.offBlocks),
    for (final record in sessions)
      if (!(startingTotals?.coversDate(record.session.date) ?? false))
        record.session.date,
  ]..sort();
  return days.isEmpty ? null : (from: days.first, to: days.last);
}

/// The PDF's file name: the dates it covers and the day it was made, so that
/// two exports of the same dates can be told apart.
String amc1Fcl050FileName({
  required CalendarDate from,
  required CalendarDate to,
  required CalendarDate madeOn,
  bool isPreview = false,
}) =>
    'amc1_fcl050_${isPreview ? 'preview_' : ''}${from}_to_$to'
    '_made_$madeOn.pdf';

typedef _DatedRow = ({
  String id,
  Amc1Fcl050Row row,
  CalendarDate date,

  /// Null on a simulator session.
  UtcInstant? offBlocks,
});

/// Builds the plan for exporting [from]..[to] under [easaProjection].
/// Fetches every committed flight with no date filter (`FlightReadRepository`
/// has no one-shot "before a date" query — see its own dartdoc on
/// `watchFlights`/`watchDrafts` being streams), then filters client-side
/// by each flight's own offBlocks date, since `FlightQuery.from`/`to`
/// only expresses "in this range", not "before it".
///
/// [sessions] are every simulator session in the logbook, treated the same way.
/// One has a date but no time of day, so it prints after that day's flights.
///
/// A flight [startingTotals] already includes is left out altogether, neither
/// printed nor sealed: the earlier logbook is its record, and printing it as
/// well would count it twice in the running totals.
Future<Amc1Fcl050ExportPlan> buildAmc1Fcl050ExportPlan({
  required FlightReadRepository flightReadRepository,
  required Projection easaProjection,
  required CalendarDate from,
  required CalendarDate to,
  List<SimulatorSessionRecord> sessions = const [],
  StartingTotals? startingTotals,
}) async {
  final allCommitted = await flightReadRepository
      .watchFlights(projection: easaProjection)
      .first;
  final allDrafts = await flightReadRepository.watchDrafts().first;

  final beforeRange = <_DatedRow>[];
  final inRange = <_DatedRow>[];

  for (final projected in allCommitted) {
    final flight = projected.record.flight;
    if (startingTotals?.covers(flight) ?? false) continue;
    final date = CalendarDate.fromUtcInstant(flight.offBlocks);
    final row = buildAmc1Fcl050Row(
      flight: flight,
      aircraft: projected.record.aircraft,
      easaProjection: easaProjection,
    );
    if (date < from) {
      beforeRange.add((
        id: projected.record.id,
        row: row,
        date: date,
        offBlocks: flight.offBlocks,
      ));
    } else if (date <= to) {
      inRange.add((
        id: projected.record.id,
        row: row,
        date: date,
        offBlocks: flight.offBlocks,
      ));
    }
  }

  final draftFlightIds = <String>[];
  for (final record in allDrafts) {
    final date = CalendarDate.fromUtcInstant(record.flight.offBlocks);
    if (date < from || date > to) continue;
    if (startingTotals?.covers(record.flight) ?? false) continue;
    final row = buildAmc1Fcl050Row(
      flight: record.flight,
      aircraft: record.aircraft,
      easaProjection: easaProjection,
    );
    inRange.add((
      id: record.id,
      row: row,
      date: date,
      offBlocks: record.flight.offBlocks,
    ));
    draftFlightIds.add(record.id);
  }

  final draftSessionIds = <String>[];
  var sessionCount = 0;
  for (final record in sessions) {
    final date = record.session.date;
    if (date > to || (startingTotals?.coversDate(date) ?? false)) continue;
    // A draft before the range is not part of any export yet, as for flights.
    if (date < from && record.isDraft) continue;
    final entry = (
      id: record.id,
      row: buildAmc1Fcl050SessionRow(record.session),
      date: date,
      offBlocks: null,
    );
    if (date < from) {
      beforeRange.add(entry);
      continue;
    }
    inRange.add(entry);
    sessionCount++;
    if (record.isDraft) draftSessionIds.add(record.id);
  }

  // Sorted chronologically by offBlocks (design spec, Architecture piece 2
  // step 2) -- CalendarDate alone can't order same-day flights, and relying
  // on insertion order would put committed flights before drafts flown
  // later the same day, plus risk Dart's List.sort switching from stable
  // insertion sort to an unstable quicksort above 32 elements. `id` breaks
  // ties so the ordering is a strict total order, keeping exports
  // byte-identical for the same input (CLAUDE.md, Printable logbook
  // export).
  inRange.sort((a, b) {
    final byDate = a.date.compareTo(b.date);
    if (byDate != 0) return byDate;
    final (aTime, bTime) = (a.offBlocks, b.offBlocks);
    if (aTime == null && bTime != null) return 1;
    if (aTime != null && bTime == null) return -1;
    final byTime = aTime == null ? 0 : aTime.compareTo(bTime!);
    return byTime != 0 ? byTime : a.id.compareTo(b.id);
  });

  return Amc1Fcl050ExportPlan(
    contentRows: [for (final entry in inRange) entry.row],
    openingBalance:
        (startingTotals == null
            ? Amc1Fcl050Totals.zero
            : amc1Fcl050StartingTotals(startingTotals)) +
        Amc1Fcl050Totals.fromRows([for (final entry in beforeRange) entry.row]),
    draftFlightIds: draftFlightIds,
    draftSessionIds: draftSessionIds,
    sessionCount: sessionCount,
  );
}
