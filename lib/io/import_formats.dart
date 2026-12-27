/// Generic-shaped descriptions of the import formats needing a direct
/// [ImportAdapter] dispatch, so `lib/ui/` can present and drive them without
/// ever naming a vendor or its adapter class itself (#68: "never let a
/// vendor's field naming past `io/`" — a UI label or a bare `FooAdapter()`
/// call is exactly that kind of leak, not just a stored field). The generic
/// CSV format needs no entry here since its own screen never names a
/// vendor.
///
/// Update alongside `ImportAdapter.displayName` as adapters are added —
/// there is no registry yet listing them for this to read live.
library;

import 'foreflight/foreflight_adapter.dart';
import 'garmin/garmin_adapter.dart';
import 'import_adapter.dart';

/// An import format needing exactly one picked file.
class SingleFileImportFormat {
  const SingleFileImportFormat({
    required this.label,
    required this.subtitle,
    required this.dialogTitle,
    required this.parse,
  });

  final String label;
  final String subtitle;
  final String dialogTitle;
  final ImportParseResult Function(String source) parse;
}

/// One file of a [TwoFileImportFormat]: what to call it, and how to tell
/// straight after picking whether it is the right one.
class ImportFileStep {
  const ImportFileStep({
    required this.title,
    required this.description,
    required this.chooseLabel,
    required this.dialogTitle,
    required this.rowNoun,
    required this.countRows,
  });

  final String title;
  final String description;
  final String chooseLabel;
  final String dialogTitle;

  /// What [countRows] counts, worded to read after a number.
  final String rowNoun;

  /// How many entries the file holds. Throws [FormatException] when it is
  /// not this step's file, or holds none.
  final int Function(String source) countRows;
}

/// An import format needing exactly two picked files.
class TwoFileImportFormat {
  const TwoFileImportFormat({
    required this.label,
    required this.subtitle,
    required this.instructions,
    required this.first,
    required this.second,
    required this.parse,
  });

  final String label;
  final String subtitle;
  final String instructions;
  final ImportFileStep first;
  final ImportFileStep second;
  final ImportParseResult Function(String first, String second) parse;
}

final SingleFileImportFormat foreFlightImportFormat = SingleFileImportFormat(
  label: 'ForeFlight',
  subtitle: 'logbook_template.csv',
  dialogTitle: 'Select logbook_template.csv',
  parse: (source) =>
      ForeFlightAdapter().parse({ForeFlightAdapter.logbookKey: source}),
);

final TwoFileImportFormat garminImportFormat = TwoFileImportFormat(
  label: 'Garmin Pilot',
  subtitle: 'Two files: aircraft first, then flights',
  instructions:
      'Garmin Pilot exports your aircraft and your flights as two separate '
      'files. Choose the aircraft file first, then the flights file. '
      'You\'ll see every flight before anything is imported.',
  first: const ImportFileStep(
    title: 'Aircraft file',
    description: 'The aircraft types you fly. Your flights refer to these.',
    chooseLabel: 'Choose aircraft file',
    dialogTitle: 'Select the aircraft types export',
    rowNoun: 'aircraft type(s)',
    countRows: GarminAdapter.countAircraftTypes,
  ),
  second: const ImportFileStep(
    title: 'Flights file',
    description: 'Your logbook entries, one row per flight.',
    chooseLabel: 'Choose flights file',
    dialogTitle: 'Select the logbook export',
    rowNoun: 'logbook entries',
    countRows: GarminAdapter.countLogEntries,
  ),
  parse: (aircraftTypes, logEntries) => GarminAdapter().parse({
    GarminAdapter.aircraftTypesKey: aircraftTypes,
    GarminAdapter.logEntriesKey: logEntries,
  }),
);
