import 'package:drift/drift.dart';

import '../../domain/model/calendar_date.dart';
import '../../domain/model/flight_duration.dart';
import '../../domain/model/utc_instant.dart';
import '../../domain/totals/starting_totals.dart';
import '../database.dart';
import '../ulid.dart';

/// One saved version. [totals] is null where the pilot removed them.
typedef StartingTotalsVersion = ({UtcInstant savedAt, StartingTotals? totals});

/// Write and read access to the starting totals. Never updates or deletes a
/// row: see [StartingTotalsTable].
class StartingTotalsRepository {
  StartingTotalsRepository(this._db);

  final AppDatabase _db;

  /// Every version, newest first, so the first is the one in force.
  Future<List<StartingTotalsVersion>> history() async {
    final rows =
        await (_db.select(
              _db.startingTotalsTable,
              // Not by insertion: a synced version arrives after it was saved, and
              // every device has to have the same one in force.
            )..orderBy([
              (t) => OrderingTerm.desc(t.savedAt),
              (t) => OrderingTerm.desc(t.id),
            ]))
            .get();
    final figures = <String, Map<String, Map<String, FlightDuration>>>{};
    for (final row in await _db.select(_db.startingTotalFiguresTable).get()) {
      ((figures[row.startingTotalsId] ??= {})[row.jurisdictionId] ??=
          {})[row.quantity] = FlightDuration(
        row.minutes,
      );
    }
    return [
      for (final row in rows)
        (
          savedAt: UtcInstant.fromDateTime(
            DateTime.fromMillisecondsSinceEpoch(row.savedAt, isUtc: true),
          ),
          totals: _fromRow(row, figures[row.id] ?? const {}),
        ),
    ];
  }

  static StartingTotals? _fromRow(
    StartingTotalsRow row,
    Map<String, Map<String, FlightDuration>> figures,
  ) {
    final (upTo, total) = (row.upToDate, row.totalMinutes);
    if (upTo == null || total == null) return null;
    return StartingTotals(
      upTo: CalendarDate.parse(upTo),
      source: row.source,
      totalTime: FlightDuration(total),
      solo: row.soloMinutes == null ? null : FlightDuration(row.soloMinutes!),
      landingsDay: row.landingsDay,
      landingsNight: row.landingsNight,
      approaches: row.approaches,
      simulatorTime: row.simulatorMinutes == null
          ? null
          : FlightDuration(row.simulatorMinutes!),
      byJurisdiction: figures,
    );
  }

  /// Puts [totals] in force, or none when null. Does nothing if that is
  /// already so, to keep the history to real changes.
  Future<void> save(StartingTotals? totals) => _db.transaction(() async {
    final latest = (await history()).firstOrNull;
    if (latest?.totals == totals) return;
    // Always later than the version it replaces: two saves can share a
    // millisecond, and that version may come from a device whose clock is fast.
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    final floor = latest?.savedAt.asUtcDateTime.millisecondsSinceEpoch ?? 0;
    final id = generateUlid();
    await _db
        .into(_db.startingTotalsTable)
        .insert(
          StartingTotalsRow(
            id: id,
            savedAt: now > floor ? now : floor + 1,
            upToDate: totals?.upTo.toString(),
            source: totals?.source,
            totalMinutes: totals?.totalTime.inMinutes,
            soloMinutes: totals?.solo?.inMinutes,
            landingsDay: totals?.landingsDay,
            landingsNight: totals?.landingsNight,
            approaches: totals?.approaches,
            simulatorMinutes: totals?.simulatorTime?.inMinutes,
          ),
        );
    await _db.batch((batch) {
      batch.insertAll(_db.startingTotalFiguresTable, [
        for (final MapEntry(key: jurisdiction, value: figures)
            in (totals?.byJurisdiction ?? const {}).entries)
          for (final MapEntry(key: quantity, value: duration)
              in figures.entries)
            StartingTotalFigureRow(
              startingTotalsId: id,
              jurisdictionId: jurisdiction,
              quantity: quantity,
              minutes: duration.inMinutes,
            ),
      ]);
    });
  });
}
