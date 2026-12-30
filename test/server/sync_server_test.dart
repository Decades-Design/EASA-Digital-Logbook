import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:easa_digital_log/data/sync/crypto/account_keys.dart';
import 'package:easa_digital_log/data/sync/crypto/locked_sync_server.dart';
import 'package:easa_digital_log/data/sync/crypto/recovery_code.dart';
import 'package:easa_digital_log/data/sync/sync_engine.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sodium/sodium_sumo.dart';

import '../../tool/seed_dev_data.dart';
import '../support/sync_devices.dart';
import '../support/sync_test_server.dart';

/// The real server in server/, with the app's own locking and merging. Runs
/// only with POCKETBASE set to the PocketBase program: see server/README.md.
void main() {
  final program = Platform.environment['POCKETBASE'];

  group('the server', () {
    late SodiumSumo sodium;
    late SyncTestServer server;
    var pilots = 0;
    late String email;

    setUpAll(() async {
      sodium = await SodiumSumoInit.init();
      server = await SyncTestServer.start(program!);
    });
    tearDownAll(() => server.stop());
    setUp(() => email = 'pilot${++pilots}@example.com');

    Future<String> post(String path, Object body, {String? token}) async =>
        (await server.call('POST', path, body: body, token: token))['token']!
            as String;

    /// Signs in with a code from the pilot's inbox. Gives the token.
    Future<String> signInByEmail() async {
      final before = server.inbox.length;
      final asked = await server.call(
        'POST',
        '/api/collections/pilots/request-otp',
        body: {'email': email},
      );
      final mail = await server.mailTo(email, from: before);
      return post('/api/collections/pilots/auth-with-otp', {
        'otpId': asked['otpId'],
        'password': RegExp(r'\b\d{8}\b').firstMatch(mail)![0],
      });
    }

    Map<String, Object?> passwordPart(AccountKeys keys, String password) {
      final made = keys.lockWithPassword(password);
      return {
        'signInSecret': base64Encode(made.signInSecret),
        'passwordLock': made.lock.toJson(),
      };
    }

    /// Starts an online copy for whoever has [token]. Gives the new token.
    Future<String> create(
      String token,
      AccountKeys keys,
      String password,
      RecoveryCode code, {
      String? replaces,
    }) => post('/api/sync/logbooks', {
      'id': keys.account,
      'proof': base64Encode(keys.proof),
      ...passwordPart(keys, password),
      'codeLock': keys.lockWithCode(code).toJson(),
      'replaces': replaces,
    }, token: token);

    /// What a new device does with only email and password.
    Future<({String token, AccountKeys keys})> signIn(String password) async {
      final salt = await server.call(
        'POST',
        '/api/sync/password/salt',
        body: {'email': email},
      );
      final secret = base64Encode(
        AccountKeys.signInWithPassword(
          sodium,
          password,
          salt: base64Decode(salt['salt']! as String),
          passes: salt['passes']! as int,
          memory: salt['memory']! as int,
        ),
      );
      final token = await post('/api/collections/pilots/auth-with-password', {
        'identity': email,
        'password': secret,
      });
      final open = await server.call(
        'POST',
        '/api/sync/password/lock',
        body: {'signInSecret': secret},
        token: token,
      );
      return (
        token: token,
        keys: AccountKeys.openWithPassword(
          sodium,
          open['id']! as String,
          KeyLock.fromJson((open['lock']! as Map).cast()),
          password,
        ),
      );
    }

    Future<List<Map<String, Object?>>> logbooks(String token) async =>
        ((await server.call(
                  'GET',
                  '/api/sync/logbooks',
                  token: token,
                ))['logbooks']!
                as List)
            .cast();

    Device device(String token, AccountKeys keys, {int batchSize = 500}) =>
        Device(
          LockedSyncServer(TestConnection(server, token, keys), sodium, keys),
          batchSize: batchSize,
        );

    Future<void> fill(Device device, int flights) => seedDevFlights(
      device.db,
      flightCount: flights,
      years: 2,
      random: Random(flights),
    );

    Matcher refused(int status) =>
        throwsA(isA<Refused>().having((r) => r.status, 'status', status));

    test('a pilot signs up, and a second device gets the logbook', () async {
      final keys = AccountKeys.create(sodium);
      final code = RecoveryCode.random(sodium);
      final token = await create(
        await signInByEmail(),
        keys,
        'a long password',
        code,
      );
      final phone = device(token, keys);
      await fill(phone, 30);
      await phone.join();

      final second = await signIn('a long password');
      final computer = device(second.token, second.keys);
      await computer.join();
      await expectSame([phone, computer]);

      final flight =
          await (computer.db.select(computer.db.flightsTable)
                ..where((t) => t.committedAt.isNotNull())
                ..limit(1))
              .getSingle();
      await computer.flights.tombstone(flight.id);
      await syncAll([phone, computer]);
      await expectSame([phone, computer]);
      expect((await phone.sync()).sent, 0);
    });

    test('a forgotten password: a code by email, then the recovery code, and '
        'nothing is lost', () async {
      final keys = AccountKeys.create(sodium);
      final code = RecoveryCode.random(sodium);
      final old = await create(
        await signInByEmail(),
        keys,
        'the forgotten one',
        code,
      );
      final phone = device(old, keys);
      await fill(phone, 30);
      await phone.join();

      final token = await signInByEmail();
      final [logbook] = await logbooks(token);
      final opened = AccountKeys.openWithCode(
        sodium,
        logbook['id']! as String,
        KeyLock.fromJson((logbook['codeLock']! as Map).cast()),
        code,
      );
      await server.call(
        'PUT',
        '/api/sync/logbooks/${opened.account}/password',
        body: passwordPart(opened, 'the new one'),
        token: token,
        proof: base64Encode(opened.proof),
      );

      await expectLater(signIn('the forgotten one'), refused(400));
      final again = await signIn('the new one');
      final newPhone = device(again.token, again.keys);
      await newPhone.join();
      expect(await newPhone.records.readAll(), await phone.records.readAll());
      // Whoever was signed in with the old password no longer is.
      await expectLater(phone.sync(), refused(401));
      expect(
        await server.mailTo(email, from: server.inbox.length - 1),
        contains('password of your account was changed'),
      );
    });

    test('the email alone opens and changes nothing', () async {
      final keys = AccountKeys.create(sodium);
      final token = await create(
        await signInByEmail(),
        keys,
        'a long password',
        RecoveryCode.random(sodium),
      );
      final phone = device(token, keys);
      await fill(phone, 5);
      await phone.join();

      final thief = await signInByEmail();
      final guess = AccountKeys.create(sodium, keys.account);
      final path = '/api/sync/logbooks/${keys.account}';
      for (final (method, end, body) in [
        ('GET', 'records?after=0', null),
        (
          'POST',
          'records',
          {'expected': 0, 'epoch': '', 'records': <Object>[]},
        ),
        ('PUT', 'password', passwordPart(guess, 'my own password')),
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
            server.call(
              method,
              '$path/$end',
              body: body,
              token: thief,
              proof: proof,
            ),
            refused(403),
            reason: end,
          );
        }
      }
      // Nor is the key as locked with the password, to try passwords on.
      final [logbook] = await logbooks(thief);
      expect(logbook.keys, isNot(contains('passwordLock')));
      await expectLater(
        server.call(
          'POST',
          '/api/sync/password/lock',
          body: {'signInSecret': base64Encode(guess.proof)},
          token: thief,
        ),
        refused(403),
      );
      expect((await phone.sync()).conflicts, 0);
    });

    test('starting over keeps the old copy, which its code opens '
        'again', () async {
      final keys = AccountKeys.create(sodium);
      final code = RecoveryCode.random(sodium);
      final phone = device(
        await create(await signInByEmail(), keys, 'forgotten', code),
        keys,
      );
      await fill(phone, 20);
      await phone.join();

      final token = await signInByEmail();
      final newKeys = AccountKeys.create(sodium);
      final newCode = RecoveryCode.random(sodium);
      await expectLater(
        create(token, newKeys, 'another password', newCode),
        refused(409),
      );
      final newToken = await create(
        token,
        newKeys,
        'another password',
        newCode,
        replaces: keys.account,
      );
      expect(
        await server.mailTo(email, from: server.inbox.length - 1),
        contains('kept for 30 days'),
      );
      expect((await signIn('another password')).keys.account, newKeys.account);

      // The code turns up.
      final reopened = await server.call(
        'PUT',
        '/api/sync/logbooks/${keys.account}/password',
        body: passwordPart(keys, 'third password'),
        token: newToken,
        proof: base64Encode(keys.proof),
      );
      final found = device(reopened['token']! as String, keys);
      await found.join();
      expect(await found.records.readAll(), await phone.records.readAll());
      final all = await logbooks(reopened['token']! as String);
      expect(
        {for (final one in all) one['id']: one['closed'] != null},
        {keys.account: false, newKeys.account: true},
      );
    });

    test('one pilot never reaches another\'s logbook', () async {
      final keys = AccountKeys.create(sodium);
      await create(
        await signInByEmail(),
        keys,
        'a long password',
        RecoveryCode.random(sodium),
      );
      email = 'other-$email';
      final other = await create(
        await signInByEmail(),
        AccountKeys.create(sodium),
        'a long password',
        RecoveryCode.random(sodium),
      );
      // Even with the key.
      await expectLater(
        TestConnection(server, other, keys).download(after: 0),
        refused(403),
      );
      await expectLater(
        server.call('GET', '/api/sync/logbooks/${keys.account}/records'),
        refused(401),
      );
      for (final collection in ['pilots', 'logbooks', 'records', 'server']) {
        for (final token in [null, other]) {
          await expectLater(
            server.call(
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
      final keys = AccountKeys.create(sodium);
      await create(
        await signInByEmail(),
        keys,
        'a long password',
        RecoveryCode.random(sodium),
      );
      Future<Map<String, Object?>> ask(String path, String email) =>
          server.call('POST', path, body: {'email': email});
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
      await signInByEmail();
      await expectLater(
        server.call(
          'POST',
          '/api/collections/pilots/request-password-reset',
          body: {'email': email},
        ),
        refused(403),
      );
    });

    test('an upload is stored whole or not at all', () async {
      final keys = AccountKeys.create(sodium);
      final connection = TestConnection(
        server,
        await create(
          await signInByEmail(),
          keys,
          'a long password',
          RecoveryCode.random(sodium),
        ),
        keys,
      );
      LockedRecord record(String id) => LockedRecord(
        id: keys.recordId('flights', id),
        after: 0,
        box: keys.seal(utf8.encode(id), []),
      );
      await connection.download(after: 0);
      expect(
        await connection.upload(
          expectedSequence: 0,
          records: [record('a'), record('b')],
        ),
        2,
      );
      expect(
        await connection.upload(expectedSequence: 1, records: [record('c')]),
        isNull,
      );
      await expectLater(
        connection.upload(
          expectedSequence: 2,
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
          connection.upload(expectedSequence: 2, records: [record(id)]),
      ]);
      expect(both, unorderedEquals([3, null]));
      final now = await connection.download(after: 0);
      expect((now.sequence, now.records.length), (3, 3));
    });

    test('after a restore of the server the devices fill the gap', () async {
      final keys = AccountKeys.create(sodium);
      final token = await create(
        await signInByEmail(),
        keys,
        'a long password',
        RecoveryCode.random(sodium),
      );
      final phone = device(token, keys);
      final computer = device(token, keys);
      await fill(phone, 10);
      await phone.join();
      await computer.join();
      // Loses what was stored last, as a restored backup would.
      final rows =
          [
            for (final row in await server.rows('records'))
              if (row['logbook'] == keys.account) row,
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
        '/api/collections/logbooks/records/${keys.account}',
        {'sequence': rows.length - 4},
      );
      final [epoch] = await server.rows('server');
      await server.asSuperuser(
        'PATCH',
        '/api/collections/server/records/${epoch['id']}',
        {'epoch': 'restored'},
      );

      await syncAll([phone, computer]);
      await expectSame([phone, computer]);
      final tablet = device(token, keys);
      await tablet.join();
      await expectSame([phone, tablet]);
    });

    group('leaving', () {
      late AccountKeys keys;
      late String token;

      setUp(() async {
        keys = AccountKeys.create(sodium);
        token = await create(
          await signInByEmail(),
          keys,
          'a long password',
          RecoveryCode.random(sodium),
        );
        final phone = device(token, keys);
        await fill(phone, 5);
        await phone.join();
      });

      Future<(bool, bool, bool)> left() async => (
        (await server.rows('pilots')).any((row) => row['email'] == email),
        (await server.rows('logbooks')).any((row) => row['id'] == keys.account),
        (await server.rows(
          'records',
        )).any((row) => row['logbook'] == keys.account),
      );

      Future<void> daysLater(int days) async {
        final then = DateTime.now().toUtc().subtract(Duration(days: days));
        await server.asSuperuser(
          'PATCH',
          '/api/collections/logbooks/records/${keys.account}',
          {'closed': then.toIso8601String()},
        );
        await server.asSuperuser('POST', '/api/crons/cleanUp');
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }

      test('with the key deletes everything at once', () async {
        final answer = await server.call(
          'DELETE',
          '/api/sync/account',
          token: token,
          proof: base64Encode(keys.proof),
        );
        expect(answer['deleted'], isTrue);
        expect(await left(), (false, false, false));
      });

      test('without the key deletes it 30 days later', () async {
        final answer = await server.call(
          'DELETE',
          '/api/sync/account',
          token: await signInByEmail(),
        );
        expect(answer['deleted'], isFalse);
        expect(
          await server.mailTo(email, from: server.inbox.length - 1),
          contains('deleted in 30 days'),
        );
        await daysLater(29);
        expect(await left(), (true, true, true));
        await daysLater(31);
        final (_, logbook, records) = await left();
        expect((logbook, records), (false, false));
      });

      test('a thief who started over can\'t erase the old copy', () async {
        final mine = AccountKeys.create(sodium);
        final thief = await create(
          await signInByEmail(),
          mine,
          'the password of a thief',
          RecoveryCode.random(sodium),
          replaces: keys.account,
        );
        final answer = await server.call(
          'DELETE',
          '/api/sync/account',
          token: thief,
          proof: base64Encode(mine.proof),
        );
        expect(answer['deleted'], isFalse);
        expect(await left(), (true, true, true));
      });
    });

    test(
      '10,000 flights go up and down in a reasonable time',
      () async {
        final keys = AccountKeys.create(sodium);
        final token = await create(
          await signInByEmail(),
          keys,
          'a long password',
          RecoveryCode.random(sodium),
        );
        final phone = device(token, keys);
        final computer = device(token, keys);
        await fill(phone, 10000);
        for (final (step, run) in [
          ('First upload', () => phone.join()),
          ('First download', () => computer.join()),
          ('Nothing to sync', () => phone.sync()),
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
