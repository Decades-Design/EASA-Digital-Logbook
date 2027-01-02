import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' show listEquals;

import '../../domain/model/aircraft.dart';
import '../../domain/model/calendar_date.dart';
import '../../domain/model/flight.dart';
import '../../domain/model/utc_instant.dart';
import '../../domain/projection/projection.dart';
import '../../domain/repository/export_record_repository.dart';
import '../../domain/repository/flight_read_repository.dart';
import '../database.dart';
import '../flight_history.dart';
import '../mappers/flight_mapper.dart';
import '../mappers/incomplete_flight_mapper.dart';
import '../tables/flight_tables.dart';
import 'aircraft_repository.dart';

class DriftFlightReadRepository implements FlightReadRepository {
  DriftFlightReadRepository(this._db) : _aircraft = AircraftRepository(_db);

  final AppDatabase _db;
  final AircraftRepository _aircraft;

  @override
  Future<ProjectedFlight?> find(
    String flightId, {
    required Projection projection,
  }) async {
    final row =
        await (_db.select(_db.flightsTable)
              ..where((t) => t.id.equals(flightId) & t.committedAt.isNotNull()))
            .getSingleOrNull();
    if (row == null) {
      return null;
    }
    return _projected(await _recordFromRow(row), projection);
  }

  @override
  Stream<List<ProjectedFlight>> watchFlights({
    required Projection projection,
    FlightQuery query = const FlightQuery(),
  }) {
    final statement = _db.select(_db.flightsTable)
      ..where((t) => t.committedAt.isNotNull() & t.tombstonedAt.isNull());

    if (query.aircraftId != null) {
      final aircraftId = query.aircraftId!;
      statement.where((t) => t.aircraftId.equals(aircraftId));
    }
    if (query.from != null) {
      final fromMs = _startOfDayUtcMs(query.from!);
      statement.where(
        (t) =>
            t.offBlocks.isBiggerOrEqualValue(fromMs) |
            t.recordedDate.isBiggerOrEqualValue('${query.from}'),
      );
    }
    if (query.to != null) {
      final toMs = _endOfDayUtcMs(query.to!);
      statement.where(
        (t) =>
            t.offBlocks.isSmallerOrEqualValue(toMs) |
            t.recordedDate.isSmallerOrEqualValue('${query.to}'),
      );
    }
    if (query.aerodromeIdentifier != null) {
      final identifier = query.aerodromeIdentifier!;
      statement.where(
        (t) =>
            existsQuery(
              _db.select(_db.flightRouteLegsTable)..where(
                (l) =>
                    l.flightId.equalsExp(t.id) &
                    l.identifier.equals(identifier),
              ),
            ) |
            existsQuery(
              _db.select(_db.flightApproachesTable)..where(
                (a) =>
                    a.flightId.equalsExp(t.id) &
                    a.aerodromeIcao.equals(identifier),
              ),
            ),
      );
    }
    if (query.capacity != null) {
      _applyCapacityFilter(statement, query.capacity!);
    }

    return statement.watch().asyncMap(
      (rows) async => [
        for (final record in await _recordsFromRows(rows))
          _projected(record, projection),
      ],
    );
  }

  void _applyCapacityFilter(
    SimpleSelectStatement<FlightsTable, FlightRow> statement,
    CapacityFilter filter,
  ) {
    if (filter.commandAuthority != null) {
      final value = filter.commandAuthority!;
      statement.where((t) => t.capacityCommandAuthority.equals(value));
    }
    if (filter.soleManipulator != null) {
      final value = filter.soleManipulator!;
      statement.where((t) => t.capacitySoleManipulator.equals(value));
    }
    if (filter.soleOccupant != null) {
      final value = filter.soleOccupant!;
      statement.where((t) => t.capacitySoleOccupant.equals(value));
    }
    if (filter.multiPilotOperation != null) {
      final value = filter.multiPilotOperation!;
      statement.where((t) => t.capacityMultiPilotOperation.equals(value));
    }
    if (filter.actingAsInstructor != null) {
      final value = filter.actingAsInstructor!;
      statement.where((t) => t.capacityActingAsInstructor.equals(value));
    }
    if (filter.actingAsExaminer != null) {
      final value = filter.actingAsExaminer!;
      statement.where((t) => t.capacityActingAsExaminer.equals(value));
    }
    if (filter.picusClaimed != null) {
      final value = filter.picusClaimed!;
      statement.where((t) => t.capacityPicusClaimed.equals(value));
    }
  }

  UtcInstant _fromEpochMs(int ms) => UtcInstant.fromDateTime(
    DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true),
  );

  int _startOfDayUtcMs(CalendarDate date) =>
      DateTime.utc(date.year, date.month, date.day).millisecondsSinceEpoch;

  int _endOfDayUtcMs(CalendarDate date) => DateTime.utc(
    date.year,
    date.month,
    date.day,
    23,
    59,
    59,
    999,
  ).millisecondsSinceEpoch;

  @override
  Stream<List<FlightRecord>> watchDeleted() {
    final statement = _db.select(_db.flightsTable)
      ..where((t) => t.tombstonedAt.isNotNull())
      ..orderBy([(t) => OrderingTerm.desc(t.tombstonedAt)]);

    return statement.watch().asyncMap(_recordsFromRows);
  }

  @override
  Stream<List<FlightRecord>> watchDrafts() {
    final statement = _db.select(_db.flightsTable)
      ..where((t) => t.committedAt.isNull());

    return statement.watch().asyncMap(_recordsFromRows);
  }

  @override
  Stream<List<IncompleteFlightRecord>> watchIncomplete() {
    final statement = _db.select(_db.incompleteFlightsTable)
      ..orderBy([(t) => OrderingTerm.asc(t.id)]);
    return statement.watch().map(
      (rows) =>
          [
            for (final row in rows)
              IncompleteFlightRecord(
                id: row.id,
                flight: decodeIncompleteFlight(row.entry),
              ),
            // In Dart, because the date is inside the stored entry.
          ]..sort((a, b) {
            final (first, second) = (a.flight.date, b.flight.date);
            if (first == second) return a.id.compareTo(b.id);
            if (first == null) return -1;
            if (second == null) return 1;
            return second.compareTo(first);
          }),
    );
  }

  @override
  Future<FlightRecord?> findDraft(String flightId) async {
    final row =
        await (_db.select(_db.flightsTable)
              ..where((t) => t.id.equals(flightId) & t.committedAt.isNull()))
            .getSingleOrNull();
    if (row == null) {
      return null;
    }
    return _recordFromRow(row);
  }

  ProjectedFlight _projected(FlightRecord record, Projection projection) =>
      ProjectedFlight(
        record: record,
        projection: projection.project(record.flight, record.aircraft),
      );

  @override
  Future<FlightHistory?> revisionHistory(String flightId) async {
    final row = await (_db.select(
      _db.flightsTable,
    )..where((t) => t.id.equals(flightId))).getSingleOrNull();
    if (row == null || row.committedAt == null) {
      return null;
    }

    final aircraft = await _aircraft.find(row.aircraftId);
    if (aircraft == null) {
      throw StateError(
        'Flight ${row.id} references aircraft ${row.aircraftId}, which no '
        'longer exists',
      );
    }

    final currentLegs = await (_db.select(
      _db.flightRouteLegsTable,
    )..where((t) => t.flightId.equals(flightId))).get();
    currentLegs.sort((a, b) => a.sequence.compareTo(b.sequence));
    final currentRoute = [for (final leg in currentLegs) leg.identifier];

    final currentApproachRows = await (_db.select(
      _db.flightApproachesTable,
    )..where((t) => t.flightId.equals(flightId))).get();
    final currentApproaches = [
      for (final a in currentApproachRows)
        <String, Object?>{
          'type': a.type,
          'aerodromeIcao': a.aerodromeIcao,
          'runway': a.runway,
          'count': a.count,
          'flownOnInstruments': a.flownOnInstruments,
        },
    ];

    final revisions =
        await (_db.select(_db.flightRevisionsTable)
              ..where((t) => t.flightId.equals(flightId))
              ..orderBy([(t) => OrderingTerm.asc(t.recordedAt)]))
            .get();

    Flight buildFlightAsOf(int asOfEpochMs) {
      final map = reconstructRowAsOf(
        row,
        revisions,
        asOfEpochMs,
        currentRoute: currentRoute,
        currentApproaches: currentApproaches,
      );
      final reconstructedRow = FlightRow.fromJson(map);
      final route = (map['route'] as List).cast<Object?>();
      final approaches = (map['approaches'] as List).cast<Object?>();

      final legs = [
        for (var i = 0; i < route.length; i++)
          FlightRouteLegRow(
            id: '',
            flightId: flightId,
            sequence: i,
            identifier: route[i] as String,
          ),
      ];
      final approachRows = [
        for (final entry in approaches)
          () {
            final a = Map<String, Object?>.from(entry as Map);
            return FlightApproachRow(
              id: '',
              flightId: flightId,
              type: a['type'] as String,
              aerodromeIcao: a['aerodromeIcao'] as String,
              runway: a['runway'] as String,
              count: a['count'] as int,
              // Absent from revisions written before v13.
              flownOnInstruments: a['flownOnInstruments'] as bool?,
            );
          }(),
      ];

      return flightFromRow(
        reconstructedRow,
        legs,
        approachRows,
        aircraftRegistration: aircraft.registration,
      );
    }

    // The state right after commit — undoing every revision, since every
    // real one happens after the commit instant by construction.
    final committedFlight = buildFlightAsOf(row.committedAt!);

    // #83: a flight committed by sealing (as opposed to #58's manual "log
    // this flight now") names the export that sealed it. The FK guarantees
    // the row exists whenever sealedByExportId is set, but this reads for
    // display, not enforcement — a null result just omits the detail rather
    // than throwing.
    ExportRecord? sealedByExport;
    if (row.sealedByExportId != null) {
      final exportRow = await (_db.select(
        _db.exportRecordsTable,
      )..where((t) => t.id.equals(row.sealedByExportId!))).getSingleOrNull();
      if (exportRow != null) {
        sealedByExport = ExportRecord(
          id: exportRow.id,
          format: exportRow.format,
          from: CalendarDate.parse(exportRow.rangeFrom),
          to: CalendarDate.parse(exportRow.rangeTo),
          exportedAt: _fromEpochMs(exportRow.exportedAt),
        );
      }
    }

    final entries = <FlightRevisionEntry>[
      FlightRevisionEntry(
        kind: FlightRevisionKind.commit,
        recordedAt: _fromEpochMs(row.committedAt!),
        after: committedFlight,
        sealedByExport: sealedByExport,
      ),
    ];

    for (final revision in revisions) {
      final after = buildFlightAsOf(revision.recordedAt);
      final before = buildFlightAsOf(revision.recordedAt - 1);
      entries.add(
        FlightRevisionEntry(
          kind: FlightRevisionKind.values.byName(revision.kind),
          recordedAt: _fromEpochMs(revision.recordedAt),
          after: after,
          before: before,
          reason: revision.reason,
        ),
      );
    }

    return FlightHistory(
      isTombstoned: row.tombstonedAt != null,
      entries: entries.reversed.toList(),
    );
  }

  Future<FlightRecord> _recordFromRow(FlightRow row) async =>
      (await _recordsFromRows([row])).single;

  /// What each flight was last built from, by id. A query re-emits every flight
  /// when one changes, so without this one save would rebuild and re-project a
  /// whole career.
  final _built =
      <
        String,
        ({
          FlightRow row,
          List<FlightRouteLegRow> legs,
          List<FlightApproachRow> approaches,
          FlightRecord record,
        })
      >{};
  Map<String, Aircraft> _knownAircraft = const {};

  /// The flights [rows] describe, in the same order. The legs, approaches and
  /// aircraft are read for all of them together: one query per flight took
  /// seconds on a career's logbook (#89).
  Future<List<FlightRecord>> _recordsFromRows(List<FlightRow> rows) async {
    if (rows.isEmpty) return const [];
    final legs = <String, List<FlightRouteLegRow>>{};
    final approaches = <String, List<FlightApproachRow>>{};
    for (var start = 0; start < rows.length; start += _idsPerQuery) {
      final ids = [
        for (final row in rows.skip(start).take(_idsPerQuery)) row.id,
      ];
      final legRows =
          await (_db.select(_db.flightRouteLegsTable)
                ..where((t) => t.flightId.isIn(ids))
                ..orderBy([(t) => OrderingTerm.asc(t.rowId)]))
              .get();
      for (final leg in legRows) {
        (legs[leg.flightId] ??= []).add(leg);
      }
      final approachRows =
          await (_db.select(_db.flightApproachesTable)
                ..where((t) => t.flightId.isIn(ids))
                ..orderBy([(t) => OrderingTerm.asc(t.rowId)]))
              .get();
      for (final approach in approachRows) {
        (approaches[approach.flightId] ??= []).add(approach);
      }
    }
    final known = _knownAircraft;
    final aircraft = _knownAircraft = {
      for (final MapEntry(key: id, :value)
          in (await _aircraft.findAll()).entries)
        id: known[id] == value ? known[id]! : value,
    };

    return [
      for (final row in rows)
        _record(
          row,
          legs[row.id] ?? const [],
          approaches[row.id] ?? const [],
          aircraft[row.aircraftId],
        ),
    ];
  }

  FlightRecord _record(
    FlightRow row,
    List<FlightRouteLegRow> legs,
    List<FlightApproachRow> approaches,
    Aircraft? aircraft,
  ) {
    if (aircraft == null) {
      throw StateError(
        'Flight ${row.id} references aircraft ${row.aircraftId}, which no '
        'longer exists',
      );
    }
    final built = _built[row.id];
    if (built != null &&
        identical(built.record.aircraft, aircraft) &&
        built.row == row &&
        listEquals(built.legs, legs) &&
        listEquals(built.approaches, approaches)) {
      return built.record;
    }
    final record = FlightRecord(
      id: row.id,
      flight: flightFromRow(
        row,
        legs,
        approaches,
        aircraftRegistration: aircraft.registration,
      ),
      aircraft: aircraft,
    );
    _built[row.id] = (
      row: row,
      legs: legs,
      approaches: approaches,
      record: record,
    );
    return record;
  }
}

/// SQLite allows a limited number of variables in one query.
const _idsPerQuery = 900;
