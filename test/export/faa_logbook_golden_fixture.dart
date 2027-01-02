import 'dart:io';
import 'dart:math';

import 'package:easa_digital_log/domain/jurisdiction/jurisdiction_profile.dart';
import 'package:easa_digital_log/domain/jurisdiction/jurisdiction_registry.dart';
import 'package:easa_digital_log/domain/model/aircraft.dart';
import 'package:easa_digital_log/domain/model/calendar_date.dart';
import 'package:easa_digital_log/domain/model/flight.dart';
import 'package:easa_digital_log/domain/model/flight_duration.dart';
import 'package:easa_digital_log/domain/model/pilot_capacity.dart';
import 'package:easa_digital_log/domain/model/utc_instant.dart';
import 'package:easa_digital_log/domain/primitives/default_primitives.dart';
import 'package:easa_digital_log/domain/projection/jurisdiction_projection.dart';
import 'package:easa_digital_log/domain/repository/flight_read_repository.dart';
import 'package:easa_digital_log/export/faa_logbook_row.dart';
import 'package:easa_digital_log/export/logbook_corrections.dart';
import 'package:easa_digital_log/export/pilot_signature.dart';

import '../support/experience_logbook.dart';
import '../support/sample_sessions.dart';

/// The rules the app ships, over [aerodromes].
final faaProjection = JurisdictionProjection(
  registry: JurisdictionRegistry([
    parseJurisdictionProfileYaml(
      File('assets/jurisdictions/us.faa.part61.yaml').readAsStringSync(),
    ),
  ]),
  primitives: defaultPrimitives,
  aerodromes: aerodromes,
  jurisdictionId: faa,
);

FaaLogbookRow faaRowOf(FlightRecord record) =>
    faaFlightRow(record.flight, record.aircraft, faaProjection);

final _skyhawk = sep.copyWith(registration: 'N5210G', model: '172S Skyhawk');
final _seminole = mep.copyWith(
  registration: 'N2137P',
  manufacturer: 'Piper',
  model: 'PA-44 Seminole',
);

/// One flight of each kind the sheet has a column for, and a simulator session.
List<FaaLogbookRow> faaGoldenRows() => [
  faaRowOf(
    flight(
      seat: Seat.dual,
      aircraft: _skyhawk,
      route: ['HOME', 'NEAR', 'HOME'],
      hours: 1.4,
      date: const CalendarDate(2026, 3, 14),
      landings: const CircuitCounts(dayFullStop: 1, dayTouchAndGo: 3),
    ).withFlight((f) => f.copyWith(remarks: 'Stalls and steep turns')),
  ),
  faaRowOf(
    flight(
      seat: Seat.unsignedDual,
      aircraft: _skyhawk,
      hours: 1.1,
      date: const CalendarDate(2026, 3, 20),
    ),
  ),
  faaRowOf(
    flight(
      seat: Seat.solo,
      aircraft: _skyhawk,
      route: ['HOME', 'AWAY'],
      hours: 2.3,
      night: 0.8,
      date: const CalendarDate(2026, 4, 2),
      landings: const CircuitCounts(nightFullStop: 3),
    ).withFlight(
      (f) => f.copyWith(nightCurrencyTakeoffs: 3, nightCurrencyLandings: 3),
    ),
  ),
  faaRowOf(
    flight(
      aircraft: _seminole,
      route: ['HOME', 'FAR'],
      hours: 2.5,
      hood: 1.2,
      date: const CalendarDate(2026, 4, 18),
      approaches: const [
        Approach(
          type: ApproachType.ils,
          aerodromeIcao: 'FAR',
          runway: '36L',
          count: 2,
        ),
        Approach(type: ApproachType.rnav, aerodromeIcao: 'AWAY', runway: '09'),
      ],
    ).withFlight(
      (f) => f.copyWith(
        otherPilotName: 'S. Pilot',
        capacity: f.capacity.copyWith(
          otherPilotRole: OtherPilotRole.safetyPilot,
        ),
        actualInstrumentTime: const FlightDuration(15),
        holdingProceduresCount: 1,
        trackingPerformed: true,
      ),
    ),
  ),
  faaRowOf(
    flight(
      seat: Seat.dual,
      aircraft: _skyhawk.copyWith(
        registration: 'N72PA',
        manufacturer: 'Schleicher',
        model: 'ASK 21',
        category: AircraftCategory.glider,
        engineCount: 0,
        engineType: EngineType.none,
      ),
      hours: 0.6,
      date: const CalendarDate(2026, 4, 25),
    ).withFlight(
      (f) => f.copyWith(
        alternativeComplianceEvents: {
          AlternativeComplianceEvent.faaFlightReview,
        },
      ),
    ),
  ),
  faaSessionRow(fullSession),
];

/// As [faaGoldenRows] would be after two corrections: one to a flight, and one
/// deleted entry.
final faaGoldenCorrections = LogbookCorrections([
  PrintedCorrection(
    entryId: 'flight',
    entry: '04/02/2026 08:00\nHOME-AWAY N5210G',
    changedAt: UtcInstant.utc(2026, 5, 20, 18, 5),
    columns: const [
      (column: 'TOTAL FLIGHT TIME', before: '02:12', after: '02:18'),
      (column: 'TYPE OF PILOT TIME, SOLO', before: '', after: '02:18'),
    ],
    reason: 'Misread the clock',
  ),
  PrintedCorrection(
    entryId: 'deleted',
    entry: '04/03/2026 08:00\nHOME N5210G',
    changedAt: UtcInstant.utc(2026, 5, 21, 7, 40),
    columns: const [
      (
        column: 'Whole entry',
        before: 'DATE (mm/dd/yyyy): 04/03/2026\nTOTAL FLIGHT TIME: 01:00',
        after: 'Deleted',
      ),
    ],
  ),
], notPrinted: 2);

const faaGoldenSignature = DatedSignature(
  PilotSignature([
    [Point(0, 10), Point(20, 0), Point(40, 12), Point(70, 4)],
  ]),
  on: CalendarDate(2026, 7, 1),
);

/// When the fixture's logbook was exported, as its footer says.
final faaGoldenExportedAt = UtcInstant.utc(2026, 7, 1, 9, 30);

extension EditedFlight on FlightRecord {
  FlightRecord withFlight(Flight Function(Flight) edit) =>
      FlightRecord(id: id, flight: edit(this.flight), aircraft: aircraft);
}
