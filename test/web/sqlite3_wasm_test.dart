import 'dart:io';

// Both come with sqlite3, and are only used to check a file against it.
// ignore: depend_on_referenced_packages
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
// ignore: implementation_imports
import 'package:sqlite3/src/hook/asset_hashes.dart';

void main() {
  test('the SQLite that browsers load is the one the sqlite3 package in '
      'pubspec.lock was released with (README.md says how to replace it)', () {
    expect(
      sha256.convert(File('web/sqlite3.wasm').readAsBytesSync()).toString(),
      assetNameToSha256Hash['sqlite3.wasm'],
      reason: 'expected the file from release $releaseTag',
    );
  });
}
