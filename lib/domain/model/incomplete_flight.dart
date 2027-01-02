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

    /// As [Flight.overflownPoints].
    @Default(<String>[]) List<String> overflownPoints,

    /// UTC date the source filed this under.
    CalendarDate? date,
    UtcInstant? offBlocks,
    UtcInstant? onBlocks,
    UtcInstant? takeoff,
    UtcInstant? landing,

    /// As [Flight.prePlannedNavigation]. Null when the source does not say.
    bool? prePlannedNavigation,

    /// Null when the source gives no indication of the pilot's role. Never
    /// defaulted: command authority cannot be recovered later (rule 2).
    PilotCapacity? capacity,
    String? otherPilotName,
    @Default(CircuitCounts()) CircuitCounts takeoffs,
    @Default(CircuitCounts()) CircuitCounts landings,

    /// As [Flight.landingTypesRecorded].
    @Default(false) bool landingTypesRecorded,

    /// As [Flight.ifrFlightPlanFiled] and [Flight.ifrTime].
    @Default(false) bool ifrFlightPlanFiled,
    FlightDuration? ifrTime,

    /// As [Flight.recordedNight], as the source gave it. Null when it gave none,
    /// or zero: that says as little as an empty column does.
    FlightDuration? recordedNight,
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

  /// This entry with its take-off and landing times moved to the block times,
  /// or null where that does not apply. For a pilot who logged block times
  /// under the wrong heading: only the pilot knows that, so nothing may call
  /// this without being asked to. The air times are cleared, since what was
  /// recorded there was never air time.
  IncompleteFlight? get wheelTimesAsBlockTimes {
    final (off, on) = (takeoff, landing);
    if (offBlocks != null || onBlocks != null || off == null || on == null) {
      return null;
    }
    return on > off
        ? copyWith(offBlocks: off, onBlocks: on, takeoff: null, landing: null)
        : null;
  }

  /// The flight's total as its source gave it, which survives only as one of
  /// [notes]. Never a time to store; it is a check on
  /// [wheelTimesAsBlockTimes].
  FlightDuration? get sourceTotal {
    for (final note in notes) {
      final match = _totalNote.firstMatch(note);
      if (match?[1] case final total?) {
        return total.contains(':')
            ? FlightDuration.parseHoursMinutes(total)
            : FlightDuration.parseDecimalHours(total);
      }
    }
    return null;
  }

  /// Whether the wheel times span clearly less or more than [sourceTotal], in
  /// which case they probably are air time after all.
  bool get wheelTimesDisagreeWithTotal {
    final (off, on, total) = (takeoff, landing, sourceTotal);
    if (off == null || on == null || total == null) return false;
    return (on.minutesSince(off) - total.inMinutes).abs() > _rounding;
  }

  /// Whether [recordedNight] is clearly longer than the block times allow, and
  /// so a mistake that [toFlight] leaves out.
  bool get nightLongerThanFlight {
    final (off, on, night) = (offBlocks, onBlocks, recordedNight);
    if (off == null || on == null || night == null) return false;
    return night.inMinutes > on.minutesSince(off) + _rounding;
  }

  FlightDuration? _nightWithin(FlightDuration block) {
    final night = recordedNight;
    if (night == null || nightLongerThanFlight) return null;
    return night > block ? block : night;
  }

  /// The [Flight] this describes, or null while a fact is [missing] other than
  /// the aircraft. What an import never says stays at "no", as it does for a
  /// flight imported complete.
  Flight? toFlight() {
    final (off, on, capacity) = (offBlocks, onBlocks, this.capacity);
    if (missing(aircraftKnown: true).isNotEmpty ||
        off == null ||
        on == null ||
        capacity == null) {
      return null;
    }
    return Flight(
      aircraftRegistration: aircraftRegistration,
      route: route,
      overflownPoints: overflownPoints,
      prePlannedNavigation: prePlannedNavigation ?? false,
      offBlocks: off,
      onBlocks: on,
      takeoff: takeoff,
      landing: landing,
      capacity: capacity,
      otherPilotName: otherPilotName,
      carryingPassengers: false,
      takeoffs: takeoffs,
      landings: landings,
      landingTypesRecorded: landingTypesRecorded,
      ifrFlightPlanFiled: ifrFlightPlanFiled,
      ifrTime: ifrTime,
      recordedNight: _nightWithin(FlightDuration(on.minutesSince(off))),
      actualInstrumentTime: actualInstrumentTime,
      simulatedInstrumentTime: simulatedInstrumentTime,
      approaches: approaches,
      holdingProceduresCount: holdingProceduresCount,
      trackingPerformed: trackingPerformed,
      remarks: remarks,
    );
  }
}

/// The minutes that rounding to a tenth of an hour can hide.
const _rounding = 3;

final _totalNote = RegExp(r'^Total duration in .+: (\d+(?:\.\d+|:\d\d)?) h\.$');
