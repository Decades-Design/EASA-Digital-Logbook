import 'package:easa_digital_log/ui/logbook/logbook_filter.dart';
import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:easa_digital_log/data/database.dart';
import '../../support/seed_sample_data.dart';
import 'package:easa_digital_log/ui/entry/new_flight_screen.dart';
import 'package:easa_digital_log/ui/logbook/flight_detail_screen.dart';
import 'package:easa_digital_log/ui/logbook/logbook_screen.dart';
import 'package:easa_digital_log/ui/providers/logbook_export_providers.dart';
import 'package:easa_digital_log/ui/providers/database_provider.dart';
import 'package:easa_digital_log/ui/providers/jurisdiction_projection_providers.dart';
import 'package:easa_digital_log/ui/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:easa_digital_log/data/mappers/incomplete_flight_mapper.dart';
import 'package:easa_digital_log/data/repositories/aircraft_repository.dart';
import 'package:easa_digital_log/data/repositories/flight_repository_drift.dart';
import 'package:easa_digital_log/data/repositories/licence_repository.dart';
import 'package:easa_digital_log/data/repositories/pilot_profile_repository.dart';
import 'package:easa_digital_log/domain/model/calendar_date.dart';
import 'package:easa_digital_log/domain/model/incomplete_flight.dart';
import 'package:easa_digital_log/domain/model/utc_instant.dart';
import '../../support/preferences.dart';
import '../../support/sample_currency_data.dart';
import '../../support/sample_totals_data.dart';

/// #56: the first widget test for this screen — proves the provider-
/// override capability actually works against a real database, jurisdiction
/// registry and aerodrome directory, not just architecturally.
void main() {
  Future<void> pumpScreen(
    WidgetTester tester, {
    Future<void> Function(AppDatabase db)? seed,
  }) async {
    tester.view.physicalSize = const Size(390, 2000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    // See aircraft_list_screen_test.dart's own note on `closeStreamsSynchronously`
    // — needed for `draftFlightRecordsProvider`/`committedFlightRecordsProvider`
    // (both drift `.watch()` streams) to behave under a widget test's fake clock.
    final db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    addTearDown(db.close);
    if (seed != null) await seed(db);

    final container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        await preferencesOverride(),
      ],
    );
    addTearDown(container.dispose);
    // `jurisdictionProjectionsProvider` reads the ~13MB bundled OurAirports
    // CSV via `rootBundle.loadString` — real file I/O, resolved via a real
    // `Timer`/event-loop turn that a widget test's fake clock never
    // advances on its own (`pumpAndSettle` only keeps pumping while new
    // *frames* get scheduled, and nothing schedules one while this is
    // still in flight, so it settles immediately without ever finishing).
    // `runAsync` gives it real wall-clock time to actually complete,
    // reading through the same container the widget below reuses.
    await tester.runAsync(() async {
      await container.read(jurisdictionProjectionsProvider.future);
      // What the flights are read with while there is no licence.
      await container.read(easaProjectionProvider.future);
    });

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const LogbookScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('a new logbook without a licence offers to add one', (
    tester,
  ) async {
    await pumpScreen(tester);

    expect(find.text('No flights logged yet'), findsOneWidget);
    expect(find.text('Add your licence'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('without a licence the flights still show, and open without a '
      'figure that depends on one', (tester) async {
    await pumpScreen(
      tester,
      seed: (db) async {
        await seedSampleData(db);
        for (final licence in await LicenceRepository(db).findAll()) {
          await LicenceRepository(db).delete(licence.jurisdictionId);
        }
      },
    );
    expect(find.text('No flights logged yet'), findsNothing);
    await tester.tap(find.textContaining('EGKA').first);
    await tester.pumpAndSettle();
    expect(find.byType(FlightDetailScreen), findsOneWidget);
    expect(find.text('Add your licence'), findsOneWidget);
    expect(find.textContaining('(EASA)'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'renders a chronological list of real, repository-backed flights once '
    'seeded',
    (tester) async {
      await pumpScreen(tester, seed: seedSampleData);

      expect(find.text('No flights logged yet'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('a date filter offers to export its dates, and other filters do '
      'not', (tester) async {
    await pumpScreen(tester, seed: seedSampleData);
    final filter = ProviderScope.containerOf(
      tester.element(find.byType(LogbookScreen)),
    ).read(logbookFilterProvider.notifier);
    final export = find.text('Export these dates');

    filter.set(const LogbookFilter(hasNightFlying: false));
    await tester.pumpAndSettle();
    expect(find.text('Clear all'), findsOneWidget);
    expect(export, findsNothing);

    filter.set(const LogbookFilter(from: CalendarDate(2020, 1, 1)));
    await tester.pumpAndSettle();
    await tester.tap(export);
    await tester.pumpAndSettle();
    expect(find.text('Export for which authority?'), findsOneWidget);
  });

  testWidgets('a row slides left to offer Repeat, which opens a new entry '
      'on the same route', (tester) async {
    await pumpScreen(tester, seed: seedSampleData);
    final row = find
        .textContaining(RegExp(r'^G-ARRW · PIC$'), findRichText: true)
        .first;
    final repeat = find.text('Repeat').hitTestable();
    expect(repeat, findsNothing);

    await tester.drag(row, const Offset(-220, 0));
    await tester.pumpAndSettle();
    expect(repeat, findsOneWidget);
    // The slide on its own opens nothing.
    expect(find.byType(NewFlightScreen), findsNothing);

    await tester.tap(repeat);
    await tester.pumpAndSettle();
    expect(find.byType(NewFlightScreen), findsOneWidget);
    expect(find.text('G-ARRW'), findsOneWidget);
    expect(find.text('EGKA'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  group('All, Accepted and Drafts', () {
    const unexportedRoute = 'EGKA → EGHH';
    const exportedRoute = 'EGKA → EGMD';
    const draftRoute = 'EGKA → EGKK';

    /// One exported flight, one complete but not exported, and one entry
    /// needing information, all on G-ARRW in the same month.
    Future<void> seedOneOfEach(AppDatabase db) async {
      await PilotProfileRepository(db).save(samplePilotProfile);
      for (final licence in sampleLicences) {
        await LicenceRepository(db).save(licence);
      }
      final sample = sampleTotalsFlights(
        const CalendarDate(2026, 6, 20),
      ).firstWhere((r) => r.aircraft.registration == 'G-ARRW');
      final aircraftId = await AircraftRepository(db).upsert(sample.aircraft);
      final flights = DriftFlightRepository(db);
      Future<String> add(int day, String destination) => flights.createDraft(
        sample.flight.copyWith(
          route: ['EGKA', destination],
          offBlocks: UtcInstant.utc(2026, 6, day, 10),
          onBlocks: UtcInstant.utc(2026, 6, day, 11),
          takeoff: null,
          landing: null,
        ),
        aircraftId: aircraftId,
      );
      await flights.commit(await add(1, 'EGMD'));
      await add(2, 'EGHH');
      await db
          .into(db.incompleteFlightsTable)
          .insert(
            IncompleteFlightsTableCompanion.insert(
              id: 'waiting',
              entry: encodeIncompleteFlight(
                const IncompleteFlight(
                  aircraftRegistration: 'G-ARRW',
                  route: ['EGKA', 'EGKK'],
                  date: CalendarDate(2026, 6, 3),
                ),
              ),
            ),
          );
    }

    void expectShown(Set<String> routes) {
      for (final route in [unexportedRoute, exportedRoute, draftRoute]) {
        expect(
          find.text(route),
          routes.contains(route) ? findsOneWidget : findsNothing,
          reason: route,
        );
      }
    }

    testWidgets('a complete flight is accepted whether or not it is exported, '
        'and only one needing information is a draft', (tester) async {
      await pumpScreen(tester, seed: seedOneOfEach);
      expectShown({unexportedRoute, exportedRoute, draftRoute});
      expect(find.text('DRAFT'), findsOneWidget);
      expect(find.text('NOT EXPORTED'), findsOneWidget);
      expect(find.text('1 flight needs attention'), findsOneWidget);
      // Counted, but without adding time: 1:00 for each complete flight.
      expect(find.text('3 · 2:00'), findsOneWidget);

      await tester.tap(find.text('Accepted'));
      await tester.pumpAndSettle();
      expectShown({unexportedRoute, exportedRoute});
      expect(find.text('2 · 2:00'), findsOneWidget);

      await tester.tap(find.text('Drafts'));
      await tester.pumpAndSettle();
      expectShown({draftRoute});
      expect(find.text('1 · 0:00'), findsOneWidget);
    });

    testWidgets('search looks only through the chosen flights, and clearing '
        'it keeps the choice', (tester) async {
      await pumpScreen(tester, seed: seedOneOfEach);
      await tester.tap(find.text('Drafts'));
      await tester.enterText(find.byType(TextField), 'g-arrw');
      await tester.pumpAndSettle();
      expectShown({draftRoute});

      await tester.enterText(find.byType(TextField), 'eghh');
      await tester.pumpAndSettle();
      expectShown({});
      expect(find.text('No flights match these filters.'), findsOneWidget);

      await tester.tap(find.text('Accepted'));
      await tester.pumpAndSettle();
      expectShown({unexportedRoute});

      await tester.enterText(find.byType(TextField), '');
      await tester.pumpAndSettle();
      expectShown({unexportedRoute, exportedRoute});
    });

    testWidgets('a draft opens to be completed', (tester) async {
      await pumpScreen(tester, seed: seedOneOfEach);
      await tester.tap(find.text(draftRoute));
      await tester.pumpAndSettle();
      expect(find.byType(NewFlightScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    Future<void> slideOpen(WidgetTester tester, String route) async {
      await tester.drag(find.text(route), const Offset(-260, 0));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete').hitTestable());
      await tester.pumpAndSettle();
    }

    Future<void> confirmDelete(WidgetTester tester) async {
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();
    }

    testWidgets('a flight never exported is deleted for good, once '
        'confirmed', (tester) async {
      await pumpScreen(tester, seed: seedOneOfEach);
      await slideOpen(tester, unexportedRoute);
      expect(find.textContaining('This cannot be undone'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expectShown({unexportedRoute, exportedRoute, draftRoute});

      await slideOpen(tester, unexportedRoute);
      await confirmDelete(tester);
      expectShown({exportedRoute, draftRoute});
      expect(find.textContaining('Deleted flights'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('an exported flight is deleted from its own page, keeps its '
        'record, and can be restored', (tester) async {
      await pumpScreen(tester, seed: seedOneOfEach);
      await tester.tap(find.text(exportedRoute));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Delete this flight'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete this flight'));
      await tester.pumpAndSettle();
      expect(find.textContaining('This cannot be undone'), findsNothing);
      await tester.enterText(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextField),
        ),
        'Entered twice',
      );
      await confirmDelete(tester);
      // Back on the Logbook, without it.
      expectShown({unexportedRoute, draftRoute});
      expect(find.text('2 · 1:00'), findsOneWidget);

      await tester.tap(find.text('Deleted flights (1)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(exportedRoute));
      await tester.pumpAndSettle();
      expect(find.text('Entered twice'), findsOneWidget);

      await tester.tap(find.widgetWithText(FilledButton, 'Restore'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Restore').last);
      await tester.pumpAndSettle();
      expect(find.text('Nothing deleted.'), findsOneWidget);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expectShown({unexportedRoute, exportedRoute, draftRoute});
      expect(tester.takeException(), isNull);
    });

    testWidgets('a draft can be deleted from the list', (tester) async {
      await pumpScreen(tester, seed: seedOneOfEach);
      await slideOpen(tester, draftRoute);
      await confirmDelete(tester);
      expectShown({unexportedRoute, exportedRoute});
    });
  });
}
