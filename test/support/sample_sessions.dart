import 'package:easa_digital_log/domain/model/aircraft.dart';
import 'package:easa_digital_log/domain/model/calendar_date.dart';
import 'package:easa_digital_log/domain/model/countersignature.dart';
import 'package:easa_digital_log/domain/model/flight.dart';
import 'package:easa_digital_log/domain/model/flight_duration.dart';
import 'package:easa_digital_log/domain/model/fstd.dart';
import 'package:easa_digital_log/domain/model/instructor_presence.dart';
import 'package:easa_digital_log/domain/model/simulator_session.dart';
import 'package:easa_digital_log/domain/model/utc_instant.dart';

/// A generic trainer, qualified by one authority only.
const genericTrainer = Fstd(
  name: 'ALSIM AL250',
  represents: RepresentedAircraft(
    category: AircraftCategory.aeroplane,
    engineType: EngineType.piston,
    engineCount: 1,
    operatingSurface: OperatingSurface.land,
    requiresMultiCrew: false,
  ),
  qualifications: {
    'eu.easa.part-fcl': FstdQualification(
      level: FstdQualificationLevel.flightNavigationProceduresTrainerLevel2,
      identifier: 'IT-123',
    ),
  },
);

/// Nothing filled in beyond what a session must have.
const plainSession = SimulatorSession(
  date: CalendarDate(2026, 3, 14),
  device: genericTrainer,
  totalTime: FlightDuration(90),
  role: SessionRole.pilot,
  multiPilotOperation: false,
);

/// Every field filled in, on a device two authorities have qualified.
final fullSession = SimulatorSession(
  date: const CalendarDate(2026, 5, 2),
  device: const Fstd(
    name: 'CAE 7000XR',
    operator: 'Sim Centre',
    location: 'Milan',
    represents: RepresentedAircraft(
      category: AircraftCategory.aeroplane,
      engineType: EngineType.turbofan,
      engineCount: 2,
      operatingSurface: OperatingSurface.land,
      requiresMultiCrew: true,
      name: 'Airbus A320',
      icaoTypeDesignator: 'A320',
      typeRatingDesignator: 'A320',
    ),
    qualifications: {
      'eu.easa.part-fcl': FstdQualification(
        level: FstdQualificationLevel.fullFlightSimulatorLevelD,
        identifier: 'IT-1A',
        capabilitySignature: 'SSSSSSS',
      ),
      'us.faa.part61': FstdQualification(
        level: FstdQualificationLevel.fullFlightSimulatorLevelC,
        identifier: '999',
        approvedForLandings: true,
      ),
    },
  ),
  totalTime: const FlightDuration(240),
  instrumentTime: const FlightDuration(200),
  role: SessionRole.pilot,
  multiPilotOperation: true,
  soleManipulator: true,
  takeoffs: const CircuitCounts(dayFullStop: 2, nightFullStop: 1),
  landings: const CircuitCounts(
    dayFullStop: 1,
    dayTouchAndGo: 2,
    nightFullStop: 3,
    nightTouchAndGo: 4,
  ),
  nightCurrencyTakeoffs: 1,
  nightCurrencyLandings: 3,
  approaches: const [
    Approach(
      type: ApproachType.ils,
      aerodromeIcao: 'LIMC',
      runway: '35L',
      count: 2,
      flownOnInstruments: true,
    ),
  ],
  holdingProceduresCount: 1,
  trackingPerformed: true,
  routeSectors: 1,
  approvedCourse: true,
  supervisor: const SessionSupervisor(
    capacity: InstructorCapacity.flightExaminer,
    name: 'E. Xaminer',
    credentialNumber: 'IT.FCL.9',
    credentialExpiry: CalendarDate(2027, 1, 31),
  ),
  otherPilotName: 'O. Ther',
  alternativeComplianceEvents: const {
    AlternativeComplianceEvent.easaClassRatingProficiencyCheck,
    AlternativeComplianceEvent.easaInstrumentProficiencyCheck,
  },
  assessmentResult: AssessmentResult.passed,
  assessedRating: 'A320/IR',
  countersignature: Countersignature(
    status: CountersignatureStatus.signed,
    signatoryName: 'E. Xaminer',
    signatoryCredentialNumber: 'IT.FCL.9',
    signatoryCredentialExpiry: const CalendarDate(2027, 1, 31),
    signedAt: UtcInstant.utc(2026, 5, 2, 18),
  ),
  remarks: 'Engine failures after take-off',
);
