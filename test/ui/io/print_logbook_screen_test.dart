import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:easa_digital_log/data/database.dart';
import 'package:easa_digital_log/data/repositories/holder_address_repository.dart';
import 'package:easa_digital_log/data/repositories/licence_repository.dart';
import 'package:easa_digital_log/domain/model/calendar_date.dart';
import 'package:easa_digital_log/domain/model/utc_instant.dart';
import 'package:easa_digital_log/domain/pilot_record/holder_address.dart';
import 'package:easa_digital_log/domain/pilot_record/licence.dart';
import 'package:easa_digital_log/domain/jurisdiction/jurisdiction_registry.dart';
import 'package:easa_digital_log/domain/jurisdiction/jurisdiction_profile.dart';
import 'package:easa_digital_log/domain/model/aerodrome_directory.dart';
import 'package:easa_digital_log/domain/primitives/default_primitives.dart';
import 'package:easa_digital_log/domain/projection/jurisdiction_projection.dart';
import 'package:easa_digital_log/domain/projection/projection.dart';
import 'package:easa_digital_log/domain/repository/export_record_repository.dart';
import 'package:easa_digital_log/domain/repository/flight_read_repository.dart';
import 'package:easa_digital_log/domain/model/flight_duration.dart';
import 'package:easa_digital_log/data/repositories/starting_totals_repository.dart';
import 'package:easa_digital_log/domain/totals/starting_totals.dart';
import 'package:easa_digital_log/export/pilot_signature.dart';
import 'package:easa_digital_log/ui/io/print_logbook_screen.dart';
import 'package:easa_digital_log/ui/io/pdf_output.dart';
import 'package:easa_digital_log/ui/io/signature_pad.dart';
import 'package:easa_digital_log/ui/logbook/logbook_filter.dart';
import 'package:easa_digital_log/ui/preferences/app_preferences.dart';
import 'package:easa_digital_log/ui/providers/database_provider.dart';
import 'package:easa_digital_log/ui/providers/logbook_export_providers.dart';
import 'package:easa_digital_log/ui/providers/repository_providers.dart';
import 'package:easa_digital_log/ui/theme/app_theme.dart';
import 'package:easa_digital_log/ui/widgets/neu.dart';
import 'package:easa_digital_log/ui/widgets/neu_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/experience_logbook.dart' show flight;
import '../../support/preferences.dart';

/// A minimal fake, same convention as `export_screen_test.dart`'s own
/// `_FakeFlightReadRepository` — this screen only ever calls `watchFlights`
/// and `watchDrafts` (via `buildLogbookExportPlan`), so everything else
/// is unreachable and just throws if that ever changes without this fake
/// being noticed.
class _FakeFlightReadRepository implements FlightReadRepository {
  _FakeFlightReadRepository(this.corrected);

  final List<CorrectedFlight> corrected;

  @override
  Stream<List<ProjectedFlight>> watchFlights({
    required Projection projection,
    FlightQuery query = const FlightQuery(),
  }) => Stream.value(const []);

  @override
  Stream<List<FlightRecord>> watchDeleted() => throw UnimplementedError();

  @override
  Stream<List<FlightRecord>> watchDrafts() => Stream.value(const []);

  @override
  Stream<List<IncompleteFlightRecord>> watchIncomplete() =>
      Stream.value(const []);

  @override
  Future<ProjectedFlight?> find(
    String flightId, {
    required Projection projection,
  }) => throw UnimplementedError();

  @override
  Future<FlightRecord?> findDraft(String flightId) =>
      throw UnimplementedError();

  @override
  Future<List<CorrectedFlight>> correctedFlights() async => corrected;

  @override
  Future<FlightHistory?> revisionHistory(String flightId) =>
      throw UnimplementedError();
}

/// Records what it is asked to do, and how many exports were on record then.
class _FakePdfOutput implements PdfOutput {
  _FakePdfOutput(this.db);

  final AppDatabase db;
  final done = <(String, int)>[];
  final fileNames = <String>{};
  bool cancelSave = false;
  bool failPrint = false;

  Future<void> _record(String action, String fileName, Uint8List bytes) async {
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
    fileNames.add(fileName);
    done.add((action, await exportCount(db)));
  }

  @override
  Future<bool> save(String fileName, Uint8List bytes) async {
    await _record('save', fileName, bytes);
    return !cancelSave;
  }

  @override
  Future<void> share(String fileName, Uint8List bytes, {Rect? from}) =>
      _record('share', fileName, bytes);

  @override
  Future<void> print(String fileName, Uint8List bytes) async {
    await _record('print', fileName, bytes);
    if (failPrint) throw StateError('no printer');
  }
}

Future<int> exportCount(AppDatabase db) async =>
    (await db.select(db.exportRecordsTable).get()).length;

void main() {
  final fakeProjection = JurisdictionProjection(
    registry: JurisdictionRegistry([
      parseJurisdictionProfileYaml(
        File('assets/jurisdictions/eu.easa.part-fcl.yaml').readAsStringSync(),
      ),
    ]),
    primitives: defaultPrimitives,
    aerodromes: AerodromeDirectory(const []),
    jurisdictionId: 'eu.easa.part-fcl',
  );

  const span = (
    from: CalendarDate(2021, 11, 4),
    to: CalendarDate(2026, 12, 20),
  );

  late _FakePdfOutput output;
  late ProviderContainer container;

  Future<AppDatabase> pumpScreen(
    WidgetTester tester, {
    List<Licence>? licences,
    ({CalendarDate from, CalendarDate to})? flown = span,
    StartingTotals? starting,
    LogbookFilter filter = const LogbookFilter(),
    PilotSignature? savedSignature,
    List<CorrectedFlight> corrected = const [],
    PrintLogbookScreen screen = const PrintEasaLogbookScreen(),
  }) async {
    tester.view.physicalSize = const Size(390, 2000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    for (final licence in licences ?? const <Licence>[]) {
      await LicenceRepository(db).save(licence);
    }
    await StartingTotalsRepository(db).save(starting);

    output = _FakePdfOutput(db);
    container = ProviderContainer(
      overrides: [
        pdfOutputProvider.overrideWithValue(output),
        databaseProvider.overrideWithValue(db),
        await preferencesOverride({
          if (savedSignature != null)
            savedSignatureKey: savedSignature.toJson(),
        }),
        authorityProjectionProvider(
          screen.jurisdictionId,
        ).overrideWith((ref) async => fakeProjection),
        flightDateSpanProvider.overrideWith((ref) async => flown),
        flightReadRepositoryProvider.overrideWithValue(
          _FakeFlightReadRepository(corrected),
        ),
      ],
    );
    addTearDown(container.dispose);
    container.read(logbookFilterProvider.notifier).set(filter);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(theme: AppTheme.light(), home: screen),
      ),
    );
    await tester.pumpAndSettle();
    return db;
  }

  Finder field(String label) => find.descendant(
    of: find.widgetWithText(NeuField, label),
    matching: find.byType(TextField),
  );

  bool canExport(WidgetTester tester) => ['Preview', 'Export & Seal'].every(
    (label) =>
        tester
            .widget<NeuButton>(find.widgetWithText(NeuButton, label))
            .onPressed !=
        null,
  );

  /// Taps [button] and waits for the PDF, which another isolate builds.
  Future<void> makePdf(WidgetTester tester, String button) async {
    await tester.tap(find.widgetWithText(NeuButton, button));
    if (button != 'Preview') {
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, button));
    }
    for (var i = 0; i < 100 && find.text('Share').evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String label) async {
    await tester.tap(find.widgetWithText(NeuButton, label));
    await tester.pumpAndSettle();
  }

  testWidgets('all dates is ready to export without picking any', (
    tester,
  ) async {
    await pumpScreen(tester);

    expect(
      find.text('Every flight, from 04-11-2021 to 20-12-2026.'),
      findsOneWidget,
    );
    expect(find.text('From'), findsNothing);
    expect(canExport(tester), isTrue);
  });

  testWidgets('an empty logbook has nothing to export', (tester) async {
    await pumpScreen(tester, flown: null);

    expect(find.text('There are no flights to export yet.'), findsOneWidget);
    expect(canExport(tester), isFalse);
  });

  testWidgets('a chosen range starts from every flight and can be typed', (
    tester,
  ) async {
    await pumpScreen(tester);
    await tester.tap(find.text('Choose dates'));
    await tester.pumpAndSettle();

    expect(find.text('04-11-2021'), findsOneWidget);
    expect(find.text('20-12-2026'), findsOneWidget);
    expect(canExport(tester), isTrue);

    await tester.enterText(field('From'), '21122026');
    await tester.pumpAndSettle();
    expect(find.textContaining('must be on or before'), findsOneWidget);
    expect(canExport(tester), isFalse);

    await tester.enterText(field('From'), '01012026');
    await tester.pumpAndSettle();
    expect(canExport(tester), isTrue);
  });

  testWidgets('addresses are optional, and each ends when the next starts', (
    tester,
  ) async {
    final db = await pumpScreen(tester);
    expect(
      find.textContaining('left blank to fill in by hand'),
      findsOneWidget,
    );

    bool canAdd() =>
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Add'))
            .onPressed !=
        null;
    Future<void> type(String label, String text) async {
      await tester.enterText(field(label), text);
      await tester.pumpAndSettle();
    }

    const address = 'Address, up to 3 lines';
    const firstStart = 'Lived here from (optional for your first address)';

    // The current address first, to show that entry order doesn't matter.
    await tester.tap(find.text('+ Add an address'));
    await tester.pumpAndSettle();
    expect(canAdd(), isFalse);
    await type(address, '2 New Road\nTown');
    expect(canAdd(), isTrue);
    await type(firstStart, '0103');
    expect(find.text('Finish this date, or clear it'), findsOneWidget);
    expect(canAdd(), isFalse);
    await type(firstStart, '01032015');
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    expect(find.text('From 01-03-2015'), findsOneWidget);

    await tester.tap(find.text('+ Add an address'));
    await tester.pumpAndSettle();
    await type(address, '1 Old Road');
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();

    expect(find.text('Until 01-03-2015'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('1 Old Road')).dy,
      lessThan(tester.getTopLeft(find.text('2 New Road, Town')).dy),
    );
    expect(
      [
        for (final row in await HolderAddressRepository(db).findAllWithIds())
          row.record,
      ],
      const [
        HolderAddress(address: '1 Old Road'),
        HolderAddress(
          address: '2 New Road\nTown',
          from: CalendarDate(2015, 3, 1),
        ),
      ],
    );

    // A second one with no start date could go either side of the first.
    await tester.tap(find.text('+ Add an address'));
    await tester.pumpAndSettle();
    await type(address, '3 Other Road');
    expect(canAdd(), isFalse);
    await type('Lived here from', '01012020');
    expect(canAdd(), isTrue);
  });

  testWidgets('a signature is drawn for the chosen dates, and changing them '
      'drops it', (tester) async {
    await pumpScreen(tester);
    await tester.tap(find.text('Draw signature'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Flights from 04-11-2021 to 20-12-2026'),
      findsOneWidget,
    );
    bool canSign() =>
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Sign'))
            .onPressed !=
        null;
    expect(canSign(), isFalse);

    final pad = find.byKey(const ValueKey('signature-pad'));
    await tester.drag(pad, const Offset(60, 20));
    await tester.pumpAndSettle();
    expect(canSign(), isTrue);
    await tester.tap(find.text('Clear'));
    await tester.pumpAndSettle();
    expect(canSign(), isFalse);

    await tester.drag(pad, const Offset(60, 20));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sign'));
    await tester.pumpAndSettle();
    expect(find.byType(SignatureView), findsOneWidget);
    expect(find.text('Remove signature'), findsOneWidget);

    await tester.tap(find.text('Choose dates'));
    await tester.pumpAndSettle();
    expect(find.byType(SignatureView), findsOneWidget); // The same dates.
    await tester.enterText(field('From'), '01012026');
    await tester.pumpAndSettle();
    expect(find.byType(SignatureView), findsNothing);
    expect(find.text('Draw signature'), findsOneWidget);
    // Nobody asked for it to be kept.
    expect(container.read(savedSignatureProvider), isNull);
  });

  const saved = PilotSignature([
    [Point(0, 0), Point(60, 20)],
  ]);

  testWidgets('a pilot is told before exporting that corrections are printed', (
    tester,
  ) async {
    final record = flight(date: const CalendarDate(2026, 3, 14));
    await pumpScreen(
      tester,
      corrected: [
        CorrectedFlight(
          record: record,
          changes: [
            FlightRevisionEntry(
              kind: FlightRevisionKind.tombstone,
              recordedAt: UtcInstant.utc(2026, 4, 1),
              before: record.flight,
              after: record.flight,
            ),
          ],
        ),
      ],
    );
    await tap(tester, 'Export & Seal');
    expect(
      find.textContaining('One change to entries you had already exported'),
      findsOneWidget,
    );
  });

  String? stored() =>
      container.read(sharedPreferencesProvider).getString(savedSignatureKey);

  testWidgets('a drawn signature is kept when the pilot says so', (
    tester,
  ) async {
    await pumpScreen(tester);
    await tester.tap(find.text('Draw signature'));
    await tester.pumpAndSettle();
    await tester.drag(
      find.byKey(const ValueKey('signature-pad')),
      const Offset(60, 20),
    );
    await tester.tap(find.text('Save this signature for later exports'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sign'));
    await tester.pumpAndSettle();

    expect(find.byType(SignatureView), findsOneWidget);
    expect(PilotSignature.tryParse(stored()), isNotNull);
    await tester.tap(find.text('Remove signature'));
    await tester.pumpAndSettle();
    expect(find.text('Sign with saved signature'), findsOneWidget);
  });

  testWidgets('a saved signature signs nothing until the pilot confirms it for '
      'these dates, and signs one export only', (tester) async {
    await pumpScreen(tester, savedSignature: saved);
    expect(find.byType(SignatureView), findsNothing);

    await tester.tap(find.text('Sign with saved signature'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Flights from 04-11-2021 to 20-12-2026'),
      findsOneWidget,
    );
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.byType(SignatureView), findsNothing);

    await tester.tap(find.text('Sign with saved signature'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sign'));
    await tester.pumpAndSettle();
    expect(find.byType(SignatureView), findsOneWidget);

    await makePdf(tester, 'Export & Seal');
    await tap(tester, 'Save to a file');
    await tap(tester, 'Done');
    expect(find.byType(SignatureView), findsNothing);
    expect(find.text('Sign with saved signature'), findsOneWidget);
  });

  testWidgets('another signature can be drawn without touching the saved one', (
    tester,
  ) async {
    await pumpScreen(tester, savedSignature: saved);
    await tester.tap(find.text('Sign with saved signature'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Redraw'));
    await tester.pumpAndSettle();
    expect(find.text('Replace my saved signature'), findsOneWidget);
    await tester.drag(
      find.byKey(const ValueKey('signature-pad')),
      const Offset(20, 60),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sign'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<SignatureView>(find.byType(SignatureView)).signature,
      isNot(same(container.read(savedSignatureProvider))),
    );
    expect(stored(), saved.toJson());
  });

  testWidgets('drawing on a short screen does not scroll the pad away', (
    tester,
  ) async {
    await pumpScreen(tester);
    await tester.tap(find.text('Draw signature'));
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(700, 330);
    await tester.pumpAndSettle();
    final pad = find.byKey(const ValueKey('signature-pad'));
    await tester.ensureVisible(pad);
    await tester.pumpAndSettle();
    final before = tester.getRect(pad);
    await tester.drag(pad, const Offset(20, -40));
    await tester.pumpAndSettle();
    expect(tester.getRect(pad), before);
  });

  testWidgets('a saved signature can be deleted', (tester) async {
    await pumpScreen(tester, savedSignature: saved);
    await tester.tap(find.text('Delete saved signature'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(stored(), isNull);
    expect(find.text('Draw signature'), findsOneWidget);
    expect(find.text('Delete saved signature'), findsNothing);
  });

  testWidgets('the EASA sheet carries the EASA number, whichever licence is '
      'primary', (tester) async {
    await pumpScreen(
      tester,
      licences: const [
        Licence(jurisdictionId: 'us.faa.part61', number: '1234567'),
        Licence(jurisdictionId: 'eu.easa.part-fcl', number: 'DE.FCL.12345'),
      ],
    );

    expect(find.text('DE.FCL.12345'), findsOneWidget);
    expect(find.text('1234567'), findsNothing);
  });

  testWidgets('starting totals say which columns they leave short, and a range '
      'they cover entirely has nothing to print', (tester) async {
    await pumpScreen(
      tester,
      starting: const StartingTotals(
        upTo: CalendarDate(2022, 12, 31),
        totalTime: FlightDuration(60000),
        byJurisdiction: {
          'eu.easa.part-fcl': {'pic': FlightDuration(50000)},
        },
      ),
    );
    expect(find.textContaining('up to 31-12-2022 are brought'), findsOneWidget);
    final short = tester.widget<NeuNote>(find.byType(NeuNote)).text;
    expect(short, contains('night landings, night, IFR, co-pilot'));
    expect(short, isNot(contains('PIC')));

    await tester.tap(find.text('Choose dates'));
    await tester.pumpAndSettle();
    expect(canExport(tester), isTrue);
    await tester.enterText(field('To'), '31122022');
    await tester.pumpAndSettle();
    expect(find.textContaining('after your starting totals'), findsOneWidget);
    expect(canExport(tester), isFalse);
    await tester.enterText(field('To'), '01012023');
    await tester.pumpAndSettle();
    expect(canExport(tester), isTrue);
  });

  testWidgets('sharing seals first, and the same PDF can then be printed and '
      'saved without a second export', (tester) async {
    final db = await pumpScreen(tester);
    await makePdf(tester, 'Export & Seal');
    expect(await exportCount(db), 0);

    await tap(tester, 'Share');
    await tap(tester, 'Print');
    await tap(tester, 'Save to a file');
    expect(output.done, [('share', 1), ('print', 1), ('save', 1)]);
    expect(
      output.fileNames.single,
      matches(r'^amc1_fcl050_2021-11-04_to_2026-12-20_made_[\d-]{10}\.pdf$'),
    );

    await tap(tester, 'Done');
    expect(find.textContaining('exported; 0 sealed'), findsOneWidget);
    expect(await exportCount(db), 1);
  });

  testWidgets('the FAA logbook has its own number, file and export record, and '
      'no addresses', (tester) async {
    final db = await pumpScreen(
      tester,
      screen: const PrintFaaLogbookScreen(),
      licences: const [
        Licence(jurisdictionId: 'eu.easa.part-fcl', number: 'IT.FCL.1'),
        Licence(jurisdictionId: 'us.faa.part61', number: '7654321'),
      ],
    );
    expect(find.text('Print FAA logbook'), findsOneWidget);
    expect(find.text('7654321'), findsOneWidget);
    expect(find.text('IT.FCL.1'), findsNothing);
    expect(find.text('+ Add an address'), findsNothing);

    await makePdf(tester, 'Export & Seal');
    await tap(tester, 'Share');
    expect(
      output.fileNames.single,
      startsWith('faa_logbook_2021-11-04_to_2026-12-20_made_'),
    );
    final record = await db.select(db.exportRecordsTable).getSingle();
    expect(record.format, faaLogbookExportFormatLabel);
  });

  testWidgets('a cancelled save, or closing without choosing, seals nothing', (
    tester,
  ) async {
    final db = await pumpScreen(tester);
    output.cancelSave = true;
    await makePdf(tester, 'Export & Seal');
    await tap(tester, 'Save to a file');
    expect(output.done, [('save', 0)]);

    await tap(tester, 'Close');
    expect(find.text('Nothing was exported or sealed.'), findsOneWidget);
    expect(await exportCount(db), 0);
  });

  testWidgets('a save is sealed once the file is written', (tester) async {
    final db = await pumpScreen(tester);
    await makePdf(tester, 'Export & Seal');
    await tap(tester, 'Save to a file');
    expect(output.done, [('save', 0)]);
    expect(await exportCount(db), 1);
  });

  testWidgets('nothing is shared when sealing fails', (tester) async {
    final db = await pumpScreen(tester);
    await makePdf(tester, 'Export & Seal');
    await db.customStatement('DROP TABLE export_records');
    await tap(tester, 'Share');
    expect(find.textContaining('could not be sealed'), findsOneWidget);
    expect(output.fileNames, isEmpty);
  });

  testWidgets('a preview can be printed and never seals, and a print that '
      'fails says so', (tester) async {
    final db = await pumpScreen(tester);
    output.failPrint = true;
    await makePdf(tester, 'Preview');
    await tap(tester, 'Print');
    expect(find.text('The PDF could not be printed.'), findsOneWidget);
    expect(output.fileNames.single, startsWith('amc1_fcl050_preview_'));
    await tap(tester, 'Close');
    expect(await exportCount(db), 0);
  });

  testWidgets("starts from the Logbook filter's dates, open ends filled in", (
    tester,
  ) async {
    await pumpScreen(
      tester,
      filter: const LogbookFilter(from: CalendarDate(2025, 1, 1)),
    );
    expect(find.text('01-01-2025'), findsOneWidget);
    expect(find.text('20-12-2026'), findsOneWidget);
    expect(find.textContaining('from your Logbook filter'), findsOneWidget);
    expect(canExport(tester), isTrue);

    await tester.enterText(field('To'), '01022026');
    await tester.pumpAndSettle();
    expect(find.textContaining('from your Logbook filter'), findsNothing);
  });

  testWidgets('a filter without dates leaves all dates chosen', (tester) async {
    await pumpScreen(tester, filter: const LogbookFilter(searchText: 'D-EABC'));
    expect(find.textContaining('Every flight, from'), findsOneWidget);
  });
}
