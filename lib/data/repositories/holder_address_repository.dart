import '../../domain/pilot_record/holder_address.dart' as domain;
import '../database.dart';
import '../mappers/pilot_record_mapper.dart';
import '../ulid.dart';

/// Write and read access to the holder's addresses. Current, editable
/// reference records like `aircraft` — no draft/committed lifecycle.
class HolderAddressRepository {
  HolderAddressRepository(this._db);

  final AppDatabase _db;

  /// Inserts a new address (returning its generated id), or replaces the row
  /// when [id] names one already stored.
  Future<String> upsert(domain.HolderAddress address, {String? id}) async {
    final resolvedId = id ?? generateUlid();
    await _db
        .into(_db.holderAddressesTable)
        .insertOnConflictUpdate(
          holderAddressToRow(address, id: resolvedId).toCompanion(false),
        );
    return resolvedId;
  }

  /// Every address with its row id, in the order it prints
  /// ([domain.HolderAddress.compare]).
  Future<List<({String id, domain.HolderAddress record})>>
  findAllWithIds() async {
    final rows = await _db.select(_db.holderAddressesTable).get();
    return [
      for (final row in rows) (id: row.id, record: holderAddressFromRow(row)),
    ]..sort((a, b) {
      final byDate = domain.HolderAddress.compare(a.record, b.record);
      return byDate != 0 ? byDate : a.id.compareTo(b.id);
    });
  }

  Future<void> delete(String id) => (_db.delete(
    _db.holderAddressesTable,
  )..where((t) => t.id.equals(id))).go();
}
