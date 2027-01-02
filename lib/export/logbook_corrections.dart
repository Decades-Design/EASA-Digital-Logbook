import '../domain/model/calendar_date.dart';
import '../domain/model/flight.dart';
import '../domain/model/flight_logbook_date.dart';
import '../domain/model/simulator_session.dart';
import '../domain/model/utc_instant.dart';
import '../domain/projection/projection.dart';
import '../domain/repository/flight_read_repository.dart';
import '../domain/repository/simulator_session_repository.dart';
import 'logbook_sheet.dart';
import 'row_text.dart';

/// What was changed since entries were first exported, as one printed logbook
/// lists it on its last pages.
///
/// An authority can hold an earlier printout, so a new one has to say where it
/// differs: Switzerland wants the change log to be "an integral part of any
/// exports / print outs" (FOCA Accepted Logbook Formats, 2.3(7)), and Germany
/// the date of each change (NfL 2212-21).
///
/// Compares what the sheet prints, not the raw facts: that is what was asserted
/// to its authority, and what a reader can find again on the page.
class LogbookCorrections {
  const LogbookCorrections(this.changes, {this.notPrinted = 0});

  static const none = LogbookCorrections([]);

  /// Oldest first. A change's number in print is its place here, from 1.
  final List<PrintedCorrection> changes;

  /// Changes that made no difference to anything this sheet prints.
  final int notPrinted;
}

/// One change to one entry.
class PrintedCorrection {
  const PrintedCorrection({
    required this.entryId,
    required this.entry,
    required this.changedAt,
    required this.columns,
    this.reason,
  });

  final String entryId;

  /// Which entry, as it read before the change: its date and what was flown.
  final String entry;
  final UtcInstant changedAt;
  final List<PrintedChange> columns;
  final String? reason;
}

/// What one printed column said [before] and [after]. Either can be empty.
typedef PrintedChange = ({String column, String before, String after});

/// What [PrintedChange.column] says when the change was to the entry itself.
const _wholeEntry = 'Whole entry';

/// The corrections to every entry [isCovered] holds for, before the change or
/// after it, by its date. That has to include entries dated before the printed
/// pages: a change to one moves the totals brought forward.
LogbookCorrections logbookCorrections<R, T>(
  LogbookSheet<R, T> sheet, {
  required List<CorrectedFlight> flights,
  required List<CorrectedSession> sessions,
  required Projection projection,
  required bool Function(CalendarDate date) isCovered,
}) {
  final changes = <PrintedCorrection>[];
  var notPrinted = 0;

  void add({
    required String id,
    required String entry,
    required UtcInstant changedAt,
    required String? reason,
    required List<PrintedChange> columns,
  }) {
    if (columns.isEmpty) {
      notPrinted++;
      return;
    }
    changes.add(
      PrintedCorrection(
        entryId: id,
        entry: entry,
        changedAt: changedAt,
        columns: columns,
        reason: reason == null || reason.isEmpty ? null : reason,
      ),
    );
  }

  for (final CorrectedFlight(:record, changes: entries) in flights) {
    R row(Flight flight) =>
        sheet.flightRow(flight, record.aircraft, projection);
    for (final change in entries) {
      final before = change.before!;
      if (![before, change.after].any((f) => isCovered(f.logbookDate))) {
        continue;
      }
      add(
        id: record.id,
        entry: [
          [
            sheet.formatDate(before.logbookDate),
            if (before.offBlocks != null) utcTime(before.offBlocks),
          ].join(' '),
          [
            if (before.route.isNotEmpty)
              {before.route.first, before.route.last}.join('-'),
            record.aircraft.registration,
          ].join(' '),
        ].join('\n'),
        changedAt: change.recordedAt,
        reason: change.reason,
        columns: switch (change.kind) {
          FlightRevisionKind.tombstone => _deleted(sheet, row(before)),
          FlightRevisionKind.restore => _restored,
          _ => _differences(sheet, row(before), row(change.after)),
        },
      );
    }
  }

  for (final CorrectedSession(:record, changes: entries) in sessions) {
    for (final (i, change) in entries.indexed) {
      final before = change.before;
      final SimulatorSession after = i + 1 < entries.length
          ? entries[i + 1].before
          : record.session;
      if (!isCovered(before.date) && !isCovered(after.date)) continue;
      add(
        id: record.id,
        entry: '${sheet.formatDate(before.date)}\n${before.device.name}',
        changedAt: change.recordedAt,
        reason: change.reason,
        columns: switch (change.kind) {
          SessionRevisionKind.remove => _deleted(
            sheet,
            sheet.sessionRow(before),
          ),
          SessionRevisionKind.restore => _restored,
          SessionRevisionKind.edit => _differences(
            sheet,
            sheet.sessionRow(before),
            sheet.sessionRow(after),
          ),
        },
      );
    }
  }

  // Changes of the same moment stay in the order they were made, and the same
  // logbook always gives the same file.
  final order = [for (final (i, change) in changes.indexed) (i, change)]
    ..sort((a, b) {
      final byTime = a.$2.changedAt.compareTo(b.$2.changedAt);
      if (byTime != 0) return byTime;
      final byEntry = a.$2.entryId.compareTo(b.$2.entryId);
      return byEntry != 0 ? byEntry : a.$1.compareTo(b.$1);
    });
  return LogbookCorrections([
    for (final (_, change) in order) change,
  ], notPrinted: notPrinted);
}

List<PrintedChange> _differences<R>(
  LogbookSheet<R, Object?> sheet,
  R before,
  R after,
) {
  final was = sheet.namedCells(before);
  final now = sheet.namedCells(after);
  return [
    for (final (i, (:column, :value)) in was.indexed)
      if (value != now[i].value)
        (column: column, before: value, after: now[i].value),
  ];
}

/// Everything a deleted entry said, since its row is no longer printed.
List<PrintedChange> _deleted<R>(LogbookSheet<R, Object?> sheet, R row) => [
  (
    column: _wholeEntry,
    before: [
      for (final (:column, :value) in sheet.namedCells(row))
        if (value.isNotEmpty) '$column: $value',
    ].join('\n'),
    after: 'Deleted',
  ),
];

const List<PrintedChange> _restored = [
  (column: _wholeEntry, before: 'Deleted', after: 'Restored'),
];
