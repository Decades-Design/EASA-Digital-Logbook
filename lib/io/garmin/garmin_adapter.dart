import '../canonical_import_row.dart';
import '../import_adapter.dart';
import 'garmin_aircraft_mapper.dart';
import 'garmin_csv_table.dart';
import 'garmin_flight_mapper.dart';

/// Imports Garmin Pilot's logbook export (#71) — two separate CSV files,
/// unlike ForeFlight's single `logbook_template.csv` (#69): an
/// aircraft-*types* export keyed by type name (e.g. `PA28-161`), not by
/// tail number, and a flight-log export naming both the tail number and
/// the type on every row. [parse] joins them per flight row.
///
/// Garmin's own PIC/SIC/dual-time columns are, like ForeFlight's, derived
/// quantities rather than this app's raw facts — see
/// `garmin_flight_mapper.dart` for the reverse-projection judgement calls
/// and why each one appends a review note. Garmin also allows a flight to
/// be logged with only a decimal total duration and no block times at
/// all; per the project owner's own call on #71, such a row is rejected
/// outright rather than given a fabricated off/on-blocks time that never
/// happened — see `garmin_flight_mapper.dart`'s `_blockTimes`.
class GarminAdapter implements ImportAdapter {
  /// Key for the aircraft-types export in [parse]'s `sources`.
  static const aircraftTypesKey = 'aircraftTypes';

  /// Key for the flight-log export in [parse]'s `sources`.
  static const logEntriesKey = 'logEntries';

  /// How many aircraft types [csv] lists. Throws [FormatException] if it is
  /// not an aircraft-types export or lists none, so a wrong file is caught
  /// when it is picked rather than after both are.
  static int countAircraftTypes(String csv) =>
      _requireRows(_aircraftTypeRows(csv), 'aircraft types');

  /// How many entries [csv] holds — [countAircraftTypes]'s counterpart for
  /// the flight log.
  static int countLogEntries(String csv) =>
      _requireRows(_logEntryRows(csv), 'flights');

  static int _requireRows(List<Map<String, String>> rows, String noun) {
    if (rows.isEmpty) throw FormatException('This file has no $noun in it.');
    return rows.length;
  }

  static List<Map<String, String>> _aircraftTypeRows(String csv) =>
      parseGarminCsvTable(
        csv,
        requiredColumns: const ['Name', 'Simulator'],
        formatDescription: 'a Garmin Pilot aircraft-types export',
      );

  static List<Map<String, String>> _logEntryRows(String csv) =>
      parseGarminCsvTable(
        csv,
        requiredColumns: const [
          'Aircraft ID',
          'Aircraft Type',
          'Time Out',
          'Time In',
        ],
        formatDescription: 'a Garmin Pilot logbook export',
      );

  @override
  String get displayName => 'Garmin Pilot (aircraft types + logbook CSV)';

  @override
  ImportParseResult parse(Map<String, String> sources) {
    final aircraftTypesCsv = sources[aircraftTypesKey];
    final logEntriesCsv = sources[logEntriesKey];
    if (aircraftTypesCsv == null || logEntriesCsv == null) {
      throw ArgumentError(
        'GarminAdapter.parse requires both "$aircraftTypesKey" and '
        '"$logEntriesKey" entries in sources.',
      );
    }

    final typeRows = _aircraftTypeRows(aircraftTypesCsv);
    final typesByName = <String, Map<String, String>>{
      for (final row in typeRows)
        if ((row['Name'] ?? '').isNotEmpty) row['Name']!: row,
    };

    final flightRows = _logEntryRows(logEntriesCsv);

    final aircraftByRegistration = <String, GarminAircraftMapping>{};
    final rows = <CanonicalImportRow>[];
    final errors = <ImportRowError>[];

    for (var i = 0; i < flightRows.length; i++) {
      final row = flightRows[i];
      // +1 for 1-based, +1 to move past the header row itself.
      final sourceRowNumber = i + 2;
      final registration = row['Aircraft ID'] ?? '';

      var aircraftMapping = aircraftByRegistration[registration];
      if (aircraftMapping == null && registration.isNotEmpty) {
        final typeRow = typesByName[row['Aircraft Type'] ?? ''];
        final mapped = typeRow == null ? null : mapGarminAircraft(typeRow);
        if (mapped != null) {
          aircraftMapping = GarminAircraftMapping(
            aircraft: mapped.aircraft.copyWith(registration: registration),
            reviewNotes: mapped.reviewNotes,
          );
          aircraftByRegistration[registration] = aircraftMapping;
        }
      }

      final mapped = mapGarminFlight(
        row: row,
        aircraft: aircraftMapping?.aircraft,
      );

      if (mapped.error != null) {
        errors.add(
          ImportRowError(rowNumber: sourceRowNumber, message: mapped.error!),
        );
        continue;
      }

      rows.add(
        CanonicalImportRow(
          sourceRowNumber: sourceRowNumber,
          flight: mapped.flight!,
          aircraft: aircraftMapping!.aircraft,
          unmappedFields: mapped.unmappedFields,
          // Aircraft-level review notes apply once per aircraft, not once
          // per flight — see foreflight_adapter.dart's identical note.
          reviewNotes: mapped.reviewNotes,
        ),
      );
    }

    return ImportParseResult(rows: rows, errors: errors);
  }
}
