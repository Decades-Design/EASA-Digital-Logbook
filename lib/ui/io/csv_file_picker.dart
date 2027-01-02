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
  final List<int> bytes;
  if (kIsWeb) {
    // A browser gives the file's contents, but no path.
    bytes = await picked.readAsBytes();
  } else {
    final path = picked.path;
    if (path == null) return null;
    try {
      bytes = await File(path).readAsBytes();
    } on FileSystemException {
      throw const FormatException('This file could not be opened.');
    }
  }
  return PickedCsv(name: picked.name, content: csvText(bytes));
}

/// [bytes] as text. Excel's plain "CSV" on Windows is in the computer's own
/// code page, which the file does not name, so reading it could only guess at
/// every accented letter.
String csvText(List<int> bytes) {
  try {
    return utf8.decode(bytes);
  } on FormatException {
    throw const FormatException(
      'This file holds letters that could not be read. In Excel, save it '
      'again as "CSV UTF-8 (Comma delimited)", then choose that file.',
    );
  }
}
