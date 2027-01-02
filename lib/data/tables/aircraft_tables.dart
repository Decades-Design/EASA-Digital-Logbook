import 'package:drift/drift.dart';

/// Mirrors `Aircraft` (#12) — "a current, editable reference record," no
/// draft/committed lifecycle, unlike `flights`.
@DataClassName('AircraftRow')
class AircraftsTable extends Table {
  @override
  String get tableName => 'aircraft';

  TextColumn get id => text()();
  TextColumn get registration => text().unique()();
  TextColumn get manufacturer => text()();
  TextColumn get model => text()();
  TextColumn get icaoTypeDesignator => text().nullable()();
  TextColumn get category => text()();
  TextColumn get engineType => text()();
  IntColumn get engineCount => integer()();

  /// Article 2(8c). Null when not recorded.
  BoolColumn get certificatedSingleEngine => boolean().nullable()();
  TextColumn get operatingSurface => text()();
  BoolColumn get requiresMultiCrew => boolean()();
  BoolColumn get usuallyTwoPilots =>
      boolean().withDefault(const Constant(false))();
  TextColumn get typeRatingDesignator => text().nullable()();

  /// `§61.51(j)`, an `AirworthinessBasis` name. Null when not recorded.
  TextColumn get airworthinessBasis => text().nullable()();

  /// #61: hidden from the entry-form picker once true, retained (never
  /// deleted) so a past flight against this registration still resolves it.
  BoolColumn get archived => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

/// One row per jurisdiction an aircraft has been configured for, present
/// even when [AircraftRequiredQualificationsTable] holds no rows for it —
/// the absent-vs-empty distinction `aircraft_test.dart` guards. See the M2
/// design spec's "aircraft_qualification_jurisdictions" section.
@DataClassName('AircraftQualificationJurisdictionRow')
class AircraftQualificationJurisdictionsTable extends Table {
  @override
  String get tableName => 'aircraft_qualification_jurisdictions';

  TextColumn get aircraftId =>
      text().references(AircraftsTable, #id, onDelete: KeyAction.cascade)();
  TextColumn get jurisdictionId => text()();

  @override
  Set<Column> get primaryKey => {aircraftId, jurisdictionId};
}

@DataClassName('AircraftRequiredQualificationRow')
class AircraftRequiredQualificationsTable extends Table {
  @override
  String get tableName => 'aircraft_required_qualifications';

  TextColumn get aircraftId =>
      text().references(AircraftsTable, #id, onDelete: KeyAction.cascade)();
  TextColumn get jurisdictionId => text()();
  TextColumn get qualification => text()();

  @override
  Set<Column> get primaryKey => {aircraftId, jurisdictionId, qualification};
}
