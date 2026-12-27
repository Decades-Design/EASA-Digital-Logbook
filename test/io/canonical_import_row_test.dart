import 'package:easa_digital_log/domain/model/aircraft.dart';
import 'package:easa_digital_log/domain/model/flight.dart';
import 'package:easa_digital_log/domain/model/flight_duration.dart';
import 'package:easa_digital_log/domain/model/pilot_capacity.dart';
import 'package:easa_digital_log/domain/model/utc_instant.dart';
import 'package:easa_digital_log/io/canonical_import_row.dart';
import 'package:flutter_test/flutter_test.dart';

const _capacity = PilotCapacity(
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

const _aircraft = Aircraft(
  registration: 'N12345',
  manufacturer: 'Cessna',
  model: '172',
  category: AircraftCategory.aeroplane,
  engineType: EngineType.piston,
  engineCount: 1,
  operatingSurface: OperatingSurface.land,
  requiresMultiCrew: false,
);

Flight _flight({String remarks = ''}) {
  final off = UtcInstant.utc(2026, 1, 1, 9);
  return Flight(
    aircraftRegistration: _aircraft.registration,
    route: const ['KABC', 'KABC'],
    prePlannedNavigation: false,
    offBlocks: off,
    onBlocks: off.add(const Duration(hours: 1)),
    capacity: _capacity,
    carryingPassengers: false,
    takeoffs: const CircuitCounts(dayFullStop: 1),
    landings: const CircuitCounts(dayFullStop: 1),
    ifrFlightPlanFiled: false,
    actualInstrumentTime: FlightDuration.zero,
    simulatedInstrumentTime: FlightDuration.zero,
    approaches: const [],
    holdingProceduresCount: 0,
    trackingPerformed: false,
    remarks: remarks,
  );
}

void main() {
  test('CanonicalImportRow carries a full Flight and Aircraft unmodified', () {
    final flight = _flight(remarks: 'Great weather');
    final row = CanonicalImportRow(
      sourceRowNumber: 3,
      flight: flight,
      aircraft: _aircraft,
      reviewNotes: const ['Approach count guessed from a blank column'],
    );

    expect(row.sourceRowNumber, 3);
    expect(row.flight, flight);
    expect(row.aircraft, _aircraft);
    expect(row.reviewNotes, ['Approach count guessed from a blank column']);
  });
}
