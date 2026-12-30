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
