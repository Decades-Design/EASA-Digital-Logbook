import 'package:drift/drift.dart';

import '../../domain/pilot_record/licence.dart' as domain;
import '../database.dart';
import '../mappers/pilot_record_mapper.dart';

/// Write and read access to the pilot's licences. Current, editable reference
/// records like `aircraft` — no draft/committed lifecycle.
class LicenceRepository {
  LicenceRepository(this._db);

  final AppDatabase _db;

  /// In the pilot's own order, primary first.
  Future<List<domain.Licence>> findAll() async {
    final rows = await (_db.select(
      _db.licencesTable,
    )..orderBy([(t) => OrderingTerm(expression: t.position)])).get();
    return [for (final row in rows) licenceFromRow(row)];
  }

  /// Adds [licence] after the ones already held, or updates it in place.
  Future<void> save(domain.Licence licence) => _db.transaction(() async {
    final held = await findAll();
    final index = held.indexWhere(
      (l) => l.jurisdictionId == licence.jurisdictionId,
    );
    await _db
        .into(_db.licencesTable)
        .insertOnConflictUpdate(
          licenceToRow(
            licence,
            position: index < 0 ? held.length : index,
          ).toCompanion(false),
        );
  });

  /// Stores the order of [jurisdictionIds], which names every held licence.
  Future<void> reorder(List<String> jurisdictionIds) =>
      _db.transaction(() async {
        for (final (position, id) in jurisdictionIds.indexed) {
          await (_db.update(_db.licencesTable)
                ..where((t) => t.jurisdictionId.equals(id)))
              .write(LicencesTableCompanion(position: Value(position)));
        }
      });

  /// Removes a licence with the ratings, medicals and aircraft qualifications
  /// held under it, which mean nothing without it. Flights are not touched.
  Future<void> delete(String jurisdictionId) => _db.transaction(() async {
    await (_db.delete(
      _db.heldRatingsTable,
    )..where((t) => t.jurisdictionId.equals(jurisdictionId))).go();
    await (_db.delete(
      _db.medicalCertificatesTable,
    )..where((t) => t.jurisdictionId.equals(jurisdictionId))).go();
    await (_db.delete(
      _db.heldAircraftQualificationsTable,
    )..where((t) => t.jurisdictionId.equals(jurisdictionId))).go();
    await (_db.update(
      _db.licencesTable,
    )..where((t) => t.basedOnJurisdictionId.equals(jurisdictionId))).write(
      const LicencesTableCompanion(basedOnJurisdictionId: Value(null)),
    );
    await (_db.delete(
      _db.licencesTable,
    )..where((t) => t.jurisdictionId.equals(jurisdictionId))).go();
    await reorder([for (final l in await findAll()) l.jurisdictionId]);
  });
}
