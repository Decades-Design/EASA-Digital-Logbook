import 'dart:async';

import 'package:easa_digital_log/domain/model/aerodrome.dart';
import 'package:easa_digital_log/domain/model/aircraft.dart';
import 'package:easa_digital_log/domain/model/calendar_date.dart';
import 'package:easa_digital_log/domain/model/flight.dart';
import 'package:easa_digital_log/domain/model/flight_duration.dart';
import 'package:easa_digital_log/domain/model/geo_coordinate.dart';
import 'package:easa_digital_log/domain/model/pilot_capacity.dart';
import 'package:easa_digital_log/domain/model/utc_instant.dart';
import 'package:easa_digital_log/domain/repository/flight_read_repository.dart';
import 'package:easa_digital_log/ui/aerodromes/aerodrome_map.dart';
import 'package:easa_digital_log/ui/aerodromes/aerodromes_screen.dart';
import 'package:easa_digital_log/ui/providers/aerodrome_search_providers.dart';
import 'package:easa_digital_log/ui/providers/flight_records_providers.dart';
import 'package:easa_digital_log/ui/providers/pilot_profile_providers.dart';
import 'package:easa_digital_log/ui/theme/app_theme.dart';
import 'package:easa_digital_log/ui/totals/figure_flights_screen.dart';
import 'package:easa_digital_log/ui/widgets/adaptive.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/preferences.dart';
import '../../support/real_fonts.dart';
import '../../support/sample_currency_data.dart';

const _aircraft = Aircraft(
  registration: 'G-TEST',
  manufacturer: 'Cessna',
  model: '152',
  category: AircraftCategory.aeroplane,
  engineType: EngineType.piston,
  engineCount: 1,
  operatingSurface: OperatingSurface.land,
  requiresMultiCrew: false,
);

FlightRecord _flown(CalendarDate date, List<String> route) {
  final off = UtcInstant.utc(date.year, date.month, date.day, 10);
  return FlightRecord(
    id: '$date $route',
    aircraft: _aircraft,
    flight: Flight(
      aircraftRegistration: 'G-TEST',
      route: route,
      prePlannedNavigation: false,
      offBlocks: off,
      onBlocks: off.add(const Duration(hours: 1)),
      capacity: const PilotCapacity(
        commandAuthority: true,
        soleManipulator: true,
        soleOccupant: true,
        multiPilotOperation: false,
        additionalCrewRequiredByRule: false,
        actingAsInstructor: false,
        actingAsExaminer: false,
        picusClaimed: false,
        picInterventionNotRequired: false,
      ),
      carryingPassengers: false,
      takeoffs: const CircuitCounts(dayFullStop: 1),
      landings: const CircuitCounts(dayFullStop: 1),
      ifrFlightPlanFiled: false,
      actualInstrumentTime: FlightDuration.zero,
      simulatedInstrumentTime: FlightDuration.zero,
      approaches: const [],
      holdingProceduresCount: 0,
      trackingPerformed: false,
      remarks: '',
    ),
  );
}

final _flights = [
  _flown(const CalendarDate(2026, 5, 1), ['EGKA', 'LFAT']),
  _flown(const CalendarDate(2026, 5, 2), ['LFAT', 'EGKA']),
  _flown(const CalendarDate(2026, 6, 3), ['EGKA', 'EGJJ']),
  _flown(const CalendarDate(2026, 6, 4), ['EGKA', "Wicker's Field", 'XQZW']),
];

final _navigator = GlobalKey<NavigatorState>();

void main() {
  setUpAll(loadAppFonts);

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 100; i++) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump(const Duration(milliseconds: 100));
      if (!tester.binding.hasScheduledFrame) return;
    }
    fail('The screen never stopped moving');
  }

  Future<void> open(WidgetTester tester, {List<FlightRecord>? flights}) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // An asset cached by the test before would never finish loading in this one.
    rootBundle.clear();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          await preferencesOverride(),
          allFlightRecordsProvider.overrideWith((ref) => flights ?? _flights),
          draftFlightRecordsProvider.overrideWith(
            (ref) => Stream.value(const []),
          ),
          startingTotalsProvider.overrideWith((ref) => null),
          pilotProfileProvider.overrideWith((ref) => samplePilotProfile),
          customAerodromesProvider.overrideWith(
            (ref) => Stream.value([
              Aerodrome(
                name: "Wicker's Field",
                position: GeoCoordinate(latitude: 51.4, longitude: -0.9),
              ),
            ]),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          navigatorKey: _navigator,
          home: const Scaffold(),
        ),
      ),
    );
    unawaited(
      _navigator.currentState!.push(
        AppPageRoute<void>(builder: (_) => const AerodromesScreen()),
      ),
    );
    await settle(tester);
  }

  /// Where the dot of [code] is, from what a screen reader is told.
  Offset dot(WidgetTester tester, String code) {
    final node = find.semantics
        .byLabel(RegExp('^${RegExp.escape(code)}, '))
        .evaluate()
        .single;
    var at = node.rect.center;
    for (SemanticsNode? up = node; up != null; up = up.parent) {
      if (up.transform case final transform?) {
        at = MatrixUtils.transformPoint(transform, at);
      }
    }
    return at;
  }

  testWidgets('tapping a dot names the aerodrome and opens its flights', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await open(tester);
    expect(find.text('AERODROMES VISITED'), findsOneWidget);

    await tester.tapAt(dot(tester, 'LFAT'));
    await settle(tester);
    expect(find.textContaining('Le Touquet'), findsOneWidget);
    expect(find.textContaining('Last flight 02-05-2026'), findsOneWidget);
    expect(find.text('AERODROMES VISITED'), findsNothing);

    await tester.tap(find.text('See all 2 flights'));
    await settle(tester);
    expect(find.byType(FigureFlightsScreen<FlightDuration>), findsOneWidget);
    expect(find.text('2 flights · All time'), findsOneWidget);
    expect(find.text('EGKA → LFAT'), findsOneWidget);
    expect(find.text('EGKA → EGJJ'), findsNothing);

    Navigator.of(tester.element(find.text('EGKA → LFAT'))).pop();
    await settle(tester);
    await tester.tap(find.byTooltip('Close'));
    await settle(tester);
    expect(find.text('AERODROMES VISITED'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('an aerodrome the pilot added is on the map, and one nobody '
      'knows is named below it', (tester) async {
    final semantics = tester.ensureSemantics();
    await open(tester);
    await tester.tapAt(dot(tester, "Wicker's Field"));
    await settle(tester);
    expect(find.text('See the flight'), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    await settle(tester);
    expect(
      find.textContaining('where it is: XQZW.', findRichText: true),
      findsOneWidget,
    );
    semantics.dispose();
  });

  testWidgets('the map moves, zooms and goes back to everything', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await open(tester);
    double apart() => (dot(tester, 'EGKA') - dot(tester, 'EGJJ')).distance;
    final before = dot(tester, 'EGKA');
    final spread = apart();

    // The page must not take a drag down for scrolling.
    await tester.drag(find.byType(AerodromeMap), const Offset(0, 60));
    await settle(tester);
    expect(dot(tester, 'EGKA').dy, greaterThan(before.dy + 20));

    await tester.tap(find.byTooltip('Show all aerodromes'));
    await settle(tester);
    expect(dot(tester, 'EGKA'), offsetMoreOrLessEquals(before, epsilon: 0.5));

    await tester.tap(find.byTooltip('Zoom out'));
    await settle(tester);
    expect(apart(), closeTo(spread / 2, 0.5));

    final mouse = TestPointer(1, PointerDeviceKind.mouse)
      ..hover(dot(tester, 'EGKA'));
    final still = dot(tester, 'EGKA');
    await tester.sendEventToBinding(mouse.scroll(const Offset(0, -200)));
    await settle(tester);
    expect(apart(), greaterThan(spread / 2 * 1.5));
    expect(dot(tester, 'EGKA'), offsetMoreOrLessEquals(still, epsilon: 0.5));
    semantics.dispose();
  });

  testWidgets('the list opens the same flights', (tester) async {
    await open(tester);
    await tester.tap(find.text('List'));
    await settle(tester);
    await tester.tap(find.text('LFAT'));
    await settle(tester);
    expect(find.text('2 flights · All time'), findsOneWidget);
  });

  testWidgets('an empty logbook shows the world', (tester) async {
    await open(tester, flights: const []);
    expect(find.byType(AerodromeMap), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
