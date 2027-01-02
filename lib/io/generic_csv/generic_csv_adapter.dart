import 'package:csv/csv.dart';

import '../../domain/model/aircraft.dart';
import '../../domain/model/flight.dart';
import '../../domain/model/flight_duration.dart';
import '../../domain/model/instructor_presence.dart';
import '../../domain/model/pilot_capacity.dart';
import '../../domain/model/utc_instant.dart';
import '../canonical_import_row.dart';
import '../csv_values.dart';
import '../import_adapter.dart';
import 'generic_csv_field.dart';
import 'generic_csv_mapping.dart';

List<Map<String, String>> _parseCsvRows(String csvContent) {
  final allRows = Csv().decode(csvContent);
  if (allRows.isEmpty) return const [];
  final headers = allRows.first.map((cell) => cell.toString().trim()).toList();

  final rows = <Map<String, String>>[];
  for (final row in allRows.skip(1)) {
    if (row.every((cell) => cell.toString().trim().isEmpty)) continue;
    final map = <String, String>{};
    for (var i = 0; i < headers.length; i++) {
      map[headers[i]] = i < row.length ? row[i].toString().trim() : '';
    }
    rows.add(map);
  }
  return rows;
}

/// Reads a value mapped to [field] out of [row], or `''` if [field] isn't
/// mapped in [mapping] at all — an unmapped optional field, not a blank
/// cell.
String _value(
  Map<String, String> row,
  GenericCsvMapping mapping,
  GenericCsvField field,
) {
  final column = mapping.columnByField[field];
  if (column == null) return '';
  return row[column] ?? '';
}

UtcInstant? _parseDateTime(
  String dateRaw,
  String timeRaw,
  CsvDateFormat format,
) {
  final parts = [
    for (final part in dateRaw.trim().split(RegExp('[-/.]')))
      int.tryParse(part),
  ];
  final clock = readTimeOfDay(timeRaw);
  if (clock == null) return null;
  if (parts case [final a?, final b?, final c?]) {
    final (year, month, day) = switch (format) {
      CsvDateFormat.isoYmd => (a, b, c),
      CsvDateFormat.usMdy => (c, a, b),
      CsvDateFormat.dmy => (c, b, a),
    };
    return utcInstantFromParts(
      year,
      month,
      day,
      hour: clock.hour,
      minute: clock.minute,
    );
  }
  return null;
}

/// Null when [raw] isn't a length of time in [format]. `1:30` can only be one
/// thing, so it is read either way, but `1.30` may be an hour and a half or an
/// hour and eighteen minutes: only the chosen format says which, and a file of
/// hours and minutes has no reason to hold it.
FlightDuration? _readDuration(String raw, CsvDurationFormat format) =>
    format == CsvDurationFormat.hoursMinutes && raw.contains(RegExp('[.,]'))
    ? null
    : readDuration(raw);

/// Zero for a value that can't be read: see [_unreadable].
FlightDuration _parseDuration(String raw, CsvDurationFormat format) =>
    _readDuration(raw, format) ?? FlightDuration.zero;

const _durationFields = [
  GenericCsvField.picDuration,
  GenericCsvField.sicDuration,
  GenericCsvField.dualReceivedDuration,
  GenericCsvField.soloDuration,
  GenericCsvField.crossCountryDuration,
];

/// What is wrong with the first figure in [row] that is neither a time nor a
/// count, or null. The row is refused: with its PIC time read as zero it would
/// look imported and count for nothing.
String? _unreadable(Map<String, String> row, GenericCsvMapping mapping) {
  for (final field in _durationFields) {
    final raw = _value(row, mapping, field);
    if (_readDuration(raw, mapping.durationFormat) == null) {
      final example = mapping.durationFormat == CsvDurationFormat.decimalHours
          ? '1.5'
          : '1:30';
      return '"${mapping.columnByField[field]}" is "$raw", which is not a '
          'time written like $example, the format chosen for this file.';
    }
  }
  for (final field in const [
    GenericCsvField.dayLandings,
    GenericCsvField.nightLandings,
  ]) {
    final raw = _value(row, mapping, field);
    if (raw.isNotEmpty && int.tryParse(raw) == null) {
      return '"${mapping.columnByField[field]}" is "$raw", which is not a '
          'number of landings.';
    }
  }
  return null;
}

/// This pilot's [PilotCapacity], reverse-projected from whichever of
/// PIC/SIC/dual-received duration columns the mapping assigns and this row
/// populates — the same "flag, don't guess" reverse projection #69/#71 use
/// against a vendor schema, narrowed to the three tiers a hand-kept
/// spreadsheet realistically distinguishes. No PICUS, evaluator or
/// examiner column exists in this canonical field set at all: a generic
/// mapping has no structured way to say more than "the pilot flying logged
/// this much time in this capacity."
PilotCapacity _classifyCapacity(
  Map<String, String> row,
  GenericCsvMapping mapping,
  List<String> notes,
) {
  final pic = _parseDuration(
    _value(row, mapping, GenericCsvField.picDuration),
    mapping.durationFormat,
  );
  final sic = _parseDuration(
    _value(row, mapping, GenericCsvField.sicDuration),
    mapping.durationFormat,
  );
  final solo = _parseDuration(
    _value(row, mapping, GenericCsvField.soloDuration),
    mapping.durationFormat,
  );
  final dualReceived = _parseDuration(
    _value(row, mapping, GenericCsvField.dualReceivedDuration),
    mapping.durationFormat,
  );

  if (dualReceived.inMinutes > 0) {
    notes.add(
      'Recorded as dual, not SPIC, and not signed. Change it if it was '
      'either, and add the instructor.',
    );
    return const PilotCapacity(
      commandAuthority: false,
      soleManipulator: true,
      soleOccupant: false,
      multiPilotOperation: false,
      additionalCrewRequiredByRule: false,
      actingAsInstructor: false,
      actingAsExaminer: false,
      picusClaimed: false,
      picInterventionNotRequired: false,
      // Without one it is dual under no authority.
      instructor: InstructorPresence(
        capacity: InstructorCapacity.flightInstructor,
        influencedFlight: true,
      ),
    );
  }

  if (sic.inMinutes > 0) {
    notes.add(
      'Recorded as a multi-pilot flight with you as co-pilot, because the '
      'file has SIC time for it.',
    );
    return const PilotCapacity(
      commandAuthority: false,
      soleManipulator: false,
      soleOccupant: false,
      // Both needed for EASA co-pilot time.
      multiPilotOperation: true,
      additionalCrewRequiredByRule: true,
      actingAsInstructor: false,
      actingAsExaminer: false,
      picusClaimed: false,
      picInterventionNotRequired: false,
      otherPilotRole: OtherPilotRole.requiredCrew,
    );
  }

  // Nobody else was aboard, whether or not the time was logged as PIC too.
  if (pic.inMinutes > 0 || solo.inMinutes > 0) {
    return PilotCapacity(
      commandAuthority: true,
      soleManipulator: true,
      soleOccupant: solo.inMinutes > 0,
      multiPilotOperation: false,
      additionalCrewRequiredByRule: false,
      actingAsInstructor: false,
      actingAsExaminer: false,
      picusClaimed: false,
      picInterventionNotRequired: false,
    );
  }

  notes.add(
    'The file has no PIC, SIC, dual or solo time for this flight, so it is '
    'recorded without your role. Open the flight to add it.',
  );
  return const PilotCapacity(
    commandAuthority: false,
    soleManipulator: false,
    soleOccupant: false,
    multiPilotOperation: false,
    additionalCrewRequiredByRule: false,
    actingAsInstructor: false,
    actingAsExaminer: false,
    picusClaimed: false,
    picInterventionNotRequired: false,
  );
}

/// Either a mapped `(flight, aircraft, reviewNotes)`
/// bundle, or an [error] — the same shape ForeFlight's/Garmin's own row
/// mappings use, and for the same reason (#69's dartdoc): one bad row
/// reports its own problem rather than aborting the file.
class GenericCsvRowMapping {
  const GenericCsvRowMapping.mapped({
    required this.flight,
    required this.aircraft,
    this.reviewNotes = const [],
  }) : error = null;

  const GenericCsvRowMapping.error(this.error)
    : flight = null,
      aircraft = null,
      reviewNotes = const [];

  final Flight? flight;
  final Aircraft? aircraft;
  final String? error;
  final List<String> reviewNotes;
}

/// Maps one CSV [row] using [mapping]. A generic CSV row has no aircraft
/// specification beyond a registration and, optionally, free-text type —
/// nothing like ForeFlight's/Garmin's own detailed aircraft tables. A
/// placeholder [Aircraft] (aeroplane, no engine, land, no qualifications)
/// is still constructed rather than erroring the row outright, because
/// `import_pipeline.dart`'s own `applyImport` already reuses an existing
/// stored registration's aircraft record instead of overwriting it — the
/// placeholder only ever matters for a registration genuinely new to this
/// app, and [_aircraftNote] asks the pilot to correct it: until they do, its
/// flights count towards no class rating.
GenericCsvRowMapping mapGenericCsvRow(
  Map<String, String> row,
  GenericCsvMapping mapping,
) {
  final registration = _value(
    row,
    mapping,
    GenericCsvField.aircraftRegistration,
  );
  if (registration.isEmpty) {
    return const GenericCsvRowMapping.error(
      'The mapped aircraft registration column is blank — cannot resolve '
      'which aircraft this flight was flown in.',
    );
  }

  final dateRaw = _value(row, mapping, GenericCsvField.date);
  final offBlocks = _parseDateTime(
    dateRaw,
    _value(row, mapping, GenericCsvField.offBlocksTime),
    mapping.dateFormat,
  );
  var onBlocks = _parseDateTime(
    dateRaw,
    _value(row, mapping, GenericCsvField.onBlocksTime),
    mapping.dateFormat,
  );
  if (offBlocks == null || onBlocks == null) {
    final dateIsFine =
        _parseDateTime(dateRaw, '00:00', mapping.dateFormat) != null;
    return GenericCsvRowMapping.error(
      dateIsFine
          ? 'The off-blocks time '
                '"${_value(row, mapping, GenericCsvField.offBlocksTime)}" or '
                'the on-blocks time '
                '"${_value(row, mapping, GenericCsvField.onBlocksTime)}" is '
                'missing or not a time like 14:05. Every flight needs both.'
          : 'The date "$dateRaw" is not a day written as '
                '${switch (mapping.dateFormat) {
                  CsvDateFormat.isoYmd => 'YYYY-MM-DD',
                  CsvDateFormat.usMdy => 'MM/DD/YYYY',
                  CsvDateFormat.dmy => 'DD/MM/YYYY',
                }}, '
                'the date format chosen for this file.',
    );
  }
  if (onBlocks == offBlocks) {
    return const GenericCsvRowMapping.error(
      'The off-blocks and on-blocks times are the same.',
    );
  }
  if (onBlocks < offBlocks) onBlocks = onBlocks.add(const Duration(days: 1));

  final departure = _value(row, mapping, GenericCsvField.departure);
  final destination = _value(row, mapping, GenericCsvField.destination);
  if (departure.isEmpty || destination.isEmpty) {
    return const GenericCsvRowMapping.error(
      'The mapped departure or destination column is blank — every flight '
      'needs both.',
    );
  }

  if (_unreadable(row, mapping) case final problem?) {
    return GenericCsvRowMapping.error(problem);
  }

  final notes = <String>[];
  final capacity = _classifyCapacity(row, mapping, notes);

  final aircraftType = _value(row, mapping, GenericCsvField.aircraftType);
  final aircraft = Aircraft(
    registration: registration,
    manufacturer: '',
    model: aircraftType,
    category: AircraftCategory.aeroplane,
    engineType: EngineType.none,
    engineCount: 1,
    operatingSurface: OperatingSurface.land,
    requiresMultiCrew: false,
  );

  final crossCountry = _parseDuration(
    _value(row, mapping, GenericCsvField.crossCountryDuration),
    mapping.durationFormat,
  );

  final flight = Flight(
    aircraftRegistration: registration,
    route: [departure, destination],
    prePlannedNavigation: crossCountry.inMinutes > 0,
    offBlocks: offBlocks,
    onBlocks: onBlocks,
    capacity: capacity,
    carryingPassengers: false,
    takeoffs: const CircuitCounts(),
    landings: CircuitCounts(
      dayFullStop:
          int.tryParse(_value(row, mapping, GenericCsvField.dayLandings)) ?? 0,
      nightFullStop:
          int.tryParse(_value(row, mapping, GenericCsvField.nightLandings)) ??
          0,
    ),
    landingTypesRecorded: false,
    ifrFlightPlanFiled: false,
    actualInstrumentTime: FlightDuration.zero,
    simulatedInstrumentTime: FlightDuration.zero,
    approaches: const [],
    holdingProceduresCount: 0,
    trackingPerformed: false,
    remarks: _value(row, mapping, GenericCsvField.remarks),
  );

  return GenericCsvRowMapping.mapped(
    flight: flight,
    aircraft: aircraft,
    reviewNotes: notes,
  );
}

const _aircraftNote =
    'A spreadsheet does not describe the aircraft, so it is recorded as a land '
    'aeroplane without an engine.';

/// Imports a spreadsheet the pilot has manually mapped to this app's
/// canonical fields (#72) — for LogTen, Skylog, MCC Pilot Log, and the
/// hand-kept spreadsheets none of the vendor adapters (#69/#71) cover.
///
/// Unlike those, there is no fixed vendor schema to validate the file
/// against — [parse] checks only that [mapping] assigns every one of
/// [requiredGenericCsvFields] to a header this file actually has, then
/// maps every data row the same "flag ambiguity, never guess" way
/// #69/#71 do.
class GenericCsvAdapter implements ImportAdapter {
  const GenericCsvAdapter(this.mapping);

  /// Key [parse] reads the CSV text from — see [ImportAdapter.parse].
  static const csvKey = 'csv';

  final GenericCsvMapping mapping;

  @override
  String get displayName => 'Generic CSV (${mapping.name})';

  @override
  ImportParseResult parse(Map<String, String> sources) {
    final csvContent = sources[csvKey];
    if (csvContent == null) {
      throw ArgumentError(
        'GenericCsvAdapter.parse requires a "$csvKey" entry in sources.',
      );
    }

    final headers = detectCsvHeaders(csvContent);
    for (final field in requiredGenericCsvFields) {
      final column = mapping.columnByField[field];
      if (column == null || !headers.contains(column)) {
        throw FormatException(
          'Mapping "${mapping.name}" requires a column for ${field.name}, '
          'but "${column ?? '(unmapped)'}" was not found among this '
          "file's headers.",
        );
      }
    }

    final rows = _parseCsvRows(csvContent);
    final canonicalRows = <CanonicalImportRow>[];
    final errors = <ImportRowError>[];

    for (var i = 0; i < rows.length; i++) {
      // +1 for 1-based, +1 to move past the header row itself.
      final sourceRowNumber = i + 2;
      final mapped = mapGenericCsvRow(rows[i], mapping);

      if (mapped.error != null) {
        errors.add(
          ImportRowError(rowNumber: sourceRowNumber, message: mapped.error!),
        );
        continue;
      }

      canonicalRows.add(
        CanonicalImportRow(
          sourceRowNumber: sourceRowNumber,
          flight: mapped.flight!,
          aircraft: mapped.aircraft!,
          reviewNotes: mapped.reviewNotes,
        ),
      );
    }

    return ImportParseResult(
      rows: canonicalRows,
      errors: errors,
      aircraftNotes: {
        for (final row in canonicalRows)
          row.aircraft.registration: const [_aircraftNote],
      },
    );
  }
}
