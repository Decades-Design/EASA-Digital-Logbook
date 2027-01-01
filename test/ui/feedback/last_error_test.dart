import 'package:easa_digital_log/ui/feedback/last_error.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('keeps what kind of error it was, never what it quotes', () async {
    SharedPreferences.setMockInitialValues({});
    PackageInfo.setMockInitialValues(
      appName: 'Quillog',
      packageName: 'x',
      version: '0.1.0',
      buildNumber: '3',
      buildSignature: '',
    );
    final prefs = await SharedPreferences.getInstance();
    final onError = FlutterError.onError;
    addTearDown(() => FlutterError.onError = onError);
    expect(lastError(prefs), isNull);

    keepLastError(prefs);
    await pumpEventQueue();
    reportFailure(
      'saving the PDF',
      const FormatException('Bad name', 'Captain Rossi'),
      StackTrace.fromString(
        '#0  parse (dart:core/num.dart:1:1)\n'
        '#1  save (package:easa_digital_log/ui/io/pdf_ready_sheet.dart:9:3)\n',
      ),
    );

    final report = lastError(prefs)!;
    expect(
      report,
      matches(RegExp(r'^\d{4}-\d\d-\d\d \d\d:\d\d UTC, version 0\.1\.0 \(3\)')),
    );
    expect(report, contains('saving the PDF: FormatException\n'));
    expect(report, contains('pdf_ready_sheet.dart:9:3'));
    expect(report, isNot(contains('dart:core')));
    expect(report, isNot(contains('Rossi')));
    expect(prefs.getString(lastErrorKey), isNot(contains('Rossi')));

    // The latest one replaces it, and a type error's words name only types.
    try {
      (null as dynamic) as int;
    } catch (error, stack) {
      recordError('loading data', error, stack);
    }
    expect(lastError(prefs), contains("type 'Null' is not a subtype"));
    expect(lastError(prefs), isNot(contains('saving the PDF')));
  });
}
