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
import 'package:easa_digital_log/ui/providers/flight_question_providers.dart';
import 'package:easa_digital_log/ui/providers/flight_records_providers.dart';
import 'package:easa_digital_log/ui/providers/jurisdiction_projection_providers.dart';
import 'package:easa_digital_log/ui/providers/jurisdiction_providers.dart';
import 'package:easa_digital_log/ui/theme/app_theme.dart';
import 'package:easa_digital_log/ui/totals/figure_flights_screen.dart';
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
      await container.read(flightQuestionsProvider.future);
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
    'without a licence it shows the time flown, and asks for one where '
    'a figure depends on it',
    (tester) async {
      await pumpScreen(
        tester,
        seed: (db) async {
          await seedSampleData(db);
          for (final licence in await LicenceRepository(db).findAll()) {
            await LicenceRepository(db).delete(licence.jurisdictionId);
          }
        },
      );
      expect(find.text('Add your licence'), findsNothing);
      await tester.tap(find.text('Function'));
      await tester.pumpAndSettle();
      expect(find.text('Add your licence'), findsOneWidget);
      expect(find.text('Solo'), findsOneWidget);
      for (final figure in ['PIC', 'Dual', 'Night', 'Cross-country']) {
        expect(find.text(figure), findsNothing, reason: figure);
      }
      await tester.tap(find.text('Conditions'));
      await tester.pumpAndSettle();
      expect(find.text('Add your licence'), findsOneWidget);
      expect(find.text('Night'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('renders real, repository-backed totals once seeded', (
    tester,
  ) async {
    await pumpScreen(tester, seed: seedSampleData);

    expect(find.text('Add your licence'), findsNothing);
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

  Future<void> choosePeriod(
    WidgetTester tester,
    String now,
    String next,
  ) async {
    await tester.tap(find.text(now).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text(next).last);
    await tester.pumpAndSettle();
  }

  /// Adds up the durations on the opened list, which must be what its headline
  /// says.
  void expectListAddsUp(WidgetTester tester) {
    final texts = [
      for (final text in tester.widgetList<Text>(
        find.descendant(
          of: find.byType(FigureFlightsScreen<FlightDuration>),
          matching: find.byType(Text),
        ),
      ))
        text.data ?? '',
    ];
    final times = [
      // What does not count is listed too, but under its own heading.
      for (final text in texts.takeWhile((text) => text != 'NOT COUNTED YET'))
        if (RegExp(r'^(\d+):(\d\d)$').firstMatch(text) case final match?)
          int.parse(match[1]!) * 60 + int.parse(match[2]!),
    ];
    expect(times.length, greaterThan(1));
    expect(times.skip(1).reduce((a, b) => a + b), times.first);
  }

  testWidgets('a period applies to every page and is named, with the days it '
      'covers', (tester) async {
    await pumpScreen(tester, seed: seedSampleData);
    await choosePeriod(tester, 'All time', 'Last year');

    final year = DateTime.now().toUtc().year - 1;
    expect(find.text('Last year'), findsOneWidget);
    expect(find.text('01-01-$year to 31-12-$year'), findsOneWidget);
    // Those name periods of their own.
    expect(find.text('RECENT'), findsNothing);
    expect(find.text('Dec'), findsOneWidget);

    for (final page in ['Aircraft', 'Function', 'Conditions', 'Ops']) {
      await tester.tap(find.text(page));
      await tester.pumpAndSettle();
      expect(find.text('Last year'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('chosen dates can be typed, and have to be in order', (
    tester,
  ) async {
    await pumpScreen(tester, seed: seedSampleData);
    await choosePeriod(tester, 'All time', 'Choose dates');
    final fields = find.byType(TextField);
    await tester.enterText(fields.first, '05062020');
    await tester.enterText(fields.last, '04062020');
    await tester.tap(find.text('Show totals'));
    await tester.pumpAndSettle();
    expect(find.text('This is before the first day'), findsOneWidget);

    await tester.enterText(fields.last, '0506');
    await tester.tap(find.text('Show totals'));
    await tester.pumpAndSettle();
    expect(find.text('Not a valid date'), findsOneWidget);

    await tester.enterText(fields.last, '05062020');
    await tester.tap(find.text('Show totals'));
    await tester.pumpAndSettle();
    expect(find.text('Chosen dates'), findsOneWidget);
    expect(find.text('05-06-2020'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'a figure opens the flights behind it, named with its licence and '
    'adding up to it',
    (tester) async {
      await pumpScreen(tester, seed: seedSampleData);
      await choosePeriod(tester, 'All time', 'Last 28 days');
      // Tall enough for every flight of the period to be built.
      tester.view.physicalSize = const Size(390, 6000);

      await tester.tap(find.text('TOTAL TIME OF FLIGHT'));
      await tester.tap(find.text('FLIGHTS'));
      await tester.pumpAndSettle();
      expect(find.text('Total time of flight'), findsOneWidget);
      expectListAddsUp(tester);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Function'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('PIC'));
      await tester.pumpAndSettle();
      expect(find.text('EASA Part-FCL'), findsOneWidget);
      expectListAddsUp(tester);

      // And a flight opens from there.
      await tester.tap(find.textContaining(' → ').first);
      await tester.pumpAndSettle();
      expect(find.text('Delete this flight'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('the graph of total hours can be read as a table, whose rows '
      'open their flights', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpScreen(tester, seed: seedSampleData);
    expect(find.bySemanticsLabel(RegExp('^Graph of total hours')), findsOne);

    // The same total heads the screen, ends the graph and ends the table.
    final headline = tester
        .widget<Text>(find.textContaining(RegExp(r'^\d+:\d\d$')).first)
        .data!;
    expect(find.textContaining('$headline on '), findsOneWidget);
    await tester.tap(find.text('Table'));
    await tester.pumpAndSettle();
    expect(
      find.bySemanticsLabel(RegExp('^Graph of total hours')),
      findsNothing,
    );
    final rows = find.bySemanticsLabel(
      RegExp(r'^Up to .* flown, .* in total$'),
    );
    expect(
      tester.getSemantics(rows.last).label,
      endsWith('$headline in total'),
    );

    // Tall enough for every flight of the year to be built.
    tester.view.physicalSize = const Size(390, 40000);
    await tester.tap(rows.last);
    await tester.pumpAndSettle();
    expectListAddsUp(tester);
    expect(tester.takeException(), isNull);
    semantics.dispose();
  });

  testWidgets('tapping the graph shows the total on that day', (tester) async {
    await pumpScreen(tester, seed: seedSampleData);
    final graph = find.byWidgetPredicate(
      (w) => w is CustomPaint && '${w.painter.runtimeType}' == '_GraphPainter',
    );
    await tester.tapAt(tester.getTopLeft(graph) + const Offset(1, 50));
    await tester.pumpAndSettle();
    expect(find.textContaining('0:00 on '), findsOneWidget);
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

    testWidgets('a figure opened shows what was carried over, and from where', (
      tester,
    ) async {
      await pumpScreen(
        tester,
        seed: (db) async {
          await LicenceRepository(db).save(sampleLicences.first);
          await StartingTotalsRepository(
            db,
          ).save(paper.copyWith(source: 'Jeppesen book'));
        },
      );
      await tester.tap(find.text('Function'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('PIC'));
      await tester.pumpAndSettle();
      expect(find.text('Carried over'), findsOneWidget);
      expect(find.text('Jeppesen book, up to 01-01-1990'), findsOneWidget);
      expect(find.text('1800:00'), findsNWidgets(2));
    });

    testWidgets('a period they only partly fall in leaves them out and warns', (
      tester,
    ) async {
      final today = CalendarDate.fromUtcInstant(
        UtcInstant.fromDateTime(DateTime.now().toUtc()),
      );
      await pumpScreen(
        tester,
        seed: (db) async {
          await seedSampleData(db);
          await StartingTotalsRepository(
            db,
          ).save(paper.copyWith(upTo: today.addDays(-10)));
        },
      );
      await choosePeriod(tester, 'All time', 'Last 28 days');
      expect(find.textContaining('have no dates inside them'), findsOneWidget);
      expect(find.textContaining('carried over'), findsNothing);
      expect(find.textContaining('already in your starting'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}
