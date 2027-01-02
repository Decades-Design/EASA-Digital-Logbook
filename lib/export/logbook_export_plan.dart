import '../domain/model/calendar_date.dart';
import '../domain/model/utc_instant.dart';
import '../domain/projection/projection.dart';
import '../domain/repository/flight_read_repository.dart';
import '../domain/repository/simulator_session_repository.dart';
import '../domain/totals/starting_totals.dart';
import 'logbook_corrections.dart';
import 'logbook_sheet.dart';

/// Everything a printed logbook needs to read before it can render
/// or seal anything (#83) — shared by preview and the real, sealing
/// export, so what a pilot previews is exactly what sealing would
/// produce. Read-only: never writes anything.
class LogbookExportPlan<R, T> {
  const LogbookExportPlan({
    required this.contentRows,
    required this.openingBalance,
    required this.draftFlightIds,
    this.draftSessionIds = const [],
    this.sessionCount = 0,
    this.corrections = LogbookCorrections.none,
  });

  /// Every committed-or-about-to-be-committed flight and simulator session in
  /// the requested range, in date order — what the PDF prints.
  final List<R> contentRows;

  /// The starting totals from an earlier logbook, if any (#81), plus
  /// the sum of every committed, non-tombstoned flight before the range
  /// — seeds `buildLogbook`'s openingBalance so running totals
  /// continue across separate export runs.
  final T openingBalance;

  /// Ids of the flights in range still draft — what
  /// [FlightRepository.sealForExport] must be called with to actually
  /// seal this export, and what the confirmation dialog counts.
  final List<String> draftFlightIds;

  /// As [draftFlightIds], for simulator sessions.
  final List<String> draftSessionIds;

  /// How many of [contentRows] are simulator sessions.
  final int sessionCount;

  /// What was changed in entries exported before, up to the end of the range.
  final LogbookCorrections corrections;

  int get flightCount => contentRows.length - sessionCount;

  int get draftCount => draftFlightIds.length + draftSessionIds.length;
}

/// The first and last days with a flight or simulator session on them, committed
/// or draft: what "all dates" exports. Null when there is nothing to export. Leaves out what
/// [startingTotals] already includes, as [buildExportPlan] does.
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
String logbookFileName(
  LogbookSheet<Object?, Object?> sheet, {
  required CalendarDate from,
  required CalendarDate to,
  required CalendarDate madeOn,
  bool isPreview = false,
}) =>
    '${sheet.fileNamePrefix}_${isPreview ? 'preview_' : ''}${from}_to_$to'
    '_made_$madeOn.pdf';

typedef _DatedRow<R> = ({
  String id,
  R row,
  CalendarDate date,

  /// Null on a simulator session.
  UtcInstant? offBlocks,
});

/// Builds the plan for exporting [from]..[to] on [sheet]. [projection] must be that
/// sheet's own authority's.
/// Fetches every committed flight with no date filter (`FlightReadRepository`
/// has no one-shot "before a date" query — see its own dartdoc on
/// `watchFlights`/`watchDrafts` being streams), then filters client-side
/// by each flight's own offBlocks date, since `FlightQuery.from`/`to`
/// only expresses "in this range", not "before it".
///
/// [sessions] are every simulator session in the logbook, treated the same way.
/// One has a date but no time of day, so it prints after that day's flights.
///
/// [correctedSessions] are the sessions changed since they were committed. The
/// flights are read here.
///
/// A flight [startingTotals] already includes is left out altogether, neither
/// printed nor sealed: the earlier logbook is its record, and printing it as
/// well would count it twice in the running totals.
Future<LogbookExportPlan<R, T>> buildExportPlan<R, T>(
  LogbookSheet<R, T> sheet, {
  required FlightReadRepository flightReadRepository,
  required Projection projection,
  required CalendarDate from,
  required CalendarDate to,
  List<SimulatorSessionRecord> sessions = const [],
  List<CorrectedSession> correctedSessions = const [],
  StartingTotals? startingTotals,
}) async {
  final corrections = logbookCorrections(
    sheet,
    flights: await flightReadRepository.correctedFlights(),
    sessions: correctedSessions,
    projection: projection,
    isCovered: (date) =>
        date <= to && !(startingTotals?.coversDate(date) ?? false),
  );
  final correctionsOf = <String, List<int>>{};
  for (final (i, change) in corrections.changes.indexed) {
    (correctionsOf[change.entryId] ??= []).add(i + 1);
  }
  final allCommitted = await flightReadRepository
      .watchFlights(projection: projection)
      .first;
  final allDrafts = await flightReadRepository.watchDrafts().first;

  final beforeRange = <_DatedRow<R>>[];
  final inRange = <_DatedRow<R>>[];

  for (final projected in allCommitted) {
    final flight = projected.record.flight;
    if (startingTotals?.covers(flight) ?? false) continue;
    final date = CalendarDate.fromUtcInstant(flight.offBlocks);
    final row = sheet.flightRow(
      flight,
      projected.record.aircraft,
      projection,
      corrections: correctionsOf[projected.record.id] ?? const [],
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
    final row = sheet.flightRow(record.flight, record.aircraft, projection);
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
      row: sheet.sessionRow(
        record.session,
        corrections: correctionsOf[record.id] ?? const [],
      ),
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

  return LogbookExportPlan(
    contentRows: [for (final entry in inRange) entry.row],
    openingBalance: sheet.add(
      startingTotals == null
          ? sheet.zero
          : sheet.startingTotals(startingTotals),
      sheet.sum([for (final entry in beforeRange) entry.row]),
    ),
    draftFlightIds: draftFlightIds,
    draftSessionIds: draftSessionIds,
    sessionCount: sessionCount,
    corrections: corrections,
  );
}
