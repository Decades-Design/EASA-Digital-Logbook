import 'dart:io';

import 'package:easa_digital_log/ui/io/pdf_output.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('clears shared PDFs and nothing else', () async {
    final directory = await Directory.systemTemp.createTemp('shared');
    addTearDown(() => directory.delete(recursive: true));
    final pdf = await File('${directory.path}/logbook.pdf').create();
    final other = await File('${directory.path}/other.txt').create();

    await clearSharedPdfs(directory);
    expect(pdf.existsSync(), isFalse);
    expect(other.existsSync(), isTrue);

    await clearSharedPdfs(Directory('${directory.path}/missing'));
  });
}
