import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';

/// The phone's own save dialog, share sheet and print window. Replaced in
/// tests, which have none of them.
class PdfOutput {
  const PdfOutput();

  /// False means the pilot cancelled.
  Future<bool> save(String fileName, Uint8List bytes) async =>
      await FilePicker.saveFile(
        fileName: fileName,
        bytes: bytes,
        mimeType: 'application/pdf',
        dialogTitle: 'Save logbook PDF',
        type: FileType.custom,
        allowedExtensions: ['pdf'],
      ) !=
      null;

  /// Android does not say whether the pilot went on to send the file.
  Future<void> share(String fileName, Uint8List bytes) =>
      Printing.sharePdf(bytes: bytes, filename: fileName);

  /// Opens the print window on A4 landscape, the sheet's own paper. Completes
  /// only when the printer is done, which can take minutes, and throws if it
  /// failed.
  Future<void> print(String fileName, Uint8List bytes) => Printing.layoutPdf(
    name: fileName,
    format: PdfPageFormat.a4.landscape,
    dynamicLayout: false,
    onLayout: (_) => bytes,
  );
}

final pdfOutputProvider = Provider<PdfOutput>((ref) => const PdfOutput());

/// Deletes the copies of logbooks that sharing leaves on the device. They have
/// to outlive the share sheet, because the app they went to may still be
/// reading them.
Future<void> clearSharedPdfs([Directory? sharedIn]) async {
  // Where the printing package writes them.
  final directory =
      sharedIn ??
      (Platform.isIOS
          ? Directory.systemTemp
          : Directory('${(await getTemporaryDirectory()).path}/share'));
  if (!await directory.exists()) return;
  await for (final file in directory.list()) {
    if (file is File && file.path.endsWith('.pdf')) await file.delete();
  }
}
