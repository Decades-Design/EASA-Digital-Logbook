import '../../domain/model/aircraft.dart';
import '../../domain/model/fstd.dart';
import '../canonical_import_row.dart';
import '../import_adapter.dart';
import 'foreflight_aircraft_mapper.dart';
import 'foreflight_flight_mapper.dart';
import 'foreflight_tables.dart';

/// Imports ForeFlight's `logbook_template.csv` export (#69) — a single CSV
/// containing two embedded tables (Aircraft, then Flights) plus typed
/// custom fields in the form `[Type]FieldName`.
///
/// [parse] throws [FormatException] if [source] doesn't have that basic
/// shape at all (no "Aircraft Table"/"Flights Table" markers) — a whole-file
/// problem, not a per-row one, so it isn't folded into
/// [ImportParseResult.errors] the way a malformed individual row is.
///
/// ForeFlight's own PIC/SIC/dual-time columns are *derived* quantities, not
/// this app's raw facts (CLAUDE.md rule 1) — reconstructing
/// [PilotCapacity] from them is an inherently lossy reverse projection.
/// See `foreflight_flight_mapper.dart`'s own dartdoc for exactly which
/// judgement calls that makes and why every one of them appends a
/// [CanonicalImportRow.reviewNotes] entry rather than staying silent.
class ForeFlightAdapter implements ImportAdapter {
  /// The only key [parse] reads — see [ImportAdapter.parse].
  static const logbookKey = 'logbook';

  @override
  String get displayName => 'ForeFlight (logbook_template.csv)';

  @override
  ImportParseResult parse(Map<String, String> sources) {
    final source = sources[logbookKey];
    if (source == null) {
      throw ArgumentError(
        'ForeFlightAdapter.parse requires a "$logbookKey" entry in sources.',
      );
    }
    final tables = parseForeFlightTables(source);

    final aircraftByRegistration = <String, ForeFlightAircraftMapping>{};
    final typeByRegistration = <String, String>{};
    final simulators = <String, ({Fstd device, List<String> reviewNotes})>{};
    for (final row in tables.aircraftRows) {
      final registration = registrationKey(row['AircraftID'] ?? '');
      if (registration.isEmpty) continue;
      if (isForeFlightSimulator(row)) {
        simulators[registration] = mapForeFlightSimulator(row);
        continue;
      }
      typeByRegistration[registration] = row['TypeCode'] ?? '';
      final mapping = mapForeFlightAircraft(row);
      if (mapping != null) aircraftByRegistration[registration] = mapping;
    }

    final rows = <CanonicalImportRow>[];
    final incomplete = <IncompleteImportRow>[];
    final sessions = <SessionImportRow>[];
    final errors = <ImportRowError>[];

    for (var i = 0; i < tables.flightRows.length; i++) {
      final row = tables.flightRows[i];
      if (row.isEmpty) continue;
      final sourceRowNumber = tables.flightDataStartLine + i;
      final registration = row['AircraftID'] ?? '';

      final key = registrationKey(registration);
      if (simulators[key] case final simulator?) {
        final mapped = mapForeFlightSession(row: row, device: simulator.device);
        if (mapped == null) {
          errors.add(
            ImportRowError(
              rowNumber: sourceRowNumber,
              message:
                  'This session in the simulator $registration has no date or '
                  'no time. Add it in ForeFlight and export again, or enter '
                  'the session by hand.',
            ),
          );
        } else {
          sessions.add(
            SessionImportRow(
              sourceRowNumber: sourceRowNumber,
              session: mapped.session,
              reviewNotes: [...simulator.reviewNotes, ...mapped.reviewNotes],
            ),
          );
        }
        continue;
      }

      final aircraftMapping = aircraftByRegistration[key];

      final mapped = mapForeFlightFlight(
        row: row,
        aircraft: aircraftMapping?.aircraft,
        aircraftType: typeByRegistration[key] ?? '',
      );

      if (mapped.incomplete case final flight?) {
        incomplete.add(
          IncompleteImportRow(
            sourceRowNumber: sourceRowNumber,
            flight: flight,
            aircraft: aircraftMapping?.aircraft,
          ),
        );
        continue;
      }

      rows.add(
        CanonicalImportRow(
          sourceRowNumber: sourceRowNumber,
          flight: mapped.flight!,
          aircraft: aircraftMapping!.aircraft,
          reviewNotes: mapped.reviewNotes,
        ),
      );
    }

    return ImportParseResult(
      rows: rows,
      incomplete: incomplete,
      sessions: sessions,
      errors: errors,
      aircraftNotes: {
        for (final mapping in aircraftByRegistration.values)
          if (mapping.reviewNotes.isNotEmpty)
            mapping.aircraft.registration: mapping.reviewNotes,
      },
    );
  }
}
