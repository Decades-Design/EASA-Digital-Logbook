import 'dart:io';
import 'dart:math';

import 'package:easa_digital_log/data/repositories/flight_repository_drift.dart';
import 'package:easa_digital_log/data/sync/logbook_records.dart';
import 'package:easa_digital_log/ui/sync/sync_controller.dart';
import 'package:easa_digital_log/ui/sync/sync_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../tool/seed_dev_data.dart';
import '../support/memory_key_store.dart';
import '../support/sync_app.dart';
import '../support/sync_test_server.dart';

/// The syncing screens against the real server in server/, the way a pilot
/// goes through them. Runs only with POCKETBASE set: see server/README.md.
void main() {
  final program = Platform.environment['POCKETBASE'];

  testWidgets(
    'a pilot turns syncing on, adds a device, settles a clash, forgets the '
    'password and leaves',
    (tester) async {
      // Widget tests answer every request with 400 otherwise.
      HttpOverrides.global = null;
      final server = (await tester.runAsync(
        () => SyncTestServer.start(program!),
      ))!;
      addTearDown(() => tester.runAsync(server.stop));
      const email = 'pilot@example.com';

      // What two of the phones share, being set up with the same one.
      final google = MemoryKeyBackup();

      Future<SyncApp> device([MemoryKeyBackup? backup]) => SyncApp.start(
        tester,
        overrides: [
          syncAddressProvider.overrideWithValue(Uri.parse(server.url)),
          keyStoreProvider.overrideWithValue(MemoryKeyStore()),
          keyBackupProvider.overrideWithValue(backup),
        ],
      );
      Future<Map<Object, String>> logbook(SyncApp app) async =>
          (await tester.runAsync(LogbookRecords(app.db).readAll))!;
      Future<void> enterEmailedCode(SyncApp app) async {
        final before = server.inbox.length;
        await app.tap('Send the code');
        await app.waitFor(find.text('Send another code'));
        final mail = (await tester.runAsync(
          () => server.mailTo(email, from: before),
        ))!;
        await app.type('Code', RegExp(r'\b\d{8}\b').firstMatch(mail)![0]!);
        await app.tap('Continue');
      }

      final synced = find.text('Synced just now');

      // ---- A new account
      final phone = await device(google);
      await tester.runAsync(
        () => seedDevFlights(
          phone.db,
          flightCount: 12,
          years: 1,
          random: Random(12),
        ),
      );
      await phone.show(const SyncScreen());
      await phone.tap('Create an account');
      await phone.tap('Send the code');
      expect(find.text('Enter your email address.'), findsOneWidget);
      await phone.type('Email', email);
      await enterEmailedCode(phone);
      await phone.type('New password', 'too short');
      await phone.tap('Continue');
      expect(find.textContaining('at least 12 characters.'), findsOneWidget);
      await phone.type('New password', 'glider teapot rain');
      await phone.tap('Continue');
      final shown = find.byType(SelectableText);
      await phone.waitFor(shown);
      final code = tester.widget<SelectableText>(shown).data!;
      const lastFour = 'Its last four characters, to show that you kept it';
      await phone.type(lastFour, 'ABCD');
      await phone.tap('Turn on syncing');
      expect(
        find.text('Those are not its last four characters.'),
        findsOneWidget,
      );
      await phone.type(lastFour, code.substring(code.length - 4).toLowerCase());
      await phone.tap('Turn on syncing');
      await phone.waitFor(synced);
      expect(phone.sync.problem, isNull);

      // ---- An empty second device gets everything without being asked
      final tablet = await device();
      await tablet.show(const SyncScreen());
      await tablet.tap('Sign in');
      await tablet.type('Email', email);
      await tablet.type('Password', 'not the password');
      await tablet.tap('Sign in');
      await tablet.waitFor(find.text('The email or the password is wrong.'));
      await tablet.type('Password', 'glider teapot rain');
      await tablet.tap('Sign in');
      await tablet.waitFor(synced);
      expect(await logbook(tablet), await logbook(phone));

      // ---- The same flight changed on both
      final flight = await tester.runAsync(
        () async =>
            (await (phone.db.select(phone.db.flightsTable)
                      ..where((t) => t.committedAt.isNull())
                      ..limit(1))
                    .get())
                .first,
      );
      Future<void> change(SyncApp app, {required bool planned}) =>
          tester.runAsync(
            () => DriftFlightRepository(
              app.db,
            ).setPrePlannedNavigation([flight!.id], value: planned),
          );
      await change(phone, planned: !flight!.prePlannedNavigation);
      await tester.runAsync(() async {
        await (tablet.db.update(
          tablet.db.flightsTable,
        )..where((t) => t.id.equals(flight.id))).write(
          flight.toCompanion(false).copyWith(remarks: const .new('Bumpy')),
        );
      });
      await phone.show(const SyncScreen());
      await phone.tap('Sync now');
      await phone.until(() => !phone.sync.running);
      await tablet.show(const SyncScreen());
      await tablet.tap('Sync now');
      final clash = find.textContaining('1 entry was changed on two devices.');
      await tablet.waitFor(clash);
      await tester.tap(clash);
      await tablet.waitFor(find.text('Bumpy'));
      expect(find.text('Pre-planned navigation'), findsOneWidget);
      await tablet.tap('Keep this device’s version');
      await tablet.waitFor(find.text('There is nothing left to choose.'));
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      await tablet.tap('Sync now');
      await tablet.until(() => tablet.sync.status.waiting == 0);
      await phone.show(const SyncScreen());
      await phone.tap('Sync now');
      await phone.until(() => !phone.sync.running);
      expect(await logbook(phone), await logbook(tablet));
      expect(
        (await logbook(phone)).values.where((text) => text.contains('Bumpy')),
        hasLength(1),
      );

      // ---- A forgotten password, on a device with its own flights
      final newPhone = await device();
      await tester.runAsync(
        () => seedDevFlights(
          newPhone.db,
          flightCount: 3,
          years: 1,
          random: Random(3),
        ),
      );
      await newPhone.show(const SyncScreen());
      await newPhone.tap('Sign in');
      await newPhone.type('Email', email);
      await newPhone.tap('I forgot my password');
      await enterEmailedCode(newPhone);
      await newPhone.type('Recovery code', code.toLowerCase());
      await newPhone.type('New password', 'another teapot rain');
      await newPhone.tap('Open my logbook');
      await newPhone.waitFor(find.text('Two logbooks'));
      await newPhone.waitFor(
        find.textContaining('Online there are 12 flights'),
      );
      await newPhone.tap('Use the online logbook');
      await newPhone.tap('Continue');
      await newPhone.waitFor(synced);
      expect(await logbook(newPhone), await logbook(phone));

      // ---- That signed the others out
      await phone.show(const SyncScreen());
      await phone.tap('Sync now');
      await phone.waitFor(find.textContaining('You have been signed out'));
      await phone.tap('Sign in');
      await phone.type('Password', 'another teapot rain');
      await phone.tap('Sign in');
      await phone.waitFor(synced);

      // ---- Forgotten once more, on a phone that got the key from Google
      final lastPhone = await device(google);
      await lastPhone.show(const SyncScreen());
      await lastPhone.tap('Sign in');
      await lastPhone.type('Email', email);
      await lastPhone.tap('I forgot my password');
      await enterEmailedCode(lastPhone);
      await lastPhone.waitFor(
        find.textContaining('was in your Google account'),
      );
      expect(find.text('Recovery code'), findsNothing);
      await lastPhone.type('New password', 'a third teapot rain');
      await lastPhone.tap('Save the new password');
      await lastPhone.waitFor(synced);
      expect(await logbook(lastPhone), await logbook(phone));

      await phone.show(const SyncScreen());
      await phone.tap('Sync now');
      await phone.waitFor(find.textContaining('You have been signed out'));
      await phone.tap('Sign in');
      await phone.type('Password', 'a third teapot rain');
      await phone.tap('Sign in');
      await phone.waitFor(synced);

      // ---- The key out of the Google account, and in again
      final keySwitch = find.byType(Switch);
      bool isOn() => tester.widget<Switch>(keySwitch).value;
      await phone.until(isOn);
      await tester.tap(keySwitch);
      await phone.tap('Remove');
      await phone.until(() => !isOn());
      expect(google.value, isNull);
      google.safe = false;
      await tester.tap(keySwitch);
      await phone.waitFor(find.textContaining('needs a screen lock'));
      expect((google.value, isOn()), (null, false));
      google.safe = true;
      await tester.tap(keySwitch);
      await phone.until(isOn);
      expect(google.value, isNotNull);

      // ---- Leaving
      final before = await logbook(phone);
      await phone.tap('Delete your account');
      await phone.tap('Delete the account');
      await phone.waitFor(find.text('Create an account'));
      expect(await logbook(phone), before);
      expect(google.value, isNull);
      expect(await tester.runAsync(() => server.rows('pilots')), isEmpty);
      for (final app in [phone, tablet, newPhone, lastPhone]) {
        await app.close();
      }
    },
    skip: program == null,
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
