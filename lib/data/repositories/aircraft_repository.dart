import 'package:drift/drift.dart';

import '../../domain/model/aircraft.dart' as domain;
import '../database.dart';
import '../mappers/aircraft_mapper.dart';
import '../mappers/incomplete_flight_mapper.dart';
import '../ulid.dart';
import 'record_uses.dart';

/// An aircraft plus the id it's stored under (#61) — `find`/`upsert` alone
/// are enough for a caller that already knows the id (the entry form
/// resolving a picked registration); a management screen listing every
/// aircraft needs the id back too, to edit or archive the one a pilot taps.
class AircraftRecord {
  const AircraftRecord({required this.id, required this.aircraft});

  final String id;
  final domain.Aircraft aircraft;
}

/// Write access to aircraft reference data. No draft/committed lifecycle —
/// `Aircraft` is "a current, editable reference record," unlike `Flight`.
class AircraftRepository {
  AircraftRepository(this._db);

  final AppDatabase _db;

  /// Inserts a new aircraft (returning its generated id), or replaces the
  /// row and its qualification rows when [id] names one already stored.
  Future<String> upsert(domain.Aircraft aircraft, {String? id}) {
    final resolvedId = id ?? generateUlid();

    return _db.transaction(() async {
      // toCompanion(false): a row given as it is leaves out its nulls, and an
      // answer the pilot cleared would stay stored.
      await _db
          .into(_db.aircraftsTable)
          .insertOnConflictUpdate(
            aircraftToRow(aircraft, id: resolvedId).toCompanion(false),
          );

      await (_db.delete(
        _db.aircraftQualificationJurisdictionsTable,
      )..where((t) => t.aircraftId.equals(resolvedId))).go();
      await (_db.delete(
        _db.aircraftRequiredQualificationsTable,
      )..where((t) => t.aircraftId.equals(resolvedId))).go();

      for (final entry in aircraft.requiredQualifications.entries) {
        await _db
            .into(_db.aircraftQualificationJurisdictionsTable)
            .insert(
              AircraftQualificationJurisdictionRow(
                aircraftId: resolvedId,
                jurisdictionId: entry.key,
              ),
            );
        for (final qualification in entry.value) {
          await _db
              .into(_db.aircraftRequiredQualificationsTable)
              .insert(
                AircraftRequiredQualificationRow(
                  aircraftId: resolvedId,
                  jurisdictionId: entry.key,
                  qualification: qualification.name,
                ),
              );
        }
      }

      return resolvedId;
    });
  }

  /// Looks up a stored aircraft's id by its registration, whatever its hyphens
  /// and capitals, so that a caller adding one reuses it instead of storing the
  /// same aircraft twice. Two stored spellings, which older logbooks can have,
  /// are told apart by the one that matches exactly.
  Future<String?> findIdByRegistration(String registration) async {
    final rows = await _db.select(_db.aircraftsTable).get();
    final key = domain.registrationKey(registration);
    String? found;
    for (final row in rows) {
      if (row.registration == registration) return row.id;
      if (domain.registrationKey(row.registration) == key) found ??= row.id;
    }
    return found;
  }

  Future<domain.Aircraft?> find(String id) async {
    final row = await (_db.select(
      _db.aircraftsTable,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
    if (row == null) {
      return null;
    }
    return _fromRow(row);
  }

  /// Every stored aircraft, active and archived alike (#61) — the
  /// management screen partitions by [domain.Aircraft.archived] itself,
  /// since both groups need to be visible there. Filtering archived ones
  /// out is the entry-form picker's own concern (#58/#61), not this
  /// repository's.
  Stream<List<AircraftRecord>> watchAll() {
    return _db.select(_db.aircraftsTable).watch().asyncMap((rows) async {
      final aircraft = await _fromRows(rows);
      return [
        for (final row in rows)
          AircraftRecord(id: row.id, aircraft: aircraft[row.id]!),
      ];
    });
  }

  /// Every stored aircraft by id, in three queries however many there are.
  Future<Map<String, domain.Aircraft>> findAll() async =>
      _fromRows(await _db.select(_db.aircraftsTable).get());

  /// A plain flag flip, not a full [upsert] — an archive/unarchive action
  /// never touches [domain.Aircraft.requiredQualifications], so it skips
  /// upsert's delete-and-reinsert of the qualification child rows for no
  /// reason.
  Future<void> setArchived(String id, bool archived) {
    return (_db.update(_db.aircraftsTable)..where((t) => t.id.equals(id)))
        .write(AircraftsTableCompanion(archived: Value(archived)));
  }

  Future<domain.Aircraft> _fromRow(AircraftRow row) async =>
      (await _fromRows([row]))[row.id]!;

  Future<Map<String, domain.Aircraft>> _fromRows(List<AircraftRow> rows) async {
    final required = <String, Map<String, Set<domain.AircraftQualification>>>{};
    final jurisdictionRows = await _db
        .select(_db.aircraftQualificationJurisdictionsTable)
        .get();
    for (final j in jurisdictionRows) {
      (required[j.aircraftId] ??= {})[j.jurisdictionId] = {};
    }
    final qualificationRows = await _db
        .select(_db.aircraftRequiredQualificationsTable)
        .get();
    for (final q in qualificationRows) {
      required[q.aircraftId]![q.jurisdictionId]!.add(
        domain.AircraftQualification.values.byName(q.qualification),
      );
    }
    return {
      for (final row in rows)
        row.id: aircraftFromRow(row, required[row.id] ?? const {}),
    };
  }

  Future<RecordUses> findUses(String id) => _db.transaction(() async {
    final aircraft = await (_db.select(
      _db.aircraftsTable,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
    if (aircraft == null) return const RecordUses();
    final flights = await (_db.select(
      _db.flightsTable,
    )..where((t) => t.aircraftId.equals(id))).get();
    final deleted = flights.where((f) => f.tombstonedAt != null).length;
    // An incomplete entry names its aircraft only by registration, as the file
    // it was imported from spelled it.
    final registration = domain.registrationKey(aircraft.registration);
    final incomplete = await _db.select(_db.incompleteFlightsTable).get();
    return RecordUses(
      active: flights.length - deleted,
      deleted: deleted,
      incomplete: incomplete
          .where(
            (row) =>
                domain.registrationKey(
                  decodeIncompleteFlight(row.entry).aircraftRegistration,
                ) ==
                registration,
          )
          .length,
    );
  });

  /// Deletes the aircraft if no entry uses it, and otherwise leaves it alone.
  /// Returns the uses found.
  Future<RecordUses> deleteIfUnused(String id) => _db.transaction(() async {
    final uses = await findUses(id);
    if (uses.isEmpty) {
      await (_db.delete(
        _db.aircraftsTable,
      )..where((t) => t.id.equals(id))).go();
    }
    return uses;
  });
}
