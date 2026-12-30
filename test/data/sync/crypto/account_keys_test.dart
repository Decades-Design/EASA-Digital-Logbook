import 'dart:convert';
import 'dart:typed_data';

import 'package:easa_digital_log/data/sync/crypto/account_keys.dart';
import 'package:easa_digital_log/data/sync/crypto/recovery_code.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sodium/sodium_sumo.dart';

void main() {
  late SodiumSumo sodium;
  late AccountKeys keys;

  setUpAll(() async => sodium = await SodiumSumoInit.init());
  setUp(() => keys = AccountKeys.create(sodium, 'account-1'));
  tearDown(() => keys.dispose());

  /// Through JSON, as a server would hold it.
  KeyLock stored(KeyLock lock) => KeyLock.fromJson(
    (jsonDecode(jsonEncode(lock.toJson())) as Map).cast<String, Object?>(),
  );

  test('the password opens the account key, and another does not', () {
    final lock = stored(keys.lockWithPassword('długie hasło 1').lock);
    final opened = AccountKeys.openWithPassword(
      sodium,
      'account-1',
      lock,
      'długie hasło 1',
    );
    expect(opened.export(), keys.export());
    expect(
      () => AccountKeys.openWithPassword(
        sodium,
        'account-1',
        lock,
        'długie hasło 2',
      ),
      throwsA(isA<WrongSecret>()),
    );
  });

  test('the recovery code opens it, and a new password then works while the '
      'data stays readable', () {
    final box = keys.seal(utf8.encode('flight'), ['id']);
    final code = RecoveryCode.random(sodium);
    final lock = stored(keys.lockWithCode(code).lock);

    final typed = RecoveryCode.tryParse(code.toString().toLowerCase())!;
    final opened = AccountKeys.openWithCode(sodium, 'account-1', lock, typed);
    final renewed = stored(opened.lockWithPassword('a new password').lock);
    final again = AccountKeys.openWithPassword(
      sodium,
      'account-1',
      renewed,
      'a new password',
    );
    expect(utf8.decode(again.unseal(box, ['id'])), 'flight');
    expect(
      () => AccountKeys.openWithCode(
        sodium,
        'account-1',
        lock,
        RecoveryCode.random(sodium),
      ),
      throwsA(isA<WrongSecret>()),
    );
  });

  test('a lock from another account does not open', () {
    final lock = keys.lockWithPassword('a long password').lock;
    expect(
      () => AccountKeys.openWithPassword(
        sodium,
        'account-2',
        lock,
        'a long password',
      ),
      throwsA(isA<WrongSecret>()),
    );
  });

  test('signing in gives the server the same secret each time, and nothing '
      'that opens the lock', () {
    final made = keys.lockWithPassword('a long password');
    final secret = AccountKeys.signInWithPassword(
      sodium,
      'a long password',
      salt: made.lock.salt,
      passes: made.lock.passes,
      memory: made.lock.memory,
    );
    expect(secret, made.signInSecret);
    // Used as the key to the box, as a dishonest server would try.
    final aead = sodium.crypto.aeadXChaCha20Poly1305IETF;
    expect(
      () => aead.decrypt(
        cipherText: made.lock.box.sublist(aead.nonceBytes),
        nonce: made.lock.box.sublist(0, aead.nonceBytes),
        key: sodium.secureCopy(secret),
        additionalData: utf8.encode('["password","account-1"]'),
      ),
      throwsA(isA<SodiumException>()),
    );

    final code = RecoveryCode.random(sodium);
    expect(
      AccountKeys.signInWithCode(sodium, code),
      keys.lockWithCode(code).signInSecret,
    );
  });

  test('a server cannot ask for less work, to guess the password', () {
    final lock = keys.lockWithPassword('a long password').lock;
    for (final (passes, memory) in [
      (1, lock.memory),
      (lock.passes, 8192),
      (lock.passes, 1 << 40),
      (1 << 30, lock.memory),
    ]) {
      expect(
        () => AccountKeys.signInWithPassword(
          sodium,
          'a long password',
          salt: lock.salt,
          passes: passes,
          memory: memory,
        ),
        throwsA(isA<WrongSecret>()),
      );
    }
  });

  test('a box opens only unchanged and where it belongs', () {
    final box = keys.seal(utf8.encode('flight'), ['id', 1]);
    expect(utf8.decode(keys.unseal(box, ['id', 1])), 'flight');
    expect(keys.seal(utf8.encode('flight'), ['id', 1]), isNot(box));
    final changed = Uint8List.fromList(box)..last ^= 1;
    for (final attempt in [
      () => keys.unseal(changed, ['id', 1]),
      () => keys.unseal(box, ['id', 2]),
      () => keys.unseal(box.sublist(0, 10), ['id', 1]),
      () => AccountKeys.create(sodium, 'account-1').unseal(box, ['id', 1]),
    ]) {
      expect(attempt, throwsA(isA<WrongSecret>()));
    }
  });

  // Every lock and record online depends on these staying the same. If this
  // fails, pilots can no longer read what they synced.
  test('what is stored today can always be opened', () {
    final fixed = AccountKeys.import(
      sodium,
      'account-1',
      Uint8List.fromList(List.generate(32, (i) => i)),
    );
    expect(
      fixed.recordId('flights', '01ABC'),
      'xZLtgN_3OwIBzSqabGJHKe5WOS2g_pja',
    );
    expect(
      utf8.decode(
        fixed.unseal(
          base64Decode(
            'OfjAaaTf/T+/M9ncQUUkOI01OlLHw5WXa94kJZlx7LKCaN41GD0mnp0Vckzn9g==',
          ),
          ['id'],
        ),
      ),
      'flight',
    );
    final password = KeyLock.fromJson(const {
      'salt': 'API3vtZv606jONOo+5bjyQ==',
      'passes': 3,
      'memory': 67108864,
      'box':
          '5H+DmgOnud85HBXmPmlVHGDxo5EmTUIVu4T2IsRH2avxZdRy4bubzYaLCqI5O+0tsx9nNtGHErBvm9ovZ9YyYEdRP5bvWJIR',
    });
    expect(
      AccountKeys.openWithPassword(
        sodium,
        'account-1',
        password,
        'correct horse',
      ).export(),
      fixed.export(),
    );
    final code = KeyLock.fromJson(const {
      'salt': '',
      'passes': 0,
      'memory': 0,
      'box':
          'CvqxBxwzmA4m3bMVhyFktwWzv5atdSMfZIMX6TvpTkcH199bTsVLygmcS/vuuE4n8u1XkZWHDjCtuZT29lTfikPmP+zuZk8H',
    });
    expect(
      AccountKeys.openWithCode(
        sodium,
        'account-1',
        code,
        RecoveryCode.tryParse('2SJ2-T3KV-8T9G-XA72-FM31-8NK9-5KET')!,
      ).export(),
      fixed.export(),
    );
  });
}
