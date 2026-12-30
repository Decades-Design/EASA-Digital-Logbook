import 'dart:math';

import 'package:easa_digital_log/data/sync/crypto/account_keys.dart';
import 'package:easa_digital_log/data/sync/sync_engine.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sodium/sodium_sumo.dart';

import '../../tool/seed_dev_data.dart';
import '../support/sync_devices.dart';

/// Syncing a career's logbook. See large_logbook_test.dart for the limits.
void main() {
  test(
    '10,000 flights sync in a reasonable time',
    () async {
      final sodium = await SodiumSumoInit.init();
      final server = FakeSyncServer(
        locks: (sodium: sodium, keys: AccountKeys.create(sodium, 'account-1')),
      );
      final phone = Device(server);
      final computer = Device(server);
      await seedDevFlights(
        phone.db,
        flightCount: 10000,
        years: 30,
        random: Random(89),
      );

      Future<SyncResult> timed(
        String step,
        int limitMs,
        Future<SyncResult> Function() run,
      ) async {
        final watch = Stopwatch()..start();
        final result = await run();
        debugPrint('$step: ${watch.elapsedMilliseconds} ms (limit $limitMs)');
        expect(watch.elapsedMilliseconds, lessThan(limitMs), reason: step);
        return result;
      }

      await timed('First upload', 60000, phone.join);
      await timed('First download', 60000, computer.join);
      await expectSame([phone, computer]);
      final idle = await timed('Nothing to sync', 10000, phone.sync);
      expect(idle.sent, 0);
      final flight =
          await (phone.db.select(phone.db.flightsTable)
                ..where((t) => t.committedAt.isNotNull())
                ..limit(1))
              .getSingle();
      await phone.flights.setPrePlannedNavigation([
        flight.id,
      ], value: !flight.prePlannedNavigation);
      expect((await timed('One change sent', 10000, phone.sync)).sent, 1);
      expect(
        (await timed('One change received', 10000, computer.sync)).received,
        1,
      );
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
