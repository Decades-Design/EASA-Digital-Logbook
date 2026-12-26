import '../domain/model/aircraft.dart';
import '../domain/model/flight.dart';
import '../domain/model/incomplete_flight.dart';

/// One flight parsed out of a vendor import file, mapped onto this app's own
/// domain model — [Flight] and [Aircraft] *are* the "canonical internal
/// model" CLAUDE.md's Import/export section requires every adapter to
/// produce (#68). There is no separate, parallel import-only model: raw
/// facts are raw facts regardless of where they came from, and duplicating
/// [Flight]'s field set in a second type would just be two places to keep in
/// sync. This class is the thin envelope an adapter wraps a mapped flight in
/// — the metadata needed to review and write it, not a reinterpretation of
/// it.
class CanonicalImportRow {
  const CanonicalImportRow({
    required this.sourceRowNumber,
    required this.flight,
    required this.aircraft,
    this.unmappedFields = const {},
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

  /// Vendor fields with no home on [Flight] or [Aircraft] — preserved
  /// verbatim as `column label -> raw value`, so [mergeUnmappedFieldsIntoRemarks]
  /// can fold them into [Flight.remarks] rather than dropping them.
  /// CLAUDE.md: "Silently dropping a field the user has been maintaining
  /// for a decade is the worst possible import outcome."
  final Map<String, String> unmappedFields;

  /// Plain-language notes about a row this adapter could not map with full
  /// confidence — a default it had to guess at, an ambiguous type
  /// designator, anything the preview step (#73) should surface before the
  /// pilot commits to importing it. Never used to *block* the import, the
  /// same non-blocking spirit as #105's qualification-gap warning.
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
}

/// Blank, zero (`0`, `0.00`, `0:00`) or `false`.
final _saysNothing = RegExp(r'^([0:.,]*|false)$', caseSensitive: false);

/// Folds [unmappedFields] into [remarks] as human-readable `label: value`
/// lines, preserving whatever the vendor tracked that this app has no raw
/// fact for. CLAUDE.md is explicit that dropping it silently is the worst
/// possible import outcome — this is the one place that promise is kept.
///
/// A no-op (returns [remarks] unchanged) when there is nothing to fold in,
/// or when no unmapped value says anything — a vendor's own CSV frequently
/// carries an empty, `0.00` or `false` column for every row, and repeating
/// that in every flight's remarks would bury the ones that matter.
String mergeUnmappedFieldsIntoRemarks(
  String remarks,
  Map<String, String> unmappedFields,
) {
  final lines = [
    for (final entry in unmappedFields.entries)
      if (!_saysNothing.hasMatch(entry.value.trim()))
        '${entry.key}: ${entry.value.trim()}',
  ];
  if (lines.isEmpty) return remarks;

  final appended = lines.join('; ');
  return remarks.isEmpty ? appended : '$remarks — $appended';
}
