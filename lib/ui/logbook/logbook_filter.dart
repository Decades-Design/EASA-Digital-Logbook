import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/model/calendar_date.dart';
import '../../domain/model/flight.dart';
import '../../domain/model/flight_logbook_date.dart';
import '../../domain/model/incomplete_flight.dart';
import '../../domain/model/pilot_capacity.dart';
import '../../domain/model/simulator_session.dart';
import '../../domain/model/utc_instant.dart';
import '../../domain/repository/flight_read_repository.dart';

/// Which part of the logbook the list shows. Kept apart from [LogbookFilter]:
/// it picks what the search and filters look through, so clearing those leaves
/// it alone.
enum LogbookScope {
  all('All'),

  /// Every complete flight, exported or not.
  accepted('Accepted'),

  /// Entries that still need information ([IncompleteFlight]). Not the
  /// repository's "draft", a complete flight that is not exported yet
  /// (CLAUDE.md rule 4): on screen that is an accepted one, tagged as not
  /// exported.
  drafts('Drafts'),

  /// Simulator sessions only. Offered once there is one.
  simulator('Simulator');

  const LogbookScope(this.label);

  final String label;

  bool get includesAccepted => this == all || this == accepted;
  bool get includesDrafts => this == all || this == drafts;
  bool get includesSessions => includesAccepted || this == simulator;
}

/// The Logbook screen's combined filter state (#64): every structured
/// dimension the acceptance criteria list (date range, aircraft, aerodrome,
/// capacity, day/night, IFR) plus one free-text field matched against
/// registration, remarks and crew names.
class LogbookFilter {
  const LogbookFilter({
    this.from,
    this.to,
    this.aircraftId,
    this.aircraftLabel,
    this.aerodromeIdentifier,
    this.capacity,
    this.ifrFlightPlanFiled,
    this.hasNightFlying,
    this.searchText = '',
  });

  final CalendarDate? from;
  final CalendarDate? to;
  final String? aircraftId;

  /// Display label for the picked aircraft (its registration) — carried
  /// alongside [aircraftId] purely so the active-filter chip has something
  /// readable to show without a second repository lookup.
  final String? aircraftLabel;
  final String? aerodromeIdentifier;
  final CapacityFilter? capacity;
  final bool? ifrFlightPlanFiled;
  final bool? hasNightFlying;
  final String searchText;

  bool get isEmpty =>
      from == null &&
      to == null &&
      aircraftId == null &&
      aerodromeIdentifier == null &&
      capacity == null &&
      ifrFlightPlanFiled == null &&
      hasNightFlying == null &&
      searchText.trim().isEmpty;

  /// The subset of this filter [FlightReadRepository.watchFlights] can
  /// apply at the SQL layer, narrowing committed flights before they ever
  /// reach Dart — purely a performance narrowing. [matches] remains the
  /// single source of truth for correctness (see its own dartdoc), applied
  /// on top of this regardless of what already ran in SQL.
  FlightQuery toFlightQuery() => FlightQuery(
    from: from,
    to: to,
    aircraftId: aircraftId,
    aerodromeIdentifier: aerodromeIdentifier,
    capacity: capacity,
  );

  LogbookFilter copyWith({
    CalendarDate? from,
    bool clearFrom = false,
    CalendarDate? to,
    bool clearTo = false,
    String? aircraftId,
    String? aircraftLabel,
    bool clearAircraft = false,
    String? aerodromeIdentifier,
    bool clearAerodrome = false,
    CapacityFilter? capacity,
    bool clearCapacity = false,
    bool? ifrFlightPlanFiled,
    bool clearIfr = false,
    bool? hasNightFlying,
    bool clearNight = false,
    String? searchText,
  }) {
    return LogbookFilter(
      from: clearFrom ? null : (from ?? this.from),
      to: clearTo ? null : (to ?? this.to),
      aircraftId: clearAircraft ? null : (aircraftId ?? this.aircraftId),
      aircraftLabel: clearAircraft
          ? null
          : (aircraftLabel ?? this.aircraftLabel),
      aerodromeIdentifier: clearAerodrome
          ? null
          : (aerodromeIdentifier ?? this.aerodromeIdentifier),
      capacity: clearCapacity ? null : (capacity ?? this.capacity),
      ifrFlightPlanFiled: clearIfr
          ? null
          : (ifrFlightPlanFiled ?? this.ifrFlightPlanFiled),
      hasNightFlying: clearNight
          ? null
          : (hasNightFlying ?? this.hasNightFlying),
      searchText: searchText ?? this.searchText,
    );
  }

  /// The single source of truth for whether [record] satisfies this
  /// filter — checked in Dart against every flight, draft and committed
  /// alike, regardless of what [toFlightQuery] already narrowed at the SQL
  /// layer for committed ones (drafts never go through SQL filtering at
  /// all — `FlightReadRepository.watchDrafts` takes no query). Re-checking
  /// a SQL-narrowed field here is a cheap no-op match, not a bug risk: it
  /// means there is exactly one place structured-filter correctness lives,
  /// not two definitions that could quietly drift apart.
  bool matches(FlightRecord record) {
    final flight = record.flight;
    return _matches(
      // `FlightRecord.aircraft` carries no id of its own (the mapper strips
      // it — see `aircraft_mapper.dart`), only the resolved `Aircraft` value,
      // so the Dart-side re-check matches by registration (`aircraftLabel`)
      // rather than by [aircraftId], which only means something to
      // `toFlightQuery`'s SQL-level `aircraft_id` column filter.
      registration: record.aircraft.registration,
      date: flight.logbookDate,
      route: flight.route,
      approaches: flight.approaches,
      flightCapacity: flight.capacity,
      ifrPlanFiled: flight.ifrFlightPlanFiled,
      landings: flight.landings,
      remarks: flight.remarks,
      otherPilotName: flight.otherPilotName,
    );
  }

  /// As [matches], for an imported entry that still lacks required facts. A
  /// fact it does not have never satisfies a filter on that fact, whichever
  /// way the filter is set: unknown is neither yes nor no.
  bool matchesIncomplete(IncompleteFlight flight) => _matches(
    registration: flight.aircraftRegistration,
    date: incompleteFlightDate(flight),
    route: flight.route,
    approaches: flight.approaches,
    flightCapacity: flight.capacity,
    // Not something an incomplete entry records.
    ifrPlanFiled: null,
    landings: flight.landings,
    remarks: flight.remarks,
    otherPilotName: flight.otherPilotName,
  );

  /// As [matches], for a simulator session. It has no registration, capacity,
  /// flight plan or night, so a filter on one of those leaves it out.
  bool matchesSession(SimulatorSession session) {
    if (aircraftLabel != null ||
        capacity != null ||
        ifrFlightPlanFiled != null ||
        hasNightFlying != null) {
      return false;
    }
    final date = session.date;
    if ((from != null && date < from!) || (to != null && date > to!)) {
      return false;
    }
    final aerodromes = [
      for (final approach in session.approaches)
        approach.aerodromeIcao.toUpperCase(),
    ];
    if (aerodromeIdentifier != null &&
        !aerodromes.contains(aerodromeIdentifier!.toUpperCase())) {
      return false;
    }
    final device = session.device;
    final haystack = [
      'simulator',
      device.name,
      device.operator,
      device.location,
      device.represents.name,
      device.represents.icaoTypeDesignator,
      device.represents.typeRatingDesignator,
      for (final held in device.qualifications.values) held.identifier,
      session.supervisor?.name,
      session.otherPilotName,
      session.remarks,
      ...aerodromes,
    ].whereType<String>().join(' ').toLowerCase();
    return haystack.contains(searchText.trim().toLowerCase());
  }

  bool _matches({
    required String registration,
    required CalendarDate? date,
    required List<String> route,
    required List<Approach> approaches,
    required PilotCapacity? flightCapacity,
    required bool? ifrPlanFiled,
    required CircuitCounts landings,
    required String remarks,
    required String? otherPilotName,
  }) {
    if (from != null || to != null) {
      if (date == null) return false;
      if (from != null && date < from!) return false;
      if (to != null && date > to!) return false;
    }

    if (aircraftLabel != null && registration != aircraftLabel) return false;

    if (aerodromeIdentifier != null) {
      final identifier = aerodromeIdentifier!.toUpperCase();
      final touchesRoute = route.any((leg) => leg.toUpperCase() == identifier);
      final touchesApproach = approaches.any(
        (a) => a.aerodromeIcao.toUpperCase() == identifier,
      );
      if (!touchesRoute && !touchesApproach) return false;
    }

    final capacityFilter = capacity;
    if (capacityFilter != null) {
      final c = flightCapacity;
      bool allows(bool? wanted, bool? actual) =>
          wanted == null || wanted == actual;
      if (!allows(capacityFilter.commandAuthority, c?.commandAuthority) ||
          !allows(capacityFilter.soleManipulator, c?.soleManipulator) ||
          !allows(capacityFilter.soleOccupant, c?.soleOccupant) ||
          !allows(capacityFilter.multiPilotOperation, c?.multiPilotOperation) ||
          !allows(capacityFilter.actingAsInstructor, c?.actingAsInstructor) ||
          !allows(capacityFilter.actingAsExaminer, c?.actingAsExaminer) ||
          !allows(capacityFilter.picusClaimed, c?.picusClaimed)) {
        return false;
      }
    }

    if (ifrFlightPlanFiled != null && ifrPlanFiled != ifrFlightPlanFiled) {
      return false;
    }

    if (hasNightFlying != null) {
      // Same raw-fact definition `logbook_view_model.dart`'s
      // `FlightRowBadge.night` already uses — a landing recorded as
      // night, not a derived "night time" figure (CLAUDE.md rule 5).
      final nightCircuits = landings.nightFullStop + landings.nightTouchAndGo;
      if ((nightCircuits > 0) != hasNightFlying) return false;
    }

    final query = searchText.trim().toLowerCase();
    if (query.isNotEmpty) {
      final haystack = [
        registration,
        remarks,
        otherPilotName,
        flightCapacity?.instructor?.name,
        flightCapacity?.endorsingInstructorName,
        flightCapacity?.countersignature?.signatoryName,
        ...route,
        for (final approach in approaches) approach.aerodromeIcao,
      ].whereType<String>().join(' ').toLowerCase();
      if (!haystack.contains(query)) return false;
    }

    return true;
  }
}

/// The day an incomplete entry belongs under: the one its source filed it
/// under, or else the day of any time it does have. Null when it has neither.
CalendarDate? incompleteFlightDate(IncompleteFlight flight) {
  final known = incompleteFlightInstant(flight);
  return flight.date ??
      (known == null ? null : CalendarDate.fromUtcInstant(known));
}

/// The earliest time an incomplete entry has, to place it within its day.
UtcInstant? incompleteFlightInstant(IncompleteFlight flight) =>
    flight.offBlocks ?? flight.takeoff ?? flight.landing ?? flight.onBlocks;

/// The filter the Logbook has on. Shared so that an export can start from the
/// same dates (#64).
final logbookFilterProvider =
    NotifierProvider<LogbookFilterNotifier, LogbookFilter>(
      LogbookFilterNotifier.new,
    );

class LogbookFilterNotifier extends Notifier<LogbookFilter> {
  @override
  LogbookFilter build() => const LogbookFilter();

  void set(LogbookFilter filter) => state = filter;
}
