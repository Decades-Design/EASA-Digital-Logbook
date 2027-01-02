import '../model/flight.dart';
import '../model/flight_question.dart';
import '../model/incomplete_flight.dart';
import '../model/simulator_session.dart';
import '../model/utc_instant.dart';

/// One flight to create as part of an import batch (#73), already resolved
/// to a stored aircraft id — the same precondition [FlightRepository.createDraft]
/// has for its own `aircraftId`.
typedef ImportBatchFlight = ({Flight flight, String aircraftId});

/// One recorded import batch (#73), independent of whichever of its
/// flights still exist — a batch whose every flight was a draft and has
/// since been undone still has this record, since [FlightRepository.undoImportBatch]
/// deletes flights, never the batch itself.
///
/// [flightCount] reflects the *current* number of flights still tagged
/// with this batch, not the size at import time — a fully-undone
/// all-drafts batch reads 0, a partially-undone batch reads however many
/// tombstoned survivors remain. That's deliberate: after undo, "how many
/// flights does this batch still account for" is the more useful question
/// than "how many did it originally create."
class ImportBatchSummary {
  const ImportBatchSummary({
    required this.id,
    required this.sourceLabel,
    required this.importedAt,
    required this.flightCount,
    this.undoneAt,
  });

  final String id;
  final String sourceLabel;
  final UtcInstant importedAt;
  final int flightCount;
  final UtcInstant? undoneAt;

  bool get isUndone => undoneAt != null;
}

/// What [FlightRepository.undoImportBatch] actually did, split by outcome —
/// #73's own "reporting the split to the user" acceptance criterion.
class ImportUndoResult {
  const ImportUndoResult({
    required this.deletedDraftCount,
    required this.tombstonedCommittedCount,
  });

  final int deletedDraftCount;
  final int tombstonedCommittedCount;
}

/// A new version of the waiting entry [id]. [aircraftId] is null when its
/// registration names no stored aircraft, which keeps it waiting.
typedef IncompleteUpdate = ({
  String id,
  IncompleteFlight flight,
  String? aircraftId,
});

/// One update that was made, and the entry as it was [before]. [draft] is the
/// flight that it became, null when it is still waiting.
typedef AppliedIncompleteUpdate = ({
  IncompleteUpdate update,
  IncompleteFlight before,
  String? importBatchId,
  ({String id, Flight flight})? draft,
});

/// Write access to flights, enforcing the draft/committed/tombstoned state
/// machine (ADR-0003, CLAUDE.md rule 4). The only interface allowed to
/// write the `flights` table — see the "Repository" section of
/// `docs/superpowers/specs/2026-08-09-m2-flight-persistence-design.md`.
///
/// Read/query methods (by date range, by aircraft, jurisdiction-projected
/// results) are #35's job, once this exists to build on.
abstract class FlightRepository {
  /// Creates a new draft flight against [aircraftId] (an id returned by
  /// `AircraftRepository.upsert`, not [Flight.aircraftRegistration]).
  /// [importBatchId] tags it as belonging to an import batch (#73); null
  /// for a flight entered by hand, which is every caller but
  /// [applyImportBatch] itself. Returns the new flight's generated id.
  Future<String> createDraft(
    Flight flight, {
    required String aircraftId,
    String? importBatchId,
  });

  /// Overwrites a draft flight in place, giving it to [aircraftId] unless that
  /// is null. Throws [StateError] if [flightId] names a committed flight.
  Future<void> updateDraft(
    String flightId,
    Flight flight, {
    String? aircraftId,
  });

  /// Deletes a draft flight outright, along with its route/approach rows.
  /// Throws [StateError] if [flightId] names a committed flight — a
  /// committed flight is tombstoned, never deleted.
  Future<void> deleteDraft(String flightId);

  /// Commits a draft, setting `committedAt` to now. Nothing in the app calls
  /// this: only [sealForExport] may commit a pilot's flight. Throws [StateError] if
  /// [flightId] is already committed.
  Future<void> commit(String flightId);

  /// Edits a committed flight: records one `edit` revision capturing the
  /// prior values of whatever changed, then writes [flight]'s new values.
  /// Throws [StateError] if [flightId] is a draft or is tombstoned.
  Future<void> updateCommitted(
    String flightId,
    Flight flight, {
    String? reason,
  });

  /// Replaces every flight's facts or none of them, recording [reason] in the
  /// history of a committed one (rule 4). Throws [StateError] if one is gone,
  /// deleted, or no longer as in `from`.
  Future<void> changeFlights(
    List<({String id, Flight from, Flight to})> changes, {
    String? reason,
  });

  /// Soft-deletes a committed flight, recording a `tombstone` revision.
  /// Throws [StateError] if [flightId] is a draft or already tombstoned.
  Future<void> tombstone(String flightId, {String? reason});

  /// Reverses [tombstone], recording a `restore` revision. One that was never
  /// exported comes back uncommitted, without history. Throws
  /// [StateError] if [flightId] is not currently tombstoned.
  Future<void> restore(String flightId, {String? reason});

  /// Creates every one of [flights] as a new draft, tagged as one import
  /// batch (#73) — CLAUDE.md's "every import is a transaction ... and must
  /// never partially apply". All-or-nothing: if any row fails, nothing
  /// among [flights] or [incomplete] is written and no batch is recorded.
  /// [incomplete] entries are stored apart, not as drafts. Returns the new
  /// batch's id.
  ///
  /// [sessions] are stored under the ids given. One in a simulator that is
  /// already saved takes that one's details, which the pilot may have
  /// corrected, and a simulator not seen before is saved with the rest.
  Future<String> applyImportBatch({
    required String sourceLabel,
    required List<ImportBatchFlight> flights,
    List<IncompleteFlight> incomplete = const [],
    Map<String, SimulatorSession> sessions = const {},
  });

  /// Replaces each waiting entry by its [IncompleteUpdate.flight], turning it
  /// into a draft where that is now complete and the aircraft is known. All of
  /// them or none. A flight is marked with the questions outside [asked] that
  /// it leaves open. Returns what [undoIncompleteUpdates] needs.
  Future<List<AppliedIncompleteUpdate>> updateIncomplete(
    List<IncompleteUpdate> updates, {
    Set<FlightQuestion>? asked,
  });

  /// Puts back the entries as they were before [updateIncomplete]. Throws
  /// [StateError], changing nothing, if one was edited, exported or removed
  /// since.
  Future<void> undoIncompleteUpdates(List<AppliedIncompleteUpdate> applied);

  /// Turns the incomplete entry [incompleteId] into the draft [flight],
  /// keeping its import batch, and removes the entry — in one transaction, so
  /// it is never both or neither. Returns the draft's id. Throws [StateError]
  /// if [incompleteId] is unknown.
  Future<String> completeIncomplete(
    String incompleteId,
    Flight flight, {
    required String aircraftId,
  });

  /// Discards an incomplete entry. Unlike a committed flight it was never
  /// asserted to anyone, so nothing is kept.
  Future<void> deleteIncomplete(String incompleteId);

  /// Which of [flightIds] still have the "no" that an import used to fill in
  /// for [Flight.prePlannedNavigation]. Leaves out flights entered by hand and
  /// exported ones where the pilot has changed that answer. A draft keeps no
  /// history, so one edited by hand cannot be told apart: ask the pilot.
  /// [exported] flights keep a history of changes.
  Future<List<({String id, bool exported})>> importedAsNotPrePlanned(
    Iterable<String> flightIds,
  );

  /// Sets [Flight.prePlannedNavigation] to [value] on all of [flightIds] or
  /// none, recording [reason] in the history of a committed one (rule 4).
  /// Throws [StateError] if one is gone, deleted or already [value].
  Future<void> setPrePlannedNavigation(
    List<String> flightIds, {
    required bool value,
    String? reason,
  });

  /// Every recorded import batch, most recent first.
  Future<List<ImportBatchSummary>> listImportBatches();

  /// Undoes [batchId]: deletes its incomplete entries and every flight in it still a draft
  /// ([deleteDraft]'s own clean-delete guarantee), tombstones every one
  /// already committed (rule 4: a committed flight is never hard-deleted),
  /// and marks the batch undone. Throws [StateError] if [batchId] is
  /// unknown or already undone.
  ///
  /// [sessionIds] are the simulator sessions it created. They are removed in
  /// the same way and counted with the flights. [aircraftIds] are the aircraft
  /// it added: those that nothing uses any more are deleted.
  Future<ImportUndoResult> undoImportBatch(
    String batchId, {
    String? reason,
    Iterable<String> sessionIds = const [],
    Iterable<String> aircraftIds = const [],
  });

  /// Seals every one of [flightIds] to committed as part of export
  /// [exportRecordId] (#83): a flight still draft is committed and gets
  /// `sealedByExportId` set to [exportRecordId]; a flight already
  /// committed (by this export's own re-run, or by some other path such
  /// as #58's manual commit) is left completely untouched — that's what
  /// makes re-exporting an already-sealed range a no-op state-wise. All
  /// in one transaction: an unknown flight id throws and nothing among
  /// [flightIds] is sealed.
  Future<void> sealForExport({
    required List<String> flightIds,
    required String exportRecordId,
  });
}
