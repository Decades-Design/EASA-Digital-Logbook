import '../model/aircraft.dart';
import '../model/calendar_date.dart';
import '../model/countersignature.dart';
import '../model/flight.dart';
import '../model/flight_duration.dart';
import '../model/instructor_presence.dart';
import '../model/simulator_session.dart';
import '../repository/flight_read_repository.dart';
import '../repository/simulator_session_repository.dart';

/// What a currency requirement can read from one flight or simulator session.
///
/// A session is not a flight and is never turned into one: this holds only
/// what can count towards recency, so simulator time still has no way into a
/// flight total. The names are [Flight]'s own.
class CountedEntry {
  CountedEntry.flight(FlightRecord record)
    : id = record.id,
      session = null,
      date = CalendarDate.fromUtcInstant(record.flight.offBlocks),
      aircraft = record.aircraft,
      blockTime = FlightDuration(
        record.flight.onBlocks.difference(record.flight.offBlocks).inMinutes,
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
      commandAuthority = record.flight.capacity.commandAuthority,
      instructorCapacity = record.flight.capacity.instructor?.capacity,
      instructionGiven =
          record.flight.capacity.instructor?.influencedFlight ?? false,
      countersignature = record.flight.capacity.countersignature;

  CountedEntry.session(SimulatorSessionRecord record)
    : id = record.id,
      session = record.session,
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
      // Nobody commands a simulator, so a session never counts as PIC.
      commandAuthority = false,
      instructorCapacity = record.session.supervisor?.capacity,
      instructionGiven = record.session.supervisor != null,
      countersignature = record.session.countersignature;

  final String id;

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
  final bool commandAuthority;
  final InstructorCapacity? instructorCapacity;
  final bool instructionGiven;
  final Countersignature? countersignature;
}
