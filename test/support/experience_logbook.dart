import 'dart:io';

import 'package:easa_digital_log/domain/experience/experience_goal.dart';
import 'package:easa_digital_log/domain/experience/experience_goal_yaml.dart';
import 'package:easa_digital_log/domain/experience/experience_progress.dart';
import 'package:easa_digital_log/domain/jurisdiction/jurisdiction_profile.dart';
import 'package:easa_digital_log/domain/jurisdiction/jurisdiction_registry.dart';
import 'package:easa_digital_log/domain/model/aerodrome.dart';
import 'package:easa_digital_log/domain/model/aerodrome_directory.dart';
import 'package:easa_digital_log/domain/model/aircraft.dart';
import 'package:easa_digital_log/domain/model/calendar_date.dart';
import 'package:easa_digital_log/domain/model/countersignature.dart';
import 'package:easa_digital_log/domain/model/flight.dart';
import 'package:easa_digital_log/domain/model/flight_duration.dart';
import 'package:easa_digital_log/domain/model/flight_logbook_date.dart';
import 'package:easa_digital_log/domain/model/flight_times.dart';
import 'package:easa_digital_log/domain/model/fstd.dart';
import 'package:easa_digital_log/domain/model/geo_coordinate.dart';
import 'package:easa_digital_log/domain/model/instructor_presence.dart';
import 'package:easa_digital_log/domain/model/pilot_capacity.dart';
import 'package:easa_digital_log/domain/model/simulator_session.dart';
import 'package:easa_digital_log/domain/model/special_operations.dart';
import 'package:easa_digital_log/domain/model/utc_instant.dart';
import 'package:easa_digital_log/domain/pilot_record/licence.dart';
import 'package:easa_digital_log/domain/primitives/default_primitives.dart';
import 'package:easa_digital_log/domain/projection/jurisdiction_projection.dart';
import 'package:easa_digital_log/domain/repository/flight_read_repository.dart';
import 'package:easa_digital_log/domain/totals/flight_shares.dart';
import 'package:easa_digital_log/domain/totals/starting_totals.dart';

const easa = 'eu.easa.part-fcl';
const faa = 'us.faa.part61';

const today = CalendarDate(2026, 12, 28);

/// On the equator, where a degree of longitude is 60 NM (111 km).
final aerodromes = AerodromeDirectory([
  for (final (code, degrees) in const [
    ('HOME', 0.0),
    ('NEAR', 0.5),
    ('AWAY', 1.0),
    ('FAR', 2.5),
    ('DIST', 4.5),
  ])
    Aerodrome(
      icaoCode: code,
      name: code,
      position: GeoCoordinate(latitude: 0, longitude: degrees),
    ),
]);

const sep = Aircraft(
  registration: 'I-SEPA',
  manufacturer: 'Cessna',
  model: '172',
  icaoTypeDesignator: 'C172',
  category: AircraftCategory.aeroplane,
  engineType: EngineType.piston,
  engineCount: 1,
  operatingSurface: OperatingSurface.land,
  requiresMultiCrew: false,
);
final mep = sep.copyWith(registration: 'I-MEPA', engineCount: 2);
final tmg = sep.copyWith(
  registration: 'I-TMGA',
  category: AircraftCategory.touringMotorGlider,
);

enum Seat { pic, solo, dual, unsignedDual, picus, spic }

const _signed = Countersignature(
  status: CountersignatureStatus.signed,
  signatoryName: 'A. Instructor',
  signatoryCredentialNumber: 'FI-1',
);

PilotCapacity capacityOf(Seat seat) => PilotCapacity(
  commandAuthority: seat == Seat.pic || seat == Seat.solo || seat == Seat.spic,
  soleManipulator: true,
  soleOccupant: seat == Seat.solo,
  multiPilotOperation: false,
  additionalCrewRequiredByRule: false,
  actingAsInstructor: false,
  actingAsExaminer: false,
  studentPilot: seat == Seat.spic ? true : null,
  picusClaimed: seat == Seat.picus,
  picInterventionNotRequired: seat == Seat.picus,
  instructor: switch (seat) {
    Seat.dual || Seat.unsignedDual || Seat.spic => InstructorPresence(
      capacity: InstructorCapacity.flightInstructor,
      influencedFlight: seat != Seat.spic,
      credentialNumber: 'FI-1',
    ),
    _ => null,
  },
  countersignature: switch (seat) {
    Seat.dual || Seat.picus || Seat.spic => _signed,
    Seat.unsignedDual => const Countersignature(
      status: CountersignatureStatus.pending,
    ),
    _ => null,
  },
);

var _ids = 0;

/// Two hours by day from HOME unless told otherwise.
FlightRecord flight({
  Seat seat = Seat.pic,
  Aircraft aircraft = sep,
  List<String> route = const ['HOME', 'HOME'],
  double hours = 2,
  double night = 0,
  double hood = 0,
  double? ifr,
  bool ifrPlan = false,
  CalendarDate date = const CalendarDate(2026, 6, 1),
  CircuitCounts landings = const CircuitCounts(dayFullStop: 1),
  CircuitCounts takeoffs = const CircuitCounts(dayFullStop: 1),
  bool landingTypesRecorded = true,
  List<Approach> approaches = const [],
  int? waterLandings,
}) {
  FlightDuration time(double hours) => FlightDuration((hours * 60).round());
  final off = DateTime.utc(date.year, date.month, date.day, 8);
  return FlightRecord(
    id: 'flight-${_ids++}',
    aircraft: aircraft,
    flight: Flight(
      aircraftRegistration: aircraft.registration,
      route: route,
      prePlannedNavigation: route.toSet().length > 1,
      offBlocks: UtcInstant.fromDateTime(off),
      onBlocks: UtcInstant.fromDateTime(
        off.add(Duration(minutes: time(hours).inMinutes)),
      ),
      capacity: capacityOf(seat),
      carryingPassengers: false,
      takeoffs: takeoffs,
      landings: landings,
      landingTypesRecorded: landingTypesRecorded,
      recordedNight: time(night),
      special: SpecialOperations(waterLandings: waterLandings),
      ifrFlightPlanFiled: ifrPlan,
      ifrTime: ifr == null ? null : time(ifr),
      actualInstrumentTime: FlightDuration.zero,
      simulatedInstrumentTime: time(hood),
      approaches: approaches,
      holdingProceduresCount: 0,
      trackingPerformed: false,
      remarks: '',
    ),
  );
}

/// [record] as it is when nobody wrote down its times.
FlightRecord withoutTimes(FlightRecord record) => FlightRecord(
  id: record.id,
  aircraft: record.aircraft,
  flight: record.flight.copyWith(
    offBlocks: null,
    onBlocks: null,
    recordedDate: record.flight.logbookDate,
    recordedTotal: record.flight.blockTime,
  ),
);

/// [hours] made of flights like [one], which is two hours long.
List<FlightRecord> hoursOf(int hours, FlightRecord Function() one) => [
  for (var done = 0; done < hours; done += 2) one(),
];

SimulatorSession session({
  double hours = 2,
  double? instrument = 2,
  FstdQualificationLevel? level =
      FstdQualificationLevel.flightNavigationProceduresTrainerLevel2,
  String jurisdiction = easa,
  bool instructor = true,
  bool signed = true,
  bool? approvedCourse,
}) => SimulatorSession(
  date: const CalendarDate(2026, 5, 1),
  device: Fstd(
    name: 'Trainer',
    represents: const RepresentedAircraft(
      category: AircraftCategory.aeroplane,
      engineType: EngineType.piston,
      engineCount: 1,
      operatingSurface: OperatingSurface.land,
      requiresMultiCrew: false,
    ),
    qualifications: {jurisdiction: FstdQualification(level: level)},
  ),
  totalTime: FlightDuration((hours * 60).round()),
  instrumentTime: instrument == null
      ? null
      : FlightDuration((instrument * 60).round()),
  role: SessionRole.pilot,
  multiPilotOperation: false,
  approvedCourse: approvedCourse,
  supervisor: instructor
      ? const SessionSupervisor(capacity: InstructorCapacity.flightInstructor)
      : null,
  countersignature: signed
      ? _signed
      : const Countersignature(status: CountersignatureStatus.pending),
);

/// The shipped profiles.
final registry = JurisdictionRegistry([
  for (final id in [easa, faa])
    parseJurisdictionProfileYaml(
      File('assets/jurisdictions/$id.yaml').readAsStringSync(),
    ),
]);

JurisdictionProjection projectionOf(String jurisdiction) =>
    JurisdictionProjection(
      registry: registry,
      primitives: defaultPrimitives,
      aerodromes: aerodromes,
      jurisdictionId: jurisdiction,
    );

ExperienceGoal shippedGoal(String path) =>
    parseExperienceGoalYaml(File('assets/goals/$path.yaml').readAsStringSync());

GoalProgress progressOf(
  ExperienceGoal goal,
  List<FlightRecord> flights, {
  List<SimulatorSession> sessions = const [],
  StartingTotals? starting,
  Set<LicenceLevel> levels = const {},
}) => ExperienceEvaluator(
  flights: projectRecords(flights, projectionOf(goal.jurisdictionId)),
  sessions: sessions,
  starting: starting,
  aerodromes: aerodromes,
  today: today,
  licenceLevels: levels,
).evaluate(goal);

extension FindRequirement on GoalProgress {
  /// The requirement called [title], at any depth and inside alternatives.
  RequirementProgress named(String title) {
    Iterable<RequirementProgress> walk(RequirementProgress r) sync* {
      yield r;
      if (r.amount case EitherAmount(:final options)) {
        yield* options.expand(walk);
      }
      yield* r.ofWhich.expand(walk);
    }

    return requirements
        .expand(walk)
        .firstWhere((r) => r.requirement.title == title);
  }

  TimeAmount time(String title) => named(title).amount as TimeAmount;
  CountAmount count(String title) => named(title).amount as CountAmount;
  SingleFlightAmount single(String title) =>
      named(title).amount as SingleFlightAmount;
}
