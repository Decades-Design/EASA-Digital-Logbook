import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'key_store.dart';

/// Where a phone keeps the key to the online logbook in its owner's own
/// account, for a new phone or a forgotten password. Apple or Google holds it
/// locked with the pilot's screen lock, and we never get it.
///
/// Useless on its own: it also takes a code from the pilot's email.
abstract interface class KeyBackup implements KeyStore {
  /// "Apple account", for the pilot.
  String get place;

  /// False if it would be stored where someone else could read it.
  Future<bool> isSafe();
}

/// Null where there is no such place.
KeyBackup? phoneKeyBackup() => Platform.isIOS
    ? const AppleKeyBackup()
    : Platform.isAndroid
    ? const GoogleKeyBackup()
    : null;

/// The iCloud Keychain, which is always end-to-end encrypted. With that turned
/// off in the iPhone's settings, the key stays on the iPhone.
class AppleKeyBackup implements KeyBackup {
  const AppleKeyBackup();

  static const _name = 'syncing key';
  static const _storage = FlutterSecureStorage(
    iOptions: IOSOptions(
      synchronizable: true,
      // One that names a device would keep it from being synchronized.
      accessibility: KeychainAccessibility.first_unlock,
    ),
  );

  @override
  String get place => 'Apple account';

  @override
  Future<bool> isSafe() async => true;

  @override
  Future<String?> read() => _storage.read(key: _name);

  @override
  Future<void> write(String value) => _storage.write(key: _name, value: value);

  /// From all the pilot's Apple devices.
  @override
  Future<void> delete() => _storage.delete(key: _name);
}

/// Google's Block Store, reached in MainActivity.kt. The key comes back when a
/// new phone is set up from the old one's backup, or the app is installed again.
class GoogleKeyBackup implements KeyBackup {
  const GoogleKeyBackup();

  static const _channel = MethodChannel('logbook/key_backup');

  @override
  String get place => 'Google account';

  @override
  Future<bool> isSafe() async =>
      await _channel.invokeMethod<bool>('isSafe') ?? false;

  @override
  Future<String?> read() async {
    final bytes = await _channel.invokeMethod<Uint8List>('read');
    return bytes == null ? null : utf8.decode(bytes);
  }

  @override
  Future<void> write(String value) =>
      _channel.invokeMethod<void>('write', utf8.encode(value));

  @override
  Future<void> delete() => _channel.invokeMethod<void>('delete');
}
