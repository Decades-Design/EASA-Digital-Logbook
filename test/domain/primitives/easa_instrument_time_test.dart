// flutter_test re-exports test/group/expect from package:test_api, so plain
// Dart tests need no separate package:test dependency.
import 'package:easa_digital_log/domain/model/flight.dart';
import 'package:easa_digital_log/domain/model/flight_duration.dart';
import 'package:easa_digital_log/domain/model/pilot_capacity.dart';
import 'package:easa_digital_log/domain/model/utc_instant.dart';
import 'package:easa_digital_log/domain/primitives/easa_instrument_time.dart';
import 'package:flutter_test/flutter_test.dart';

const _block = FlightDuration(90); // 1:30

PilotCapacity _capacity() => const PilotCapacity(
  commandAuthority: true,
  soleManipulator: true,
  soleOccupant: true,
  multiPilotOperation: false,
  additionalCrewRequiredByRule: false,
  actingAsInstructor: false,
  actingAsExaminer: false,
  picusClaimed: false,
  picInterventionNotRequired: false,
);

Flight _flight({
  required bool ifrFlightPlanFiled,
  FlightDuration? ifrTime,
  FlightDuration actualInstrumentTime = FlightDuration.zero,
  FlightDuration simulatedInstrumentTime = FlightDuration.zero,
}) => Flight(
  aircraftRegistration: 'G-ABCD',
  route: const ['EGKA', 'EGKA'],
  prePlannedNavigation: false,
  offBlocks: UtcInstant.utc(2026, 1, 1, 9, 0),
  onBlocks: UtcInstant.utc(2026, 1, 1, 10, 30),
  capacity: _capacity(),
  carryingPassengers: false,
  takeoffs: const CircuitCounts(dayFullStop: 1),
  landings: const CircuitCounts(dayFullStop: 1),
  ifrFlightPlanFiled: ifrFlightPlanFiled,
  ifrTime: ifrTime,
  actualInstrumentTime: actualInstrumentTime,
  simulatedInstrumentTime: simulatedInstrumentTime,
  approaches: const [],
  holdingProceduresCount: 0,
  trackingPerformed: false,
  remarks: '',
);

void main() {
  group('easaInstrumentTime', () {
    test('credits the time flown under IFR, not the whole block', () {
      final result = easaInstrumentTime(
        _flight(ifrFlightPlanFiled: true, ifrTime: const FlightDuration(40)),
        _block,
      );

      expect(result['ifr']?.value, const FlightDuration(40));
      expect(result['ifr']?.creditable, isTrue);
    });

    test('a plan filed with no IFR time recorded is unknown, not zero', () {
      final result = easaInstrumentTime(
        _flight(ifrFlightPlanFiled: true),
        _block,
      );

      expect(result['ifr']?.creditable, isFalse);
    });

    test('a recorded zero is zero, even with a plan filed', () {
      final result = easaInstrumentTime(
        _flight(ifrFlightPlanFiled: true, ifrTime: FlightDuration.zero),
        _block,
      );

      expect(result['ifr']?.value, FlightDuration.zero);
      expect(result['ifr']?.creditable, isTrue);
    });

    test('more IFR time than the flight lasted is not credited', () {
      final result = easaInstrumentTime(
        _flight(ifrFlightPlanFiled: true, ifrTime: const FlightDuration(91)),
        _block,
      );

      expect(result['ifr']?.creditable, isFalse);
    });

    test('no IFR flight plan filed is zero IFR time', () {
      final result = easaInstrumentTime(
        _flight(ifrFlightPlanFiled: false),
        _block,
      );

      expect(result['ifr']?.value, FlightDuration.zero);
      expect(result['ifr']?.creditable, isTrue);
    });

    test('IFR time in visual conditions counts in full: the operational '
        'condition, not the meteorological one', () {
      final result = easaInstrumentTime(
        _flight(
          ifrFlightPlanFiled: true,
          ifrTime: _block,
          actualInstrumentTime: FlightDuration.zero,
          simulatedInstrumentTime: FlightDuration.zero,
        ),
        _block,
      );

      expect(result['ifr']?.value, _block);
    });
  });
}
