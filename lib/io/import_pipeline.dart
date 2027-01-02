import '../data/repositories/aircraft_repository.dart';
import '../domain/model/aircraft.dart';
import '../domain/model/flight_question.dart';
import '../domain/model/incomplete_flight.dart';
import '../domain/repository/flight_read_repository.dart';
import '../domain/repository/flight_repository.dart';
import '../domain/repository/simulator_session_repository.dart';
import 'canonical_import_row.dart';
import 'duplicate_matcher.dart';
import 'import_adapter.dart';

/// One [CanonicalImportRow] paired with its duplicate verdict (#75), if
/// any. Nothing here writes anything — #73's "preview step": a caller can
/// review every mapped row (and, separately, [ImportPreview.errors] for
/// every row that couldn't be mapped at all) before ever calling
/// [applyImport].
class ImportPreviewRow {
  const ImportPreviewRow({required this.row, this.duplicate});

  final CanonicalImportRow row;
  final DuplicateMatch? duplicate;
}

/// [ImportPreviewRow]'s counterpart for a row missing a required fact.
class ImportPreviewIncompleteRow {
  const ImportPreviewIncompleteRow({required this.row, this.duplicate});

  final IncompleteImportRow row;
  final DuplicateMatch? duplicate;
}

/// [ImportPreviewRow]'s counterpart for a simulator session.
class ImportPreviewSession {
  const ImportPreviewSession({required this.row, this.duplicate});

  final SessionImportRow row;
  final DuplicateMatch? duplicate;
}

/// Everything a preview screen (not yet built — #73 scopes this PR to the
/// data/orchestration layer) needs to show: every mappable row with its
/// duplicate verdict, and every row that failed to map at all. Building
/// this touches no database — [existingFlights] is supplied by the caller,
/// already fetched.
class ImportPreview {
  const ImportPreview({
    required this.rows,
    required this.errors,
    this.incomplete = const [],
    this.sessions = const [],
    this.aircraftNotes = const {},
  });

  final List<ImportPreviewRow> rows;
  final List<ImportPreviewIncompleteRow> incomplete;
  final List<ImportPreviewSession> sessions;
  final List<ImportRowError> errors;

  /// See [ImportParseResult.aircraftNotes].
  final Map<String, List<String>> aircraftNotes;

  static bool _switches(ImportPreviewIncompleteRow row) =>
      row.row.flight.wheelTimesAsBlockTimes != null &&
      !row.row.flight.wheelTimesDisagreeWithTotal;

  /// How many entries [withWheelTimesAsBlockTimes] would change.
  int get wheelTimesCount => incomplete.where(_switches).length;

  /// Stored flights that the file marks as cross-country, by the id of the
  /// duplicate found for them. One that also matches an unmarked row is left
  /// out, since the file does not say which of the two it is.
  Set<String> get crossCountryDuplicateIds {
    final marked = <String>{};
    final unmarked = <String>{};
    void add(DuplicateMatch? duplicate, {required bool crossCountry}) {
      if (duplicate == null) return;
      (crossCountry ? marked : unmarked).add(duplicate.existingFlightId);
    }

    for (final ImportPreviewRow(:row, :duplicate) in rows) {
      add(duplicate, crossCountry: row.flight.prePlannedNavigation);
    }
    for (final ImportPreviewIncompleteRow(:row, :duplicate) in incomplete) {
      add(duplicate, crossCountry: row.flight.prePlannedNavigation ?? false);
    }
    return marked.difference(unmarked);
  }

  /// This preview with the file's totals standing in for missing block times,
  /// for a pilot whose licences do not ask for those.
  ImportPreview withTotalsForMissingTimes() =>
      _withEntries((entry) => entry.withSourceTotal);

  /// This preview with wheel times moved to the block times, for a pilot who
  /// says that is what they are. Entries whose total says otherwise are left
  /// for the pilot to check one by one after the import.
  ImportPreview withWheelTimesAsBlockTimes() => _withEntries(
    (entry) =>
        entry.wheelTimesDisagreeWithTotal ? null : entry.wheelTimesAsBlockTimes,
  );

  /// This preview with each waiting entry as [change] makes it, or as it was
  /// where that is null. One that then lacks nothing joins [rows].
  ImportPreview _withEntries(
    IncompleteFlight? Function(IncompleteFlight entry) change,
  ) {
    final rows = [...this.rows];
    final incomplete = <ImportPreviewIncompleteRow>[];
    for (final entry in this.incomplete) {
      final changed = change(entry.row.flight);
      if (changed == null) {
        incomplete.add(entry);
        continue;
      }
      final row = IncompleteImportRow(
        sourceRowNumber: entry.row.sourceRowNumber,
        flight: changed,
        aircraft: entry.row.aircraft,
      );
      if (row.completed case final completed?) {
        rows.add(ImportPreviewRow(row: completed, duplicate: entry.duplicate));
      } else {
        incomplete.add(
          ImportPreviewIncompleteRow(row: row, duplicate: entry.duplicate),
        );
      }
    }
    rows.sort((a, b) => a.row.sourceRowNumber - b.row.sourceRowNumber);
    return ImportPreview(
      rows: rows,
      incomplete: incomplete,
      sessions: sessions,
      errors: errors,
      aircraftNotes: aircraftNotes,
    );
  }
}

/// Builds an [ImportPreview] from [parseResult], checking every mapped row
/// for a duplicate against [existingFlights] (#75) — typically a caller's
/// combined drafts and committed flights, the same pool
/// `duplicate_matcher.dart`'s own dartdoc describes.
ImportPreview buildImportPreview({
  required ImportParseResult parseResult,
  required List<FlightRecord> existingFlights,
  List<IncompleteFlightRecord> existingIncomplete = const [],
  List<SimulatorSessionRecord> existingSessions = const [],
}) {
  final matches = findDuplicates(
    incoming: parseResult.rows,
    existingFlights: existingFlights,
  );
  final incompleteMatches = findIncompleteDuplicates(
    incoming: [for (final row in parseResult.incomplete) row.flight],
    existingFlights: existingFlights,
    existingIncomplete: existingIncomplete,
  );
  return ImportPreview(
    rows: [
      for (var i = 0; i < parseResult.rows.length; i++)
        ImportPreviewRow(row: parseResult.rows[i], duplicate: matches[i]),
    ],
    incomplete: [
      for (var i = 0; i < parseResult.incomplete.length; i++)
        ImportPreviewIncompleteRow(
          row: parseResult.incomplete[i],
          duplicate: incompleteMatches[i],
        ),
    ],
    sessions: [
      for (final row in parseResult.sessions)
        ImportPreviewSession(
          row: row,
          duplicate: findSessionDuplicate(
            candidate: row.session,
            existingSessions: existingSessions,
          ),
        ),
    ],
    errors: parseResult.errors,
    aircraftNotes: parseResult.aircraftNotes,
  );
}

/// Commits [rows], [incomplete] and [sessions] as one all-or-nothing import batch (#73).
///
/// Resolves each row's [CanonicalImportRow.aircraft] to a stored aircraft
/// id, reusing an existing registration's id
/// ([AircraftRepository.findIdByRegistration]) rather than overwriting it
/// — a pilot may have corrected that aircraft's data by hand since the
/// last import, and blindly re-upserting from a vendor CSV every time
/// would silently clobber that. Only a registration seen for the first
/// time gets a new [AircraftRepository.upsert] row. Each distinct
/// registration among [rows] is resolved once, not once per flight.
///
/// [rows] is exactly what should be imported — a caller has already
/// dropped whatever the pilot chose to skip (a duplicate, or a row they
/// didn't want) before calling this. There is no partial-skip concept
/// inside the transaction itself: skipping happens by not including a row
/// here, the same division of responsibility [buildImportPreview] keeps
/// pure and this function's own transaction keeps atomic.
///
/// The caller names each of [sessions] with a new id, and gives those ids and
/// the aircraft added back to [FlightRepository.undoImportBatch].
///
/// [asked] is what the pilot's licences need answered. A flight remembers what
/// else its file left open, for when another licence is added.
Future<({String batchId, List<String> addedAircraftIds})> applyImport({
  required List<CanonicalImportRow> rows,
  List<IncompleteImportRow> incomplete = const [],
  Map<String, SessionImportRow> sessions = const {},
  required String sourceLabel,
  required AircraftRepository aircraftRepository,
  required FlightRepository flightRepository,
  Set<FlightQuestion>? asked,
}) async {
  final aircraftIds = <String, String>{};
  final addedAircraftIds = <String>[];
  final batchFlights = <ImportBatchFlight>[];

  Future<String> resolve(Aircraft aircraft) async {
    final key = registrationKey(aircraft.registration);
    if (aircraftIds[key] case final id?) return id;
    var id = await aircraftRepository.findIdByRegistration(
      aircraft.registration,
    );
    if (id == null) {
      id = await aircraftRepository.upsert(aircraft);
      addedAircraftIds.add(id);
    }
    return aircraftIds[key] = id;
  }

  for (final row in rows) {
    batchFlights.add((
      flight: asked == null ? row.flight : markNotAsked(row.flight, asked),
      aircraftId: await resolve(row.aircraft),
    ));
  }
  // Stored now, so the entry form recognises the registration later.
  for (final row in incomplete) {
    if (row.aircraft case final aircraft?) await resolve(aircraft);
  }

  final batchId = await flightRepository.applyImportBatch(
    sourceLabel: sourceLabel,
    flights: batchFlights,
    incomplete: [for (final row in incomplete) row.flight],
    sessions: {
      for (final MapEntry(key: id, value: row) in sessions.entries)
        id: row.session,
    },
  );
  return (batchId: batchId, addedAircraftIds: addedAircraftIds);
}
