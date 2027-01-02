import 'dart:io';
import 'dart:math';

import 'package:easa_digital_log/data/sync/crypto/account_keys.dart';
import 'package:easa_digital_log/domain/model/aircraft.dart';
import 'package:easa_digital_log/domain/model/calendar_date.dart';
import 'package:easa_digital_log/domain/model/flight.dart';
import 'package:easa_digital_log/domain/model/flight_duration.dart';
import 'package:easa_digital_log/domain/model/pilot_capacity.dart';
import 'package:easa_digital_log/domain/model/utc_instant.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sodium/sodium_sumo.dart';

import '../../support/export_flight.dart';
import '../../support/sync_devices.dart';

/// Some of them logged without their times.
Flight _flight(Random random) {
  final flight = _timedFlight(random);
  return random.nextInt(4) > 0
      ? flight
      : flight.copyWith(
          offBlocks: null,
          onBlocks: null,
          recordedDate: CalendarDate(2026, 6, 1 + random.nextInt(28)),
          recordedTotal: const FlightDuration(90),
        );
}

Flight _timedFlight(Random random) => Flight(
  aircraftRegistration: 'any',
  route: ['EPWA', if (random.nextBool()) 'EPGD', 'EPKK'],
  prePlannedNavigation: false,
  offBlocks: UtcInstant.utc(2026, 6, 1 + random.nextInt(28), 10),
  onBlocks: UtcInstant.utc(2026, 7, 1, 11),
  capacity: const PilotCapacity(
    commandAuthority: true,
    soleManipulator: true,
    soleOccupant: true,
    multiPilotOperation: false,
    additionalCrewRequiredByRule: false,
    actingAsInstructor: false,
    actingAsExaminer: false,
    picusClaimed: false,
    picInterventionNotRequired: false,
  ),
  carryingPassengers: false,
  takeoffs: const CircuitCounts(dayFullStop: 1),
  landings: const CircuitCounts(dayFullStop: 1),
  ifrFlightPlanFiled: false,
  actualInstrumentTime: FlightDuration.zero,
  simulatedInstrumentTime: FlightDuration.zero,
  approaches: const [],
  holdingProceduresCount: 0,
  trackingPerformed: false,
  remarks: '${random.nextInt(1 << 30)}',
);

Aircraft _aircraft(Random random) => Aircraft(
  // Few enough to be entered on several devices.
  registration: 'SP-${random.nextInt(6)}',
  manufacturer: 'Cessna',
  model: random.nextInt(3) == 0 ? '172' : '152',
  category: AircraftCategory.aeroplane,
  engineType: EngineType.piston,
  engineCount: 1,
  operatingSurface: OperatingSurface.land,
  requiresMultiCrew: false,
);

/// One thing a pilot might do.
Future<void> _act(Device device, Random random) async {
  final flights = await device.db.select(device.db.flightsTable).get();
  final aircraft = await device.db.select(device.db.aircraftsTable).get();
  if (aircraft.isEmpty || random.nextInt(6) == 0) {
    final added = _aircraft(random);
    final same = await device.aircraft.findIdByRegistration(added.registration);
    await device.aircraft.upsert(added, id: same);
    return;
  }
  final plane = aircraft[random.nextInt(aircraft.length)];
  if (random.nextInt(8) == 0) {
    await device.aircraft.deleteIfUnused(plane.id);
    return;
  }
  if (flights.isEmpty || random.nextInt(4) == 0) {
    await device.flights.createDraft(_flight(random), aircraftId: plane.id);
    return;
  }
  final flight = flights[random.nextInt(flights.length)];
  final change = random.nextInt(3);
  if (flight.committedAt == null) {
    switch (change) {
      case 0:
        await exportFlight(device.db, flight.id);
      case 1:
        await device.flights.deleteDraft(flight.id);
      default:
        await device.flights.updateDraft(flight.id, _flight(random));
    }
  } else if (flight.tombstonedAt != null) {
    await device.flights.restore(flight.id);
  } else if (change == 0) {
    await device.flights.tombstone(flight.id);
  } else {
    await device.flights.updateCommitted(flight.id, _flight(random));
  }
}

/// Pilots doing anything, anywhere, syncing whenever: whatever the order, all
/// devices end up the same, and nothing about an exported flight is lost.
///
/// `SYNC_SEEDS=2000 flutter test test/data/sync/sync_random_test.dart` tries
/// more than the usual few, from the one in `SYNC_FROM` on.
void main() {
  final from = int.parse(Platform.environment['SYNC_FROM'] ?? '0');
  final seeds = int.parse(Platform.environment['SYNC_SEEDS'] ?? '25');

  test('$seeds random histories on three devices end the same', () async {
    final sodium = await SodiumSumoInit.init();
    final keys = AccountKeys.create(sodium, 'account-1');
    for (var seed = from; seed < from + seeds; seed++) {
      final random = Random(seed);
      final server = FakeSyncServer(
        locks: seed.isOdd ? (sodium: sodium, keys: keys) : null,
      );
      final devices = [
        for (var i = 0; i < 3; i++) Device(server, batchSize: 1 + seed % 7),
      ];
      try {
        for (final device in devices) {
          for (var i = random.nextInt(4); i > 0; i--) {
            await _act(device, random);
          }
          await device.join();
        }
        // Every version an exported flight ever had, by its remarks. The same
        // correction made on two devices is kept once.
        final versions = <String, Set<String>>{};
        Future<void> remember(Device device) async {
          for (final f
              in await device.db.select(device.db.flightsTable).get()) {
            if (f.committedAt == null) continue;
            final history = await device.flightReads.revisionHistory(f.id);
            (versions[f.id] ??= {}).addAll([
              for (final entry in history!.entries) entry.after.remarks,
            ]);
          }
        }

        for (var step = 0; step < 40; step++) {
          final device = devices[random.nextInt(3)];
          if (random.nextInt(3) == 0) {
            final other = devices[random.nextInt(3)];
            if (random.nextInt(3) == 0 && other != device) {
              server.beforeUpload = () => other.sync().then((_) {});
            }
            await device.sync();
          } else {
            await _act(device, random);
          }
          for (final conflict in await device.engine.conflicts()) {
            if (random.nextInt(4) == 0) {
              await device.engine.resolve(
                conflict.key,
                keepMine: random.nextBool(),
              );
            }
          }
          await remember(device);
        }

        server.beforeUpload = null;
        for (var round = 0; round < 6; round++) {
          for (final device in devices) {
            await device.sync();
            for (final conflict in await device.engine.conflicts()) {
              await device.engine.resolve(
                conflict.key,
                keepMine: random.nextBool(),
              );
            }
          }
        }
        await syncAll(devices);
        await expectSame(devices);

        for (final MapEntry(key: id, value: seen) in versions.entries) {
          final history = await devices.first.flightReads.revisionHistory(id);
          expect({
            for (final entry in history!.entries) entry.after.remarks,
          }, containsAll(seen));
          final times = [for (final e in history.entries) e.recordedAt];
          expect(times.toSet().length, times.length);
          // Each version follows from the one before it.
          final steps = history.entries.reversed.toList();
          for (var i = 1; i < steps.length; i++) {
            expect(steps[i].before, steps[i - 1].after);
          }
        }
      } catch (_) {
        printOnFailure('Seed $seed');
        rethrow;
      }
      for (final device in devices) {
        await device.db.close();
      }
    }
  }, timeout: Timeout.none);
}
