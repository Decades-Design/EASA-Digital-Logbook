import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../tool/check_encryption.dart';
import '../support/memory_key_store.dart';

/// Keeps the check for phones working, and shows if a change to the encryption
/// could no longer open what was locked before.
void main() {
  testWidgets('what was locked before still opens', (tester) async {
    final store = MemoryKeyStore();
    final backup = MemoryKeyBackup();
    await tester.pumpWidget(
      MaterialApp(
        home: EncryptionCheck(store: store, backup: backup),
      ),
    );
    for (var i = 0; i < 400; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await tester.pump();
      if (find.text('Checking…').evaluate().isEmpty) break;
    }
    expect(find.textContaining('FAILED'), findsNothing);
    expect(find.text('All checks passed'), findsOneWidget);
    expect((store.value, backup.value), (null, null));
  });
}
