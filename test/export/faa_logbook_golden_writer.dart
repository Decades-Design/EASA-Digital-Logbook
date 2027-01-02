import 'dart:io';

import 'package:easa_digital_log/export/faa_logbook_sheet.dart';
import 'package:easa_digital_log/export/logbook_layout.dart';
import 'package:flutter_test/flutter_test.dart';

import 'faa_logbook_golden_fixture.dart';

/// As `amc1_fcl050_golden_writer.dart`: run it only via
/// `dart run tool/regenerate_golden_pdf.dart faa_logbook`.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('write the FAA golden PDF', () async {
    final document = await buildLogbook(
      faaLogbookSheet,
      holderName: 'Jane Pilot',
      holderLicenceNumber: '1234567',
      rows: faaGoldenRows(),
      corrections: faaGoldenCorrections,
      signature: faaGoldenSignature,
      exportedAt: faaGoldenExportedAt,
    );
    File(
      'test/fixtures/pdf/faa_logbook_golden.pdf',
    ).writeAsBytesSync(await document.save());
  });
}
