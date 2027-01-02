import 'package:drift/drift.dart';

import '../domain/repository/export_record_repository.dart';
import 'database.dart';

/// Makes flights that were sealed without ever being exported editable again.
///
/// "Save flight" on the entry form used to commit a new flight at once, so it
/// was tagged exported and could not be deleted for good, although only an
/// export may commit one (CLAUDE.md rule 4). Runs on every open, which also
/// corrects a restored backup, and after a deleted flight is restored. Nothing
/// it corrects can recur, so it otherwise finds no rows.
///
/// A flight a logbook PDF included after it was saved stays sealed: exporting
/// left such a flight's row as it was, so the export's dates are the evidence.
/// One whose date was edited since stays sealed too if there was any export,
/// because its date at that time is not looked up here. Deleted flights are
/// left alone, or they would reappear in the logbook.
///
/// The edits kept meanwhile go as well: a flight never exported has no
/// revision history (ADR-0003).
Future<void> reopenUnexportedFlights(AppDatabase db) =>
    db.transaction(() async {
      final formats = [
        for (final format in sealingExportFormats) "'$format'",
      ].join(', ');
      final rows = await db.customSelect('''
            SELECT id FROM flights AS f
            WHERE committed_at IS NOT NULL
              AND sealed_by_export_id IS NULL
              AND tombstoned_at IS NULL
              AND NOT EXISTS (
                SELECT 1 FROM export_records AS e
                WHERE e.format IN ($formats)
                  AND e.exported_at >= f.committed_at
                  AND (
                    COALESCE(
                      f.recorded_date,
                      strftime('%Y-%m-%d', f.off_blocks / 1000, 'unixepoch')
                    ) BETWEEN e.range_from AND e.range_to
                    OR EXISTS (
                      SELECT 1 FROM flight_revisions AS r
                      WHERE r.flight_id = f.id
                        AND r.changed_fields LIKE '%"offBlocks"%'
                    )
                  )
              )
            ''').get();
      for (final row in rows) {
        final id = row.read<String>('id');
        await (db.delete(
          db.flightRevisionsTable,
        )..where((t) => t.flightId.equals(id))).go();
        await (db.update(db.flightsTable)..where((t) => t.id.equals(id))).write(
          const FlightsTableCompanion(committedAt: Value(null)),
        );
      }
    });
