import 'dart:convert';

import '../../domain/model/calendar_date.dart';
import '../../domain/model/countersignature.dart';
import '../../domain/model/flight.dart';
import '../../domain/model/flight_duration.dart';
import '../../domain/model/incomplete_flight.dart';
import '../../domain/model/instructor_presence.dart';
import '../../domain/model/pilot_capacity.dart';
import '../../domain/model/utc_instant.dart';

typedef _Json = Map<String, Object?>;

/// The `incomplete_flights.entry` document for [flight]. Written by hand, not
/// generated, so renaming a Dart field cannot silently orphan stored entries.
String encodeIncompleteFlight(IncompleteFlight flight) => jsonEncode({
  'aircraftRegistration': flight.aircraftRegistration,
  'route': flight.route,
  'overflownPoints': flight.overflownPoints,
  'date': flight.date?.toString(),
  'offBlocks': flight.offBlocks?.toIso8601String(),
  'onBlocks': flight.onBlocks?.toIso8601String(),
  'recordedTotal': ?flight.recordedTotal?.inMinutes,
  'takeoff': flight.takeoff?.toIso8601String(),
  'landing': flight.landing?.toIso8601String(),
  'prePlannedNavigation': flight.prePlannedNavigation,
  'capacity': _encodeCapacity(flight.capacity),
  'otherPilotName': flight.otherPilotName,
  'takeoffs': _encodeCounts(flight.takeoffs),
  'landings': _encodeCounts(flight.landings),
  'landingTypesRecorded': flight.landingTypesRecorded,
  'alternativeComplianceEvents': [
    for (final event in flight.alternativeComplianceEvents) event.name,
  ],
  'ifrFlightPlanFiled': flight.ifrFlightPlanFiled,
  'ifrMinutes': flight.ifrTime?.inMinutes,
  'nightMinutes': flight.recordedNight?.inMinutes,
  'actualInstrumentMinutes': flight.actualInstrumentTime.inMinutes,
  'simulatedInstrumentMinutes': flight.simulatedInstrumentTime.inMinutes,
  'approaches': [
    for (final approach in flight.approaches)
      {
        'type': approach.type.name,
        'aerodromeIcao': approach.aerodromeIcao,
        'runway': approach.runway,
        'count': approach.count,
        'flownOnInstruments': approach.flownOnInstruments,
      },
  ],
  'holdingProceduresCount': flight.holdingProceduresCount,
  'trackingPerformed': flight.trackingPerformed,
  'remarks': flight.remarks,
  'notes': flight.notes,
});

IncompleteFlight decodeIncompleteFlight(String entry) {
  final json = jsonDecode(entry) as _Json;
  final notes = _strings(json['notes']);
  // Entries stored before the Garmin import read its cross-country time as a
  // pre-planned route say so only in this note, which told the pilot to set it
  // by hand.
  final markedCrossCountry = notes.any(_isOldCrossCountryNote);
  final ifrMinutes = json['ifrMinutes'] as int?;
  final nightMinutes = json['nightMinutes'] as int?;
  return IncompleteFlight(
    aircraftRegistration: json['aircraftRegistration']! as String,
    route: _strings(json['route']),
    // This and the IFR facts are absent from entries stored before an import
    // could supply them.
    overflownPoints: _strings(json['overflownPoints'] ?? const []),
    date: _date(json['date']),
    offBlocks: _instant(json['offBlocks']),
    onBlocks: _instant(json['onBlocks']),
    recordedTotal: switch (json['recordedTotal']) {
      final int minutes => FlightDuration(minutes),
      _ => null,
    },
    takeoff: _instant(json['takeoff']),
    landing: _instant(json['landing']),
    prePlannedNavigation:
        json['prePlannedNavigation'] as bool? ??
        (markedCrossCountry ? true : null),
    capacity: _decodeCapacity(json['capacity'] as _Json?),
    otherPilotName: json['otherPilotName'] as String?,
    takeoffs: _decodeCounts(json['takeoffs']! as _Json),
    landings: _decodeCounts(json['landings']! as _Json),
    // Absent from entries stored before the split was tracked.
    landingTypesRecorded: json['landingTypesRecorded'] as bool? ?? false,
    alternativeComplianceEvents: {
      for (final name
          in json['alternativeComplianceEvents'] as List? ?? const [])
        AlternativeComplianceEvent.values.byName(name as String),
    },
    ifrFlightPlanFiled: json['ifrFlightPlanFiled'] as bool? ?? false,
    ifrTime: ifrMinutes == null ? null : FlightDuration(ifrMinutes),
    recordedNight: nightMinutes == null
        ? _oldNight(notes)
        : FlightDuration(nightMinutes),
    actualInstrumentTime: FlightDuration(
      json['actualInstrumentMinutes']! as int,
    ),
    simulatedInstrumentTime: FlightDuration(
      json['simulatedInstrumentMinutes']! as int,
    ),
    approaches: [
      for (final approach in (json['approaches']! as List).cast<_Json>())
        Approach(
          type: ApproachType.values.byName(approach['type']! as String),
          aerodromeIcao: approach['aerodromeIcao']! as String,
          runway: approach['runway']! as String,
          count: approach['count']! as int,
          flownOnInstruments: approach['flownOnInstruments'] as bool?,
        ),
    ],
    holdingProceduresCount: json['holdingProceduresCount']! as int,
    trackingPerformed: json['trackingPerformed']! as bool,
    remarks: json['remarks']! as String,
    notes: [
      for (final note in notes)
        if (!_isOldCrossCountryNote(note) && !_oldNightNote.hasMatch(note))
          note,
    ],
  );
}

/// How the night time of an entry was kept before the entry had a place for it.
final _oldNightNote = RegExp(r'^Night duration in .+: (\S+) h\.$');

FlightDuration? _oldNight(List<String> notes) {
  for (final note in notes) {
    final figure = _oldNightNote.firstMatch(note)?[1];
    if (figure == null) continue;
    try {
      return figure.contains(':')
          ? FlightDuration.parseHoursMinutes(figure)
          : FlightDuration.parseDecimalHours(figure.replaceAll(',', '.'));
    } on FormatException {
      return null;
    }
  }
  return null;
}

bool _isOldCrossCountryNote(String note) =>
    note.contains('prePlannedNavigation is left false');

List<String> _strings(Object? value) => (value! as List).cast<String>();

UtcInstant? _instant(Object? value) =>
    value == null ? null : UtcInstant.parse(value as String);

CalendarDate? _date(Object? value) =>
    value == null ? null : CalendarDate.parse(value as String);

_Json _encodeCounts(CircuitCounts counts) => {
  'dayFullStop': counts.dayFullStop,
  'dayTouchAndGo': counts.dayTouchAndGo,
  'nightFullStop': counts.nightFullStop,
  'nightTouchAndGo': counts.nightTouchAndGo,
};

CircuitCounts _decodeCounts(_Json json) => CircuitCounts(
  dayFullStop: json['dayFullStop']! as int,
  dayTouchAndGo: json['dayTouchAndGo']! as int,
  nightFullStop: json['nightFullStop']! as int,
  nightTouchAndGo: json['nightTouchAndGo']! as int,
);

_Json? _encodeCapacity(PilotCapacity? capacity) {
  if (capacity == null) return null;
  final instructor = capacity.instructor;
  final signature = capacity.countersignature;
  return {
    'commandAuthority': capacity.commandAuthority,
    'soleManipulator': capacity.soleManipulator,
    'soleOccupant': capacity.soleOccupant,
    'multiPilotOperation': capacity.multiPilotOperation,
    'additionalCrewRequiredByRule': capacity.additionalCrewRequiredByRule,
    'actingAsInstructor': capacity.actingAsInstructor,
    'actingAsExaminer': capacity.actingAsExaminer,
    'examinerInPilotSeat': capacity.examinerInPilotSeat,
    'studentPilot': capacity.studentPilot,
    'picusClaimed': capacity.picusClaimed,
    'picInterventionNotRequired': capacity.picInterventionNotRequired,
    'manipulationMinutes': capacity.manipulationTime?.inMinutes,
    'soloEndorsementHeld': capacity.soloEndorsementHeld,
    'endorsingInstructorName': capacity.endorsingInstructorName,
    'otherPilotRole': capacity.otherPilotRole?.name,
    'instructor': instructor == null
        ? null
        : {
            'capacity': instructor.capacity.name,
            'influencedFlight': instructor.influencedFlight,
            'name': instructor.name,
            'credentialNumber': instructor.credentialNumber,
            'credentialExpiry': instructor.credentialExpiry?.toString(),
          },
    'countersignature': signature == null
        ? null
        : {
            'status': signature.status.name,
            'signatoryName': signature.signatoryName,
            'signatoryCredentialNumber': signature.signatoryCredentialNumber,
            'signatoryCredentialExpiry': signature.signatoryCredentialExpiry
                ?.toString(),
            'signedAt': signature.signedAt?.toIso8601String(),
          },
  };
}

PilotCapacity? _decodeCapacity(_Json? json) {
  if (json == null) return null;
  final instructor = json['instructor'] as _Json?;
  final signature = json['countersignature'] as _Json?;
  final manipulationMinutes = json['manipulationMinutes'] as int?;
  final otherPilotRole = json['otherPilotRole'] as String?;
  return PilotCapacity(
    commandAuthority: json['commandAuthority']! as bool,
    soleManipulator: json['soleManipulator']! as bool,
    soleOccupant: json['soleOccupant']! as bool,
    multiPilotOperation: json['multiPilotOperation']! as bool,
    additionalCrewRequiredByRule: json['additionalCrewRequiredByRule']! as bool,
    actingAsInstructor: json['actingAsInstructor']! as bool,
    actingAsExaminer: json['actingAsExaminer']! as bool,
    examinerInPilotSeat: json['examinerInPilotSeat'] as bool?,
    studentPilot: json['studentPilot'] as bool?,
    picusClaimed: json['picusClaimed']! as bool,
    picInterventionNotRequired: json['picInterventionNotRequired']! as bool,
    manipulationTime: manipulationMinutes == null
        ? null
        : FlightDuration(manipulationMinutes),
    soloEndorsementHeld: json['soloEndorsementHeld'] as bool?,
    endorsingInstructorName: json['endorsingInstructorName'] as String?,
    otherPilotRole: otherPilotRole == null
        ? null
        : OtherPilotRole.values.byName(otherPilotRole),
    instructor: instructor == null
        ? null
        : InstructorPresence(
            capacity: InstructorCapacity.values.byName(
              instructor['capacity']! as String,
            ),
            influencedFlight: instructor['influencedFlight']! as bool,
            name: instructor['name'] as String?,
            credentialNumber: instructor['credentialNumber'] as String?,
            credentialExpiry: _date(instructor['credentialExpiry']),
          ),
    countersignature: signature == null
        ? null
        : Countersignature(
            status: CountersignatureStatus.values.byName(
              signature['status']! as String,
            ),
            signatoryName: signature['signatoryName'] as String?,
            signatoryCredentialNumber:
                signature['signatoryCredentialNumber'] as String?,
            signatoryCredentialExpiry: _date(
              signature['signatoryCredentialExpiry'],
            ),
            signedAt: _instant(signature['signedAt']),
          ),
  );
}
