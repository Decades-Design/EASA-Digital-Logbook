import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';

/// Asks where to save [bytes], which on a phone includes Drive and other
/// storage apps. False means the pilot cancelled.
///
/// A browser downloads the file instead, and never says whether the pilot
/// stopped that, so there it always counts as saved.
Future<bool> saveToFile(
  String fileName,
  Uint8List bytes, {
  required String mimeType,
  required String dialogTitle,
}) async {
  final savedTo = await FilePicker.saveFile(
    fileName: fileName,
    bytes: bytes,
    mimeType: mimeType,
    dialogTitle: dialogTitle,
  );
  return kIsWeb || savedTo != null;
}
