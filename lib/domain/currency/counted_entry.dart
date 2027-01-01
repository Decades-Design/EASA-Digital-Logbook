import '../model/aircraft.dart';
import '../model/calendar_date.dart';
import '../model/countersignature.dart';
import '../model/flight.dart';
import '../model/flight_duration.dart';
import '../model/instructor_presence.dart';
import '../model/simulator_session.dart';
import '../model/special_operations.dart';
import '../repository/flight_read_repository.dart';
import '../repository/simulator_session_repository.dart';

/// What a currency requirement can read from one flight or simulator session.
///
/// A session is not a flight and is never turned into one: this holds only
/// what can count towards recency, so simulator time still has no way into a
/// flight total. The names are [Flight]'s own.
class CountedEntry {
  /// [surface] narrows a flight in an amphibian to what it did on land or on
  /// water, see [onSurface].
  CountedEntry.flight(FlightRecord record, {OperatingSurface? surface})
    : id = record.id,
      session = null,
      _record = record,
      date = CalendarDate.fromUtcInstant(record.flight.offBlocks),
      aircraft = surface == null
          ? record.aircraft
          : record.aircraft.copyWith(operatingSurface: surface),
      takeoffsElsewhere = _elsewhere(
        surface,
        record.flight.takeoffs,
        record.flight.special.waterTakeoffs,
      ),
      landingsElsewhere = _elsewhere(
        surface,
        record.flight.landings,
        record.flight.special.waterLandings,
      ),
      special = record.flight.special,
      blockTime = FlightDuration(
        record.flight.onBlocks.minutesSince(record.flight.offBlocks),
      ),
      takeoffs = record.flight.takeoffs,
      landings = record.flight.landings,
      landingTypesRecorded = record.flight.landingTypesRecorded,
      nightCurrencyTakeoffs = record.flight.nightCurrencyTakeoffs,
      nightCurrencyLandings = record.flight.nightCurrencyLandings,
      approaches = record.flight.approaches,
      holdingProceduresCount = record.flight.holdingProceduresCount,
      trackingPerformed = record.flight.trackingPerformed,
      hasInstrumentTime =
          record.flight.actualInstrumentTime > FlightDuration.zero ||
          record.flight.simulatedInstrumentTime > FlightDuration.zero,
      routeSectors = record.flight.routeSectors,
      ifrFlightPlanFiled = record.flight.ifrFlightPlanFiled,
      ifrTime = record.flight.ifrTime,
      alternativeComplianceEvents = record.flight.alternativeComplianceEvents,
      assessmentResult = record.flight.assessmentResult,
      // A type that needs two pilots has no single-pilot flights, whatever an
      // import left out.
      multiPilotOperation =
          record.flight.capacity.multiPilotOperation ||
          record.aircraft.requiresMultiCrew,
      commandAuthority = record.flight.capacity.commandAuthority,
      instructorCapacity = record.flight.capacity.instructor?.capacity,
      instructionGiven =
          record.flight.capacity.instructor?.influencedFlight ?? false,
      countersignature = record.flight.capacity.countersignature;

  CountedEntry.session(SimulatorSessionRecord record)
    : id = record.id,
      session = record.session,
      _record = null,
      takeoffsElsewhere = 0,
      landingsElsewhere = 0,
      special = const SpecialOperations(),
      date = record.session.date,
      aircraft = record.session.device.represents.toAircraft(),
      blockTime = FlightDuration.zero,
      takeoffs = record.session.takeoffs,
      landings = record.session.landings,
      landingTypesRecorded = true,
      nightCurrencyTakeoffs = record.session.nightCurrencyTakeoffs,
      nightCurrencyLandings = record.session.nightCurrencyLandings,
      approaches = record.session.approaches,
      holdingProceduresCount = record.session.holdingProceduresCount,
      trackingPerformed = record.session.trackingPerformed,
      hasInstrumentTime = record.session.instrumentTime == null
          ? null
          : record.session.instrumentTime! > FlightDuration.zero,
      routeSectors = record.session.routeSectors,
      // `FCL.010` defines IFR time for an aircraft in flight.
      ifrFlightPlanFiled = false,
      ifrTime = null,
      alternativeComplianceEvents = record.session.alternativeComplianceEvents,
      assessmentResult = record.session.assessmentResult,
      multiPilotOperation =
          record.session.multiPilotOperation ||
          record.session.device.represents.requiresMultiCrew,
      // Nobody commands a simulator, so a session never counts as PIC.
      commandAuthority = false,
      instructorCapacity = record.session.supervisor?.capacity,
      instructionGiven = record.session.supervisor != null,
      countersignature = record.session.countersignature;

  final String id;
  final FlightRecord? _record;

  /// Null for a flight.
  final SimulatorSession? session;
  final CalendarDate date;

  /// The aircraft flown, or the one the device represents.
  final Aircraft aircraft;

  /// Zero for a session, which has none.
  final FlightDuration blockTime;
  final CircuitCounts takeoffs;
  final CircuitCounts landings;
  final bool landingTypesRecorded;

  /// How many of [takeoffs] and [landings] were on the other surface than the
  /// one [onSurface] narrowed this to. Which of them were at night or to a full
  /// stop is not recorded, so a narrower count takes the most that could be.
  final int takeoffsElsewhere;
  final int landingsElsewhere;
  final SpecialOperations special;
  final int? nightCurrencyTakeoffs;
  final int? nightCurrencyLandings;
  final List<Approach> approaches;
  final int holdingProceduresCount;
  final bool trackingPerformed;

  /// Null when a session does not say.
  final bool? hasInstrumentTime;

  /// Null when nobody said.
  final int? routeSectors;
  final bool ifrFlightPlanFiled;
  final FlightDuration? ifrTime;

  /// Under IFR or by reference to instruments for any part of it.
  bool get hasInstrumentFlying =>
      ifrFlightPlanFiled ||
      (ifrTime ?? FlightDuration.zero) > FlightDuration.zero ||
      (hasInstrumentTime ?? false);
  final Set<AlternativeComplianceEvent> alternativeComplianceEvents;
  final AssessmentResult? assessmentResult;
  final bool multiPilotOperation;
  final bool commandAuthority;
  final InstructorCapacity? instructorCapacity;
  final bool instructionGiven;
  final Countersignature? countersignature;

  /// Whether land and water are both possible, so that one flight can count
  /// towards either of two classes. A type rating covers both, and a simulator
  /// has no surface.
  bool get isAmphibianFlight =>
      _record != null &&
      aircraft.operatingSurface == OperatingSurface.amphibian &&
      aircraft.typeRatingDesignator == null;

  int get _movements => _total(takeoffs) + _total(landings);

  /// Whether this used [surface]. Null when nobody said. A flight on which this
  /// pilot neither took off nor landed used neither, and is left to count for
  /// both.
  bool? usedSurface(OperatingSurface surface) {
    if (_movements == 0) return true;
    final (takeoffs, landings) = (special.waterTakeoffs, special.waterLandings);
    if (takeoffs == null || landings == null) return null;
    final onWater = takeoffs + landings;
    return surface == OperatingSurface.sea ? onWater > 0 : onWater < _movements;
  }

  /// This flight as one in an aircraft for [surface] alone.
  CountedEntry onSurface(OperatingSurface surface) =>
      CountedEntry.flight(_record!, surface: surface);

  static int _elsewhere(
    OperatingSurface? surface,
    CircuitCounts counts,
    int? onWater,
  ) => switch (surface) {
    null || OperatingSurface.amphibian => 0,
    OperatingSurface.land => onWater ?? 0,
    OperatingSurface.sea => _total(counts) - (onWater ?? 0),
  };

  static int _total(CircuitCounts counts) =>
      counts.dayFullStop +
      counts.dayTouchAndGo +
      counts.nightFullStop +
      counts.nightTouchAndGo;
}
