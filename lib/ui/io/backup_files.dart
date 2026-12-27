import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

/// Asks the pilot for a backup file. Null means they cancelled.
///
/// Offers every file: Android filters by type, not by name, and gives a backup
/// that came from Drive or email no type that means "logbook". `stageBackup`
/// is what tells whether it is one.
Future<File?> pickBackupFile() async {
  final picked = await FilePicker.pickFile(
    dialogTitle: 'Choose a logbook backup file',
  );
  final path = picked?.path;
  return path == null ? null : File(path);
}

/// Asks where to save [bytes], which on a phone includes Drive and other
/// storage apps. False means the pilot cancelled.
Future<bool> saveBackupFile(String fileName, Uint8List bytes) async =>
    await FilePicker.saveFile(
      fileName: fileName,
      bytes: bytes,
      mimeType: 'application/vnd.sqlite3',
      dialogTitle: 'Save logbook backup',
    ) !=
    null;

/// Asks where to save the data export. False means the pilot cancelled.
Future<bool> saveDataExportFile(String fileName, Uint8List bytes) async =>
    await FilePicker.saveFile(
      fileName: fileName,
      bytes: bytes,
      mimeType: 'application/json',
      dialogTitle: 'Save all your data',
    ) !=
    null;

/// Deletes the copies the file dialog leaves in the app's cache of every
/// backup and logbook the pilot chose.
Future<void> clearChosenFiles() => FilePicker.clearTemporaryFiles();
