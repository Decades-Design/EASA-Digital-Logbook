/// Regenerates one golden PDF in `test/fixtures/pdf/` (#79), which a
/// determinism test compares every export against. Run this only after a
/// deliberate, reviewed change to a printed logbook; a golden file that moves
/// silently defeats the whole point of the golden test. One at a time, because
/// every run changes the file's identity tag.
///
/// Shells out to `flutter test` rather than running the generator directly:
/// the layout loads font assets via `rootBundle`, which needs a Flutter test
/// binding to resolve — the same reason `check_schema_snapshot.dart` shells out
/// to `flutter pub run drift_dev` instead of running it in-process.
///
/// Run: `dart run tool/regenerate_golden_pdf.dart amc1_fcl050`, or
/// `faa_logbook`.
library;

import 'dart:io';

Future<void> main(List<String> arguments) async {
  final name = arguments.singleOrNull;
  if (name != 'amc1_fcl050' && name != 'faa_logbook') {
    stderr.writeln('regenerate_golden_pdf: name amc1_fcl050 or faa_logbook.');
    exit(1);
  }
  final result = await Process.run('flutter', [
    'test',
    'test/export/${name}_golden_writer.dart',
  ], runInShell: true);

  stdout.write(result.stdout);
  stderr.write(result.stderr);

  if (result.exitCode != 0) {
    stderr.writeln('regenerate_golden_pdf: failed to regenerate the PDF.');
    exit(1);
  }

  stdout.writeln(
    'regenerate_golden_pdf: wrote test/fixtures/pdf/${name}_golden.pdf — '
    'review the diff (e.g. open it and compare on paper) before committing.',
  );
}
