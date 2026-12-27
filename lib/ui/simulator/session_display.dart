import '../../domain/model/countersignature.dart';
import '../../domain/model/flight.dart';
import '../../domain/model/fstd.dart';
import '../../domain/model/instructor_presence.dart';
import '../../domain/model/simulator_session.dart';
import '../aircraft/aircraft_labels.dart';
import '../entry/entry_form_types.dart';
import '../entry/flight_diff.dart';
import '../entry/widgets/approach_row.dart';
import '../jurisdiction_display.dart';
import '../widgets/date_format.dart';
import '../widgets/duration_text.dart';

const _easaLevels = {
  FstdQualificationLevel.fullFlightSimulatorLevelA: 'FFS level A',
  FstdQualificationLevel.fullFlightSimulatorLevelB: 'FFS level B',
  FstdQualificationLevel.fullFlightSimulatorLevelC: 'FFS level C',
  FstdQualificationLevel.fullFlightSimulatorLevelD: 'FFS level D',
  FstdQualificationLevel.flightTrainingDeviceLevel1: 'FTD 1',
  FstdQualificationLevel.flightTrainingDeviceLevel2: 'FTD 2',
  FstdQualificationLevel.flightTrainingDeviceLevel3: 'FTD 3',
  FstdQualificationLevel.flightNavigationProceduresTrainerLevel1: 'FNPT I',
  FstdQualificationLevel.flightNavigationProceduresTrainerLevel2: 'FNPT II',
  FstdQualificationLevel.flightNavigationProceduresTrainerLevel2Mcc:
      'FNPT II MCC',
  FstdQualificationLevel.flightNavigationProceduresTrainerLevel3: 'FNPT III',
  FstdQualificationLevel.flightNavigationProceduresTrainerLevel3Mcc:
      'FNPT III MCC',
  FstdQualificationLevel.basicInstrumentTrainingDevice: 'BITD',
};

const _faaLevels = {
  FstdQualificationLevel.fullFlightSimulatorLevelA: 'FFS level A',
  FstdQualificationLevel.fullFlightSimulatorLevelB: 'FFS level B',
  FstdQualificationLevel.fullFlightSimulatorLevelC: 'FFS level C',
  FstdQualificationLevel.fullFlightSimulatorLevelD: 'FFS level D',
  FstdQualificationLevel.flightTrainingDeviceLevel4: 'FTD level 4',
  FstdQualificationLevel.flightTrainingDeviceLevel5: 'FTD level 5',
  FstdQualificationLevel.flightTrainingDeviceLevel6: 'FTD level 6',
  FstdQualificationLevel.flightTrainingDeviceLevel7: 'FTD level 7',
  FstdQualificationLevel.advancedAviationTrainingDevice: 'AATD',
  FstdQualificationLevel.basicAviationTrainingDevice: 'BATD',
};

/// The levels each authority gives, as its own certificates name them.
const fstdLevelsByJurisdiction = {
  'eu.easa.part-fcl': _easaLevels,
  'us.faa.part61': _faaLevels,
};

String fstdLevelLabel(FstdQualificationLevel level) =>
    _easaLevels[level] ?? _faaLevels[level] ?? level.name;

/// A saved simulator in one line.
String simulatorLabel(Fstd device) => [
  device.name,
  if (device.represents.name.isNotEmpty) device.represents.name,
].join(' · ');

/// How the [held] authorities have qualified it, and what that leaves open.
String simulatorLevels(Fstd device, List<String> held) {
  final parts = <String>[];
  final unknown = <String>[];
  for (final id in held) {
    final qualification = device.qualifications[id];
    final level = qualification?.level;
    if (qualification?.qualified == false) {
      parts.add('${_authority(id)}: not qualified');
    } else if (level == null) {
      parts.add('${_authority(id)}: level not known');
      unknown.add(_authority(id));
    } else {
      parts.add('${_authority(id)}: ${fstdLevelLabel(level)}');
    }
  }
  return [
    '${parts.join(' · ')}.',
    if (unknown.isNotEmpty)
      'It cannot count for ${unknown.join(' or ')} currency until its level '
          'is known.',
  ].join(' ');
}

String sessionRoleLabel(SessionRole role) => switch (role) {
  SessionRole.pilot => 'Pilot',
  SessionRole.instructor => 'Instructor',
  SessionRole.examiner => 'Examiner',
};

/// What the device was, in a few words: the aircraft where it has a name, or
/// else the device's own.
String sessionTitle(SimulatorSession session) =>
    session.device.represents.name.isEmpty
    ? session.device.name
    : session.device.represents.name;

bool isSessionUnsigned(SimulatorSession session) =>
    session.countersignature?.status == CountersignatureStatus.pending;

String circuitCountsText(CircuitCounts counts) {
  final parts = [
    if (counts.dayFullStop > 0) '${counts.dayFullStop} day, full stop',
    if (counts.dayTouchAndGo > 0) '${counts.dayTouchAndGo} day, touch and go',
    if (counts.nightFullStop > 0) '${counts.nightFullStop} night, full stop',
    if (counts.nightTouchAndGo > 0)
      '${counts.nightTouchAndGo} night, touch and go',
  ];
  return parts.isEmpty ? 'none' : parts.join('\n');
}

String takeoffCountsText(CircuitCounts counts) {
  final day = counts.dayFullStop + counts.dayTouchAndGo;
  final night = counts.nightFullStop + counts.nightTouchAndGo;
  final parts = [if (day > 0) '$day day', if (night > 0) '$night night'];
  return parts.isEmpty ? 'none' : parts.join('\n');
}

String _yesNo(bool value) => value ? 'Yes' : 'No';

/// Everything recorded about [session], in reading order. What nobody answered
/// is left out. Every label is used once, so that [diffSessionsForDisplay] can
/// match two versions by it.
List<(String label, String value)> describeSession(
  SimulatorSession session,
  AppDateFormat dateFormat,
) {
  final SimulatorSession(:device, :supervisor, :countersignature) = session;
  final aircraft = device.represents;
  return [
    ('Date', dateFormat.format(session.date)),
    ('Total time of session', session.totalTime.text),
    if (session.instrumentTime case final time?) ('Instrument time', time.text),
    ('Your role', sessionRoleLabel(session.role)),
    ('Multi-pilot operation', _yesNo(session.multiPilotOperation)),
    if (session.otherPilotName case final name?) ('Other pilot', name),
    ('Device', device.name),
    if (device.operator case final operator?) ('Operator', operator),
    if (device.location case final location?) ('Location', location),
    if (aircraft.name.isNotEmpty) ('Represents', aircraft.name),
    (
      'Aircraft class',
      [
        aircraftCategoryLabel(aircraft.category),
        operatingSurfaceLabel(aircraft.operatingSurface),
        '${aircraft.engineCount} × ${engineTypeLabel(aircraft.engineType)}',
      ].join(', '),
    ),
    ('Aircraft needs two pilots', _yesNo(aircraft.requiresMultiCrew)),
    if (aircraft.icaoTypeDesignator case final type?) ('ICAO type', type),
    if (aircraft.typeRatingDesignator case final type?) ('Type rating', type),
    for (final MapEntry(key: id, value: held)
        in device.qualifications.entries) ...[
      (
        '${_authority(id)} qualification',
        !held.qualified
            ? 'Not qualified'
            : held.level == null
            ? 'Not confirmed'
            : fstdLevelLabel(held.level!),
      ),
      if (held.identifier case final number?)
        ('${_authority(id)} number', number),
      if (held.capabilitySignature case final signature?)
        ('${_authority(id)} capability signature', signature),
      if (held.approvedForLandings case final approved?)
        ('${_authority(id)} approval for landings', _yesNo(approved)),
    ],
    if (supervisor != null) ...[
      (
        'Run by',
        supervisor.capacity == InstructorCapacity.flightExaminer
            ? 'Examiner'
            : 'Instructor',
      ),
      if (supervisor.name case final name?) ('Their name', name),
      if (supervisor.credentialNumber case final number?)
        ('Their licence number', number),
      if (supervisor.credentialExpiry case final date?)
        ('Their expiry or recency end date', dateFormat.format(date)),
    ],
    if (session.alternativeComplianceEvents.isNotEmpty)
      (
        'Purpose',
        purposesOfEvents(session.alternativeComplianceEvents).join('\n'),
      ),
    if (session.assessmentResult case final result?)
      (
        'Result',
        switch (result) {
          AssessmentResult.passed => 'Passed',
          AssessmentResult.partiallyPassed => 'Partially passed',
          AssessmentResult.failed => 'Failed',
        },
      ),
    if (session.assessedRating case final rating?) ('Rating tested', rating),
    if (session.takeoffs != const CircuitCounts())
      ('Take-offs', takeoffCountsText(session.takeoffs)),
    if (session.landings != const CircuitCounts())
      ('Landings', circuitCountsText(session.landings)),
    if (session.nightCurrencyTakeoffs case final count?)
      ('Take-offs for FAA night currency', '$count'),
    if (session.nightCurrencyLandings case final count?)
      ('Landings for FAA night currency', '$count'),
    if (session.soleManipulator case final sole?)
      ('Alone on the controls', _yesNo(sole)),
    if (session.approvedCourse case final approved?)
      ('Part 142 approved course', _yesNo(approved)),
    if (session.routeSectors case final sectors?) ('Route sectors', '$sectors'),
    if (session.approaches.isNotEmpty)
      (
        'Approaches',
        [
          for (final approach in session.approaches)
            [
              '${approachTypeLabels[approach.type]} ${approach.aerodromeIcao} '
                  '${approach.runway} ×${approach.count}',
              if (approach.flownOnInstruments case final instruments?)
                instruments ? 'on instruments' : 'visually',
            ].join(', '),
        ].join('\n'),
      ),
    if (session.holdingProceduresCount > 0)
      ('Holds', '${session.holdingProceduresCount}'),
    if (session.trackingPerformed) ('Tracking', 'Yes'),
    if (countersignature != null)
      (
        'Signature',
        switch (countersignature.status) {
          CountersignatureStatus.pending => 'Not signed yet',
          CountersignatureStatus.signed => 'Signed',
          CountersignatureStatus.refused => 'Refused',
        },
      ),
    if (session.remarks.isNotEmpty) ('Remarks', session.remarks),
  ];
}

String _authority(String jurisdictionId) =>
    jurisdictionShortLabels[jurisdictionId] ?? jurisdictionId;

/// What changed from [before] to [after], for the dialog shown before saving
/// and for the history.
List<FlightFieldChange> diffSessionsForDisplay(
  SimulatorSession before,
  SimulatorSession after,
  AppDateFormat dateFormat,
) {
  final old = {for (final (l, v) in describeSession(before, dateFormat)) l: v};
  final now = {for (final (l, v) in describeSession(after, dateFormat)) l: v};
  return [
    for (final label in {...old.keys, ...now.keys})
      if (old[label] != now[label])
        FlightFieldChange(label, old[label] ?? '—', now[label] ?? '—'),
  ];
}
