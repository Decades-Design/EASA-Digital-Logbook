import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';

/// A CSV file the pilot chose, already read into memory.
class PickedCsv {
  const PickedCsv({required this.name, required this.content});

  final String name;
  final String content;
}

/// Asks the pilot for one CSV file. Null means they cancelled.
typedef CsvFilePicker =
    Future<PickedCsv?> Function({required String dialogTitle});

/// Opens the platform's file dialog. Throws [FormatException] for a file that
/// cannot be read as text, so callers have one kind of "bad file" to report.
Future<PickedCsv?> pickCsvFile({required String dialogTitle}) async {
  final picked = await FilePicker.pickFile(
    dialogTitle: dialogTitle,
    type: FileType.custom,
    allowedExtensions: ['csv'],
  );
  if (picked == null) return null;
  if (kIsWeb) {
    // A browser gives the file's contents, but no path.
    return PickedCsv(
      name: picked.name,
      content: utf8.decode(await picked.readAsBytes()),
    );
  }
  final path = picked.path;
  if (path == null) return null;
  try {
    return PickedCsv(
      name: picked.name,
      content: await File(path).readAsString(),
    );
  } on FileSystemException {
    throw const FormatException('This file could not be read as a CSV.');
  }
}
