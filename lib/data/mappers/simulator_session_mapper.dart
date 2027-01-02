import 'dart:convert';

import '../../domain/model/aircraft.dart';
import '../../domain/model/calendar_date.dart';
import '../../domain/model/countersignature.dart';
import '../../domain/model/flight.dart';
import '../../domain/model/flight_duration.dart';
import '../../domain/model/fstd.dart';
import '../../domain/model/instructor_presence.dart';
import '../../domain/model/simulator_session.dart';
import '../../domain/model/utc_instant.dart';

typedef _Json = Map<String, Object?>;

/// The `simulator_sessions.session` document for [session]. Written by hand,
/// not generated, so renaming a Dart field cannot silently orphan stored
/// sessions. A field added later must be read as absent from older ones.
String encodeSimulatorSession(SimulatorSession session) {
  final supervisor = session.supervisor;
  final signature = session.countersignature;
  return jsonEncode({
    'date': session.date.toString(),
    'device': _encodeDevice(session.device),
    'totalMinutes': session.totalTime.inMinutes,
    'instrumentMinutes': session.instrumentTime?.inMinutes,
    'role': session.role.name,
    'multiPilotOperation': session.multiPilotOperation,
    'soleManipulator': session.soleManipulator,
    'takeoffs': _encodeCounts(session.takeoffs),
    'landings': _encodeCounts(session.landings),
    'nightCurrencyTakeoffs': session.nightCurrencyTakeoffs,
    'nightCurrencyLandings': session.nightCurrencyLandings,
    'approaches': [
      for (final approach in session.approaches)
        {
          'type': approach.type.name,
          'aerodromeIcao': approach.aerodromeIcao,
          'runway': approach.runway,
          'count': approach.count,
          'flownOnInstruments': approach.flownOnInstruments,
        },
    ],
    'holdingProceduresCount': session.holdingProceduresCount,
    'trackingPerformed': session.trackingPerformed,
    'routeSectors': session.routeSectors,
    'approvedCourse': session.approvedCourse,
    'supervisor': supervisor == null
        ? null
        : {
            'capacity': supervisor.capacity.name,
            'name': supervisor.name,
            'credentialNumber': supervisor.credentialNumber,
            'credentialExpiry': supervisor.credentialExpiry?.toString(),
          },
    'otherPilotName': session.otherPilotName,
    'alternativeComplianceEvents': [
      for (final event in session.alternativeComplianceEvents) event.name,
    ],
    'assessmentResult': session.assessmentResult?.name,
    'assessedRating': session.assessedRating,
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
    'remarks': session.remarks,
  });
}

SimulatorSession decodeSimulatorSession(String document) {
  final json = jsonDecode(document) as _Json;
  final supervisor = json['supervisor'] as _Json?;
  final signature = json['countersignature'] as _Json?;
  final instrumentMinutes = json['instrumentMinutes'] as int?;
  final signedAt = signature?['signedAt'] as String?;
  final result = json['assessmentResult'] as String?;
  return SimulatorSession(
    date: CalendarDate.parse(json['date']! as String),
    device: _decodeDevice(json['device']! as _Json),
    totalTime: FlightDuration(json['totalMinutes']! as int),
    instrumentTime: instrumentMinutes == null
        ? null
        : FlightDuration(instrumentMinutes),
    role: SessionRole.values.byName(json['role']! as String),
    multiPilotOperation: json['multiPilotOperation']! as bool,
    soleManipulator: json['soleManipulator'] as bool?,
    takeoffs: _decodeCounts(json['takeoffs']! as _Json),
    landings: _decodeCounts(json['landings']! as _Json),
    nightCurrencyTakeoffs: json['nightCurrencyTakeoffs'] as int?,
    nightCurrencyLandings: json['nightCurrencyLandings'] as int?,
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
    routeSectors: json['routeSectors'] as int?,
    approvedCourse: json['approvedCourse'] as bool?,
    supervisor: supervisor == null
        ? null
        : SessionSupervisor(
            capacity: InstructorCapacity.values.byName(
              supervisor['capacity']! as String,
            ),
            name: supervisor['name'] as String?,
            credentialNumber: supervisor['credentialNumber'] as String?,
            credentialExpiry: _date(supervisor['credentialExpiry']),
          ),
    otherPilotName: json['otherPilotName'] as String?,
    alternativeComplianceEvents: {
      for (final name
          in (json['alternativeComplianceEvents']! as List).cast<String>())
        AlternativeComplianceEvent.values.byName(name),
    },
    assessmentResult: result == null
        ? null
        : AssessmentResult.values.byName(result),
    assessedRating: json['assessedRating'] as String?,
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
            signedAt: signedAt == null ? null : UtcInstant.parse(signedAt),
          ),
    remarks: json['remarks']! as String,
  );
}

/// The `simulators.device` document for [device].
String encodeFstd(Fstd device) => jsonEncode(_encodeDevice(device));

Fstd decodeFstd(String document) =>
    _decodeDevice(jsonDecode(document) as _Json);

_Json _encodeDevice(Fstd device) {
  final represents = device.represents;
  return {
    'name': device.name,
    'operator': device.operator,
    'location': device.location,
    'represents': {
      'category': represents.category.name,
      'engineType': represents.engineType.name,
      'engineCount': represents.engineCount,
      'certificatedSingleEngine': represents.certificatedSingleEngine,
      'operatingSurface': represents.operatingSurface.name,
      'requiresMultiCrew': represents.requiresMultiCrew,
      'name': represents.name,
      'icaoTypeDesignator': represents.icaoTypeDesignator,
      'typeRatingDesignator': represents.typeRatingDesignator,
    },
    'qualifications': {
      for (final MapEntry(key: jurisdiction, value: held)
          in device.qualifications.entries)
        jurisdiction: {
          'qualified': held.qualified,
          'level': held.level?.name,
          'identifier': held.identifier,
          'capabilitySignature': held.capabilitySignature,
          'approvedForLandings': held.approvedForLandings,
        },
    },
  };
}

Fstd _decodeDevice(_Json json) {
  final represents = json['represents']! as _Json;
  return Fstd(
    name: json['name']! as String,
    operator: json['operator'] as String?,
    location: json['location'] as String?,
    represents: RepresentedAircraft(
      category: AircraftCategory.values.byName(
        represents['category']! as String,
      ),
      engineType: EngineType.values.byName(represents['engineType']! as String),
      engineCount: represents['engineCount']! as int,
      certificatedSingleEngine: represents['certificatedSingleEngine'] as bool?,
      operatingSurface: OperatingSurface.values.byName(
        represents['operatingSurface']! as String,
      ),
      requiresMultiCrew: represents['requiresMultiCrew']! as bool,
      name: represents['name']! as String,
      icaoTypeDesignator: represents['icaoTypeDesignator'] as String?,
      typeRatingDesignator: represents['typeRatingDesignator'] as String?,
    ),
    qualifications: {
      for (final MapEntry(key: jurisdiction, :value)
          in (json['qualifications']! as _Json).entries)
        jurisdiction: _decodeQualification(value! as _Json),
    },
  );
}

FstdQualification _decodeQualification(_Json json) {
  final level = json['level'] as String?;
  return FstdQualification(
    qualified: json['qualified'] as bool? ?? true,
    level: level == null ? null : FstdQualificationLevel.values.byName(level),
    identifier: json['identifier'] as String?,
    capabilitySignature: json['capabilitySignature'] as String?,
    approvedForLandings: json['approvedForLandings'] as bool?,
  );
}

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
