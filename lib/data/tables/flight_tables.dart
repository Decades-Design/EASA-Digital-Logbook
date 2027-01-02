import 'package:drift/drift.dart';

import 'aircraft_tables.dart';
import 'export_record_table.dart';
import 'import_batch_table.dart';

/// One row per flight, current state only. `committedAt`/`tombstonedAt`
/// double as both the state flag and the instant of that state change — see
/// the M2 design spec's "Lifecycle" section. Only
/// `FlightRepository`/`DriftFlightRepository` may write this table.
@DataClassName('FlightRow')
class FlightsTable extends Table {
  @override
  String get tableName => 'flights';

  TextColumn get id => text()();
  TextColumn get aircraftId => text().references(AircraftsTable, #id)();
  BoolColumn get prePlannedNavigation => boolean()();

  /// Null on a flight logged with [recordedDate] and [recordedTotalMinutes]
  /// instead.
  IntColumn get offBlocks => integer().nullable()();
  IntColumn get onBlocks => integer().nullable()();

  /// ISO 8601 date. See [Flight.recordedTotal].
  TextColumn get recordedDate => text().nullable()();
  IntColumn get recordedTotalMinutes => integer().nullable()();
  IntColumn get takeoff => integer().nullable()();
  IntColumn get landing => integer().nullable()();
  TextColumn get otherPilotName => text().nullable()();
  TextColumn get otherPilotCredentialNumber => text().nullable()();
  BoolColumn get carryingPassengers => boolean()();

  // Flattened CircuitCounts, ×2 (takeoffs, landings).
  IntColumn get takeoffsDayFullStop => integer()();
  IntColumn get takeoffsDayTouchAndGo => integer()();
  IntColumn get takeoffsNightFullStop => integer()();
  IntColumn get takeoffsNightTouchAndGo => integer()();
  IntColumn get landingsDayFullStop => integer()();
  IntColumn get landingsDayTouchAndGo => integer()();
  IntColumn get landingsNightFullStop => integer()();
  IntColumn get landingsNightTouchAndGo => integer()();

  /// False on every flight saved before v13 -- see
  /// [Flight.landingTypesRecorded].
  BoolColumn get landingTypesRecorded =>
      boolean().withDefault(const Constant(false))();
  IntColumn get nightCurrencyTakeoffs => integer().nullable()();
  IntColumn get nightCurrencyLandings => integer().nullable()();
  IntColumn get ownPowerMovement => integer().nullable()();

  /// JSON array of identifiers, in the order flown over.
  TextColumn get overflownPoints => text().withDefault(const Constant('[]'))();

  /// Null where the pilot left it to be worked out -- see
  /// [Flight.recordedNight].
  IntColumn get recordedNightMinutes => integer().nullable()();

  /// Null where nobody said -- see [Flight.routeSectors].
  IntColumn get routeSectors => integer().nullable()();

  /// Flattened `SpecialOperations`, null where nobody said.
  IntColumn get sailplaneTows => integer().nullable()();
  IntColumn get bannerTows => integer().nullable()();
  IntColumn get simulatedTows => integer().nullable()();
  BoolColumn get qualifiedTowPilotAboard => boolean().nullable()();
  TextColumn get launchMethod => text().nullable()();
  IntColumn get mountainLandings => integer().nullable()();
  IntColumn get waterTakeoffs => integer().nullable()();
  IntColumn get waterLandings => integer().nullable()();

  BoolColumn get ifrFlightPlanFiled => boolean()();

  /// Null where nobody recorded it, never backfilled -- see [Flight.ifrTime].
  IntColumn get ifrTimeMinutes => integer().nullable()();
  IntColumn get actualInstrumentMinutes => integer()();
  IntColumn get simulatedInstrumentMinutes => integer()();
  IntColumn get holdingProceduresCount => integer()();
  BoolColumn get trackingPerformed => boolean()();

  TextColumn get seriesGroupId => text().nullable()();
  TextColumn get airworthinessBasis => text().nullable()();
  TextColumn get remarks => text()();

  /// Comma-joined `FlightQuestion.id`s, empty where everything was asked --
  /// see [Flight.notAsked].
  TextColumn get notAsked => text().withDefault(const Constant(''))();

  /// #121: comma-joined [AlternativeComplianceEvent] names, e.g.
  /// `'faaFlightReview,faaInstrumentProficiencyCheck'`. Empty string, not
  /// null, when the set is empty — matches [Flight.remarks]'s "empty
  /// string, not null, when there is nothing to say" convention, and the
  /// set is small enough that a comma-joined
  /// column is simpler than a child table.
  TextColumn get alternativeComplianceEvents =>
      text().withDefault(const Constant(''))();

  TextColumn get assessmentResult => text().nullable()();
  TextColumn get assessedRating => text().nullable()();

  // Flattened PilotCapacity.
  BoolColumn get capacityCommandAuthority => boolean()();
  BoolColumn get capacitySoleManipulator => boolean()();
  BoolColumn get capacitySoleOccupant => boolean()();
  BoolColumn get capacityMultiPilotOperation => boolean()();
  BoolColumn get capacityAdditionalCrewRequiredByRule => boolean()();
  BoolColumn get capacityActingAsInstructor => boolean()();
  BoolColumn get capacityActingAsExaminer => boolean()();
  BoolColumn get capacityExaminerInPilotSeat => boolean().nullable()();
  BoolColumn get capacityStudentPilot => boolean().nullable()();
  BoolColumn get capacityPicusClaimed => boolean()();
  BoolColumn get capacityPicInterventionNotRequired => boolean()();
  IntColumn get capacityManipulationTimeMinutes => integer().nullable()();
  IntColumn get capacitySafetyPilotTimeMinutes => integer().nullable()();
  BoolColumn get capacityRatedForAircraft => boolean().nullable()();
  BoolColumn get capacitySoloEndorsementHeld => boolean().nullable()();
  TextColumn get capacityEndorsingInstructorName => text().nullable()();

  // Flattened PilotCapacity.instructor (InstructorPresence?).
  TextColumn get capacityInstructorCapacity => text().nullable()();
  BoolColumn get capacityInstructorInfluencedFlight => boolean().nullable()();
  TextColumn get capacityInstructorName => text().nullable()();
  TextColumn get capacityInstructorCredentialNumber => text().nullable()();
  TextColumn get capacityInstructorCredentialExpiry => text().nullable()();

  TextColumn get capacityOtherPilotRole => text().nullable()();

  // Flattened PilotCapacity.countersignature (Countersignature?).
  TextColumn get capacityCountersignatureStatus => text().nullable()();
  TextColumn get capacityCountersignatureSignatoryName => text().nullable()();
  TextColumn get capacityCountersignatureSignatoryCredentialNumber =>
      text().nullable()();
  TextColumn get capacityCountersignatureSignatoryCredentialExpiry =>
      text().nullable()();
  IntColumn get capacityCountersignatureSignedAt => integer().nullable()();

  IntColumn get committedAt => integer().nullable()();
  IntColumn get tombstonedAt => integer().nullable()();

  /// The export that sealed this flight from draft to committed (#83) —
  /// null for a flight committed some other way (e.g. #58's "log this
  /// flight now"), which is why this is a separate field from
  /// `committedAt` rather than reusing it. Set exactly once, the moment
  /// this flight transitions; committed entries never change lifecycle
  /// fields again.
  TextColumn get sealedByExportId =>
      text().nullable().references(ExportRecordsTable, #id)();

  /// The import batch this flight was created by (#73), if any — null for
  /// a flight entered by hand. Kept even after `undoImportBatch` tombstones
  /// this flight (a committed flight can't be deleted — rule 4), so its
  /// provenance survives the undo; only a still-draft flight's row (and
  /// this reference along with it) actually disappears on undo.
  TextColumn get importBatchId =>
      text().nullable().references(ImportBatchesTable, #id)();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('FlightRouteLegRow')
class FlightRouteLegsTable extends Table {
  @override
  String get tableName => 'flight_route_legs';

  TextColumn get id => text()();
  TextColumn get flightId =>
      text().references(FlightsTable, #id, onDelete: KeyAction.cascade)();
  IntColumn get sequence => integer()();
  TextColumn get identifier => text()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('FlightApproachRow')
class FlightApproachesTable extends Table {
  @override
  String get tableName => 'flight_approaches';

  TextColumn get id => text()();
  TextColumn get flightId =>
      text().references(FlightsTable, #id, onDelete: KeyAction.cascade)();
  TextColumn get type => text()();
  TextColumn get aerodromeIcao => text()();
  TextColumn get runway => text()();
  IntColumn get count => integer()();

  /// Null where nobody recorded it, never defaulted.
  BoolColumn get flownOnInstruments => boolean().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// One row per edit event on a committed flight — not per changed field, so
/// a revision's `reason` and `recordedAt` apply to the whole edit. Never
/// cascades on flight deletion: a committed flight is never hard-deleted
/// (see "Deleting a committed flight" in the design spec), so its revisions
/// always outlive it.
@DataClassName('FlightRevisionRow')
class FlightRevisionsTable extends Table {
  @override
  String get tableName => 'flight_revisions';

  TextColumn get id => text()();
  TextColumn get flightId => text().references(FlightsTable, #id)();
  IntColumn get recordedAt => integer()();
  TextColumn get kind => text()();
  TextColumn get reason => text().nullable()();
  TextColumn get changedFields => text()();

  @override
  Set<Column> get primaryKey => {id};
}
