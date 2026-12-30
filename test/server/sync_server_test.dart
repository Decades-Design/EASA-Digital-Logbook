import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:easa_digital_log/data/sync/crypto/account_keys.dart';
import 'package:easa_digital_log/data/sync/crypto/locked_sync_server.dart';
import 'package:easa_digital_log/data/sync/crypto/recovery_code.dart';
import 'package:easa_digital_log/data/sync/online/sync_account.dart';
import 'package:easa_digital_log/data/sync/online/sync_api.dart';
import 'package:easa_digital_log/data/sync/sync_engine.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sodium/sodium_sumo.dart';

import '../../tool/seed_dev_data.dart';
import '../support/memory_key_store.dart';
import '../support/sync_devices.dart';
import '../support/sync_test_server.dart';

/// The app's syncing against the real server in server/. Runs only with
/// POCKETBASE set to the PocketBase program: see server/README.md.
void main() {
  final program = Platform.environment['POCKETBASE'];

  group('the server', () {
    late SodiumSumo sodium;
    late SyncTestServer server;
    var pilots = 0;
    late String email;
    late DateTime now;

    setUpAll(() async {
      sodium = await SodiumSumoInit.init();
      server = await SyncTestServer.start(program!);
    });
    tearDownAll(() => server.stop());
    setUp(() {
      email = 'pilot${++pilots}@example.com';
      now = DateTime.now();
    });

    /// The app on one more device, with nobody signed in unless [store] says.
    Future<SyncAccount> app([
      MemoryKeyStore? store,
      MemoryKeyBackup? backup,
    ]) async {
      final account = SyncAccount(
        sodium,
        server.api,
        store ?? MemoryKeyStore(),
        now: () => now,
        backup: backup,
      );
      await account.load();
      return account;
    }

    /// With the code from the pilot's inbox.
    Future<EmailSignIn> byEmail(SyncAccount account) async {
      final before = server.inbox.length;
      final request = await account.requestCode(email);
      final mail = await server.mailTo(email, from: before);
      return account.enterCode(
        email,
        request,
        RegExp(r'\b\d{8}\b').firstMatch(mail)![0]!,
      );
    }

    /// A new pilot with [flights] online, on their first device.
    Future<({SyncAccount account, Device device, RecoveryCode code})> signUp({
      int flights = 5,
      String password = 'a long password',
      MemoryKeyStore? store,
    }) async {
      final account = await app(store);
      final code = account.newCode();
      await account.start(await byEmail(account), password, code);
      final device = Device(await account.server());
      await seedDevFlights(
        device.db,
        flightCount: flights,
        years: 2,
        random: Random(flights),
      );
      await device.join();
      return (account: account, device: device, code: code);
    }

    /// Checks that whoever is signed in with [account] gets [logbook].
    Future<void> expectReads(SyncAccount account, Device logbook) async {
      final device = Device(await account.server());
      await device.join();
      expect(await device.records.readAll(), await logbook.records.readAll());
    }

    AccountKeys keysIn(MemoryKeyStore store) {
      final saved = (jsonDecode(store.value!) as Map).cast<String, Object?>();
      return AccountKeys.import(
        sodium,
        saved['logbook']! as String,
        base64Decode(saved['key']! as String),
      );
    }

    String tokenIn(MemoryKeyStore store) =>
        (jsonDecode(store.value!) as Map)['token'] as String;

    Matcher refused(int status) =>
        throwsA(isA<SyncRefused>().having((r) => r.status, 'status', status));
    final wrong = throwsA(isA<WrongSecret>());
    final signInNeeded = throwsA(isA<SyncSignInNeeded>());

    /// The last email so far, which has to be to this test's pilot.
    Future<String> lastMail() =>
        server.mailTo(email, from: server.inbox.length - 1);

    test('a pilot signs up, and a second device gets the logbook', () async {
      final phone = await signUp(flights: 30);
      final second = await app();
      await second.signIn(' $email ', 'a long password');
      final computer = Device(await second.server());
      await computer.join();
      await expectSame([phone.device, computer]);

      final flight =
          await (computer.db.select(computer.db.flightsTable)
                ..where((t) => t.committedAt.isNotNull())
                ..limit(1))
              .getSingle();
      await computer.flights.tombstone(flight.id);
      await syncAll([phone.device, computer]);
      await expectSame([phone.device, computer]);
      expect((await phone.device.sync()).sent, 0);
    });

    test('a wrong code, password or email gets nowhere', () async {
      final phone = await signUp();
      final other = await app();
      final request = await other.requestCode(email);
      await expectLater(other.enterCode(email, request, '00000000'), wrong);
      await expectLater(other.signIn(email, 'another password'), wrong);
      await expectLater(other.signIn('x$email', 'a long password'), wrong);
      expect(other.email, isNull);
      expect(phone.account.signedIn, isTrue);
    });

    test('who is signed in is still there after a restart', () async {
      final store = MemoryKeyStore();
      final phone = await signUp(store: store);
      final restarted = await app(store);
      expect((restarted.email, restarted.signedIn), (email, true));
      await expectReads(restarted, phone.device);

      await restarted.signOut();
      expect((await app(store)).email, isNull);
      await expectLater(restarted.server(), signInNeeded);
    });

    test('a sign-in in use is renewed', () async {
      final store = MemoryKeyStore();
      final phone = await signUp(store: store);
      DateTime since() =>
          DateTime.parse((jsonDecode(store.value!) as Map)['since'] as String);
      final start = since();
      now = now.add(const Duration(days: 6));
      await phone.account.server();
      expect(since(), start);
      now = now.add(const Duration(days: 2));
      final renewed = await phone.account.server();
      expect(since().isAtSameMomentAs(now), isTrue);
      expect((await renewed.download(after: 0)).changes, isNotEmpty);
    });

    test('a forgotten password: a code by email, then the recovery code, and '
        'nothing is lost', () async {
      final phone = await signUp(flights: 30, password: 'the forgotten one');
      final newPhone = await app();
      final pilot = await byEmail(newPhone);
      await expectLater(
        newPhone.unlock(pilot, pilot.open!, newPhone.newCode(), 'the new one'),
        wrong,
      );
      await newPhone.unlock(pilot, pilot.open!, phone.code, 'the new one');
      await expectReads(newPhone, phone.device);
      expect(
        await lastMail(),
        contains('password of your account was changed'),
      );

      await expectLater(
        (await app()).signIn(email, 'the forgotten one'),
        wrong,
      );
      await (await app()).signIn(email, 'the new one');
    });

    test('a forgotten password: the key in the Google account opens the '
        'logbook, but only the one it belongs to', () async {
      final store = MemoryKeyStore();
      final first = await signUp(store: store);
      final google = MemoryKeyBackup();
      final phone = await app(store, google);

      google.safe = false;
      expect(await phone.saveKey(), isFalse);
      expect(google.value, isNull);
      google.safe = true;
      expect(await phone.saveKey(), isTrue);
      expect(await phone.isKeySaved(), isTrue);

      final newPhone = await app(null, google);
      final pilot = await byEmail(newPhone);
      expect(await newPhone.hasSavedKeyOf(pilot), isTrue);
      await newPhone.unlockWithSavedKey(pilot, 'the new one');
      await expectReads(newPhone, first.device);
      await (await app()).signIn(email, 'the new one');

      // Another pilot on the same phone.
      email = 'pilot${++pilots}@example.com';
      await signUp();
      final other = await app(null, google);
      final otherPilot = await byEmail(other);
      expect(await other.hasSavedKeyOf(otherPilot), isFalse);
      await expectLater(
        other.unlockWithSavedKey(otherPilot, 'the new one'),
        wrong,
      );
    });

    test('a forgotten password: a device with the key sets a new one, and the '
        'others sign in again', () async {
      final phone = await signUp();
      final computer = await app();
      await computer.signIn(email, 'a long password');
      final onComputer = Device(await computer.server());
      await onComputer.join();

      await phone.account.changePassword('the new one');
      await expectLater(onComputer.sync(), signInNeeded);
      expect((computer.email, computer.signedIn), (email, false));
      await expectLater(computer.changePassword('mine'), signInNeeded);
      // It has the key, so a code by email is enough there too.
      await computer.changePassword(
        'the newest one',
        pilot: await byEmail(computer),
      );
      expect(computer.signedIn, isTrue);
      await expectReads(computer, phone.device);
      await (await app()).signIn(email, 'the newest one');
    });

    test('a new recovery code replaces the old one', () async {
      final phone = await signUp();
      final code = phone.account.newCode();
      await phone.account.changeCode(code);
      final other = await app();
      final pilot = await byEmail(other);
      await expectLater(
        other.unlock(pilot, pilot.open!, phone.code, 'a new password'),
        wrong,
      );
      await other.unlock(pilot, pilot.open!, code, 'a new password');
      await expectReads(other, phone.device);
    });

    test('the email alone opens and changes nothing', () async {
      final store = MemoryKeyStore();
      final phone = await signUp(store: store);
      final id = keysIn(store).account;

      final before = server.inbox.length;
      final asked = await server.api.call(
        'POST',
        '/api/collections/pilots/request-otp',
        body: {'email': email},
      );
      final code = RegExp(
        r'\b\d{8}\b',
      ).firstMatch(await server.mailTo(email, from: before))![0];
      final thief =
          (await server.api.call(
                'POST',
                '/api/collections/pilots/auth-with-otp',
                body: {'otpId': asked['otpId'], 'password': code},
              ))['token']!
              as String;
      final guess = AccountKeys.create(sodium, id);
      final made = await guess.lockWithPassword('my own password');
      for (final (method, end, body) in [
        ('GET', 'records', null),
        (
          'POST',
          'records',
          {'expected': 0, 'epoch': '', 'records': <Object>[]},
        ),
        (
          'PUT',
          'password',
          {
            'signInSecret': base64Encode(made.signInSecret),
            'passwordLock': made.lock.toJson(),
          },
        ),
        (
          'PUT',
          'code',
          {
            'codeLock': guess
                .lockWithCode(RecoveryCode.random(sodium))
                .toJson(),
          },
        ),
      ]) {
        for (final proof in [null, base64Encode(guess.proof)]) {
          await expectLater(
            server.api.call(
              method,
              '/api/sync/logbooks/$id/$end',
              body: body,
              token: thief,
              proof: proof,
            ),
            refused(403),
            reason: end,
          );
        }
      }
      // Nor does it get the key as locked with the password, to try passwords
      // on.
      final list = await server.api.call(
        'GET',
        '/api/sync/logbooks',
        token: thief,
      );
      expect(
        ((list['logbooks']! as List).single as Map).keys,
        isNot(contains('passwordLock')),
      );
      await expectLater(
        server.api.call(
          'POST',
          '/api/sync/password/lock',
          body: {'signInSecret': base64Encode(guess.proof)},
          token: thief,
        ),
        refused(403),
      );
      expect((await phone.device.sync()).conflicts, 0);
    });

    test('starting over keeps the old copy, which its code opens '
        'again', () async {
      final phone = await signUp(flights: 20, password: 'forgotten');
      final other = await app();
      final pilot = await byEmail(other);
      final newCode = other.newCode();
      await expectLater(
        other.start(pilot, 'another password', newCode),
        throwsA(isA<SyncAlreadyStarted>()),
      );
      await other.start(pilot, 'another password', newCode, replace: true);
      expect(await lastMail(), contains('kept for 30 days'));
      expect(
        (await (await other.server()).download(after: 0)).changes,
        isEmpty,
      );
      // The old phone has to sign in again, and then sees it is another one.
      await expectLater(phone.device.sync(), signInNeeded);
      await phone.account.signIn(email, 'another password');
      final onPhone = await phone.account.server();
      await expectLater(
        phone.device.engine.sync(onPhone),
        throwsA(isA<SyncJoinNeeded>()),
      );

      // The code turns up.
      final found = await app();
      final again = await byEmail(found);
      expect(again.logbooks, hasLength(2));
      final old = again.logbooks.singleWhere((copy) => copy.closed != null);
      await found.unlock(again, old, phone.code, 'third password');
      await expectReads(found, phone.device);
      final now = await byEmail(found);
      expect(now.open!.id, old.id);
    });

    test('a device whose copy was replaced hears of it', () async {
      final store = MemoryKeyStore();
      final phone = await signUp(store: store);
      final keys = keysIn(store);
      final other = await app();
      await other.start(
        await byEmail(other),
        'another password',
        other.newCode(),
        replace: true,
      );
      final otherStore = MemoryKeyStore();
      await (await app(otherStore)).signIn(email, 'another password');
      await expectLater(
        OnlineLogbook(
          server.api,
          id: keys.account,
          token: tokenIn(otherStore),
          proof: base64Encode(keys.proof),
        ).download(after: 0),
        throwsA(isA<SyncReplaced>()),
      );
      expect(phone.account.email, email);
    });

    test('one pilot never reaches another\'s logbook', () async {
      final store = MemoryKeyStore();
      await signUp(store: store);
      final keys = keysIn(store);
      email = 'other-$email';
      final otherStore = MemoryKeyStore();
      await signUp(store: otherStore);
      final other = tokenIn(otherStore);
      OnlineLogbook connect(String token) => OnlineLogbook(
        server.api,
        id: keys.account,
        token: token,
        proof: base64Encode(keys.proof),
      );
      // Even with the key.
      await expectLater(connect(other).download(after: 0), refused(403));
      await expectLater(connect('').download(after: 0), signInNeeded);
      for (final collection in ['pilots', 'logbooks', 'records', 'server']) {
        for (final token in [null, other]) {
          await expectLater(
            server.api.call(
              'GET',
              '/api/collections/$collection/records',
              token: token,
            ),
            refused(403),
            reason: collection,
          );
        }
      }
    });

    test('the server never says whether an email has an account', () async {
      await signUp();
      Future<Map<String, Object?>> ask(String path, String email) =>
          server.api.call('POST', path, body: {'email': email});
      final unknown = 'nobody$pilots@example.com';
      final salt = await ask('/api/sync/password/salt', unknown);
      expect(await ask('/api/sync/password/salt', unknown), salt);
      final known = await ask('/api/sync/password/salt', email);
      expect(salt.keys.toSet(), known.keys.toSet());
      expect(
        (salt['salt']! as String).length,
        (known['salt']! as String).length,
      );
      expect(
        (salt['passes'], salt['memory']),
        (known['passes'], known['memory']),
      );
      expect(
        (await ask('/api/collections/pilots/request-otp', unknown)).keys,
        (await ask('/api/collections/pilots/request-otp', email)).keys,
      );
    });

    test('PocketBase\'s own password reset is off', () async {
      await signUp();
      await expectLater(
        server.api.call(
          'POST',
          '/api/collections/pilots/request-password-reset',
          body: {'email': email},
        ),
        refused(403),
      );
    });

    test('an upload is stored whole or not at all', () async {
      final store = MemoryKeyStore();
      await signUp(flights: 1, store: store);
      final keys = keysIn(store);
      final logbook = OnlineLogbook(
        server.api,
        id: keys.account,
        token: tokenIn(store),
        proof: base64Encode(keys.proof),
      );
      LockedRecord record(String id) => LockedRecord(
        id: keys.recordId('flights', id),
        after: 0,
        box: keys.seal(utf8.encode(id), []),
      );
      final start = (await logbook.download(after: 0)).sequence;
      expect(
        await logbook.upload(
          expectedSequence: start,
          records: [record('a'), record('b')],
        ),
        start + 2,
      );
      expect(
        await logbook.upload(
          expectedSequence: start + 1,
          records: [record('c')],
        ),
        isNull,
      );
      await expectLater(
        logbook.upload(
          expectedSequence: start + 2,
          records: [
            record('c'),
            LockedRecord(id: 'bad', after: 2, box: record('d').box),
          ],
        ),
        refused(400),
      );
      // Two devices at once: one of them has to look again.
      final both = await Future.wait([
        for (final id in ['e', 'f'])
          logbook.upload(expectedSequence: start + 2, records: [record(id)]),
      ]);
      expect(both, unorderedEquals([start + 3, null]));
      final now = await logbook.download(after: start);
      expect((now.sequence, now.records.length), (start + 3, 3));
    });

    test('after a restore of the server the devices fill the gap', () async {
      final store = MemoryKeyStore();
      final phone = await signUp(flights: 10, store: store);
      final id = keysIn(store).account;
      final computer = Device(await phone.account.server());
      await computer.join();
      // Loses what was stored last, as a restored backup would.
      final rows =
          [
            for (final row in await server.rows('records'))
              if (row['logbook'] == id) row,
          ]..sort(
            (a, b) => (a['sequence']! as int).compareTo(b['sequence']! as int),
          );
      for (final row in rows.skip(rows.length - 4)) {
        await server.asSuperuser(
          'DELETE',
          '/api/collections/records/records/${row['id']}',
        );
      }
      await server.asSuperuser(
        'PATCH',
        '/api/collections/logbooks/records/$id',
        {'sequence': rows.length - 4},
      );
      final [epoch] = await server.rows('server');
      await server.asSuperuser(
        'PATCH',
        '/api/collections/server/records/${epoch['id']}',
        {'epoch': 'restored'},
      );

      await syncAll([phone.device, computer]);
      await expectSame([phone.device, computer]);
      await expectReads(phone.account, phone.device);
    });

    group('leaving', () {
      late SyncAccount account;
      late String id;

      setUp(() async {
        final store = MemoryKeyStore();
        account = (await signUp(store: store)).account;
        id = keysIn(store).account;
      });

      Future<(bool, bool, bool)> left() async => (
        (await server.rows('pilots')).any((row) => row['email'] == email),
        (await server.rows('logbooks')).any((row) => row['id'] == id),
        (await server.rows('records')).any((row) => row['logbook'] == id),
      );

      Future<void> daysLater(int days) async {
        final then = DateTime.now().toUtc().subtract(Duration(days: days));
        await server.asSuperuser(
          'PATCH',
          '/api/collections/logbooks/records/$id',
          {'closed': then.toIso8601String()},
        );
        await server.asSuperuser('POST', '/api/crons/cleanUp');
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }

      test('with the key deletes everything at once', () async {
        expect(await account.delete(), isTrue);
        expect(await left(), (false, false, false));
        expect(account.email, isNull);
      });

      test('without the key deletes it 30 days later', () async {
        final other = await app();
        expect(await other.delete(pilot: await byEmail(other)), isFalse);
        expect(await lastMail(), contains('deleted in 30 days'));
        await daysLater(29);
        expect(await left(), (true, true, true));
        await daysLater(31);
        final (_, logbook, records) = await left();
        expect((logbook, records), (false, false));
      });

      test('a thief who started over can\'t erase the old copy', () async {
        final thief = await app();
        await thief.start(
          await byEmail(thief),
          'the password of a thief',
          thief.newCode(),
          replace: true,
        );
        expect(await thief.delete(), isFalse);
        expect(await left(), (true, true, true));
      });
    });

    test(
      '10,000 flights go up and down in a reasonable time',
      () async {
        final account = await app();
        await account.start(
          await byEmail(account),
          'a long password',
          account.newCode(),
        );
        final phone = Device(await account.server());
        final computer = Device(await account.server());
        await seedDevFlights(
          phone.db,
          flightCount: 10000,
          years: 30,
          random: Random(89),
        );
        for (final (step, run) in [
          ('First upload', phone.join),
          ('First download', computer.join),
          ('Nothing to sync', phone.sync),
        ]) {
          final watch = Stopwatch()..start();
          final SyncResult result = await run();
          debugPrint('$step: ${watch.elapsedMilliseconds} ms, $result');
          expect(watch.elapsed, lessThan(const Duration(minutes: 1)));
        }
        await expectSame([phone, computer]);
      },
      timeout: const Timeout(Duration(minutes: 3)),
    );
  }, skip: program == null ? 'POCKETBASE is not set' : null);
}
