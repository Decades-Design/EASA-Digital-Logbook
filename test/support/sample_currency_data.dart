import 'package:easa_digital_log/domain/model/aircraft.dart';
import 'package:easa_digital_log/domain/pilot_record/licence.dart';
import 'package:easa_digital_log/domain/model/calendar_date.dart';
import 'package:easa_digital_log/domain/model/flight.dart';
import 'package:easa_digital_log/domain/model/flight_duration.dart';
import 'package:easa_digital_log/domain/model/pilot_capacity.dart';
import 'package:easa_digital_log/domain/model/utc_instant.dart';
import 'package:easa_digital_log/domain/pilot_record/held_rating.dart';
import 'package:easa_digital_log/domain/pilot_record/medical_certificate.dart';
import 'package:easa_digital_log/domain/pilot_record/pilot_profile.dart';
import 'package:easa_digital_log/domain/repository/flight_read_repository.dart';

/// A pilot whose records give a deliberate spread of currency states
/// (satisfied, due soon, expired, in grace). Every date is relative to `today`
/// so the spread holds whenever the tests run.
const samplePilotProfile = PilotProfile(
  dateOfBirth: CalendarDate(1985, 6, 15),
  homeBaseIcao: 'EGKA',
);

/// An EASA licence, primary, and an FAA certificate based on it.
const sampleLicences = [
  Licence(jurisdictionId: 'eu.easa.part-fcl', number: 'DE.FCL.12345'),
  Licence(
    jurisdictionId: 'us.faa.part61',
    basedOnJurisdictionId: 'eu.easa.part-fcl',
  ),
];

const sampleAircraft = Aircraft(
  registration: 'G-ABCD',
  manufacturer: 'Cessna',
  model: '172S',
  icaoTypeDesignator: 'C172',
  category: AircraftCategory.aeroplane,
  engineType: EngineType.piston,
  engineCount: 1,
  operatingSurface: OperatingSurface.land,
  requiresMultiCrew: false,
);

const _picCapacity = PilotCapacity(
  commandAuthority: true,
  soleManipulator: true,
  soleOccupant: true,
  multiPilotOperation: false,
  additionalCrewRequiredByRule: false,
  actingAsInstructor: false,
  actingAsExaminer: false,
  picusClaimed: false,
  picInterventionNotRequired: false,
);

Flight _sampleFlight({
  required CalendarDate date,
  CircuitCounts? landings,
  CircuitCounts? takeoffs,
  List<Approach> approaches = const [],
  int holdingProceduresCount = 0,
  bool trackingPerformed = false,
  Set<AlternativeComplianceEvent> alternativeComplianceEvents = const {},
}) {
  final offBlocks = UtcInstant.utc(date.year, date.month, date.day, 10);
  return Flight(
    aircraftRegistration: sampleAircraft.registration,
    route: const ['EGKA', 'EGKA'],
    prePlannedNavigation: false,
    offBlocks: offBlocks,
    onBlocks: offBlocks.add(const Duration(hours: 1)),
    capacity: _picCapacity,
    carryingPassengers: false,
    takeoffs: takeoffs ?? const CircuitCounts(),
    landings: landings ?? const CircuitCounts(),
    ifrFlightPlanFiled: false,
    actualInstrumentTime: FlightDuration.zero,
    simulatedInstrumentTime: FlightDuration.zero,
    approaches: approaches,
    holdingProceduresCount: holdingProceduresCount,
    trackingPerformed: trackingPerformed,
    alternativeComplianceEvents: alternativeComplianceEvents,
    remarks: '',
  );
}

/// This pilot's flights, deliberately chosen to exercise a spread of
/// currency states rather than an all-green dashboard:
/// - 10 days ago: 12 landings + 4 takeoffs. Both authorities' passenger rules
///   count the two separately and show whichever is tighter, so each reads
///   "4 / 3".
/// - 60 days ago: an EASA class-rating proficiency check with no result
///   recorded, so SEP (land) revalidation under `FCL.740.A(b)(1)(i)` is still
///   open.
/// - ~8 months ago: 6 approaches, a holding procedure and course tracking —
///   inside FAA instrument currency's 12-month grace window but outside its
///   ordinary 6-month one, so the two rows land in different states.
/// - exactly 730 days ago (the earliest date the rule's own 24-month
///   window still counts): an FAA flight review — lands its `expiryFrom`
///   projection inside the hero row's 30-day window, the screen's "DUE
///   SOON" example (see the flight's own comment below for the exact
///   mechanics).
List<FlightRecord> sampleCurrencyFlights(CalendarDate today) => [
  FlightRecord(
    id: 'sample-currency-1',
    flight: _sampleFlight(
      date: today.addDays(-10),
      takeoffs: const CircuitCounts(dayFullStop: 4),
      landings: const CircuitCounts(dayFullStop: 12),
    ),
    aircraft: sampleAircraft,
  ),
  FlightRecord(
    id: 'sample-currency-2',
    flight: _sampleFlight(
      date: today.addDays(-60),
      alternativeComplianceEvents: const {
        AlternativeComplianceEvent.easaClassRatingProficiencyCheck,
      },
    ),
    aircraft: sampleAircraft,
  ),
  FlightRecord(
    id: 'sample-currency-3',
    flight: _sampleFlight(
      date: today.addDays(-240),
      approaches: const [
        Approach(
          type: ApproachType.ils,
          aerodromeIcao: 'EGKA',
          runway: '02',
          count: 6,
        ),
      ],
      holdingProceduresCount: 1,
      trackingPerformed: true,
    ),
    aircraft: sampleAircraft,
  ),
  FlightRecord(
    id: 'sample-currency-4',
    // `RuleWindow.expiryFrom` projects forward from the *occurrence's own*
    // date by the window's month count (24), not from today — a flight
    // review flown exactly 730 days ago (the earliest date that still
    // counts inside the rule's own 24-calendar-month window) keeps this
    // rule current only through the last day of the same calendar month
    // two years on, which lands inside the hero row's 30-day window
    // relative to `today`. This is the screen's "DUE SOON" example, next
    // to instrument currency's "EXPIRED" one.
    flight: _sampleFlight(
      date: today.addDays(-730),
      alternativeComplianceEvents: const {
        AlternativeComplianceEvent.faaFlightReview,
      },
    ).copyWith(assessmentResult: AssessmentResult.passed),
    aircraft: sampleAircraft,
  ),
];

/// The SEP(land) class rating, which expires 25 days from [today].
List<HeldRating> sampleHeldRatings(CalendarDate today) => [
  HeldRating(
    kind: HeldRatingKind.classRating,
    designator: 'SEP(land)',
    jurisdictionId: 'eu.easa.part-fcl',
    issueDate: today.addDays(-700),
    expiryDate: today.addDays(25),
  ),
];

List<MedicalCertificate> sampleMedicalCertificates(CalendarDate today) => [
  MedicalCertificate(
    certificateClass: MedicalCertificateClass.easaClass2,
    jurisdictionId: 'eu.easa.part-fcl',
    issueDate: today.addDays(-300),
  ),
  MedicalCertificate(
    certificateClass: MedicalCertificateClass.faaThirdClass,
    jurisdictionId: 'us.faa.part61',
    issueDate: today.addDays(-200),
  ),
];
