import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:easa_digital_log/data/database.dart';
import 'package:easa_digital_log/main.dart';
import 'package:easa_digital_log/ui/preferences/app_preferences.dart';
import 'package:easa_digital_log/ui/entry/widgets/entry_footer.dart';
import 'package:easa_digital_log/ui/logbook/flight_detail_screen.dart';
import 'package:easa_digital_log/ui/logbook/logbook_screen.dart';
import 'package:easa_digital_log/ui/providers/database_provider.dart';
import 'package:easa_digital_log/ui/providers/jurisdiction_projection_providers.dart';
import 'package:easa_digital_log/ui/widgets/date_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../support/preferences.dart';
import '../../support/seed_sample_data.dart';

/// #136: the whole app at tablet size, and a phone left as it was.
void main() {
  const landscape = Size(1280, 800);
  const portrait = Size(800, 1280);

  setUpAll(
    () => PackageInfo.setMockInitialValues(
      appName: 'Quillog',
      packageName: 'digilog',
      version: '1',
      buildNumber: '1',
      buildSignature: '',
    ),
  );

  Future<void> resize(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    await tester.pumpAndSettle();
  }

  Future<void> pumpApp(
    WidgetTester tester,
    Size size, {
    double textScale = 1,
    bool seeded = true,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    addTearDown(db.close);
    if (seeded) await seedSampleData(db);
    final container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        await preferencesOverride({
          aboutLogbookAcceptedKey: aboutLogbookVersion,
          welcomeFinishedKey: true,
        }),
      ],
    );
    addTearDown(container.dispose);
    await tester.runAsync(
      () => container.read(jurisdictionProjectionsProvider.future),
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(container: container, child: const MainApp()),
    );
    // The rule files Settings reads load on the real clock.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pumpAndSettle();
  }

  Rect rect(WidgetTester tester, Finder finder) => tester.getRect(finder);

  /// The logbook's rows, newest first.
  Finder rows() => find.descendant(
    of: find.byType(LogbookScreen),
    matching: find.text('BLOCK'),
  );

  group('every tab and the entry form fit', () {
    for (final (size, textScale) in [
      (landscape, 1.0),
      (portrait, 1.0),
      (const Size(960, 600), 1.0),
      (const Size(600, 960), 1.0),
      (landscape, 1.3),
      (const Size(600, 960), 1.3),
    ]) {
      testWidgets('${size.width} by ${size.height}, text ×$textScale', (
        tester,
      ) async {
        await pumpApp(tester, size, textScale: textScale);
        expect(tester.takeException(), isNull);
        for (final tab in ['Currency', 'Totals', 'Settings']) {
          await tester.tap(find.text(tab).first);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: tab);
        }
        await tester.tap(find.byTooltip('New flight'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }
  });

  testWidgets('a tablet has its tabs down the side, a phone on its side does '
      'not', (tester) async {
    await pumpApp(tester, landscape);
    expect(
      rect(tester, find.text('Settings').first).left,
      lessThan(100),
      reason: 'on the rail',
    );
    // A large phone on its side, which is wider than a small tablet.
    await resize(tester, const Size(998, 448));
    expect(rect(tester, find.text('Settings').first).left, greaterThan(700));
    expect(find.byType(FlightDetailScreen), findsNothing);
  });

  testWidgets('a message for an empty logbook is in the middle', (
    tester,
  ) async {
    await pumpApp(tester, landscape, seeded: false);
    final rail = rect(tester, find.text('Settings').first).right;
    expect(
      rect(tester, find.text('Add your licence').hitTestable()).center.dx,
      closeTo((rail + 1280) / 2, 20),
    );
  });

  testWidgets('in landscape a tapped flight opens beside the list', (
    tester,
  ) async {
    await pumpApp(tester, landscape);
    FlightDetailScreen pane() => tester.widget(find.byType(FlightDetailScreen));
    final newest = pane().record.id;
    expect(find.byTooltip('Back'), findsNothing);

    await tester.tap(rows().at(1));
    await tester.pumpAndSettle();
    final second = pane().record.id;
    expect(second, isNot(newest));
    expect(rows(), findsWidgets, reason: 'the list is still there');

    // Turned upright there is one column; turned back, the same flight.
    await resize(tester, portrait);
    expect(find.byType(FlightDetailScreen), findsNothing);
    await resize(tester, landscape);
    expect(pane().record.id, second);
  });

  testWidgets('the entry form keeps its bottom bar small once it has figures', (
    tester,
  ) async {
    await pumpApp(tester, landscape);
    // Of the newest flights, one the form can edit.
    await tester.tap(rows().at(1));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit').hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('Edit flight'), findsOneWidget);

    double barTop() => rect(tester, find.byType(EntryFooter)).top;
    expect(find.textContaining('Show working'), findsOneWidget);
    expect(barTop(), greaterThan(600));
    // Opened, the working takes at most two fifths of the height.
    await tester.tap(find.textContaining('Show working'));
    await tester.pumpAndSettle();
    expect(barTop(), greaterThan(400));
    expect(tester.takeException(), isNull);
  });

  testWidgets('deleting the flight beside the list shows another', (
    tester,
  ) async {
    await pumpApp(tester, landscape);
    await tester.tap(rows().at(1));
    await tester.pumpAndSettle();
    FlightDetailScreen pane() => tester.widget(find.byType(FlightDetailScreen));
    final deleted = pane().record.id;
    await tester.scrollUntilVisible(
      find.text('Delete this flight'),
      300,
      scrollable: find
          .descendant(
            of: find.byType(FlightDetailScreen),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.tap(find.text('Delete this flight'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pump(const Duration(seconds: 1));
    // Totals reads the flights again on the real clock.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pumpAndSettle();
    expect(find.byType(LogbookScreen), findsOneWidget);
    expect(pane().record.id, isNot(deleted));
  });

  testWidgets('in portrait a flight opens as a page in a readable column', (
    tester,
  ) async {
    await pumpApp(tester, portrait);
    await tester.tap(rows().first);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Back'), findsOneWidget);
    await resize(tester, landscape);
    final page = rect(tester, find.byType(FlightDetailScreen));
    expect(page.width, 760);
    expect(page.center.dx, 640);

    // The empty space beside the column scrolls it.
    final route = find.descendant(
      of: find.byType(FlightDetailScreen),
      matching: find.text('Off blocks'),
    );
    final before = tester.getTopLeft(route).dy;
    await tester.dragFrom(const Offset(60, 600), const Offset(0, -200));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(route).dy, lessThan(before - 100));
  });

  testWidgets('turning the tablet keeps what was typed in a new flight', (
    tester,
  ) async {
    await pumpApp(tester, portrait);
    await tester.tap(find.byTooltip('New flight'));
    await tester.pumpAndSettle();
    final date = find.descendant(
      of: find.byType(DateField),
      matching: find.byType(EditableText),
    );
    // Half typed, which only the field itself knows about.
    await tester.enterText(date, '0312');
    await tester.pump();
    String typed() => tester.widget<EditableText>(date).controller.text;
    final halfTyped = typed();
    Rect section(String label) => rect(tester, find.text(label));
    expect(
      section('Take-offs and landings').left,
      section('Aircraft').left,
      reason: 'one column',
    );

    await resize(tester, landscape);
    expect(typed(), halfTyped);
    expect(
      section('Take-offs and landings').left,
      greaterThan(section('Aircraft').left + 400),
      reason: 'two columns',
    );
    await resize(tester, portrait);
    expect(typed(), halfTyped);
  });

  testWidgets('turning the tablet keeps a half-typed date on a page in a '
      'column', (tester) async {
    const upright = Size(700, 1100);
    await pumpApp(tester, upright);
    await tester.tap(find.text('Settings').first);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Starting totals'));
    await tester.tap(find.text('Starting totals'));
    await tester.pumpAndSettle();
    final field = find
        .descendant(
          of: find.byType(DateField),
          matching: find.byType(EditableText),
        )
        .first;
    await tester.enterText(field, '0312');
    await tester.pump();
    String typed() => tester.widget<EditableText>(field).controller.text;
    final halfTyped = typed();
    await resize(tester, Size(upright.height, upright.width));
    expect(typed(), halfTyped);
  });
}
