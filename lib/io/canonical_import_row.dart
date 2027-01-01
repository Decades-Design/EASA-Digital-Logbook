import '../domain/model/aircraft.dart';
import '../domain/model/flight.dart';
import '../domain/model/incomplete_flight.dart';
import '../domain/model/simulator_session.dart';

/// One flight parsed out of a vendor import file, mapped onto this app's own
/// domain model — [Flight] and [Aircraft] *are* the "canonical internal
/// model" CLAUDE.md's Import/export section requires every adapter to
/// produce (#68). There is no separate, parallel import-only model: raw
/// facts are raw facts regardless of where they came from, and duplicating
/// [Flight]'s field set in a second type would just be two places to keep in
/// sync. This class is the thin envelope an adapter wraps a mapped flight in
/// — the metadata needed to review and write it, not a reinterpretation of
/// it.
///
/// A vendor column with no home on [Flight] or [Aircraft], such as fuel or
/// distance, is left out: only the pilot's own remarks come across.
class CanonicalImportRow {
  const CanonicalImportRow({
    required this.sourceRowNumber,
    required this.flight,
    required this.aircraft,
    this.reviewNotes = const [],
  });

  /// 1-based position in the source file. The preview step (#73) and any
  /// per-row error report point back to this, not a database id — nothing
  /// has been written yet when this row is produced.
  final int sourceRowNumber;

  final Flight flight;

  /// Not yet resolved against `AircraftRepository`. **Adapters have no
  /// knowledge of the database** (this issue's own acceptance criterion) —
  /// turning this into a stored aircraft id (reusing an existing
  /// registration or creating a new record) is the import pipeline's job,
  /// the same way `NewFlightScreen._resolveAircraftId` already does it for
  /// a hand-entered flight.
  final Aircraft aircraft;

  /// Plain-language notes about a row this adapter could not map with full
  /// confidence — a default it had to guess at, an ambiguous type
  /// designator, anything the preview step (#73) should surface before the
  /// pilot commits to importing it. Never used to *block* the import, the
  /// same non-blocking spirit as #105's qualification-gap warning.
  final List<String> reviewNotes;
}

/// One source row that is a simulator session, which is never a flight.
class SessionImportRow {
  const SessionImportRow({
    required this.sourceRowNumber,
    required this.session,
    this.reviewNotes = const [],
  });

  /// See [CanonicalImportRow.sourceRowNumber].
  final int sourceRowNumber;

  /// Its device is the source's own description, as for
  /// [CanonicalImportRow.aircraft].
  final SimulatorSession session;

  /// See [CanonicalImportRow.reviewNotes].
  final List<String> reviewNotes;
}

/// One source row that is a real flight but lacks a fact every [Flight] must
/// have. Imported as an [IncompleteFlight] for the pilot to finish, rather
/// than rejected or padded out with a guess.
class IncompleteImportRow {
  const IncompleteImportRow({
    required this.sourceRowNumber,
    required this.flight,
    this.aircraft,
  });

  /// See [CanonicalImportRow.sourceRowNumber].
  final int sourceRowNumber;
  final IncompleteFlight flight;

  /// Null when the source does not say enough to describe the aircraft.
  final Aircraft? aircraft;

  List<RequiredFact> get missing =>
      flight.missing(aircraftKnown: aircraft != null);

  /// This row as a complete one, or null while something is [missing].
  CanonicalImportRow? get completed {
    final flight = this.flight.toFlight();
    final aircraft = this.aircraft;
    return flight == null || aircraft == null
        ? null
        : CanonicalImportRow(
            sourceRowNumber: sourceRowNumber,
            flight: flight,
            aircraft: aircraft,
            reviewNotes: this.flight.notes,
          );
  }
}
