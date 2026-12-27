import '../domain/model/aircraft.dart';
import '../domain/model/countersignature.dart';
import '../domain/model/flight.dart';
import '../domain/model/flight_duration.dart';
import '../domain/model/flight_times.dart';
import '../domain/model/utc_instant.dart';
import '../domain/projection/projection.dart';
import '../domain/projection/projection_result.dart';
import 'amc1_fcl050_row.dart';

String _twoDigits(int value) => value.toString().padLeft(2, '0');

/// `dd/mm/yy` per the sheet's own group 1 sub-heading — not this app's
/// usual ISO formatting, since that is a display convention the printed
/// template itself specifies.
String _formatDate(UtcInstant instant) {
  final utc = instant.asUtcDateTime;
  return '${_twoDigits(utc.day)}/${_twoDigits(utc.month)}/'
      '${_twoDigits(utc.year % 100)}';
}

String _formatTime(UtcInstant instant) {
  final utc = instant.asUtcDateTime;
  return '${_twoDigits(utc.hour)}:${_twoDigits(utc.minute)}';
}

/// Only what may be logged. A PICUS claim nobody signed, or IFR time nobody
/// recorded, prints as nothing: the sheet asserts its figures to an
/// authority, and has no way to show one as pending.
FlightDuration _quantity(ProjectionResult result, String name) {
  final quantity = result[name];
  return quantity != null && quantity.creditable
      ? quantity.value
      : FlightDuration.zero;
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
  AlternativeComplianceEvent.easaAssessmentOfCompetence:
      'Assessment of competence',
  AlternativeComplianceEvent.easaRefresherTraining:
      'Revalidation refresher training',
};

/// Group 12, `AMC1 FCL.050(i)(10)`: tests, checks and refresher training are
/// always entered there, ahead of whatever the pilot wrote.
String _remarks(Flight flight) {
  final result = switch (flight.assessmentResult) {
    AssessmentResult.passed => 'passed',
    AssessmentResult.partiallyPassed => 'partially passed',
    AssessmentResult.failed => 'failed',
    null => null,
  };
  return [
    for (final MapEntry(key: event, value: label) in _assessmentLabels.entries)
      if (flight.alternativeComplianceEvents.contains(event))
        [label, ?flight.assessedRating, ?result].join(', '),
    if (flight.remarks.isNotEmpty) flight.remarks,
  ].join('. ');
}

/// Group 12's countersignature line (#78) — null when
/// [PilotCapacity.countersignature] is null, the ordinary case, since
/// `AMC1 FCL.050` requires one only for SPIC, PICUS, and instruction
/// received. Deliberately does not name *which* of those applies: that is
/// a projection conclusion, not a fact this mapper derives.
String? _countersignatureLine(Countersignature? countersignature) {
  if (countersignature == null) return null;

  switch (countersignature.status) {
    case CountersignatureStatus.signed:
      final name = countersignature.signatoryName;
      final credential = countersignature.signatoryCredentialNumber;
      final who = name == null ? 'Countersigned' : 'Countersigned by $name';
      return credential == null ? who : '$who ($credential)';
    case CountersignatureStatus.pending:
      return 'Countersignature pending';
    case CountersignatureStatus.refused:
      return 'Countersignature refused';
  }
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
    date: _formatDate(flight.offBlocks),
    departurePlace: route.isNotEmpty ? route.first : '',
    departureTime: _formatTime(flight.offBlocks),
    arrivalPlace: route.length > 1 ? route.last : '',
    arrivalTime: _formatTime(flight.onBlocks),
    aircraftMakeModelVariant: [
      aircraft.manufacturer,
      aircraft.model,
    ].where((s) => s.isNotEmpty).join(' '),
    aircraftRegistration: aircraft.registration,
    singlePilotSingleEngine: _quantity(result, 'singlePilotSingleEngine'),
    singlePilotMultiEngine: _quantity(result, 'singlePilotMultiEngine'),
    multiPilotTime: _quantity(result, 'multiPilot'),
    totalTimeOfFlight: blockTime,
    namesPic: _namesPic(flight),
    landingsDay: flight.landings.dayFullStop + flight.landings.dayTouchAndGo,
    landingsNight:
        flight.landings.nightFullStop + flight.landings.nightTouchAndGo,
    countersignature: _countersignatureLine(flight.capacity.countersignature),
    operationalNight: _quantity(result, 'night'),
    operationalIfr: _quantity(result, 'ifr'),
    // SPIC and PICUS are already in it: AMC1 FCL.050(i)(8)(i) enters them "as
    // PIC", and adding them again would print the flight twice over.
    pilotFunctionPic: _quantity(result, 'pic'),
    pilotFunctionCoPilot: _quantity(result, 'copilot'),
    pilotFunctionDual: _quantity(result, 'dual'),
    pilotFunctionInstructor: _quantity(result, 'instructor'),
    remarks: _remarks(flight),
  );
}
