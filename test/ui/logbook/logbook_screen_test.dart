import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:easa_digital_log/data/database.dart';
import '../../support/seed_sample_data.dart';
import 'package:easa_digital_log/ui/entry/new_flight_screen.dart';
import 'package:easa_digital_log/ui/logbook/logbook_screen.dart';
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
    await tester.runAsync(
      () => container.read(jurisdictionProjectionsProvider.future),
    );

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

  testWidgets(
    'shows the no-licence empty state for a fresh install with no pilot '
    'profile',
    (tester) async {
      await pumpScreen(tester);

      expect(find.text('No licence on file yet'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'renders a chronological list of real, repository-backed flights once '
    'seeded',
    (tester) async {
      await pumpScreen(tester, seed: seedSampleData);

      expect(find.text('No licence on file yet'), findsNothing);
      expect(find.text('No flights logged yet'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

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
    const draftRoute = 'EGKA → EGHH';
    const acceptedRoute = 'EGKA → EGMD';
    const waitingRoute = 'EGKA → EGKK';

    /// One accepted flight, one draft, one entry needing information, all on
    /// G-ARRW in the same month.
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
      for (final route in [draftRoute, acceptedRoute, waitingRoute]) {
        expect(
          find.text(route),
          routes.contains(route) ? findsOneWidget : findsNothing,
          reason: route,
        );
      }
    }

    testWidgets('each choice shows its own flights', (tester) async {
      await pumpScreen(tester, seed: seedOneOfEach);
      expectShown({draftRoute, acceptedRoute, waitingRoute});
      // Counted, but without adding time: 1:00 for each complete flight.
      expect(find.text('3 · 2:00'), findsOneWidget);

      await tester.tap(find.text('Accepted'));
      await tester.pumpAndSettle();
      expectShown({acceptedRoute});
      expect(find.text('1 · 1:00'), findsOneWidget);

      await tester.tap(find.text('Drafts'));
      await tester.pumpAndSettle();
      expectShown({draftRoute, waitingRoute});
    });

    testWidgets('search looks only through the chosen flights, and clearing '
        'it keeps the choice', (tester) async {
      await pumpScreen(tester, seed: seedOneOfEach);
      await tester.tap(find.text('Drafts'));
      await tester.enterText(find.byType(TextField), 'g-arrw');
      await tester.pumpAndSettle();
      expectShown({draftRoute, waitingRoute});

      await tester.enterText(find.byType(TextField), 'eghh');
      await tester.pumpAndSettle();
      expectShown({draftRoute});

      await tester.enterText(find.byType(TextField), 'egmd');
      await tester.pumpAndSettle();
      expectShown({});
      expect(find.text('No flights match these filters.'), findsOneWidget);

      await tester.tap(find.text('Accepted'));
      await tester.pumpAndSettle();
      expectShown({acceptedRoute});

      await tester.enterText(find.byType(TextField), '');
      await tester.pumpAndSettle();
      expectShown({acceptedRoute});
    });

    testWidgets('an entry needing information opens to be completed', (
      tester,
    ) async {
      await pumpScreen(tester, seed: seedOneOfEach);
      expect(find.text('NEEDS INFO'), findsOneWidget);
      await tester.tap(find.text(waitingRoute));
      await tester.pumpAndSettle();
      expect(find.byType(NewFlightScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'with nothing exported, Accepted says how a flight gets there',
      (tester) async {
        await pumpScreen(
          tester,
          seed: (db) async {
            await seedOneOfEach(db);
            await db.delete(db.flightsTable).go();
          },
        );
        await tester.tap(find.text('Accepted'));
        await tester.pumpAndSettle();
        expect(find.textContaining('No accepted flights yet'), findsOneWidget);
      },
    );
  });
}
