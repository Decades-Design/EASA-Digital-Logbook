import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:easa_digital_log/data/database.dart';
import 'package:easa_digital_log/data/repositories/aircraft_repository.dart';
import 'package:easa_digital_log/data/repositories/flight_read_repository_drift.dart';
import 'package:easa_digital_log/data/repositories/flight_repository_drift.dart';
import 'package:easa_digital_log/data/repositories/licence_repository.dart';
import 'package:easa_digital_log/domain/model/calendar_date.dart';
import 'package:easa_digital_log/domain/model/flight_logbook_date.dart';
import 'package:easa_digital_log/domain/model/flight_question.dart';
import 'package:easa_digital_log/domain/model/flight_times.dart';
import 'package:easa_digital_log/domain/model/incomplete_flight.dart';
import 'package:easa_digital_log/domain/pilot_record/licence.dart';
import 'package:easa_digital_log/domain/repository/flight_read_repository.dart';
import 'package:easa_digital_log/io/canonical_import_row.dart';
import 'package:easa_digital_log/io/import_adapter.dart';
import 'package:easa_digital_log/ui/entry/new_flight_screen.dart';
import 'package:easa_digital_log/ui/io/import_preview_screen.dart';
import 'package:easa_digital_log/ui/io/print_logbook_screen.dart';
import 'package:easa_digital_log/ui/logbook/flight_detail_screen.dart';
import 'package:easa_digital_log/ui/logbook/incomplete_flights.dart';
import 'package:easa_digital_log/ui/providers/aerodrome_providers.dart';
import 'package:easa_digital_log/ui/providers/database_provider.dart';
import 'package:easa_digital_log/ui/providers/jurisdiction_providers.dart';
import 'package:easa_digital_log/ui/theme/app_theme.dart';
import 'package:easa_digital_log/ui/widgets/neu_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/experience_logbook.dart' as logbook;
import '../../support/experience_logbook.dart' show easa, faa;
import '../../support/preferences.dart';
import '../../support/sample_fleet.dart';

/// Flights logged by the total time the pilot wrote down, on every screen that
/// makes or shows one.
void main() {
  const easaLicence = Licence(jurisdictionId: easa);
  const faaLicence = Licence(jurisdictionId: faa);

  late AppDatabase db;
  late DriftFlightRepository flights;
  late DriftFlightReadRepository reader;
  late ProviderContainer container;

  Future<void> open(WidgetTester tester, List<Licence> licences) async {
    tester.view.physicalSize = const Size(390, 9000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    addTearDown(db.close);
    flights = DriftFlightRepository(db);
    reader = DriftFlightReadRepository(db);
    await seedSampleFleet(db);
    for (final licence in licences) {
      await LicenceRepository(db).save(licence);
    }
    container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        // The assets, which a widget test's fake clock never finishes loading.
        jurisdictionRegistryProvider.overrideWith(
          (ref) async => logbook.registry,
        ),
        aerodromeDirectoryProvider.overrideWith(
          (ref) async => logbook.aerodromes,
        ),
        await preferencesOverride(),
      ],
    );
    addTearDown(container.dispose);
  }

  Future<void> show(WidgetTester tester, Widget screen) async {
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(theme: AppTheme.light(), home: const Text('Behind')),
      ),
    );
    tester
        .state<NavigatorState>(find.byType(Navigator))
        .push<void>(MaterialPageRoute(builder: (_) => screen))
        .ignore();
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Finder boxes(String label) => find.descendant(
    of: find.widgetWithText(NeuField, label),
    matching: find.byType(TextField),
  );

  Future<void> setTime(
    WidgetTester tester,
    String label,
    String hour,
    String minute,
  ) async {
    await tap(tester, find.text(label));
    await tap(tester, find.byTooltip('Switch to text input mode'));
    final fields = find.descendant(
      of: find.byType(Dialog),
      matching: find.byType(TextField),
    );
    await tester.enterText(fields.at(0), hour);
    await tester.enterText(fields.at(1), minute);
    await tap(tester, find.text('OK'));
  }

  // One-shot queries: a drift stream started inside a widget test's fake clock
  // never delivers to an `await`.
  Future<List<FlightRecord>> drafts() async => [
    for (final row in await db.select(db.flightsTable).get())
      (await reader.findDraft(row.id))!,
  ];
  Future<int> waiting() async =>
      (await db.select(db.incompleteFlightsTable).get()).length;

  Future<FlightRecord> addUntimed() async {
    final id = await flights.createDraft(
      logbook
          .withoutTimes(logbook.flight(hours: 1.4))
          .flight
          .copyWith(aircraftRegistration: 'G-ARRW'),
      aircraftId: (await AircraftRepository(
        db,
      ).findIdByRegistration('G-ARRW'))!,
    );
    return (await reader.findDraft(id))!;
  }

  IncompleteFlight entry({
    String registration = 'G-ARRW',
    List<String> notes = const ['Total duration in ForeFlight: 1.4 h.'],
  }) => IncompleteFlight(
    aircraftRegistration: registration,
    route: const ['HOME', 'AWAY'],
    date: const CalendarDate(2026, 6, 1),
    capacity: logbook.capacityOf(logbook.Seat.pic),
    notes: notes,
  );
  Future<void> wait(List<IncompleteFlight> entries) => flights.applyImportBatch(
    sourceLabel: 'Test',
    flights: const [],
    incomplete: entries,
  );

  group('the flight form', () {
    testWidgets('takes a total where only the FAA licence is held, and the '
        'two times instead of it', (tester) async {
      await open(tester, const [faaLicence]);
      await show(tester, const NewFlightScreen());
      await tester.enterText(find.byType(TextField).first, 'G-ARRW');
      await tap(tester, find.text('Just me'));
      await tester.enterText(boxes('From'), 'HOME');
      await tester.enterText(boxes('To'), 'AWAY');
      await tap(tester, find.text('Save').last);
      expect(find.text('Missing: times, or the total time.'), findsOneWidget);

      await tester.enterText(boxes('Total time').first, '1');
      await tester.enterText(boxes('Total time').last, '24');
      await tester.pumpAndSettle();
      // With one time there is no total to enter, until it is taken away.
      await setTime(tester, 'Off blocks', '10', '00');
      expect(boxes('Total time'), findsNothing);
      await tap(tester, find.text('Clear'));
      await tap(tester, find.text('Save').last);

      final saved = (await drafts()).single.flight;
      expect(saved.recordedTotal!.inMinutes, 84);
      expect(saved.offBlocks, isNull);
      expect(saved.notAsked, {
        FlightQuestion.blockTimes,
        FlightQuestion.prePlannedRoute,
        FlightQuestion.ifr,
      });
    });

    testWidgets('asks for the times where an EASA licence is held', (
      tester,
    ) async {
      await open(tester, const [faaLicence, easaLicence]);
      await show(tester, const NewFlightScreen());
      expect(boxes('Total time'), findsNothing);
      await tester.enterText(find.byType(TextField).first, 'G-ARRW');
      await tap(tester, find.text('Just me'));
      await tester.enterText(boxes('From'), 'HOME');
      await tester.enterText(boxes('To'), 'AWAY');
      await tap(tester, find.text('Save').last);
      expect(find.text('Missing: off blocks, on blocks.'), findsOneWidget);
      expect(await drafts(), isEmpty);
    });

    testWidgets('keeps the total of a flight that has one, and takes the '
        'times once they are found', (tester) async {
      await open(tester, const [easaLicence]);
      final record = await addUntimed();
      await show(tester, NewFlightScreen.edit(record: record, isDraft: true));
      expect(boxes('Total time'), findsNWidgets(2));
      await tester.enterText(find.byType(TextField).last, 'Calm');
      await tester.pumpAndSettle();
      await tap(tester, find.text('Save').last);
      expect(
        (await drafts()).single.flight,
        record.flight.copyWith(remarks: 'Calm'),
      );

      await show(
        tester,
        NewFlightScreen.edit(record: (await drafts()).single, isDraft: true),
      );
      await setTime(tester, 'Off blocks', '10', '00');
      await tap(tester, find.text('Save').last);
      expect(
        (await drafts()).single.flight.recordedTotal,
        isNotNull,
        reason: 'one time says nothing',
      );
      await setTime(tester, 'On blocks', '11', '30');
      await tap(tester, find.text('Save').last);
      final timed = (await drafts()).single.flight;
      expect(timed.blockTimes, isNotNull);
      expect(timed.blockTime.inMinutes, 90);
      expect((timed.recordedDate, timed.recordedTotal), (null, null));
      expect(timed.logbookDate, record.flight.logbookDate);
    });

    testWidgets('finishes an imported flight with the total of its file', (
      tester,
    ) async {
      await open(tester, const [easaLicence]);
      await wait([entry()]);
      final row = (await db.select(db.incompleteFlightsTable).get()).single;
      await show(
        tester,
        NewFlightScreen.complete(
          record: IncompleteFlightRecord(id: row.id, flight: entry()),
        ),
      );
      await tap(tester, find.text('No times, use the total of 1:24'));
      await tap(tester, find.text('Save').last);
      expect(await waiting(), 0);
      expect((await drafts()).single.flight.recordedTotal!.inMinutes, 84);
    });
  });

  group('waiting flights', () {
    testWidgets('take their totals together, and can be put back', (
      tester,
    ) async {
      await open(tester, const [easaLicence]);
      await wait([
        entry(),
        entry(notes: const ['Total duration in ForeFlight: 0.9 h.']),
        // Nothing to log it by.
        entry(notes: const []),
      ]);
      await show(tester, const IncompleteFlightsScreen());
      expect(
        find.text('2 flights have a total time but no block times.'),
        findsOneWidget,
      );
      await tap(tester, find.text('Use the total times from your file'));
      expect(find.text('Together: 2:18'), findsOneWidget);
      expect(
        find.textContaining('In your printed logbook their departure'),
        findsOneWidget,
      );
      await tap(tester, find.text('Use the total of 2 flight(s)'));
      expect(await waiting(), 1);
      expect(
        [for (final record in await drafts()) record.flight.blockTime.inMinutes]
          ..sort(),
        [54, 84],
      );

      await tap(tester, find.text('Undo'));
      expect(await waiting(), 3);
      expect(await drafts(), isEmpty);
    });

    testWidgets('with wheel times are left for the pilot to choose', (
      tester,
    ) async {
      await open(tester, const [easaLicence]);
      final timed = logbook.flight(hours: 1.4).flight;
      await wait([
        entry(),
        entry().copyWith(takeoff: timed.offBlocks, landing: timed.onBlocks),
      ]);
      await show(tester, const IncompleteFlightsScreen());
      await tap(tester, find.text('Use the total times from your file'));
      expect(find.text('Use the total of 1 flight(s)'), findsOneWidget);
      expect(
        find.textContaining('1 not ticked: it has wheels off and on times'),
        findsOneWidget,
      );
    });
  });

  for (final (licences, drafted, left) in [
    ([faaLicence], 1, 0),
    ([easaLicence, faaLicence], 0, 1),
  ]) {
    testWidgets('an import with totals alone gives $drafted complete flights '
        'and leaves $left waiting with ${licences.length} licence(s)', (
      tester,
    ) async {
      await open(tester, licences);
      await show(
        tester,
        ImportPreviewScreen(
          parseResult: ImportParseResult(
            rows: const [],
            incomplete: [
              IncompleteImportRow(
                sourceRowNumber: 1,
                flight: entry(),
                aircraft: sampleFleet.firstWhere(
                  (aircraft) => aircraft.registration == 'G-ARRW',
                ),
              ),
            ],
            errors: const [],
          ),
          sourceLabel: 'Test',
        ),
      );
      await tap(tester, find.text('Import 1 flight(s)'));
      expect((await drafts()).length, drafted);
      expect(await waiting(), left);
    });
  }

  testWidgets('the flight says that its times are not recorded', (
    tester,
  ) async {
    await open(tester, const [easaLicence]);
    final record = await addUntimed();
    await show(tester, FlightDetailScreen(record: record, isDraft: true));
    expect(find.text('not recorded'), findsOneWidget);
    expect(find.text('1:24'), findsWidgets);
  });

  testWidgets('printing says which columns stay empty, where they are asked '
      'for', (tester) async {
    await open(tester, const [easaLicence, faaLicence]);
    await addUntimed();
    final note = find.text(
      '1 flight was logged by its total time. Its departure and arrival times '
      'stay empty.',
    );
    await show(tester, const PrintEasaLogbookScreen());
    expect(note, findsOneWidget);
    await show(tester, const PrintFaaLogbookScreen());
    expect(note, findsNothing);
  });
}
