import 'dart:math';

import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:easa_digital_log/data/database.dart';
import 'package:easa_digital_log/data/repositories/flight_repository_drift.dart';
import 'package:easa_digital_log/data/repositories/held_rating_repository.dart';
import 'package:easa_digital_log/data/repositories/licence_repository.dart';
import 'package:easa_digital_log/data/repositories/medical_certificate_repository.dart';
import 'package:easa_digital_log/data/repositories/pilot_profile_repository.dart';
import 'package:easa_digital_log/domain/model/calendar_date.dart';
import 'package:easa_digital_log/domain/model/utc_instant.dart';
import 'package:easa_digital_log/export/logbook_export_plan.dart';
import 'package:easa_digital_log/export/amc1_fcl050_layout.dart';
import 'package:easa_digital_log/export/logbook_layout.dart';
import 'package:easa_digital_log/ui/currency/currency_screen.dart';
import 'package:easa_digital_log/ui/logbook/logbook_screen.dart';
import 'package:easa_digital_log/ui/providers/currency_providers.dart';
import 'package:easa_digital_log/ui/providers/database_provider.dart';
import 'package:easa_digital_log/ui/providers/logbook_export_providers.dart';
import 'package:easa_digital_log/ui/providers/flight_records_providers.dart';
import 'package:easa_digital_log/ui/providers/jurisdiction_providers.dart';
import 'package:easa_digital_log/ui/providers/repository_providers.dart';
import 'package:easa_digital_log/ui/theme/app_theme.dart';
import 'package:easa_digital_log/ui/totals/totals_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../tool/seed_dev_data.dart';
import '../support/preferences.dart';
import '../support/sample_currency_data.dart';

/// #89: the app over 10,000 flights, a career's logbook.
///
/// Prints how long each step takes and fails on one far over what it took when
/// this was written, which is about a fifth of its limit on a desktop. Tests
/// run unoptimised, so the figures are no measure of a phone: they catch work
/// that grows faster than the logbook, such as a query per flight.
void main() {
  const flightCount = 10000;

  Future<T> timed<T>(String step, int limitMs, Future<T> Function() run) async {
    final watch = Stopwatch()..start();
    final result = await run();
    final took = watch.elapsedMilliseconds;
    debugPrint('$step: $took ms (limit $limitMs)');
    expect(took, lessThan(limitMs), reason: step);
    return result;
  }

  Future<ProviderContainer> openLogbook(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    // See aircraft_list_screen_test.dart's own note on this flag.
    final db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    addTearDown(db.close);
    final container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        await preferencesOverride(),
      ],
    );
    addTearDown(container.dispose);
    await tester.runAsync(() async {
      final today = CalendarDate.fromUtcInstant(
        UtcInstant.fromDateTime(DateTime.now().toUtc()),
      );
      await PilotProfileRepository(db).save(samplePilotProfile);
      for (final licence in sampleLicences) {
        await LicenceRepository(db).save(licence);
      }
      for (final rating in sampleHeldRatings(today)) {
        await HeldRatingRepository(db).upsert(rating);
      }
      for (final medical in sampleMedicalCertificates(today)) {
        await MedicalCertificateRepository(db).upsert(medical);
      }
      await seedDevFlights(
        db,
        flightCount: flightCount,
        years: 30,
        random: Random(89),
      );
      await container.read(easaProjectionProvider.future);
      await container.read(currencyRuleLoaderProvider.future);
      await container.read(primaryJurisdictionIdProvider.future);
      container.listen(allFlightRecordsProvider, (_, _) {});
      await timed(
        'Reading every flight',
        6000,
        () => container.read(allFlightRecordsProvider.future),
      );
    });
    return container;
  }

  Future<void> show(
    WidgetTester tester,
    ProviderContainer container,
    Widget screen,
  ) async {
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(theme: AppTheme.light(), home: screen),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('the Logbook opens, scrolls, searches and takes a change', (
    tester,
  ) async {
    final container = await openLogbook(tester);
    await timed(
      'Opening the Logbook',
      15000,
      () => show(tester, container, const LogbookScreen()),
    );

    final scroll = tester
        .state<ScrollableState>(
          find
              .descendant(
                of: find.byType(CustomScrollView),
                matching: find.byType(Scrollable),
              )
              .first,
        )
        .position;
    const frames = 60;
    await timed('$frames frames of scrolling', 6000, () async {
      for (var i = 1; i <= frames; i++) {
        scroll.jumpTo(i * 60);
        await tester.pump();
      }
    });
    scroll.jumpTo(0);
    await tester.pump();

    await timed('Typing one letter of a search', 5000, () async {
      await tester.enterText(find.byType(TextField).first, 'E');
      await tester.pump();
    });
    await tester.enterText(find.byType(TextField).first, '');
    await tester.pump();

    final draft = container.read(draftFlightRecordsProvider).value!.first;
    bool showsChange() =>
        container
            .read(allFlightRecordsProvider)
            .value
            ?.any((record) => record.flight.remarks == 'Changed') ??
        false;
    await timed('Saving one flight', 5000, () async {
      await tester.runAsync(
        () => DriftFlightRepository(
          container.read(databaseProvider),
        ).updateDraft(draft.id, draft.flight.copyWith(remarks: 'Changed')),
      );
      // The query runs on the real clock, and Riverpod passes its result on
      // with the next frame.
      for (var tries = 0; tries < 200 && !showsChange(); tries++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
    });
    expect(showsChange(), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Totals and Currency open', (tester) async {
    final container = await openLogbook(tester);
    await timed(
      'Opening Totals',
      5000,
      () => show(tester, container, const TotalsScreen()),
    );
    await timed(
      'Opening Currency',
      5000,
      () => show(tester, container, const CurrencyScreen()),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('the whole logbook exports as a PDF', (tester) async {
    final container = await openLogbook(tester);
    await tester.runAsync(() async {
      final plan = await timed(
        'Preparing the export',
        5000,
        () async => buildExportPlan(
          amc1Fcl050Sheet,
          flightReadRepository: container.read(flightReadRepositoryProvider),
          projection: await container.read(easaProjectionProvider.future),
          from: const CalendarDate(1990, 1, 1),
          to: const CalendarDate(2100, 1, 1),
        ),
      );
      expect(plan.flightCount, greaterThan(flightCount * 0.95));
      await timed(
        'Making the PDF',
        60000,
        () => logbookPdf(
          amc1Fcl050Sheet,
          holderName: 'Sample Pilot',
          holderLicenceNumber: 'DE.FCL.12345',
          rows: plan.contentRows,
        ),
      );
    });
  });
}
