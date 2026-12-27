import 'package:freezed_annotation/freezed_annotation.dart';

import 'calendar_date.dart';
import 'flight.dart';
import 'flight_duration.dart';
import 'pilot_capacity.dart';
import 'utc_instant.dart';

part 'incomplete_flight.freezed.dart';

/// A fact a [Flight] cannot exist without.
enum RequiredFact { aircraft, date, route, offBlocks, onBlocks, crew }

/// An imported entry that lacks one or more facts every [Flight] must have —
/// typically block times, when the source only recorded take-off and landing.
///
/// Deliberately a separate type rather than a [Flight] with nullable times.
/// Everything that adds flights up (totals, currency, the printed logbook)
/// takes a [Flight], so an incomplete entry cannot reach any of them, and no
/// placeholder time ever has to be invented to store one. It becomes a real
/// draft [Flight] once the pilot supplies what is missing.
@freezed
abstract class IncompleteFlight with _$IncompleteFlight {
  const IncompleteFlight._();

  const factory IncompleteFlight({
    /// Empty when the source named no aircraft.
    required String aircraftRegistration,
    required List<String> route,

    /// UTC date the source filed this under.
    CalendarDate? date,
    UtcInstant? offBlocks,
    UtcInstant? onBlocks,
    UtcInstant? takeoff,
    UtcInstant? landing,

    /// Null when the source gives no indication of the pilot's role. Never
    /// defaulted: command authority cannot be recovered later (rule 2).
    PilotCapacity? capacity,
    String? otherPilotName,
    @Default(CircuitCounts()) CircuitCounts takeoffs,
    @Default(CircuitCounts()) CircuitCounts landings,

    /// As [Flight.landingTypesRecorded].
    @Default(false) bool landingTypesRecorded,
    @Default(FlightDuration.zero) FlightDuration actualInstrumentTime,
    @Default(FlightDuration.zero) FlightDuration simulatedInstrumentTime,
    @Default(<Approach>[]) List<Approach> approaches,
    @Default(0) int holdingProceduresCount,
    @Default(false) bool trackingPerformed,
    @Default('') String remarks,

    /// What the source did say about the gaps, in words — a total duration, a
    /// time that was rejected and why. Shown to help the pilot fill them in,
    /// never read as data.
    @Default(<String>[]) List<String> notes,
  }) = _IncompleteFlight;

  /// What still has to be supplied, in the order the entry form asks for it.
  /// [aircraftKnown] is whether [aircraftRegistration] names a stored
  /// aircraft, which this type cannot tell on its own.
  List<RequiredFact> missing({required bool aircraftKnown}) => [
    if (!aircraftKnown) RequiredFact.aircraft,
    if (date == null) RequiredFact.date,
    if (route.length < 2) RequiredFact.route,
    if (offBlocks == null) RequiredFact.offBlocks,
    if (onBlocks == null) RequiredFact.onBlocks,
    if (capacity == null) RequiredFact.crew,
  ];
}
