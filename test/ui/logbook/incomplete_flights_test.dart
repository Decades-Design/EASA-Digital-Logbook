import 'dart:io';

import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:easa_digital_log/data/database.dart';
import 'package:easa_digital_log/data/mappers/incomplete_flight_mapper.dart';
import 'package:easa_digital_log/data/repositories/aircraft_repository.dart';
import 'package:easa_digital_log/data/repositories/flight_read_repository_drift.dart';
import 'package:easa_digital_log/data/repositories/flight_repository_drift.dart';
import 'package:easa_digital_log/domain/model/flight.dart';
import 'package:easa_digital_log/domain/model/incomplete_flight.dart';
import 'package:easa_digital_log/domain/repository/flight_read_repository.dart';
import 'package:easa_digital_log/io/canonical_import_row.dart';
import 'package:easa_digital_log/io/import_adapter.dart';
import 'package:easa_digital_log/io/import_formats.dart';
import 'package:easa_digital_log/io/import_pipeline.dart';
import 'package:easa_digital_log/ui/entry/new_flight_screen.dart';
import 'package:easa_digital_log/ui/io/import_preview_screen.dart';
import 'package:easa_digital_log/ui/logbook/incomplete_flights.dart';
import 'package:easa_digital_log/ui/providers/database_provider.dart';
import 'package:easa_digital_log/ui/providers/flight_records_providers.dart';
import 'package:easa_digital_log/ui/theme/app_theme.dart';
import 'package:easa_digital_log/ui/widgets/neu_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/preferences.dart';

/// Imported entries that lack required facts, from the import preview to the
/// draft they become. Uses the Garmin fixtures; row numbers are lines in
/// `logbook_entries_sample.csv`.
void main() {
  const wheelsOnlyRow = 13;
  const instructorRow = 14;

  String read(String name) =>
      File('test/io/garmin/fixtures/$name').readAsStringSync();
  ImportParseResult parse() => garminImportFormat.parse(
    read('aircraft_types_sample.csv'),
    read('logbook_entries_sample.csv'),
  );

  late AppDatabase db;
  late DriftFlightRepository flights;
  late DriftFlightReadRepository reader;

  setUp(() {
    db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    flights = DriftFlightRepository(db);
    reader = DriftFlightReadRepository(db);
  });
  tearDown(() => db.close());

  // One-shot queries: a drift stream started inside a widget test's fake clock
  // never delivers to an `await`.
  Future<List<IncompleteFlightRecord>> waiting() async => [
    for (final row in await db.select(db.incompleteFlightsTable).get())
      IncompleteFlightRecord(
        id: row.id,
        flight: decodeIncompleteFlight(row.entry),
      ),
  ];
  Future<List<FlightRecord>> drafts() async => [
    for (final row in await db.select(db.flightsTable).get())
      (await reader.findDraft(row.id))!,
  ];

  Future<String> importAll(ImportParseResult result) async =>
      (await applyImport(
        rows: result.rows,
        incomplete: result.incomplete,
        sourceLabel: 'Test',
        aircraftRepository: AircraftRepository(db),
        flightRepository: flights,
      )).batchId;

  Future<IncompleteFlightRecord> stored(int sourceRow) async {
    final flight = parse().incomplete
        .firstWhere((r) => r.sourceRowNumber == sourceRow)
        .flight;
    return (await waiting()).firstWhere((record) => record.flight == flight);
  }

  Future<void> pump(WidgetTester tester, Widget screen) async {
    tester.view.physicalSize = const Size(412, 9000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          await preferencesOverride(),
          allFlightRecordsProvider.overrideWith((ref) => <FlightRecord>[]),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(
                  context,
                ).push<void>(MaterialPageRoute(builder: (_) => screen)),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  Future<void> setTime(
    WidgetTester tester,
    String label,
    String hour,
    String minute,
  ) async {
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.keyboard_outlined));
    await tester.pumpAndSettle();
    final fields = find.descendant(
      of: find.byType(Dialog),
      matching: find.byType(TextField),
    );
    await tester.enterText(fields.first, hour);
    await tester.enterText(fields.last, minute);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
  }

  test('incomplete entries are stored apart from drafts, and undo removes '
      'them', () async {
    final result = parse();
    final batchId = await importAll(result);

    expect(await drafts(), hasLength(result.rows.length));
    expect(
      await reader.watchIncomplete().first,
      hasLength(result.incomplete.length),
    );

    final undone = await flights.undoImportBatch(batchId);
    expect(
      undone.deletedDraftCount,
      result.rows.length + result.incomplete.length,
    );
    expect(await waiting(), isEmpty);
  });

  test('importing the same file again flags every entry as a duplicate, '
      'waiting or completed', () async {
    final result = parse();
    await importAll(result);
    // One is completed meanwhile, so its waiting entry is gone.
    final record = await stored(wheelsOnlyRow);
    final template = (await drafts()).first;
    await flights.completeIncomplete(
      record.id,
      template.flight.copyWith(
        aircraftRegistration: 'N100AB',
        route: record.flight.route,
        offBlocks: record.flight.takeoff!.subtract(const Duration(minutes: 7)),
        onBlocks: record.flight.landing!.add(const Duration(minutes: 5)),
      ),
      aircraftId: (await AircraftRepository(
        db,
      ).findIdByRegistration('N100AB'))!,
    );

    final preview = buildImportPreview(
      parseResult: result,
      existingFlights: await drafts(),
      existingIncomplete: await waiting(),
    );
    expect(
      preview.incomplete.map((row) => row.duplicate),
      everyElement(isNotNull),
    );
  });

  testWidgets('the preview lists what each entry is missing and imports it', (
    tester,
  ) async {
    final all = parse();
    final result = ImportParseResult(
      rows: const [],
      incomplete: [
        all.incomplete.firstWhere((r) => r.sourceRowNumber == wheelsOnlyRow),
      ],
      errors: const [],
    );
    await pump(
      tester,
      ImportPreviewScreen(parseResult: result, sourceLabel: 'Test'),
    );

    expect(find.text('Missing: off blocks, on blocks'), findsOneWidget);
    await tester.tap(find.text('Import 1 flight(s)'));
    await tester.pumpAndSettle();

    final message = find.textContaining('1 needs information');
    expect(message, findsOneWidget);
    expect(find.text('Undo'), findsOneWidget);
    await tester.pump(const Duration(seconds: 11));
    await tester.pumpAndSettle();
    expect(message, findsNothing);
    expect(await waiting(), hasLength(1));
    expect(await drafts(), isEmpty);
  });

  testWidgets('adding the block times turns a wheels-only entry into a draft', (
    tester,
  ) async {
    await importAll(
      ImportParseResult(
        rows: const [],
        incomplete: parse().incomplete,
        errors: const [],
      ),
    );
    final record = await stored(wheelsOnlyRow);
    await pump(tester, NewFlightScreen.complete(record: record));

    expect(find.text('Missing: off blocks, on blocks'), findsOneWidget);
    expect(find.text('Take-off 10:07Z, landing 10:58Z.'), findsOneWidget);
    await tester.tap(find.text('Save').last);
    await tester.pumpAndSettle();
    expect(await drafts(), isEmpty);

    await setTime(tester, 'Off blocks', '10', '00');
    await setTime(tester, 'On blocks', '11', '03');
    await tester.tap(find.text('Save').last);
    await tester.pumpAndSettle();

    final draft = (await drafts()).single.flight;
    expect(draft.offBlocks!.toIso8601String(), '2026-01-11T10:00:00.000Z');
    expect(draft.onBlocks!.toIso8601String(), '2026-01-11T11:03:00.000Z');
    expect(draft.takeoff, record.flight.takeoff);
    expect(draft.landing, record.flight.landing);
    expect(draft.capacity, record.flight.capacity);
    expect(draft.landings, record.flight.landings);
    expect(draft.remarks, 'Wheels times only');
    expect((await waiting()).map((r) => r.id), isNot(contains(record.id)));
  });

  testWidgets('an imported instructor flight stays one, and a flight '
      'past midnight lands the next day', (tester) async {
    await importAll(parse());
    final record = await stored(instructorRow);
    await pump(
      tester,
      NewFlightScreen.complete(
        record: IncompleteFlightRecord(
          id: record.id,
          flight: record.flight.copyWith(route: const ['LIQB', 'LIRZ']),
        ),
      ),
    );
    expect(find.text('What were you doing?'), findsOneWidget);

    await setTime(tester, 'On blocks', '00', '20');
    final before = (await drafts()).map((d) => d.id).toSet();
    await tester.tap(find.text('Save').last);
    await tester.pumpAndSettle();

    final draft = (await drafts())
        .firstWhere((d) => !before.contains(d.id))
        .flight;
    expect(draft.capacity.actingAsInstructor, isTrue);
    expect(draft.capacity.commandAuthority, isTrue);
    expect(draft.onBlocks!.toIso8601String(), '2026-01-13T00:20:00.000Z');
  });

  testWidgets('an entry with no date does not borrow today\'s', (tester) async {
    await importAll(parse());
    final record = await stored(wheelsOnlyRow);
    await pump(
      tester,
      NewFlightScreen.complete(
        record: IncompleteFlightRecord(
          id: record.id,
          flight: record.flight.copyWith(date: null),
        ),
      ),
    );

    expect(find.text('Missing: date, off blocks, on blocks'), findsOneWidget);
    final date = find.descendant(
      of: find.widgetWithText(NeuField, 'Date'),
      matching: find.byType(TextField),
    );
    expect(tester.widget<TextField>(date).controller!.text, isEmpty);

    await tester.enterText(date, '12012026');
    await tester.pumpAndSettle();
    expect(find.text('Missing: off blocks, on blocks'), findsOneWidget);
    // Missing again as soon as it is no longer a whole date.
    await tester.enterText(date, '12-01');
    await tester.pumpAndSettle();
    expect(find.text('Missing: date, off blocks, on blocks'), findsOneWidget);
  });

  /// The wheels-only entry, with a total that says its wheel times are what
  /// the pilot flew block to block.
  IncompleteImportRow mislogged() {
    final row = parse().incomplete.firstWhere(
      (r) => r.sourceRowNumber == wheelsOnlyRow,
    );
    return IncompleteImportRow(
      sourceRowNumber: row.sourceRowNumber,
      aircraft: row.aircraft,
      flight: row.flight.copyWith(
        notes: const ['Total duration in Garmin: 0.85 h.'],
      ),
    );
  }

  ImportParseResult only(List<IncompleteImportRow> incomplete) =>
      ImportParseResult(
        rows: const [],
        incomplete: incomplete,
        errors: const [],
      );

  void expectSwitched(Flight flight) {
    expect(flight.offBlocks!.toIso8601String(), '2026-01-11T10:07:00.000Z');
    expect(flight.onBlocks!.toIso8601String(), '2026-01-11T10:58:00.000Z');
    expect(flight.takeoff, isNull);
    expect(flight.landing, isNull);
    expect(flight.remarks, 'Wheels times only');
  }

  testWidgets('waiting entries can switch wheel times to block times, and '
      'back', (tester) async {
    await importAll(only([mislogged()]));
    final before = (await waiting()).single;
    await pump(tester, const IncompleteFlightsScreen());

    await tester.tap(find.text('Use wheel times as block times'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Switch 1 flight(s)'));
    await tester.pumpAndSettle();

    expect(find.text('1 flight(s) completed.'), findsOneWidget);
    expect(await waiting(), isEmpty);
    expectSwitched((await drafts()).single.flight);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(await drafts(), isEmpty);
    expect((await waiting()).single.id, before.id);
    expect((await waiting()).single.flight, before.flight);
  });

  testWidgets('an entry whose total contradicts its wheel times is left '
      'unticked', (tester) async {
    await importAll(parse());
    await pump(tester, const IncompleteFlightsScreen());
    await tester.tap(find.text('Use wheel times as block times'));
    await tester.pumpAndSettle();

    expect(find.text('Imported total: 01:06'), findsOneWidget);
    expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isFalse);
    expect(find.text('Switch 0 flight(s)'), findsOneWidget);
  });

  test('switching keeps an entry waiting while other facts are missing, and '
      'undo refuses once a flight was changed', () async {
    final row = mislogged();
    await importAll(
      only([
        row,
        IncompleteImportRow(
          sourceRowNumber: 99,
          aircraft: row.aircraft,
          flight: row.flight.copyWith(capacity: null),
        ),
      ]),
    );
    final aircraftId = await AircraftRepository(
      db,
    ).findIdByRegistration('N100AB');
    final applied = await flights.updateIncomplete([
      for (final record in await waiting())
        (
          id: record.id,
          flight: record.flight.wheelTimesAsBlockTimes!,
          aircraftId: aircraftId,
        ),
    ]);

    final left = (await waiting()).single.flight;
    expect(left.missing(aircraftKnown: true), [RequiredFact.crew]);
    expect(left.offBlocks, row.flight.takeoff);

    // The same file again still finds both.
    final preview = buildImportPreview(
      parseResult: only([
        row,
        IncompleteImportRow(
          sourceRowNumber: 99,
          aircraft: row.aircraft,
          flight: row.flight.copyWith(capacity: null),
        ),
      ]),
      existingFlights: await drafts(),
      existingIncomplete: await waiting(),
    );
    expect(
      preview.incomplete.map((row) => row.duplicate),
      everyElement(isNotNull),
    );

    final draft = (await drafts()).single;
    await flights.updateDraft(draft.id, draft.flight.copyWith(remarks: 'New'));
    await expectLater(flights.undoIncompleteUpdates(applied), throwsStateError);
    expect(await waiting(), hasLength(1));
    expect((await drafts()).single.flight.remarks, 'New');
  });

  testWidgets('the import preview can switch them before importing', (
    tester,
  ) async {
    await pump(
      tester,
      ImportPreviewScreen(
        parseResult: only([mislogged()]),
        sourceLabel: 'Test',
      ),
    );
    expect(find.text('Missing: off blocks, on blocks'), findsOneWidget);

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(find.text('Missing: off blocks, on blocks'), findsNothing);
    await tester.tap(find.text('Import 1 flight(s)'));
    await tester.pumpAndSettle();

    expect(await waiting(), isEmpty);
    expectSwitched((await drafts()).single.flight);
  });

  testWidgets('the entry form can switch one flight', (tester) async {
    await importAll(only([mislogged()]));
    await pump(
      tester,
      NewFlightScreen.complete(record: (await waiting()).single),
    );
    await tester.tap(find.text('Use wheel times as block times'));
    await tester.pumpAndSettle();
    expect(
      find.text('Nothing missing. Check the details, then save.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Save').last);
    await tester.pumpAndSettle();

    expectSwitched((await drafts()).single.flight);
  });

  testWidgets('the notice counts waiting entries, and the list can delete '
      'one', (tester) async {
    await importAll(parse());
    final count = parse().incomplete.length;
    await pump(
      tester,
      const Scaffold(
        body: IncompleteFlightsNotice(consequence: 'Not counted.'),
      ),
    );

    await tester.tap(find.textContaining('$count flights need information'));
    await tester.pumpAndSettle();
    // The aircraft of this one was never described by the import.
    expect(find.text('Missing: aircraft'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.delete_outline).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(find.byType(IncompleteFlightCard), findsNWidgets(count - 1));
  });

  testWidgets('a dismissed notice stays away until another entry waits, on '
      'that screen only', (tester) async {
    const waiting = IncompleteFlight(aircraftRegistration: 'G-ABCD', route: []);
    Future<void> import() => DriftFlightRepository(db).applyImportBatch(
      sourceLabel: 'Test importer',
      flights: const [],
      incomplete: const [waiting],
    );
    await import();
    await pump(
      tester,
      const Scaffold(
        body: Column(
          children: [
            IncompleteFlightsNotice(consequence: 'A.', dismissKey: 'a'),
            IncompleteFlightsNotice(consequence: 'B.', dismissKey: 'b'),
            IncompleteFlightsNotice(consequence: 'Export.'),
          ],
        ),
      ),
    );
    // An export always says what it leaves out.
    expect(find.byTooltip('Dismiss'), findsNWidgets(2));

    await tester.tap(find.byTooltip('Dismiss').first);
    await tester.pumpAndSettle();
    expect(find.textContaining('A.'), findsNothing);
    expect(find.textContaining('B.'), findsOneWidget);
    expect(find.textContaining('Export.'), findsOneWidget);

    await import();
    await tester.pumpAndSettle();
    expect(find.textContaining('2 flights need information'), findsNWidgets(3));
  });

  test('RequiredFact.crew is reported when the source names no role', () {
    const flight = IncompleteFlight(aircraftRegistration: '', route: []);
    expect(flight.missing(aircraftKnown: false), RequiredFact.values);
  });
}
