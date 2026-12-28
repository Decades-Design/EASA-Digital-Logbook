import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';

import 'pdf_output.dart';
import 'save_file.dart';

/// Asks the pilot for a backup file, and opens it. Null means they cancelled.
///
/// Offers every file: Android filters by type, not by name, and gives a backup
/// that came from Drive or email no type that means "logbook". `checkedBackup`
/// is what tells whether it is one.
Future<Stream<List<int>>?> pickBackupFile() async {
  final picked = await FilePicker.pickFile(
    dialogTitle: 'Choose a logbook backup file',
  );
  // A browser gives the file's contents, but no path.
  if (kIsWeb) return picked?.readAsByteStream();
  final path = picked?.path;
  return path == null ? null : File(path).openRead();
}

/// False means the pilot cancelled.
Future<bool> saveBackupFile(String fileName, Uint8List bytes) => saveToFile(
  fileName,
  bytes,
  mimeType: 'application/vnd.sqlite3',
  dialogTitle: 'Save logbook backup',
);

/// False means the pilot cancelled.
Future<bool> saveDataExportFile(String fileName, Uint8List bytes) => saveToFile(
  fileName,
  bytes,
  mimeType: 'application/json',
  dialogTitle: 'Save all your data',
);

/// Deletes the copies left in the app's cache: by the file dialog, of every
/// backup and logbook the pilot chose, and by the share sheet, of every logbook
/// PDF they shared.
Future<void> clearChosenAndSharedFiles() async {
  // A browser leaves none.
  if (kIsWeb) return;
  await FilePicker.clearTemporaryFiles();
  await clearSharedPdfs();
}
