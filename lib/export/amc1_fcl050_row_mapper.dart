import '../domain/model/aircraft.dart';
import '../domain/model/calendar_date.dart';
import '../domain/model/countersignature.dart';
import '../domain/model/flight.dart';
import '../domain/model/flight_logbook_date.dart';
import '../domain/model/flight_times.dart';
import '../domain/model/fstd.dart';
import '../domain/model/pilot_capacity.dart';
import '../domain/model/simulator_session.dart';
import '../domain/model/utc_instant.dart';
import '../domain/projection/projection.dart';
import 'amc1_fcl050_row.dart';
import 'row_text.dart';

String _twoDigits(int value) => value.toString().padLeft(2, '0');

/// `dd/mm/yy` per the sheet's own group 1 sub-heading — not this app's
/// usual ISO formatting, since that is a display convention the printed
/// template itself specifies.
String _formatDate(CalendarDate date) =>
    '${_twoDigits(date.day)}/${_twoDigits(date.month)}/'
    '${_twoDigits(date.year % 100)}';

String _formatTime(UtcInstant? instant) {
  if (instant == null) return '';
  final utc = instant.asUtcDateTime;
  return '${_twoDigits(utc.hour)}:${_twoDigits(utc.minute)}';
}

/// Group 7: `'SELF'` when this pilot held command authority, by the same
/// convention every paper EASA logbook uses; otherwise whoever else did —
/// the instructor or examiner when one was aboard, or
/// [Flight.otherPilotName] for every other arrangement. Blank, never guessed,
/// when none of these names anyone.
String _namesPic(Flight flight) {
  if (flight.capacity.commandAuthority) return 'SELF';
  return flight.capacity.instructor?.name ?? flight.otherPilotName ?? '';
}

const Map<AlternativeComplianceEvent, String> _assessmentLabels = {
  AlternativeComplianceEvent.easaSkillTest: 'Skill test',
  AlternativeComplianceEvent.easaClassRatingProficiencyCheck:
      'Proficiency check',
  AlternativeComplianceEvent.easaInstrumentProficiencyCheck:
      'Instrument rating proficiency check',
  AlternativeComplianceEvent.easaMountainRatingProficiencyCheck:
      'Mountain rating proficiency check',
  AlternativeComplianceEvent.easaAssessmentOfCompetence:
      'Assessment of competence',
  AlternativeComplianceEvent.easaRefresherTraining:
      'Revalidation refresher training',
};

/// Group 12, `AMC1 FCL.050(i)(10)`: tests, checks and refresher training are
/// always entered there, ahead of whatever the pilot wrote.
String _remarks({
  required Set<AlternativeComplianceEvent> events,
  required AssessmentResult? assessmentResult,
  required String? assessedRating,
  required String remarks,
  String? role,
}) {
  return [
    ?role,
    ...eventRemarks(
      _assessmentLabels,
      events: events,
      result: assessmentResult,
      rating: assessedRating,
    ),
    if (remarks.isNotEmpty) remarks,
  ].join('. ');
}

/// Maps one [flight] flown in [aircraft] to a printed `AMC1 FCL.050` row,
/// deriving every jurisdiction-dependent figure (group 5's single/multi-
/// pilot split, group 9's night/IFR time, group 10's pilot function time)
/// via [easaProjection] — the same division `foreflight_flight_exporter
/// .dart` uses for FAA's own export, applied to EASA's sheet instead.
///
/// Everything else is a raw [Flight]/[Aircraft] fact read directly: dates,
/// places, times, aircraft identity and landings counts already have a
/// single, jurisdiction-independent meaning, so there is nothing to
/// project for them.
Amc1Fcl050Row buildAmc1Fcl050Row({
  required Flight flight,
  required Aircraft aircraft,
  required Projection easaProjection,
}) {
  final blockTime = flight.blockTime;
  final result = easaProjection.project(flight, aircraft);
  final route = flight.route;

  return Amc1Fcl050Row(
    date: _formatDate(flight.logbookDate),
    departurePlace: route.isNotEmpty ? route.first : '',
    // Left empty on a flight logged with a total alone.
    departureTime: _formatTime(flight.offBlocks),
    arrivalPlace: route.length > 1 ? route.last : '',
    arrivalTime: _formatTime(flight.onBlocks),
    aircraftMakeModelVariant: [
      aircraft.manufacturer,
      aircraft.model,
    ].where((s) => s.isNotEmpty).join(' '),
    aircraftRegistration: aircraft.registration,
    singlePilotSingleEngine: creditedTime(result, 'singlePilotSingleEngine'),
    singlePilotMultiEngine: creditedTime(result, 'singlePilotMultiEngine'),
    multiPilotTime: creditedTime(result, 'multiPilot'),
    totalTimeOfFlight: blockTime,
    namesPic: _namesPic(flight),
    landingsDay: flight.landings.dayFullStop + flight.landings.dayTouchAndGo,
    landingsNight:
        flight.landings.nightFullStop + flight.landings.nightTouchAndGo,
    // A missing signature for dual is not printed: the time counts without it.
    countersignature:
        receivedInstruction(flight.capacity) &&
            flight.capacity.countersignature?.status ==
                CountersignatureStatus.pending
        ? null
        : countersignatureLine(flight.capacity.countersignature),
    operationalNight: creditedTime(result, 'night'),
    operationalIfr: creditedTime(result, 'ifr'),
    // SPIC and PICUS are already in it: AMC1 FCL.050(i)(8)(i) enters them "as
    // PIC", and adding them again would print the flight twice over.
    pilotFunctionPic: creditedTime(result, 'pic'),
    pilotFunctionCoPilot: creditedTime(result, 'copilot'),
    pilotFunctionDual: creditedTime(result, 'dual'),
    pilotFunctionInstructor: creditedTime(result, 'instructor'),
    remarks: _remarks(
      events: flight.alternativeComplianceEvents,
      assessmentResult: flight.assessmentResult,
      assessedRating: flight.assessedRating,
      remarks: flight.remarks,
    ),
  );
}

/// The devices `AMC1 FCL.050(i)(9)(i)` enters by their own kind.
const _namedByKind = {
  FstdQualificationLevel.flightNavigationProceduresTrainerLevel1: 'FNPT I',
  FstdQualificationLevel.flightNavigationProceduresTrainerLevel2: 'FNPT II',
  FstdQualificationLevel.flightNavigationProceduresTrainerLevel2Mcc:
      'FNPT II MCC',
  FstdQualificationLevel.flightNavigationProceduresTrainerLevel3: 'FNPT III',
  FstdQualificationLevel.flightNavigationProceduresTrainerLevel3Mcc:
      'FNPT III MCC',
};

/// Maps a simulator session to its printed row. Group 11's type is the
/// aircraft and the device's qualification number, `AMC1 FCL.050(i)(9)(i)`.
Amc1Fcl050Row buildAmc1Fcl050SessionRow(SimulatorSession session) {
  final Fstd(:name, :represents, :qualifications) = session.device;
  final held = qualifications['eu.easa.part-fcl'];
  final aircraft = [
    represents.name,
    represents.icaoTypeDesignator ?? '',
    name,
  ].firstWhere((text) => text.isNotEmpty, orElse: () => '');
  return Amc1Fcl050Row.fstdSession(
    fstdDate: _formatDate(session.date),
    fstdType: [
      _namedByKind[held?.level] ?? aircraft,
      ?held?.identifier,
    ].join(' '),
    fstdTime: session.totalTime,
    remarks: _remarks(
      role: switch (session.role) {
        SessionRole.pilot => null,
        SessionRole.instructor => 'As instructor',
        SessionRole.examiner => 'As examiner',
      },
      events: session.alternativeComplianceEvents,
      assessmentResult: session.assessmentResult,
      assessedRating: session.assessedRating,
      remarks: session.remarks,
    ),
    countersignature: countersignatureLine(session.countersignature),
  );
}
