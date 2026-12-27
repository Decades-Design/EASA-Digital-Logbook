import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:easa_digital_log/data/database.dart';
import 'package:easa_digital_log/data/repositories/licence_repository.dart';
import 'package:easa_digital_log/data/repositories/starting_totals_repository.dart';
import 'package:easa_digital_log/domain/model/calendar_date.dart';
import 'package:easa_digital_log/domain/model/flight_duration.dart';
import 'package:easa_digital_log/domain/model/utc_instant.dart';
import 'package:easa_digital_log/domain/totals/starting_totals.dart';
import '../../support/sample_currency_data.dart' show sampleLicences;
import '../../support/seed_sample_data.dart';
import 'package:easa_digital_log/ui/providers/database_provider.dart';
import 'package:easa_digital_log/ui/providers/flight_records_providers.dart';
import 'package:easa_digital_log/ui/providers/jurisdiction_projection_providers.dart';
import 'package:easa_digital_log/ui/providers/jurisdiction_providers.dart';
import 'package:easa_digital_log/ui/theme/app_theme.dart';
import 'package:easa_digital_log/ui/totals/totals_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import '../../support/preferences.dart';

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

    // See aircraft_list_screen_test.dart's own note on `closeStreamsSynchronously`.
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
    await tester.runAsync(() async {
      // Listened to rather than only read, since Riverpod pauses a stream
      // nobody listens to; and inside `runAsync`, so the streams start on
      // the real clock.
      container.listen(allFlightRecordsProvider, (_, _) {});
      await container.read(jurisdictionProjectionsProvider.future);
      await container.read(allFlightRecordsProvider.future);
      await container.read(primaryJurisdictionIdProvider.future);
    });

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(theme: AppTheme.light(), home: const TotalsScreen()),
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

  testWidgets('renders real, repository-backed totals once seeded', (
    tester,
  ) async {
    await pumpScreen(tester, seed: seedSampleData);

    expect(find.text('No licence on file yet'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('PIC, night and the like always show which licence they are read '
      'under, and follow it when it changes', (tester) async {
    await pumpScreen(tester, seed: seedSampleData);
    // Total time is the same under every licence, so it names none.
    expect(find.text('EASA Part-FCL'), findsNothing);

    await tester.tap(find.text('Function'));
    await tester.pumpAndSettle();
    expect(find.text('EASA Part-FCL'), findsOneWidget);
    expect(find.text('PICUS'), findsOneWidget);
    expect(find.text('Acting PIC'), findsNothing);

    await tester.tap(find.text('EASA Part-FCL'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('FAA Part 61').last);
    await tester.pumpAndSettle();
    expect(find.text('FAA Part 61'), findsOneWidget);
    expect(find.text('Acting PIC'), findsOneWidget);
    expect(find.text('PICUS'), findsNothing);

    // The choice holds on the next page, and is still named there.
    await tester.tap(find.text('Conditions'));
    await tester.pumpAndSettle();
    expect(find.text('FAA Part 61'), findsOneWidget);
    expect(find.text('Night'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a sideways swipe turns the page', (tester) async {
    await pumpScreen(tester, seed: seedSampleData);
    expect(find.text('RECENT'), findsOneWidget);

    await tester.fling(find.text('RECENT'), const Offset(-300, 0), 1000);
    await tester.pumpAndSettle();
    expect(find.text('RECENT'), findsNothing);
    expect(find.text('SINGLE-PILOT'), findsOneWidget);
  });

  group('with starting totals', () {
    const paper = StartingTotals(
      upTo: CalendarDate(1990, 1, 1),
      totalTime: FlightDuration(2000 * 60),
      landingsDay: 1500,
      byJurisdiction: {
        'eu.easa.part-fcl': {'pic': FlightDuration(1800 * 60)},
      },
    );

    testWidgets('every career figure adds them, says so, and says when one was '
        'never entered', (tester) async {
      await pumpScreen(
        tester,
        seed: (db) async {
          await LicenceRepository(db).save(sampleLicences.first);
          await StartingTotalsRepository(db).save(paper);
        },
      );
      expect(find.text('2000:00'), findsOneWidget);
      expect(
        find.text('includes 2000:00 carried over, up to 01-01-1990'),
        findsOneWidget,
      );

      await tester.tap(find.text('Function'));
      await tester.pumpAndSettle();
      expect(find.text('1800:00'), findsOneWidget);
      expect(find.text('1800:00 carried over'), findsOneWidget);
      // PICUS, SPIC, co-pilot, dual, instructor and solo.
      expect(find.text('flights in the app only'), findsNWidgets(6));

      await tester.tap(find.text('Ops'));
      await tester.pumpAndSettle();
      expect(
        find.text('1500 landings in all, 1500 carried over'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('flights they already include are not added again', (
      tester,
    ) async {
      final today = CalendarDate.fromUtcInstant(
        UtcInstant.fromDateTime(DateTime.now().toUtc()),
      );
      await pumpScreen(
        tester,
        seed: (db) async {
          await seedSampleData(db);
          await StartingTotalsRepository(db).save(paper.copyWith(upTo: today));
        },
      );
      expect(find.text('2000:00'), findsOneWidget);
      expect(
        find.textContaining('are already in your starting totals'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  });
}
