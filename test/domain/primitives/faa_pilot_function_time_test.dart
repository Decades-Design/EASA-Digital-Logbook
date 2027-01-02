// flutter_test re-exports test/group/expect from package:test_api, so plain
// Dart tests need no separate package:test dependency.
import 'package:easa_digital_log/domain/model/aircraft.dart';
import 'package:easa_digital_log/domain/model/countersignature.dart';
import 'package:easa_digital_log/domain/model/flight.dart';
import 'package:easa_digital_log/domain/model/flight_duration.dart';
import 'package:easa_digital_log/domain/model/instructor_presence.dart';
import 'package:easa_digital_log/domain/model/pilot_capacity.dart';
import 'package:easa_digital_log/domain/model/utc_instant.dart';
import 'package:easa_digital_log/domain/primitives/faa_pilot_function_time.dart';
import 'package:easa_digital_log/domain/projection/derived_quantity.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../fixtures/decoders/pilot_capacity_fixture.dart';

const _block = FlightDuration(90); // 1:30, matching the EASA test's fixture

Flight _flightWith(PilotCapacity capacity) => Flight(
  aircraftRegistration: 'N12345',
  route: const ['KJFK', 'KJFK'],
  prePlannedNavigation: false,
  offBlocks: UtcInstant.utc(2026, 1, 1, 9, 0),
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

Map<String, DerivedQuantity> _evaluate(
  Flight flight, {
  Aircraft aircraft = _aircraft,
}) => faaPilotFunctionTime(flight, aircraft, _block);

/// (minutes, creditable). Default when a name is absent from a fixture's
/// entry below is (0, true).
typedef _Expected = (int, bool);

const _full = (90, true);

/// Every one of the sixteen capacity scenarios, FAA outcome — transcribed
/// from the same "Expected projections" comments the EASA table reads,
/// so the two side by side are exactly what #19's acceptance criteria ask
/// for ("table-driven tests mirroring the EASA test matrix").
final Map<String, Map<String, _Expected>> _expected = {
  'pic_sole_occupant': {'loggedPic': _full, 'actingPic': _full, 'solo': _full},
  'pic_with_passengers': {'loggedPic': _full, 'actingPic': _full},
  'sole_manipulator_receiving_instruction': {
    'loggedPic': _full,
    'dualReceived': _full,
  },
  'dual_received_not_manipulating': {'dualReceived': _full},
  'spic': {'loggedPic': _full, 'actingPic': _full},
  // §61.51(f) does not ask who was flying, so a co-pilot flying the sector
  // meets it as well as (e)(1)(i).
  'picus_countersigned': {'loggedPic': _full, 'sic': _full},
  'picus_pending': {'loggedPic': _full, 'sic': _full},
  'picus_refused': {'loggedPic': _full, 'sic': _full},
  'co_pilot_sic': {'sic': _full},
  'flight_instructor': {'loggedPic': _full, 'actingPic': _full},
  'examiner': {'actingPic': _full},
  'skill_test_with_examiner': {'loggedPic': _full},
  'mid_flight_takeover': {'loggedPic': (45, true), 'actingPic': _full},
  'second_pilot_single_pilot_aircraft': {},
  'student_solo': {'loggedPic': _full, 'actingPic': _full, 'solo': _full},
  'safety_pilot': {'loggedPic': _full, 'actingPic': _full},
};

const List<String> _allQuantityNames = [
  'loggedPic',
  'actingPic',
  'dualReceived',
  'sic',
  'solo',
];

void main() {
  group('faaPilotFunctionTime, table-driven over every capacity fixture', () {
    for (final entry in _expected.entries) {
      final fixture = entry.key;
      final overrides = entry.value;

      test(fixture, () {
        final capacity = pilotCapacityFromFixture(fixture);
        final result = _evaluate(_flightWith(capacity));

        for (final name in _allQuantityNames) {
          final (expectedMinutes, expectedCreditable) =
              overrides[name] ?? (0, true);
          final quantity = result[name];
          expect(quantity, isNotNull, reason: '$fixture: missing "$name"');
          expect(
            quantity!.value,
            FlightDuration(expectedMinutes),
            reason: '$fixture: "$name" value',
          );
          expect(
            quantity.creditable,
            expectedCreditable,
            reason: '$fixture: "$name" creditability',
          );
        }
      });
    }

    test('every fixture is covered by this table', () {
      const knownFixtures = [
        'co_pilot_sic',
        'dual_received_not_manipulating',
        'examiner',
        'flight_instructor',
        'mid_flight_takeover',
        'pic_sole_occupant',
        'pic_with_passengers',
        // §61.51(f) does not ask who was flying, so a co-pilot flying the sector
        // meets it as well as (e)(1)(i).
        'picus_countersigned',
        'picus_pending',
        'picus_refused',
        'safety_pilot',
        'second_pilot_single_pilot_aircraft',
        'skill_test_with_examiner',
        'sole_manipulator_receiving_instruction',
        'spic',
        'student_solo',
      ];
      expect(_expected.keys.toSet(), knownFixtures.toSet());
    });
  });

  group('logging PIC versus acting PIC', () {
    test('an examiner acts as PIC but does not log it', () {
      // §91.3 command authority is independent of §61.51(e)(1)(i) sole
      // manipulation. #19's own acceptance criteria call this distinction
      // out explicitly.
      final result = _evaluate(
        _flightWith(pilotCapacityFromFixture('examiner')),
      );

      expect(result['actingPic']!.value, _block);
      expect(result['loggedPic']!.value, FlightDuration.zero);
    });

    test('the candidate on a checkride logs PIC but does not act as it', () {
      final result = _evaluate(
        _flightWith(pilotCapacityFromFixture('skill_test_with_examiner')),
      );

      expect(result['loggedPic']!.value, _block);
      expect(result['actingPic']!.value, FlightDuration.zero);
    });
  });

  test(
    'student solo counts as PIC with the endorsement only, and says so while '
    'nobody has said',
    () {
      final solo = pilotCapacityFromFixture(
        'student_solo',
      ).copyWith(studentPilot: true);
      expect(solo.soloEndorsementHeld, isTrue);
      DerivedQuantity pic(bool? endorsed) => _evaluate(
        _flightWith(solo.copyWith(soloEndorsementHeld: endorsed)),
      )['loggedPic']!;
      expect(pic(true).creditable, isTrue);
      expect(pic(false).value, FlightDuration.zero);
      expect(pic(null).creditable, isFalse);
      expect(pic(null).explanation, contains('not recorded whether'));
    },
  );

  group('the safety pilot case, both seats', () {
    test('the flying pilot logs PIC, acts as PIC, and is not solo', () {
      final result = _evaluate(
        _flightWith(pilotCapacityFromFixture('safety_pilot')),
      );

      expect(result['loggedPic']!.value, _block);
      expect(result['actingPic']!.value, _block);
      expect(result['solo']!.value, FlightDuration.zero);
    });
  });

  group('mid-flight takeover', () {
    test(
      'logged PIC is exactly the manipulated portion, acting PIC is the whole flight',
      () {
        final result = _evaluate(
          _flightWith(pilotCapacityFromFixture('mid_flight_takeover')),
        );

        expect(result['loggedPic']!.value, const FlightDuration(45));
        expect(result['actingPic']!.value, _block);
      },
    );
  });

  group('dual received excludes an examiner', () {
    test('an examiner who actively flew is not "training received" — no '
        'fixture covers this, so it is asserted directly', () {
      // skill_test_with_examiner.yaml has influencedFlight: false, so it
      // cannot distinguish "examiner, not gated" from "gated on
      // InstructorCapacity.flightInstructor" — both give dualReceived: 0
      // there either way. This fixture is the one that can tell them
      // apart: an examiner who *did* influence the flight.
      const capacity = PilotCapacity(
        commandAuthority: false,
        soleManipulator: true,
        soleOccupant: false,
        multiPilotOperation: false,
        additionalCrewRequiredByRule: false,
        actingAsInstructor: false,
        actingAsExaminer: false,
        picusClaimed: false,
        picInterventionNotRequired: false,
        instructor: InstructorPresence(
          capacity: InstructorCapacity.flightExaminer,
          influencedFlight: true,
        ),
      );

      final result = _evaluate(_flightWith(capacity));

      expect(
        result['dualReceived']!.value,
        FlightDuration.zero,
        reason:
            '§61.51(h) is training received, not an examiner flying '
            'part of a checkride',
      );
    });
  });

  group('§61.51(e) and (f), beyond the shared fixtures', () {
    const base = PilotCapacity(
      commandAuthority: false,
      soleManipulator: false,
      soleOccupant: false,
      multiPilotOperation: false,
      additionalCrewRequiredByRule: false,
      actingAsInstructor: false,
      actingAsExaminer: false,
      picusClaimed: false,
      picInterventionNotRequired: false,
    );
    final twoPilot = _aircraft.copyWith(requiresMultiCrew: true);

    DerivedQuantity of(
      String name,
      PilotCapacity capacity, {
      Aircraft aircraft = _aircraft,
    }) => _evaluate(_flightWith(capacity), aircraft: aircraft)[name]!;

    test(
      '(e)(1)(i): a pilot not rated for the aircraft logs no PIC on dual',
      () {
        final dual = base.copyWith(soleManipulator: true);

        expect(of('loggedPic', dual).value, _block);
        expect(
          of('loggedPic', dual.copyWith(ratedForAircraft: false)).value,
          FlightDuration.zero,
        );
      },
    );

    test('says so when it had to assume the pilot was rated', () {
      final dual = base.copyWith(soleManipulator: true);

      expect(of('loggedPic', dual).explanation, contains('not recorded'));
      expect(
        of('loggedPic', dual.copyWith(ratedForAircraft: true)).explanation,
        isNot(contains('not recorded')),
      );
    });

    test('(e)(4): a student alone needs the solo endorsement', () {
      final solo = base.copyWith(
        commandAuthority: true,
        soleManipulator: true,
        soleOccupant: true,
        ratedForAircraft: false,
      );

      expect(
        of('loggedPic', solo.copyWith(soloEndorsementHeld: true)).value,
        _block,
      );
      expect(
        of('loggedPic', solo.copyWith(soloEndorsementHeld: false)).value,
        FlightDuration.zero,
      );
    });

    test('(e)(1)(iii): acting PIC logs PIC while the other pilot flies, only '
        'where two are required', () {
      final commanding = base.copyWith(
        commandAuthority: true,
        multiPilotOperation: true,
      );

      expect(of('loggedPic', commanding).value, FlightDuration.zero);
      expect(of('loggedPic', commanding, aircraft: twoPilot).value, _block);
      expect(
        of(
          'loggedPic',
          commanding.copyWith(additionalCrewRequiredByRule: true),
        ).value,
        _block,
      );
    });

    test('(e)(3): an instructor logs PIC without holding command', () {
      final instructing = base.copyWith(actingAsInstructor: true);

      expect(of('loggedPic', instructing).value, _block);
      expect(of('actingPic', instructing).value, FlightDuration.zero);
    });

    test('(f): SIC needs a required second pilot, not just two aboard', () {
      final right = base.copyWith(multiPilotOperation: true);

      expect(of('sic', right).value, FlightDuration.zero);
      expect(of('sic', right, aircraft: twoPilot).value, _block);
    });

    test('(f): SIC does not depend on who was flying', () {
      final flying = base.copyWith(soleManipulator: true);

      expect(of('sic', flying, aircraft: twoPilot).value, _block);
    });

    test('§91.109(c): a safety pilot logs only the hooded time, as SIC or, '
        'when acting as PIC, as PIC', () {
      const hooded = FlightDuration(40);
      final safety = base.copyWith(safetyPilotTime: hooded);

      expect(of('sic', safety).value, hooded);
      expect(of('loggedPic', safety).value, FlightDuration.zero);

      final inCommand = safety.copyWith(commandAuthority: true);
      expect(of('sic', inCommand).value, FlightDuration.zero);
      expect(of('loggedPic', inCommand).value, hooded);
    });

    test('(h)(2): training counts only once the instructor has signed', () {
      const instructor = InstructorPresence(
        capacity: InstructorCapacity.flightInstructor,
        influencedFlight: true,
        credentialNumber: '1234567CFI',
      );
      final dual = base.copyWith(instructor: instructor);

      for (final (signature, creditable) in const [
        (null, false),
        (Countersignature(status: CountersignatureStatus.pending), false),
        (Countersignature(status: CountersignatureStatus.refused), false),
        (Countersignature(status: CountersignatureStatus.signed), true),
      ]) {
        final result = of(
          'dualReceived',
          dual.copyWith(countersignature: signature),
        );
        expect(result.value, _block, reason: '$signature');
        expect(result.creditable, creditable, reason: '$signature');
      }
    });

    test('(j): nothing is logged in an aircraft without a qualifying '
        'airworthiness basis', () {
      final capacity = base.copyWith(
        commandAuthority: true,
        soleManipulator: true,
        soleOccupant: true,
      );
      final result = _evaluate(
        _flightWith(
          capacity,
        ).copyWith(airworthinessBasis: AirworthinessBasis.notQualifying),
      );

      for (final quantity in result.values) {
        expect(quantity.value, FlightDuration.zero);
        expect(quantity.explanation, contains('§61.51(j)'));
      }
    });

    test('§1.1: flight time starts at first movement under own power', () {
      final result = _evaluate(
        _flightWith(
          base.copyWith(soleManipulator: true),
        ).copyWith(ownPowerMovement: UtcInstant.utc(2026, 1, 1, 9, 10)),
      );

      expect(result['loggedPic']!.value, const FlightDuration(80));
    });
  });
}
