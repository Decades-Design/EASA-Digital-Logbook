import 'package:drift/drift.dart';

/// Mirrors `PilotProfile` (#51) — always exactly one row, at the fixed id
/// [PilotProfileRepository.singletonId]: CLAUDE.md scopes this app to one
/// pilot's own legal record, never a list of pilots.
@DataClassName('PilotProfileRow')
class PilotProfileTable extends Table {
  @override
  String get tableName => 'pilot_profile';

  TextColumn get id => text()();
  TextColumn get dateOfBirth => text()();

  /// No longer read or written since v14, which moved it to the order of
  /// [LicencesTable]. Kept because the earlier migration steps add it and
  /// v14's copies from it.
  TextColumn get primaryJurisdictionId =>
      text().withDefault(const Constant('eu.easa.part-fcl'))();

  /// Mirrors `PilotProfile.homeBaseIcao` — nullable, never defaulted, since a
  /// pilot who hasn't set one should read back as unset, not backfilled.
  TextColumn get homeBaseIcao => text().nullable()();

  /// Mirrors `PilotProfile.holderName` — nullable, never defaulted (#83).
  TextColumn get holderName => text().nullable()();

  /// No longer read or written since v14, which moved it to
  /// [LicencesTable.number]. Kept for the same reason as
  /// [primaryJurisdictionId].
  TextColumn get primaryLicenceNumber => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Mirrors `Licence` — a current, editable reference record like `aircraft`.
@DataClassName('LicenceRow')
class LicencesTable extends Table {
  @override
  String get tableName => 'licences';

  TextColumn get jurisdictionId => text()();

  /// False for one in training or planned -- see `Licence.held`.
  BoolColumn get held => boolean().withDefault(const Constant(true))();
  TextColumn get number => text().nullable()();
  TextColumn get basedOnJurisdictionId => text().nullable()();
  TextColumn get level => text().nullable()();

  /// Both asked only for a LAPL -- see `Licence.issueDate`.
  TextColumn get issueDate => text().nullable()();
  BoolColumn get heldHigherLicence => boolean().nullable()();

  /// Counted from 0. The licence at 0 is the primary one.
  IntColumn get position => integer()();

  @override
  Set<Column> get primaryKey => {jurisdictionId};
}

/// Mirrors `MedicalCertificate` (#51) — a current, editable reference
/// record like `aircraft`, not a draft/committed flight: a pilot corrects a
/// mistyped issue date the same way they correct a mistyped aircraft
/// registration.
@DataClassName('MedicalCertificateRow')
class MedicalCertificatesTable extends Table {
  @override
  String get tableName => 'medical_certificates';

  TextColumn get id => text()();
  TextColumn get certificateClass => text()();
  TextColumn get jurisdictionId => text()();
  TextColumn get issueDate => text()();
  TextColumn get previousExpiryDate => text().nullable()();
  BoolColumn get singlePilotCommercialPassengers =>
      boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

/// Mirrors `HolderAddress` — a current, editable reference record like
/// `aircraft`.
@DataClassName('HolderAddressRow')
class HolderAddressesTable extends Table {
  @override
  String get tableName => 'holder_addresses';

  TextColumn get id => text()();
  TextColumn get address => text()();
  TextColumn get fromDate => text().nullable()();

  /// Not read or written: an address ends when the next one starts. Kept
  /// because test builds already have the column.
  TextColumn get toDate => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}
