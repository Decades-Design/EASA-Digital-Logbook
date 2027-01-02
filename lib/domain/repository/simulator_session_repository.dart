import '../model/simulator_session.dart';
import '../model/utc_instant.dart';

/// A stored [SimulatorSession].
class SimulatorSessionRecord {
  const SimulatorSessionRecord({
    required this.id,
    required this.session,
    this.committedAt,
    this.removedAt,
  });

  final String id;
  final SimulatorSession session;

  /// When an export first included it, or null before that.
  final UtcInstant? committedAt;

  /// When it was removed from the logbook, for a committed session.
  final UtcInstant? removedAt;

  bool get isDraft => committedAt == null;
}

enum SessionRevisionKind { edit, remove, restore }

/// One change to a committed session, with the session as it was [before].
class SessionRevision {
  const SessionRevision({
    required this.kind,
    required this.recordedAt,
    required this.before,
    this.reason,
  });

  final SessionRevisionKind kind;
  final UtcInstant recordedAt;
  final SimulatorSession before;
  final String? reason;
}

/// A committed session that was changed, as it is now, with its [changes] oldest
/// first.
class CorrectedSession {
  const CorrectedSession({required this.record, required this.changes});

  final SimulatorSessionRecord record;
  final List<SessionRevision> changes;
}

/// The simulator sessions, under the same rule as flights (CLAUDE.md rule 4):
/// freely changed until an export includes them, and after that every change
/// keeps what was there before.
abstract class SimulatorSessionRepository {
  /// Every session in the logbook, newest first. Leaves out removed ones.
  Stream<List<SimulatorSessionRecord>> watchAll();

  /// The committed sessions that were removed, most recently removed first.
  Stream<List<SimulatorSessionRecord>> watchRemoved();

  /// One session, removed or not. Null if there is none.
  Future<SimulatorSessionRecord?> find(String id);

  Future<String> create(SimulatorSession session);

  /// Saves [session] over [id]. Keeps the earlier version, with [reason], if
  /// it was committed. Throws [StateError] if it was removed.
  Future<void> update(String id, SimulatorSession session, {String? reason});

  /// Deletes a draft for good. A committed session is only marked as removed.
  Future<void> remove(String id, {String? reason});

  /// Puts back a committed session that was removed.
  Future<void> restore(String id, {String? reason});

  /// The changes since [id] was committed, newest first.
  Future<List<SessionRevision>> revisions(String id);

  /// Every session changed since it was committed, removed ones included: what
  /// a printed logbook has to list as corrections.
  Future<List<CorrectedSession>> correctedSessions();

  /// Commits every draft among [ids] as part of export [exportRecordId], and
  /// leaves the rest alone. All of them or none.
  Future<void> sealForExport({
    required List<String> ids,
    required String exportRecordId,
  });
}
