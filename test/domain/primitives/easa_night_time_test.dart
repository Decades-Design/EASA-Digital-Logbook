// flutter_test re-exports test/group/expect from package:test_api, so plain
// Dart tests need no separate package:test dependency.
import 'package:easa_digital_log/domain/model/aerodrome.dart';
import 'package:easa_digital_log/domain/model/aerodrome_directory.dart';
import 'package:easa_digital_log/domain/model/flight.dart';
import 'package:easa_digital_log/domain/model/flight_duration.dart';
import 'package:easa_digital_log/domain/model/geo_coordinate.dart';
import 'package:easa_digital_log/domain/model/pilot_capacity.dart';
import 'package:easa_digital_log/domain/model/utc_instant.dart';
import 'package:easa_digital_log/domain/primitives/easa_night_time.dart';
import 'package:flutter_test/flutter_test.dart';

/// London, used throughout because `test/domain/model/solar_position_test.dart`
/// already validates civil twilight for this exact position against the US
/// Naval Observatory: 2024-06-21 02:55Z-21:09Z, 2024-12-21 07:24Z-16:34Z.
final _london = GeoCoordinate(latitude: 51.5074, longitude: -0.1278);

AerodromeDirectory _directoryWith(Map<String, GeoCoordinate> aerodromes) =>
    AerodromeDirectory([
      for (final entry in aerodromes.entries)
        Aerodrome(icaoCode: entry.key, name: entry.key, position: entry.value),
    ]);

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
  required List<String> route,
  required UtcInstant offBlocks,
  required UtcInstant onBlocks,
  UtcInstant? takeoff,
  UtcInstant? landing,
}) => Flight(
  aircraftRegistration: 'G-TEST',
  route: route,
  prePlannedNavigation: false,
  offBlocks: offBlocks,
  onBlocks: onBlocks,
  takeoff: takeoff,
  landing: landing,
  capacity: _capacity(),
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

void main() {
  final recordedAerodromes = _directoryWith({'KXXX': _london});

  group('night time the pilot recorded', () {
    // Wholly in daylight, so a computed figure would be zero.
    Flight recorded(int minutes, {List<String> route = const ['KXXX']}) =>
        _flight(
          route: route,
          offBlocks: UtcInstant.utc(2024, 6, 21, 10, 0),
          onBlocks: UtcInstant.utc(2024, 6, 21, 11, 30),
        ).copyWith(recordedNight: FlightDuration(minutes));

    test('is used instead of the computed figure', () {
      final night = easaNightTime(recorded(25), recordedAerodromes)['night']!;
      expect(night.value, const FlightDuration(25));
      expect(night.creditable, isTrue);
    });

    test('is used where no aerodrome could be resolved', () {
      final night = easaNightTime(
        recorded(25, route: const ['ZZZZ']),
        recordedAerodromes,
      )['night']!;
      expect(night.value, const FlightDuration(25));
      expect(night.creditable, isTrue);
    });

    test('of zero overrides a computed night', () {
      final flight = _flight(
        route: const ['KXXX'],
        offBlocks: UtcInstant.utc(2024, 12, 21, 20, 0),
        onBlocks: UtcInstant.utc(2024, 12, 21, 21, 0),
      );
      expect(
        easaNightTime(flight, recordedAerodromes)['night']!.value,
        const FlightDuration(60),
      );
      expect(
        easaNightTime(
          flight.copyWith(recordedNight: FlightDuration.zero),
          recordedAerodromes,
        )['night']!.value,
        FlightDuration.zero,
      );
    });

    test('longer than the flight is not credited', () {
      final night = easaNightTime(recorded(91), recordedAerodromes)['night']!;
      expect(night.creditable, isFalse);
    });

    // FCL.010 counts the pushback, §1.1 does not.
    test('of the whole flight after a pushback', () {
      final flight = recorded(
        90,
      ).copyWith(ownPowerMovement: UtcInstant.utc(2024, 6, 21, 10, 10));
      final night = easaNightTime(flight, recordedAerodromes)['night']!;
      expect(night.value, const FlightDuration(90));
      expect(night.creditable, isTrue);
    });
  });

  group(
    'easaNightTime — a stationary flight (departs and lands at London)',
    () {
      final aerodromes = _directoryWith({'EGXX': _london});

      test('wholly within daylight is zero night time', () {
        final flight = _flight(
          route: const ['EGXX', 'EGXX'],
          offBlocks: UtcInstant.utc(2024, 6, 21, 10, 0),
          onBlocks: UtcInstant.utc(2024, 6, 21, 11, 30),
        );

        final result = easaNightTime(flight, aerodromes);

        expect(result['night']?.value, FlightDuration.zero);
        expect(result['night']?.creditable, isTrue);
      });

      test('wholly within night is the full flight duration', () {
        // Civil twilight ends 21:09Z and begins again 02:55Z on this date —
        // 22:00Z to 23:00Z is well inside the fully-dark window.
        final flight = _flight(
          route: const ['EGXX', 'EGXX'],
          offBlocks: UtcInstant.utc(2024, 6, 21, 22, 0),
          onBlocks: UtcInstant.utc(2024, 6, 21, 23, 0),
        );

        final result = easaNightTime(flight, aerodromes);

        expect(result['night']?.value, const FlightDuration(60));
      });

      test('a flight crossing evening civil twilight splits correctly', () {
        // Civil twilight ends 16:34Z on the December solstice. A flight
        // 16:00Z-17:00Z should show roughly the first 34 minutes as day and
        // the last 26 as night.
        final flight = _flight(
          route: const ['EGXX', 'EGXX'],
          offBlocks: UtcInstant.utc(2024, 12, 21, 16, 0),
          onBlocks: UtcInstant.utc(2024, 12, 21, 17, 0),
        );

        final result = easaNightTime(flight, aerodromes);

        expect(result['night']?.value, isNot(FlightDuration.zero));
        expect(result['night']?.value, isNot(const FlightDuration(60)));
        expect(
          result['night']?.value.inMinutes,
          closeTo(26, 2),
          reason:
              '60 minutes minus the ~34 minutes still before civil '
              'twilight ends at 16:34Z',
        );
      });

      test('a flight crossing morning civil twilight splits correctly', () {
        // Civil twilight begins 07:24Z on the December solstice. A flight
        // 07:00Z-08:00Z should show roughly the first 24 minutes as night and
        // the last 36 as day.
        final flight = _flight(
          route: const ['EGXX', 'EGXX'],
          offBlocks: UtcInstant.utc(2024, 12, 21, 7, 0),
          onBlocks: UtcInstant.utc(2024, 12, 21, 8, 0),
        );

        final result = easaNightTime(flight, aerodromes);

        expect(
          result['night']?.value.inMinutes,
          closeTo(24, 2),
          reason: 'the ~24 minutes before civil twilight begins at 07:24Z',
        );
      });

      // FCL.010 counts flight time from first moving to coming to rest.
      test('taxiing in the dark counts, whatever the airborne times', () {
        final flight = _flight(
          route: const ['EGXX', 'EGXX'],
          offBlocks: UtcInstant.utc(2024, 6, 21, 22, 0),
          onBlocks: UtcInstant.utc(2024, 6, 21, 23, 0),
          takeoff: UtcInstant.utc(2024, 6, 21, 22, 10),
          landing: UtcInstant.utc(2024, 6, 21, 22, 50),
        );

        final result = easaNightTime(flight, aerodromes);

        expect(result['night']?.value, const FlightDuration(60));
      });
    },
  );

  group('easaNightTime — position resolution', () {
    test('an unresolvable route reports it rather than guessing', () {
      final flight = _flight(
        route: const ['ZZZZ', 'ZZZZ'],
        offBlocks: UtcInstant.utc(2024, 6, 21, 22, 0),
        onBlocks: UtcInstant.utc(2024, 6, 21, 23, 0),
      );

      final result = easaNightTime(flight, _directoryWith(const {}));

      expect(result['night']?.creditable, isFalse);
      expect(result['night']?.explanation, contains('cannot be computed'));
    });

    test('one resolvable endpoint is used for the whole flight', () {
      final aerodromes = _directoryWith({'EGXX': _london});
      final flight = _flight(
        route: const ['ZZZZ', 'EGXX'],
        offBlocks: UtcInstant.utc(2024, 6, 21, 10, 0),
        onBlocks: UtcInstant.utc(2024, 6, 21, 11, 0),
      );

      final result = easaNightTime(flight, aerodromes);

      expect(result['night']?.creditable, isTrue);
      expect(result['night']?.value, FlightDuration.zero);
    });

    test('position genuinely interpolates: a flight from an already-dark '
        'position toward a still-light one is neither wholly day nor '
        'wholly night', () {
      // Same latitude and date as the validated London figures, but 30
      // degrees of longitude either side — roughly two hours of local
      // solar time earlier (east) and later (west) than London.
      final east = GeoCoordinate(latitude: 51.5074, longitude: 30);
      final west = GeoCoordinate(latitude: 51.5074, longitude: -30);
      final aerodromes = _directoryWith({'EGEA': east, 'EGWE': west});

      // London's own civil twilight ends 21:09Z on this date; departing
      // from the east (already past its own, earlier twilight end) at
      // 20:00Z and arriving in the west (not yet at its own, later
      // twilight end) at 22:00Z should straddle the transition.
      final flight = _flight(
        route: const ['EGEA', 'EGWE'],
        offBlocks: UtcInstant.utc(2024, 6, 21, 20, 0),
        onBlocks: UtcInstant.utc(2024, 6, 21, 22, 0),
      );

      final result = easaNightTime(flight, aerodromes);

      expect(result['night']?.value, isNot(FlightDuration.zero));
      expect(result['night']?.value, isNot(const FlightDuration(120)));
    });
  });
}
