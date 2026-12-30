import 'package:easa_digital_log/data/sync/online/key_backup.dart';
import 'package:easa_digital_log/data/sync/online/key_store.dart';

class MemoryKeyStore implements KeyStore {
  String? value;

  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String value) async => this.value = value;
  @override
  Future<void> delete() async => value = null;
}

/// The pilot's Apple or Google account, for all their devices.
class MemoryKeyBackup extends MemoryKeyStore implements KeyBackup {
  bool safe = true;

  @override
  String get place => 'Google account';
  @override
  Future<bool> isSafe() async => safe;
}
