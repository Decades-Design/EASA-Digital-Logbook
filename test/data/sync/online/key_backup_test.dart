import 'package:easa_digital_log/data/sync/online/key_backup.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// What the app and MainActivity.kt say to each other. Only a phone can check
/// the other side: tool/check_encryption.dart.
void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  const channel = MethodChannel('logbook/key_backup');
  const backup = GoogleKeyBackup();
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('the key goes to Block Store as bytes and comes back', () async {
    Object? stored;
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'isSafe':
          return true;
        case 'write':
          stored = call.arguments;
        case 'delete':
          stored = null;
        case 'read':
          return stored;
      }
      return null;
    });
    expect(await backup.isSafe(), isTrue);
    expect(await backup.read(), isNull);
    await backup.write('the key');
    expect(stored, isA<Uint8List>());
    expect(await backup.read(), 'the key');
    await backup.delete();
    expect(await backup.read(), isNull);
  });

  test("a phone without Google's services says so", () async {
    messenger.setMockMethodCallHandler(
      channel,
      (_) async => throw PlatformException(code: 'key_backup'),
    );
    await expectLater(backup.isSafe(), throwsA(isA<PlatformException>()));
  });
}
