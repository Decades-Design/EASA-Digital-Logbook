import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:easa_digital_log/data/database.dart';
import 'package:easa_digital_log/data/repositories/licence_repository.dart';
import 'package:easa_digital_log/data/repositories/starting_totals_repository.dart';
import 'package:easa_digital_log/domain/model/calendar_date.dart';
import 'package:easa_digital_log/domain/model/flight_duration.dart';
import 'package:easa_digital_log/domain/totals/starting_totals.dart';
import 'package:easa_digital_log/ui/entry/widgets/duration_field.dart';
import 'package:easa_digital_log/ui/providers/database_provider.dart';
import 'package:easa_digital_log/ui/settings/starting_totals_screen.dart';
import 'package:easa_digital_log/ui/theme/app_theme.dart';
import 'package:easa_digital_log/ui/widgets/neu.dart';
import 'package:easa_digital_log/ui/widgets/neu_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/preferences.dart';
import '../../support/sample_currency_data.dart' show sampleLicences;

void main() {
  Future<StartingTotalsRepository> pumpScreen(
    WidgetTester tester, {
    List<StartingTotals> saved = const [],
    bool easaOnly = false,
  }) async {
    tester.view.physicalSize = const Size(390, 2600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    addTearDown(db.close);
    for (final licence in easaOnly ? sampleLicences.take(1) : sampleLicences) {
      await LicenceRepository(db).save(licence);
    }
    final repository = StartingTotalsRepository(db);
    for (final totals in saved) {
      await repository.save(totals);
    }

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          await preferencesOverride(),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const Scaffold(body: Text('home')),
        ),
      ),
    );
    tester
        .state<NavigatorState>(find.byType(Navigator))
        .push<void>(
          MaterialPageRoute(builder: (_) => const StartingTotalsScreen()),
        );
    await tester.pumpAndSettle();
    return repository;
  }

  /// The hours box, or with [index] 1 the minutes box, of the [nth] duration
  /// called [label]: EASA's come before the FAA's.
  Finder duration(String label, {int index = 0, int nth = 0}) => find
      .descendant(
        of: find
            .byWidgetPredicate((w) => w is DurationField && w.label == label)
            .at(nth),
        matching: find.byType(TextField),
      )
      .at(index);

  Finder field(String label) => find.descendant(
    of: find.widgetWithText(NeuField, label),
    matching: find.byType(TextField),
  );

  bool canSave(WidgetTester tester) =>
      tester
          .widget<NeuButton>(find.widgetWithText(NeuButton, 'Save'))
          .onPressed !=
      null;

  testWidgets('the date and total time are enough, and what is left blank is '
      'stored as not entered', (tester) async {
    final repository = await pumpScreen(tester);
    expect(canSave(tester), isFalse);

    await tester.enterText(field('Totals up to and including'), '30062020');
    await tester.enterText(duration('Total time of flight'), '1200');
    await tester.enterText(duration('Total time of flight', index: 1), '30');
    // The same quantity under two authorities, two figures.
    await tester.enterText(duration('Cross-country'), '500');
    await tester.enterText(duration('Cross-country', nth: 1), '400');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(find.text('home'), findsOneWidget);
    expect(
      (await repository.history()).single.totals,
      const StartingTotals(
        upTo: CalendarDate(2020, 6, 30),
        totalTime: FlightDuration(72030),
        byJurisdiction: {
          'eu.easa.part-fcl': {'crossCountry': FlightDuration(30000)},
          'us.faa.part61': {'crossCountry': FlightDuration(24000)},
        },
      ),
    );
  });

  testWidgets('decimal hours turn into hours and minutes', (tester) async {
    await pumpScreen(tester);
    await tester.enterText(duration('Total time of flight'), '1234.6');
    await tester.showKeyboard(duration('Solo'));
    await tester.pumpAndSettle();
    expect(find.text('1234'), findsOneWidget);
    expect(find.text('36'), findsOneWidget);
  });

  testWidgets('an unreadable figure or a future date cannot be saved', (
    tester,
  ) async {
    await pumpScreen(tester);
    await tester.enterText(field('Totals up to and including'), '30062020');
    await tester.enterText(duration('Total time of flight'), '1200');
    await tester.pumpAndSettle();
    expect(canSave(tester), isTrue);

    await tester.enterText(duration('Solo', index: 1), '75');
    await tester.pumpAndSettle();
    expect(find.text('Not a valid time'), findsOneWidget);
    expect(canSave(tester), isFalse);

    await tester.enterText(duration('Solo', index: 1), '');
    await tester.enterText(field('Totals up to and including'), '30062990');
    await tester.pumpAndSettle();
    expect(canSave(tester), isFalse);
  });

  testWidgets('figures that do not fit the total are pointed out but allowed', (
    tester,
  ) async {
    await pumpScreen(tester);
    await tester.enterText(field('Totals up to and including'), '30062020');
    await tester.enterText(duration('Total time of flight'), '100');
    await tester.enterText(duration('Single-pilot, single-engine'), '80');
    await tester.enterText(duration('Night'), '101');
    await tester.pumpAndSettle();
    expect(find.text('More than your total time'), findsOneWidget);
    expect(find.textContaining('add up to 80:00'), findsOneWidget);
    expect(canSave(tester), isTrue);
  });

  testWidgets('an earlier version can be filled in again, and the figures of a '
      'licence no longer held survive a save', (tester) async {
    const first = StartingTotals(
      upTo: CalendarDate(2020, 6, 30),
      totalTime: FlightDuration(72000),
      byJurisdiction: {
        'us.faa.part61': {'loggedPic': FlightDuration(600)},
      },
    );
    final second = first.copyWith(totalTime: const FlightDuration(66000));
    final repository = await pumpScreen(
      tester,
      saved: [first, second],
      easaOnly: true,
    );
    await tester.tap(find.text('1200:00 up to 30-06-2020'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(
      [for (final v in await repository.history()) v.totals],
      [first, second, first],
    );
  });

  testWidgets('removing them asks first and keeps the history', (tester) async {
    const totals = StartingTotals(
      upTo: CalendarDate(2020, 6, 30),
      totalTime: FlightDuration(72000),
    );
    final repository = await pumpScreen(tester, saved: [totals]);
    await tester.tap(find.text('Remove starting totals'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    expect(
      [for (final v in await repository.history()) v.totals],
      [null, totals],
    );
  });
}
