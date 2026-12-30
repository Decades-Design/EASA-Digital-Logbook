import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Where a device keeps the one thing that must not lie in an ordinary file.
abstract interface class KeyStore {
  /// Null if there is nothing, or nothing readable any more.
  Future<String?> read();
  Future<void> write(String value);
  Future<void> delete();
}

/// Android's Keystore or the iPhone's Keychain. Not for the browser: there the
/// package calls itself experimental.
///
/// On a new phone set up from the old one's backup there is nothing readable,
/// because the key that protects it never leaves the old one. The pilot signs
/// in again there.
class PhoneKeyStore implements KeyStore {
  const PhoneKeyStore();

  static const _name = 'syncing';
  static const _storage = FlutterSecureStorage(
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.first_unlock_this_device,
    ),
  );

  @override
  Future<String?> read() => _storage.read(key: _name);

  @override
  Future<void> write(String value) => _storage.write(key: _name, value: value);

  @override
  Future<void> delete() => _storage.delete(key: _name);
}
