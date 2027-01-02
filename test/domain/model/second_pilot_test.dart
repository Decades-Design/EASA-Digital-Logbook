import 'package:easa_digital_log/domain/model/aircraft.dart';
import 'package:easa_digital_log/domain/model/flight.dart';
import 'package:easa_digital_log/domain/model/flight_duration.dart';
import 'package:easa_digital_log/domain/model/instructor_presence.dart';
import 'package:easa_digital_log/domain/model/pilot_capacity.dart';
import 'package:easa_digital_log/domain/model/second_pilot.dart';
import 'package:easa_digital_log/domain/model/utc_instant.dart';
import 'package:easa_digital_log/domain/primitives/easa_multi_pilot_time.dart';
import 'package:easa_digital_log/domain/primitives/easa_pilot_function_time.dart';
import 'package:easa_digital_log/domain/primitives/faa_pilot_function_time.dart';
import 'package:flutter_test/flutter_test.dart';

const _block = FlightDuration(90);

Aircraft _aircraft({required bool needsTwo}) => Aircraft(
  registration: 'G-TEST',
  manufacturer: 'Beechcraft',
  model: 'King Air',
  category: AircraftCategory.aeroplane,
  engineType: EngineType.turboprop,
  engineCount: 2,
  operatingSurface: OperatingSurface.land,
  requiresMultiCrew: needsTwo,
);

/// The other pilot in command and flying, unless told otherwise.
PilotCapacity _capacity(
  SecondPilotFacts facts, {
  bool inCommand = false,
  InstructorPresence? instructor,
}) => PilotCapacity(
  commandAuthority: inCommand,
  soleManipulator: false,
  soleOccupant: false,
  multiPilotOperation: facts.multiPilot,
  additionalCrewRequiredByRule: facts.requiredByRule,
  otherPilotRole: facts.role,
  actingAsInstructor: false,
  actingAsExaminer: false,
  picusClaimed: false,
  picInterventionNotRequired: false,
  instructor: instructor,
);

Flight _flight(PilotCapacity capacity) => Flight(
  aircraftRegistration: 'G-TEST',
  route: const ['EGKA', 'EGHH'],
  prePlannedNavigation: false,
  offBlocks: UtcInstant.utc(2026, 1, 1, 9),
  onBlocks: UtcInstant.utc(2026, 1, 1, 10, 30),
  capacity: capacity,
  carryingPassengers: false,
  takeoffs: const CircuitCounts(dayFullStop: 1),
  landings: const CircuitCounts(dayFullStop: 1),
  ifrFlightPlanFiled: false,
  actualInstrumentTime: FlightDuration.zero,
  simulatedInstrumentTime: FlightDuration.zero,
  approaches: const [],
  holdingProceduresCount: 0,
  trackingPerformed: false,
  remarks: '',
);

/// (minutes, whether they count) of the right-hand seat, for each authority.
((int, bool) easa, (int, bool) faa) _coPilotTime(
  PilotCapacity capacity,
  Aircraft aircraft,
) {
  final flight = _flight(capacity);
  final easa = easaPilotFunctionTime(flight, aircraft, _block)['copilot']!;
  final faa = faaPilotFunctionTime(flight, aircraft, _block)['sic']!;
  return (
    (easa.value.inMinutes, easa.creditable),
    (faa.value.inMinutes, faa.creditable),
  );
}

void main() {
  group('every answer comes back as it was given', () {
    for (final answer in SecondPilot.values) {
      for (final needsTwo in [true, false]) {
        // Two pilots by certification is the same flight whatever the operator
        // also asks for.
        if (needsTwo && answer == SecondPilot.byRules) continue;
        for (final inCommand in [true, false]) {
          test('$answer, aircraft needs two: $needsTwo, '
              'in command: $inCommand', () {
            final facts = secondPilotFacts(answer, otherInCommand: !inCommand);
            expect(
              secondPilotOf(
                _capacity(facts, inCommand: inCommand),
                _aircraft(needsTwo: needsTwo),
              ),
              answer,
            );
          });
        }
      }
    }
  });

  group('the right-hand seat, EASA and FAA on the same flight', () {
    const full = (90, true);
    const none = (0, true);
    for (final (answer, needsTwo, expected) in [
      (SecondPilot.byAircraft, true, full),
      (SecondPilot.byAircraft, false, full),
      (SecondPilot.byRules, false, full),
      (SecondPilot.notRequired, false, none),
      (SecondPilot.notRequired, true, none),
    ]) {
      test('$answer, aircraft needs two: $needsTwo', () {
        final facts = secondPilotFacts(answer, otherInCommand: true);
        expect(_coPilotTime(_capacity(facts), _aircraft(needsTwo: needsTwo)), (
          expected,
          expected,
        ));
      });
    }
  });

  group('flights logged before the question was asked', () {
    const nothing = (multiPilot: false, requiredByRule: false, role: null);
    const onlyMulti = (multiPilot: true, requiredByRule: false, role: null);

    test('count in an aircraft that needs two pilots', () {
      final aircraft = _aircraft(needsTwo: true);
      for (final facts in [nothing, onlyMulti]) {
        final capacity = _capacity(facts);
        expect(_coPilotTime(capacity, aircraft), ((90, true), (90, true)));
        expect(easaIsMultiPilot(_flight(capacity), aircraft), isTrue);
      }
    });

    test('in another aircraft are not taken for co-pilot time', () {
      final aircraft = _aircraft(needsTwo: false);
      expect(_coPilotTime(_capacity(nothing), aircraft), (
        (0, true),
        (0, true),
      ));
      // EASA would count it if the reason were known, so it says so.
      expect(_coPilotTime(_capacity(onlyMulti), aircraft), (
        (90, false),
        (0, true),
      ));
    });
  });

  test('a pilot beside an instructor in a two-pilot aircraft is not its '
      'co-pilot', () {
    final capacity = _capacity(
      const (multiPilot: true, requiredByRule: false, role: null),
      instructor: const InstructorPresence(
        capacity: InstructorCapacity.flightInstructor,
        influencedFlight: true,
      ),
    );
    final aircraft = _aircraft(needsTwo: true);
    expect(flewAsCoPilot(capacity, aircraft), isFalse);
    final easa = easaPilotFunctionTime(_flight(capacity), aircraft, _block);
    expect(easa['copilot']!.value, FlightDuration.zero);
    expect(easa['dual']!.value, _block);
  });
}
