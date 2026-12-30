import 'package:drift/drift.dart';

/// One row per record the logbook and its online copy have in common, or that
/// the two disagree on. Empty until syncing is turned on.
///
/// Changes are found by comparing the logbook with [content], so no other
/// table keeps track of what was edited and no write to them can be missed.
@DataClassName('SyncBaseRow')
class SyncBaseTable extends Table {
  @override
  String get tableName => 'sync_base';

  /// The `SyncKind.name`, and the record's id within it.
  TextColumn get kind => text()();
  TextColumn get recordId => text()();

  /// The record as it last was both here and online, as canonical JSON with
  /// any details only a newer app knows. Null if it never was the same.
  TextColumn get content => text().nullable()();

  /// Whether the pilot has to choose between this device's version and
  /// [onlineContent], which is null where the online copy deleted the record.
  BoolColumn get inConflict => boolean().withDefault(const Constant(false))();
  TextColumn get onlineContent => text().nullable()();

  /// When this device first saw the change it has not sent, and what the
  /// record was then ('null' if deleted). Kept only where the newest wins.
  IntColumn get changedAt => integer().nullable()();
  TextColumn get changedContent => text().nullable()();

  @override
  Set<Column> get primaryKey => {kind, recordId};
}

/// Where this device is with the online copy. No row until it joined one.
@DataClassName('SyncStateRow')
class SyncStateTable extends Table {
  @override
  String get tableName => 'sync_state';

  /// Always 'singleton'.
  TextColumn get id => text()();

  /// The online copy this device belongs to, and its `SyncDownload.epoch`.
  TextColumn get account => text()();
  TextColumn get epoch => text()();

  /// Everything up to this `SyncDownload.sequence` was received.
  IntColumn get sequence => integer()();
  IntColumn get lastSyncedAt => integer()();

  /// The kinds and columns this app knew when it last synced, as a JSON list.
  /// Those added since may have values waiting in `sync_base`.
  TextColumn get knownFields => text()();

  @override
  Set<Column> get primaryKey => {id};
}
