import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:sodium/sodium_sumo.dart';

import 'recovery_code.dart';

/// The password or recovery code doesn't open this lock, or the lock was
/// changed. The two can't be told apart.
class WrongSecret implements Exception {}

/// The account key locked with a password or a recovery code. Safe for a
/// server to hold: only the password or code opens it.
class KeyLock {
  const KeyLock({
    required this.salt,
    required this.passes,
    required this.memory,
    required this.box,
  });

  factory KeyLock.fromJson(Map<String, Object?> json) => KeyLock(
    salt: base64Decode(json['salt']! as String),
    passes: json['passes']! as int,
    memory: json['memory']! as int,
    box: base64Decode(json['box']! as String),
  );

  Map<String, Object?> toJson() => {
    'salt': base64Encode(salt),
    'passes': passes,
    'memory': memory,
    'box': base64Encode(box),
  };

  final Uint8List salt;

  /// How much work Argon2id does per guess: passes over [memory] bytes. Both 0
  /// for a recovery code, which nobody can guess anyway.
  final int passes;
  final int memory;

  final Uint8List box;
}

/// A new [KeyLock], and what proves to the server that the person signing in
/// knows the same password. The server can't get to the password from it.
typedef NewKeyLock = ({KeyLock lock, Uint8List signInSecret});

/// A password after Argon2id, which makes every guess at it slow.
class StretchedPassword {
  StretchedPassword._(this._master, this.signInSecret);

  /// [salt], [passes] and [memory] are those of the pilot's [KeyLock], which the
  /// server gives before anyone signs in. Throws [WrongSecret] if they are not
  /// what this app would have chosen.
  static Future<StretchedPassword> from(
    SodiumSumo sodium,
    String password, {
    required Uint8List salt,
    required int passes,
    required int memory,
  }) async {
    // A dishonest server could ask for next to no work, to make the password
    // easy to guess from what it is sent, or for so much that the app never
    // comes back.
    if (salt.length != sodium.crypto.pwhash.saltBytes ||
        passes < AccountKeys.newPasses ||
        memory < AccountKeys.newMemory ||
        passes > 20 ||
        memory > 1024 * 1024 * 1024) {
      throw WrongSecret();
    }
    // Takes long enough to freeze the screen. A browser has no isolates.
    final bytes = kIsWeb
        ? _stretch(sodium, password, salt, passes, memory)
        : await Isolate.run(
            () async => _stretch(
              await SodiumSumoInit.init(),
              password,
              salt,
              passes,
              memory,
            ),
          );
    final master = sodium.secureCopy(bytes);
    bytes.fillRange(0, bytes.length, 0);
    final signIn = AccountKeys._derive(sodium, master, 2);
    final secret = signIn.extractBytes();
    signIn.dispose();
    return StretchedPassword._(master, secret);
  }

  static Uint8List _stretch(
    SodiumSumo sodium,
    String password,
    Uint8List salt,
    int passes,
    int memory,
  ) {
    final key = sodium.crypto.pwhash(
      outLen: 32,
      password: password.toCharArray(),
      salt: salt,
      opsLimit: passes,
      memLimit: memory,
      alg: CryptoPwhashAlgorithm.argon2id13,
    );
    final bytes = key.extractBytes();
    key.dispose();
    return bytes;
  }

  /// One key derived from this opens the lock, and another is [signInSecret],
  /// so that knowing one doesn't give the other.
  final SecureKey _master;

  /// What the server asks for to sign in.
  final Uint8List signInSecret;

  void dispose() => _master.dispose();
}

/// The key to everything a pilot syncs, in the forms it is used and kept.
///
/// It is random and stays the same when the password changes, so a pilot who
/// forgot theirs loses nothing as long as one copy can still be opened. Nobody
/// else, the server included, ever has it unlocked.
class AccountKeys {
  AccountKeys._(this._sodium, this.account, this._key)
    : _records = _derive(_sodium, _key, 1),
      _ids = _derive(_sodium, _key, 2);

  /// Makes the key of a new account, by default one with a new name.
  factory AccountKeys.create(SodiumSumo sodium, [String? account]) =>
      AccountKeys._(
        sodium,
        account ?? newName(sodium),
        sodium.secureRandom(32),
      );

  /// The key as [export] gave it.
  factory AccountKeys.import(
    SodiumSumo sodium,
    String account,
    Uint8List bytes,
  ) => AccountKeys._(sodium, account, sodium.secureCopy(bytes));

  /// Throws [WrongSecret] if [password] doesn't open [lock].
  factory AccountKeys.openWithPassword(
    SodiumSumo sodium,
    String account,
    KeyLock lock,
    StretchedPassword password,
  ) => _open(sodium, account, lock, 'password', password._master);

  /// Throws [WrongSecret] if [code] doesn't open [lock].
  factory AccountKeys.openWithCode(
    SodiumSumo sodium,
    String account,
    KeyLock lock,
    RecoveryCode code,
  ) {
    final master = _ofCode(sodium, code);
    try {
      return _open(sodium, account, lock, 'code', master);
    } finally {
      master.dispose();
    }
  }

  /// A random name of the kind the server gives its records.
  static String newName(Sodium sodium) => [
    for (var i = 0; i < 15; i++)
      _nameLetters[sodium.randombytes.uniform(_nameLetters.length)],
  ].join();
  static const _nameLetters = 'abcdefghijklmnopqrstuvwxyz0123456789';

  final SodiumSumo _sodium;

  /// The account the key belongs to. Bound into everything it locks.
  final String account;
  final SecureKey _key;
  final SecureKey _records;
  final SecureKey _ids;

  /// Argon2id's work for a new password lock: more than OWASP's minimum (19
  /// MiB, 2 passes), and little enough for a browser and an older phone. Kept
  /// in each lock, so raising it doesn't shut anyone out.
  static const int newPasses = 3;
  static const int newMemory = 64 * 1024 * 1024;

  /// The key itself, for the phone's own key store and for nothing else.
  Uint8List export() => _key.extractBytes();

  Future<NewKeyLock> lockWithPassword(String password) =>
      _lockStretched('password', password);

  /// For a device the pilot is adding, which shows [code].
  Future<KeyLock> lockForDevice(DeviceCode code) async =>
      (await _lockStretched('device', code.symbols)).lock;

  /// Throws [WrongSecret] if [lock] was made with another code.
  static Future<AccountKeys> openForDevice(
    SodiumSumo sodium,
    String account,
    KeyLock lock,
    DeviceCode code,
  ) async {
    final stretched = await StretchedPassword.from(
      sodium,
      code.symbols,
      salt: lock.salt,
      passes: lock.passes,
      memory: lock.memory,
    );
    try {
      return _open(sodium, account, lock, 'device', stretched._master);
    } finally {
      stretched.dispose();
    }
  }

  Future<NewKeyLock> _lockStretched(String kind, String secret) async {
    final salt = _sodium.randombytes.buf(_sodium.crypto.pwhash.saltBytes);
    final stretched = await StretchedPassword.from(
      _sodium,
      secret,
      salt: salt,
      passes: newPasses,
      memory: newMemory,
    );
    final box = _lock(kind, stretched._master);
    stretched.dispose();
    return (
      lock: KeyLock(salt: salt, passes: newPasses, memory: newMemory, box: box),
      signInSecret: stretched.signInSecret,
    );
  }

  KeyLock lockWithCode(RecoveryCode code) {
    final master = _ofCode(_sodium, code);
    final box = _lock('code', master);
    master.dispose();
    return KeyLock(salt: Uint8List(0), passes: 0, memory: 0, box: box);
  }

  /// Shows the server that this device has the key unlocked, which being signed
  /// in doesn't: a code sent by email is enough for that. The server asks for
  /// it before it lets anyone change or erase a logbook.
  Uint8List get proof {
    final key = _derive(_sodium, _key, 3);
    final bytes = key.extractBytes();
    key.dispose();
    return bytes;
  }

  /// Tells this key from another one of the same account, and nothing else.
  /// Anyone may know it.
  String get name => recordId('key', '');

  /// The name a record has online. A keyed hash, because the app's own ids
  /// tell when an entry was made, and the kind what it is.
  String recordId(String kind, String id) => base64UrlEncode(
    _sodium.crypto.genericHash(
      message: _bytes([kind, id]),
      outLen: 24,
      key: _ids,
    ),
  );

  /// Locks [content] so that it opens only under the same [boundTo].
  Uint8List seal(Uint8List content, List<Object> boundTo) =>
      _box(_sodium, _records, content, ['record', account, ...boundTo]);

  /// Throws [WrongSecret] if [box] was made with another key, bound to
  /// something else, or changed.
  Uint8List unseal(Uint8List box, List<Object> boundTo) =>
      _unbox(_sodium, _records, box, ['record', account, ...boundTo]);

  void dispose() {
    _key.dispose();
    _records.dispose();
    _ids.dispose();
  }

  // ---- Locks

  Uint8List _lock(String kind, SecureKey master) {
    final key = _derive(_sodium, master, 1);
    try {
      return _key.runUnlockedSync(
        (bytes) => _box(_sodium, key, bytes, [kind, account]),
      );
    } finally {
      key.dispose();
    }
  }

  static AccountKeys _open(
    SodiumSumo sodium,
    String account,
    KeyLock lock,
    String kind,
    SecureKey master,
  ) {
    final key = _derive(sodium, master, 1);
    try {
      final bytes = _unbox(sodium, key, lock.box, [kind, account]);
      final keys = AccountKeys.import(sodium, account, bytes);
      bytes.fillRange(0, bytes.length, 0);
      return keys;
    } finally {
      key.dispose();
    }
  }

  static SecureKey _ofCode(SodiumSumo sodium, RecoveryCode code) =>
      sodium.secureCopy(
        sodium.crypto.genericHash(
          message: _bytes(['recovery code', code.symbols]),
          outLen: 32,
        ),
      );

  static SecureKey _derive(SodiumSumo sodium, SecureKey master, int number) =>
      sodium.crypto.kdf.deriveFromKey(
        masterKey: master,
        // Never change: every lock and record online depends on it.
        context: 'plogsync',
        subkeyId: BigInt.from(number),
        subkeyLen: 32,
      );

  // ---- Boxes: a random nonce, then XChaCha20-Poly1305. Its nonce is long
  // enough to pick at random without ever meeting the same one twice.

  static Uint8List _box(
    SodiumSumo sodium,
    SecureKey key,
    Uint8List content,
    List<Object> boundTo,
  ) {
    final aead = sodium.crypto.aeadXChaCha20Poly1305IETF;
    final nonce = sodium.randombytes.buf(aead.nonceBytes);
    final locked = aead.encrypt(
      message: content,
      nonce: nonce,
      key: key,
      additionalData: _bytes(boundTo),
    );
    return Uint8List.fromList([...nonce, ...locked]);
  }

  static Uint8List _unbox(
    SodiumSumo sodium,
    SecureKey key,
    Uint8List box,
    List<Object> boundTo,
  ) {
    final aead = sodium.crypto.aeadXChaCha20Poly1305IETF;
    if (box.length < aead.nonceBytes + aead.aBytes) throw WrongSecret();
    try {
      return aead.decrypt(
        cipherText: Uint8List.sublistView(box, aead.nonceBytes),
        nonce: Uint8List.sublistView(box, 0, aead.nonceBytes),
        key: key,
        additionalData: _bytes(boundTo),
      );
    } on SodiumException {
      throw WrongSecret();
    }
  }

  /// As a JSON list, so that no two lists give the same bytes.
  static Uint8List _bytes(List<Object> parts) => utf8.encode(jsonEncode(parts));
}
