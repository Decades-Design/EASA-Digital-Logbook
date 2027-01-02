import 'dart:convert';

import 'package:easa_digital_log/data/mappers/incomplete_flight_mapper.dart';
import 'package:easa_digital_log/domain/model/calendar_date.dart';
import 'package:easa_digital_log/domain/model/countersignature.dart';
import 'package:easa_digital_log/domain/model/flight.dart';
import 'package:easa_digital_log/domain/model/flight_duration.dart';
import 'package:easa_digital_log/domain/model/incomplete_flight.dart';
import 'package:easa_digital_log/domain/model/instructor_presence.dart';
import 'package:easa_digital_log/domain/model/pilot_capacity.dart';
import 'package:easa_digital_log/domain/model/utc_instant.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('an entry with every field set survives storage unchanged', () {
    final flight = IncompleteFlight(
      aircraftRegistration: 'G-ABCD',
      route: const ['EGKA', 'EGKB', 'EGTB'],
      date: const CalendarDate(2026, 6, 1),
      offBlocks: UtcInstant.utc(2026, 6, 1, 23, 50),
      onBlocks: UtcInstant.utc(2026, 6, 2, 1),
      takeoff: UtcInstant.utc(2026, 6, 2),
      landing: UtcInstant.utc(2026, 6, 2, 0, 50),
      capacity: PilotCapacity(
        commandAuthority: true,
        soleManipulator: false,
        soleOccupant: true,
        multiPilotOperation: false,
        additionalCrewRequiredByRule: true,
        actingAsInstructor: false,
        actingAsExaminer: true,
        examinerInPilotSeat: false,
        studentPilot: true,
        picusClaimed: false,
        picInterventionNotRequired: true,
        manipulationTime: const FlightDuration(12),
        soloEndorsementHeld: false,
        endorsingInstructorName: 'A',
        otherPilotRole: OtherPilotRole.safetyPilot,
        instructor: const InstructorPresence(
          capacity: InstructorCapacity.flightExaminer,
          influencedFlight: true,
          name: 'B',
          credentialNumber: 'C.1',
          credentialExpiry: CalendarDate(2027, 1, 2),
        ),
        countersignature: Countersignature(
          status: CountersignatureStatus.signed,
          signatoryName: 'D',
          signatoryCredentialNumber: 'E',
          signatoryCredentialExpiry: const CalendarDate(2028, 3, 4),
          signedAt: UtcInstant.utc(2026, 6, 3),
        ),
      ),
      otherPilotName: 'F',
      takeoffs: const CircuitCounts(
        dayFullStop: 1,
        dayTouchAndGo: 2,
        nightFullStop: 3,
        nightTouchAndGo: 4,
      ),
      landings: const CircuitCounts(
        dayFullStop: 5,
        dayTouchAndGo: 6,
        nightFullStop: 7,
        nightTouchAndGo: 8,
      ),
      recordedNight: const FlightDuration(7),
      actualInstrumentTime: const FlightDuration(9),
      simulatedInstrumentTime: const FlightDuration(10),
      approaches: const [
        Approach(
          type: ApproachType.ils,
          aerodromeIcao: 'EGKB',
          runway: '21',
          count: 2,
        ),
      ],
      holdingProceduresCount: 1,
      trackingPerformed: true,
      remarks: 'G',
      notes: const ['H'],
    );

    expect(decodeIncompleteFlight(encodeIncompleteFlight(flight)), flight);
  });

  test('an entry with nothing but a registration survives storage', () {
    const flight = IncompleteFlight(aircraftRegistration: 'G-ABCD', route: []);

    expect(decodeIncompleteFlight(encodeIncompleteFlight(flight)), flight);
  });

  test('a night time kept as a note is read as the night time', () {
    for (final (figure, minutes) in [('0.5', 30), ('0:25', 25)]) {
      final read = decodeIncompleteFlight(
        encodeIncompleteFlight(
          IncompleteFlight(
            aircraftRegistration: 'G-ABCD',
            route: const [],
            notes: [
              'Total duration in Garmin: 1.5 h.',
              'Night duration in Garmin: $figure h.',
            ],
          ),
        ),
      );
      expect(read.recordedNight, FlightDuration(minutes));
      expect(read.notes, ['Total duration in Garmin: 1.5 h.']);
    }
  });

  test('an entry stored with the old cross-country note is read as '
      'pre-planned, without the note', () {
    final stored =
        jsonDecode(
                encodeIncompleteFlight(
                  const IncompleteFlight(
                    aircraftRegistration: 'G-ABCD',
                    route: [],
                    notes: [
                      "Garmin's Cross Country Duration measures its own "
                          '(FAA-style, distance-based) definition, not '
                          "EASA's FCL.010 pre-planned-navigation test — "
                          'prePlannedNavigation is left false. Set it manually '
                          'if this flight qualifies.',
                      'Total duration in Garmin: 1.5 h.',
                    ],
                  ),
                ),
              )
              as Map<String, Object?>
          ..remove('prePlannedNavigation');

    final read = decodeIncompleteFlight(jsonEncode(stored));
    expect(read.prePlannedNavigation, isTrue);
    expect(read.notes, ['Total duration in Garmin: 1.5 h.']);
  });
}
