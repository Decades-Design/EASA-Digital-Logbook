import 'dart:io';

import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:easa_digital_log/data/database.dart';
import 'package:easa_digital_log/data/logbook_storage_io.dart';
import 'package:easa_digital_log/main.dart';
import 'package:easa_digital_log/ui/entry/new_flight_screen.dart';
import 'package:easa_digital_log/ui/logbook/flight_detail_screen.dart';
import 'package:easa_digital_log/ui/logbook/logbook_filters_screen.dart';
import 'package:easa_digital_log/ui/preferences/app_preferences.dart';
import 'package:easa_digital_log/ui/providers/database_provider.dart';
import 'package:easa_digital_log/ui/providers/jurisdiction_projection_providers.dart';
import 'package:easa_digital_log/ui/settings/backup_screen.dart';
import 'package:easa_digital_log/ui/settings/pilot_record_screen.dart';
import 'package:easa_digital_log/ui/site/site_app.dart';
import 'package:easa_digital_log/ui/site/site_pages.dart';
import 'package:easa_digital_log/ui/totals/figure_flights_screen.dart';
import 'package:easa_digital_log/ui/welcome/welcome_screen.dart';
import 'package:flutter/gestures.dart' show PointerScrollEvent;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../support/preferences.dart';
import '../../support/real_fonts.dart';
import '../../support/seed_sample_data.dart';

/// What a browser gets: the app's screens arranged as a website, each with an
/// address that the browser's Back, Forward and reload can be trusted with.
void main() {
  const desktop = Size(1440, 900);

  setUpAll(() async {
    await loadAppFonts();
    PackageInfo.setMockInitialValues(
      appName: 'Quillog',
      packageName: 'digilog',
      version: '1',
      buildNumber: '1',
      buildSignature: '',
    );
  });

  /// Lets files and assets load, which only happens in real time, until
  /// nothing on the page moves.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 100; i++) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump(const Duration(milliseconds: 100));
      if (!tester.binding.hasScheduledFrame) return;
    }
    fail('The page never stopped moving');
  }

  /// Every address the browser was told, with whether it replaced the last.
  late List<(String, bool)> told;

  Future<void> pumpSite(
    WidgetTester tester, {
    Size size = desktop,
    String at = '/',
    double textScale = 1,
    bool seeded = true,
    bool accepted = true,
    bool welcomed = true,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    told = [];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.navigation,
      (call) async {
        if (call.method == 'routeInformationUpdated') {
          final arguments = call.arguments as Map<Object?, Object?>;
          told.add((
            arguments['uri']! as String,
            arguments['replace']! as bool,
          ));
        }
        return null;
      },
    );
    // An asset cached by the test before would never finish loading in this one.
    rootBundle.clear();
    final db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    addTearDown(db.close);
    if (seeded) await seedSampleData(db);
    final folder = Directory.systemTemp.createTempSync('site_test');
    addTearDown(() => folder.deleteSync(recursive: true));
    final container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        await preferencesOverride({
          if (accepted) aboutLogbookAcceptedKey: aboutLogbookVersion,
          if (welcomed) welcomeFinishedKey: true,
        }),
        logbookStorageProvider.overrideWithValue(
          FileLogbookStorage(File('${folder.path}/none.sqlite'), folder),
        ),
      ],
    );
    addTearDown(container.dispose);
    await tester.runAsync(
      () => container.read(jurisdictionProjectionsProvider.future),
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MainApp(website: true, startAt: Uri.parse(at)),
      ),
    );
    await settle(tester);
  }

  String address() => told.last.$1;

  /// What a browser sends for Back, Forward or a typed address.
  Future<void> browserGoesTo(WidgetTester tester, String uri) async {
    final message = const JSONMethodCodec().encodeMethodCall(
      MethodCall('pushRouteInformation', {'location': uri, 'state': null}),
    );
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      'flutter/navigation',
      message,
      (_) {},
    );
    await settle(tester);
  }

  /// "Before you start" can be accepted only once its end was on the screen.
  Future<void> acceptBeforeYouStart(WidgetTester tester) async {
    final page = tester.state<ScrollableState>(find.byType(Scrollable).first);
    page.position.jumpTo(page.position.maxScrollExtent);
    await settle(tester);
    await tester.tap(find.text('I understand'));
    await settle(tester);
  }

  Finder menu(String label) => find
      .descendant(
        of: find.byType(SiteApp),
        matching: find.widgetWithText(InkWell, label),
      )
      .first;

  /// The table's rows, newest first.
  Finder rows() => find.textContaining('EGKA → ');

  Future<void> openFlight(WidgetTester tester) async {
    await tester.tap(rows().first);
    await settle(tester);
  }

  for (final (size, textScale) in [
    (desktop, 1.0),
    (const Size(1920, 1080), 1.0),
    (const Size(1024, 700), 1.0),
    (const Size(860, 700), 1.0),
    (const Size(420, 800), 1.0),
    (desktop, 1.5),
  ]) {
    testWidgets('every page fits a window ${size.width} wide, text '
        '×$textScale', (tester) async {
      await pumpSite(tester, size: size, textScale: textScale);
      expect(tester.takeException(), isNull);
      for (final uri in [
        for (final section in SiteSection.values) section.uri.toString(),
        for (final (path, _, _) in settingsPages) '/settings/$path',
        '/needs-information',
        '/deleted',
        '/privacy-policy',
        '/new-flight',
      ]) {
        await browserGoesTo(tester, uri);
        expect(tester.takeException(), isNull, reason: uri);
      }
      await browserGoesTo(tester, '/');
      await openFlight(tester);
      expect(find.byType(FlightDetailScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('an empty logbook fits too', (tester) async {
    await pumpSite(tester, seeded: false);
    for (final section in SiteSection.values) {
      await browserGoesTo(tester, section.uri.toString());
      expect(tester.takeException(), isNull, reason: section.label);
    }
  });

  testWidgets('a flight has an address that Back leaves and Forward and a '
      'reload find again', (tester) async {
    await pumpSite(tester);
    await openFlight(tester);
    final flight = address();
    expect(flight, startsWith('/flights/'));
    expect(told.last.$2, isFalse, reason: 'a new step in the history');

    await browserGoesTo(tester, '/');
    expect(find.byType(FlightDetailScreen), findsNothing);

    await browserGoesTo(tester, flight);
    expect(find.byType(FlightDetailScreen), findsOneWidget);

    // Reloaded.
    await tester.pumpWidget(const SizedBox());
    await settle(tester);
    await pumpSite(tester, at: flight);
    // Another database, so another set of ids: said plainly, not blank.
    expect(find.text('This flight is not in the logbook'), findsOneWidget);
  });

  testWidgets('opens at the address it was given', (tester) async {
    await pumpSite(tester, at: '/settings/backup');
    expect(find.byType(BackupScreen), findsOneWidget);
  });

  testWidgets('a new pilot reads what the app is before the page asked for', (
    tester,
  ) async {
    await pumpSite(tester, at: '/settings/backup', accepted: false);
    expect(find.byType(BackupScreen), findsNothing);
    await acceptBeforeYouStart(tester);
    expect(find.byType(BackupScreen), findsOneWidget);
    expect(address(), '/settings/backup');
  });

  testWidgets('a new pilot with only a keyboard can read it to the end', (
    tester,
  ) async {
    await pumpSite(tester, accepted: false);
    final page = tester.state<ScrollableState>(find.byType(Scrollable).first);
    for (var i = 0; i < 100 && page.position.extentAfter > 0; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await settle(tester);
    }
    expect(find.text('Scroll to the end to continue'), findsNothing);
  });

  testWidgets('the welcome comes before the page asked for, and what it opens '
      'has a way back', (tester) async {
    await pumpSite(
      tester,
      at: '/settings/backup',
      seeded: false,
      welcomed: false,
    );
    expect(find.byType(BackupScreen), findsNothing);
    // No menu yet.
    expect(find.widgetWithText(InkWell, 'Progress'), findsNothing);
    await tester.tap(find.text('Add your details'));
    await settle(tester);
    expect(find.byType(PilotRecordScreen), findsOneWidget);
    expect(address(), '/settings/profile');
    // The breadcrumbs lead back.
    await tester.tap(find.text('Welcome'));
    await settle(tester);
    expect(find.byType(PilotRecordScreen), findsNothing);

    await tester.tap(find.text('Add your details'));
    await settle(tester);
    // As the browser's Back does.
    await browserGoesTo(tester, '/settings');
    expect(find.byType(PilotRecordScreen), findsNothing);
    expect(find.byType(WelcomeScreen), findsOneWidget);

    await tester.tap(find.text('Skip set-up'));
    await settle(tester);
    await tester.tap(find.text('Skip anyway'));
    await settle(tester);
    expect(find.byType(BackupScreen), findsOneWidget);
    expect(address(), '/settings/backup');
  });

  for (final size in [desktop, const Size(860, 700), const Size(420, 800)]) {
    for (final textScale in [1.0, 1.5]) {
      testWidgets('what a new pilot sees first fits a window ${size.width} '
          'wide, text ×$textScale', (tester) async {
        await pumpSite(
          tester,
          size: size,
          textScale: textScale,
          seeded: false,
          accepted: false,
          welcomed: false,
        );
        expect(tester.takeException(), isNull);
        await acceptBeforeYouStart(tester);
        expect(find.byType(WelcomeScreen), findsOneWidget);
        await tester.ensureVisible(find.text('Open my logbook'));
        await settle(tester);
        await tester.tap(find.text('Open my logbook'));
        await settle(tester);
        expect(find.byType(WelcomeScreen), findsNothing);
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('the welcome guide is a page of Settings', (tester) async {
    await pumpSite(tester, at: '/settings/welcome');
    await tester.tap(
      find.textContaining(RegExp('Add the rest|Change your details')),
    );
    await settle(tester);
    expect(address(), '/settings/profile');
    await browserGoesTo(tester, '/settings/welcome');
    expect(find.text('Skip set-up'), findsNothing);
    await tester.tap(menu('Totals'));
    await settle(tester);
    expect(address(), '/totals');
  });

  testWidgets('an address that leads nowhere is replaced, so Back is not sent '
      'to it again', (tester) async {
    await pumpSite(tester);
    await browserGoesTo(tester, '/totals/flights');
    expect(address(), '/totals');
    expect(told.last.$2, isTrue);
  });

  testWidgets('breadcrumbs lead back through what was opened', (tester) async {
    await pumpSite(tester, at: '/totals');
    await tester.tap(find.text('This year').first);
    await settle(tester);
    expect(address(), '/totals/flights');
    await tester.tap(rows().hitTestable().first);
    await settle(tester);
    expect(find.byType(FlightDetailScreen), findsOneWidget);

    await tester.tap(find.text('Flight time').hitTestable().first);
    await settle(tester);
    expect(find.byType(FlightDetailScreen), findsNothing);
    expect(find.byWidgetPredicate((w) => w is FigureFlightsScreen), findsOne);
    expect(address(), '/totals/flights');
  });

  group('leaving a form with unsaved changes', () {
    Future<void> fillIn(WidgetTester tester) async {
      await pumpSite(tester, at: '/new-flight');
      await tester.enterText(find.byType(TextField).at(2), 'EGKA');
      final add = find.byIcon(Icons.add).hitTestable();
      await tester.tap(add.first);
      await settle(tester);
    }

    testWidgets('by Back asks, and stays with its address if told to', (
      tester,
    ) async {
      await fillIn(tester);
      await browserGoesTo(tester, '/');
      expect(find.text('Leave without finishing?'), findsOneWidget);
      expect(address(), '/new-flight', reason: 'put back in the browser');
      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await settle(tester);
      expect(find.byType(NewFlightScreen), findsOneWidget);
    });

    testWidgets('by the menu goes on there once discarded', (tester) async {
      await fillIn(tester);
      await tester.tap(menu('Totals'));
      await settle(tester);
      await tester.tap(find.text("Don't save"));
      await settle(tester);
      expect(find.byType(NewFlightScreen), findsNothing);
      expect(address(), '/totals');
    });

    testWidgets('after staying, closing it later goes nowhere else', (
      tester,
    ) async {
      await fillIn(tester);
      await tester.tap(menu('Totals'));
      await settle(tester);
      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await settle(tester);
      // The page's own Cancel.
      await tester.tap(find.text('Cancel').hitTestable());
      await settle(tester);
      await tester.tap(find.text("Don't save"));
      await settle(tester);
      expect(address(), '/');
    });
  });

  testWidgets('filters open over the page, and Escape closes them', (
    tester,
  ) async {
    await pumpSite(tester);
    await tester.tap(find.text('Filters'));
    await settle(tester);
    expect(find.byType(LogbookFiltersScreen), findsOneWidget);
    expect(find.byType(Dialog), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(tester);
    expect(find.byType(LogbookFiltersScreen), findsNothing);
  });

  testWidgets('the menu can be reached by a screen reader', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpSite(tester);
    expect(find.semantics.byLabel('Currency'), findsOne);
    handle.dispose();
  });

  testWidgets('the Tab key goes through the menu and on into the page', (
    tester,
  ) async {
    await pumpSite(tester);
    String focused() {
      final element = primaryFocus!.context! as Element;
      final texts = find.descendant(
        of: find.byElementPredicate((e) => e == element),
        matching: find.byType(Text),
      );
      return texts.evaluate().isEmpty
          ? ''
          : (texts.evaluate().first.widget as Text).data ?? '';
    }

    final reached = <String>[];
    for (var i = 0; i < 12; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      reached.add(focused());
    }
    expect(
      reached,
      containsAllInOrder(['Currency', 'Settings', 'New flight', 'Filters']),
    );
  });

  testWidgets('turning the wheel beside the page scrolls it', (tester) async {
    await pumpSite(tester);
    final title = find.text('Logbook').last;
    final before = tester.getTopLeft(title).dy;
    await tester.sendEventToBinding(
      const PointerScrollEvent(
        position: Offset(20, 500),
        scrollDelta: Offset(0, 60),
      ),
    );
    await settle(tester);
    expect(tester.getTopLeft(title).dy, lessThan(before));
  });
}
