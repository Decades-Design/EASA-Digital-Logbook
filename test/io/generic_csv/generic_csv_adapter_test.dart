import 'dart:io';

import 'package:easa_digital_log/domain/model/pilot_capacity.dart';
import 'package:easa_digital_log/io/generic_csv/generic_csv_adapter.dart';
import 'package:easa_digital_log/io/generic_csv/generic_csv_field.dart';
import 'package:easa_digital_log/io/generic_csv/generic_csv_mapping.dart';
import 'package:easa_digital_log/io/import_adapter.dart';
import 'package:flutter_test/flutter_test.dart';

/// Exercises [GenericCsvAdapter] against a hand-kept-spreadsheet-shaped
/// fixture: `MM/DD/YYYY` dates, decimal-hours durations, an unmapped
/// "Fuel" column, a blank registration, an unparseable date, and a
/// midnight-Zulu rollover — the same kind of coverage #69's/#71's own
/// adapter tests give a fixed vendor schema, applied here to a
/// user-defined mapping instead.
void main() {
  late String csv;
  late GenericCsvMapping mapping;

  setUpAll(() {
    csv = File(
      'test/io/generic_csv/fixtures/sample_logbook.csv',
    ).readAsStringSync();
    mapping = const GenericCsvMapping(
      name: 'Test spreadsheet',
      columnByField: {
        GenericCsvField.date: 'Date',
        GenericCsvField.offBlocksTime: 'Off',
        GenericCsvField.onBlocksTime: 'On',
        GenericCsvField.aircraftRegistration: 'Reg',
        GenericCsvField.aircraftType: 'Type',
        GenericCsvField.departure: 'From',
        GenericCsvField.destination: 'To',
        GenericCsvField.picDuration: 'PIC',
        GenericCsvField.sicDuration: 'SIC',
        GenericCsvField.dualReceivedDuration: 'Dual',
        GenericCsvField.soloDuration: 'Solo',
        GenericCsvField.dayLandings: 'DayLdg',
        GenericCsvField.nightLandings: 'NightLdg',
        GenericCsvField.remarks: 'Notes',
      },
      dateFormat: CsvDateFormat.usMdy,
      durationFormat: CsvDurationFormat.decimalHours,
    );
  });

  ImportParseResult parse() =>
      GenericCsvAdapter(mapping).parse({GenericCsvAdapter.csvKey: csv});

  test('maps every clean row and reports every unmappable one', () {
    final result = parse();

    expect(result.rows, hasLength(6));
    expect(result.errors, hasLength(2));
    expect(result.hasErrors, isTrue);
  });

  test('a plain solo PIC flight maps cleanly, aircraft flagged for review', () {
    final result = parse();
    final row = result.rows.firstWhere((r) => r.sourceRowNumber == 2);

    expect(row.flight.route, ['KABC', 'KDEF']);
    expect(row.flight.capacity.commandAuthority, isTrue);
    expect(row.flight.capacity.soleManipulator, isTrue);
    expect(row.flight.capacity.soleOccupant, isTrue);
    expect(row.aircraft.registration, 'N100AB');
    expect(row.aircraft.model, 'C172');
    expect(row.reviewNotes, isEmpty);
    expect(result.aircraftNotes.keys, ['N100AB', 'N200CD']);
  });

  test('dual received is mapped with commandAuthority false and a review '
      'note about the SPIC/dual gap', () {
    final result = parse();
    final row = result.rows.firstWhere((r) => r.sourceRowNumber == 3);

    expect(row.flight.capacity.commandAuthority, isFalse);
    expect(row.flight.capacity.soleManipulator, isTrue);
    expect(row.flight.capacity.instructor?.influencedFlight, isTrue);
    expect(row.reviewNotes, contains(contains('not SPIC')));
  });

  test('SIC is mapped as required crew, not holding command authority', () {
    final result = parse();
    final row = result.rows.firstWhere((r) => r.sourceRowNumber == 4);

    expect(row.flight.capacity.commandAuthority, isFalse);
    expect(row.flight.capacity.additionalCrewRequiredByRule, isTrue);
    // EASA counts co-pilot time only with both of these.
    expect(row.flight.capacity.multiPilotOperation, isTrue);
    expect(row.flight.capacity.otherPilotRole, OtherPilotRole.requiredCrew);
    expect(row.reviewNotes, contains(contains('co-pilot')));
  });

  test('a blank mapped registration becomes an error, never a guess', () {
    final result = parse();
    final error = result.errors.firstWhere((e) => e.rowNumber == 5);

    expect(error.message, contains('aircraft registration'));
  });

  test('an unparseable date becomes an error for that row only, not the '
      'whole file', () {
    final result = parse();
    final error = result.errors.firstWhere((e) => e.rowNumber == 6);

    expect(error.message, contains('"bad-date"'));
    expect(error.message, contains('MM/DD/YYYY'));
    // The rows before and after the bad one still mapped.
    expect(result.rows.any((r) => r.sourceRowNumber == 4), isTrue);
    expect(result.rows.any((r) => r.sourceRowNumber == 7), isTrue);
  });

  test('a mapped Notes column becomes remarks, and an unmapped Fuel column '
      'is left out', () {
    final result = parse();
    final row = result.rows.firstWhere((r) => r.sourceRowNumber == 7);

    expect(row.flight.remarks, 'Great flight');
  });

  test('a flight crossing midnight Zulu rolls the on-blocks date forward '
      'rather than reading as a negative block time', () {
    final result = parse();
    final row = result.rows.firstWhere((r) => r.sourceRowNumber == 8);

    expect(row.flight.offBlocks.toIso8601String(), '2026-01-07T23:50:00.000Z');
    expect(row.flight.onBlocks.toIso8601String(), '2026-01-08T00:20:00.000Z');
  });

  test('a row with no PIC/SIC/dual populated defaults to every capacity '
      'flag unset, flagged for review', () {
    final result = parse();
    final row = result.rows.firstWhere((r) => r.sourceRowNumber == 9);

    expect(
      row.flight.capacity,
      const PilotCapacity(
        commandAuthority: false,
        soleManipulator: false,
        soleOccupant: false,
        multiPilotOperation: false,
        additionalCrewRequiredByRule: false,
        actingAsInstructor: false,
        actingAsExaminer: false,
        picusClaimed: false,
        picInterventionNotRequired: false,
      ),
    );
    expect(row.reviewNotes, contains(contains('without your role')));
  });

  test('throws FormatException when the mapping names a column this file '
      "doesn't have", () {
    final badMapping = GenericCsvMapping(
      name: 'Broken mapping',
      columnByField: {
        ...mapping.columnByField,
        GenericCsvField.date: 'NoSuchColumn',
      },
      dateFormat: mapping.dateFormat,
      durationFormat: mapping.durationFormat,
    );

    expect(
      () =>
          GenericCsvAdapter(badMapping).parse({GenericCsvAdapter.csvKey: csv}),
      throwsFormatException,
    );
  });

  test('throws FormatException when a required field is not mapped at all', () {
    final incompleteMapping = GenericCsvMapping(
      name: 'Incomplete mapping',
      columnByField: Map.of(mapping.columnByField)
        ..remove(GenericCsvField.destination),
      dateFormat: mapping.dateFormat,
      durationFormat: mapping.durationFormat,
    );

    expect(
      () => GenericCsvAdapter(
        incompleteMapping,
      ).parse({GenericCsvAdapter.csvKey: csv}),
      throwsFormatException,
    );
  });

  test('cross-country time means a pre-planned route, and only then', () {
    final result =
        GenericCsvAdapter(
          const GenericCsvMapping(
            name: 'Cross-country',
            columnByField: {
              GenericCsvField.date: 'Date',
              GenericCsvField.offBlocksTime: 'Off',
              GenericCsvField.onBlocksTime: 'On',
              GenericCsvField.aircraftRegistration: 'Reg',
              GenericCsvField.departure: 'From',
              GenericCsvField.destination: 'To',
              GenericCsvField.crossCountryDuration: 'XC',
            },
            dateFormat: CsvDateFormat.isoYmd,
            durationFormat: CsvDurationFormat.hoursMinutes,
          ),
        ).parse({
          GenericCsvAdapter.csvKey:
              'Date,Off,On,Reg,From,To,XC\n'
              '2026-01-01,10:00,11:30,N100AB,KABC,KDEF,1:30\n'
              '2026-01-02,10:00,11:30,N100AB,KABC,KDEF,\n'
              '2026-01-03,10:00,11:30,N100AB,KABC,KDEF,0:00\n',
        });

    expect(
      [for (final row in result.rows) row.flight.prePlannedNavigation],
      [true, false, false],
    );
  });

  group('a spreadsheet kept another way', () {
    ImportParseResult parseRow(
      String row, {
      CsvDateFormat dateFormat = CsvDateFormat.dmy,
      CsvDurationFormat durationFormat = CsvDurationFormat.decimalHours,
    }) =>
        GenericCsvAdapter(
          GenericCsvMapping(
            name: 'Messy',
            columnByField: const {
              GenericCsvField.date: 'Date',
              GenericCsvField.offBlocksTime: 'Off',
              GenericCsvField.onBlocksTime: 'On',
              GenericCsvField.aircraftRegistration: 'Reg',
              GenericCsvField.departure: 'From',
              GenericCsvField.destination: 'To',
              GenericCsvField.picDuration: 'PIC',
              GenericCsvField.dayLandings: 'Landings',
            },
            dateFormat: dateFormat,
            durationFormat: durationFormat,
          ),
        ).parse({
          GenericCsvAdapter.csvKey:
              'Date;Off;On;Reg;From;To;PIC;Landings\n$row\n',
        });

    test('dates with dots, times with seconds and decimal commas are read', () {
      final row = parseRow(
        '25.03.2024;14:00:00;15:30:00;D-EABC;EDDF;EDDM;1,5;1',
      ).rows.single;

      expect(
        row.flight.offBlocks.toIso8601String(),
        '2024-03-25T14:00:00.000Z',
      );
      expect(row.flight.capacity.commandAuthority, isTrue);
    });

    test('a day that is not in the calendar is refused, not moved to the '
        'next month or the year 24', () {
      for (final date in ['31/04/2024', '03/25/2024', '25/03/24']) {
        final result = parseRow('$date;14:00;15:30;D-EABC;EDDF;EDDM;1.5;1');

        expect(result.rows, isEmpty, reason: date);
        expect(result.errors.single.message, contains(date));
      }
    });

    test('an impossible time of day is refused', () {
      final result = parseRow('25/03/2024;14:00;25:30;D-EABC;EDDF;EDDM;1.5;1');

      expect(result.errors.single.message, contains('25:30'));
    });

    test('a figure that cannot be read is refused, never taken as zero', () {
      for (final figures in ['one;1', '1.5;one']) {
        final result = parseRow(
          '25/03/2024;14:00;15:30;D-EABC;EDDF;EDDM;$figures',
        );

        expect(result.rows, isEmpty, reason: figures);
        expect(result.errors.single.message, contains('"one"'));
      }
    });

    test('1:30 is read whichever format was chosen, but 1.30 is not read as '
        'hours and minutes', () {
      const row = '25/03/2024;14:00;15:30;D-EABC;EDDF;EDDM';
      expect(parseRow('$row;1:30;1').rows, hasLength(1));
      expect(
        parseRow(
          '$row;1.30;1',
          durationFormat: CsvDurationFormat.hoursMinutes,
        ).errors.single.message,
        contains('1:30'),
      );
    });
  });
}
