/// The logbook entries that refer to a stored aircraft or simulator. It can be
/// deleted only when there are none: an entry must never lose what it was
/// flown in (CLAUDE.md rule 4).
class RecordUses {
  const RecordUses({this.active = 0, this.deleted = 0, this.incomplete = 0});

  /// In the logbook, exported or not.
  final int active;

  /// Deleted by the pilot after an export, so still restorable.
  final int deleted;

  /// Imported entries that still need information.
  final int incomplete;

  bool get isEmpty => active + deleted + incomplete == 0;
}
