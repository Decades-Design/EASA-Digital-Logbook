import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:easa_digital_log/data/database.dart';
import 'package:easa_digital_log/data/repositories/aircraft_repository.dart';
import 'package:easa_digital_log/data/repositories/flight_repository_drift.dart';
import 'package:easa_digital_log/data/repositories/held_rating_repository.dart';
import 'package:easa_digital_log/data/repositories/licence_repository.dart';
import 'package:easa_digital_log/data/repositories/medical_certificate_repository.dart';
import 'package:easa_digital_log/data/repositories/pilot_profile_repository.dart';
import 'package:easa_digital_log/domain/model/aircraft.dart';
import 'package:easa_digital_log/domain/model/calendar_date.dart';
import 'package:easa_digital_log/domain/model/flight.dart';
import 'package:easa_digital_log/domain/model/flight_duration.dart';
import 'package:easa_digital_log/domain/model/pilot_capacity.dart';
import 'package:easa_digital_log/domain/model/utc_instant.dart';
import 'package:easa_digital_log/ui/logbook/flight_detail_screen.dart';
import 'package:easa_digital_log/ui/preferences/app_preferences.dart';
import 'package:easa_digital_log/ui/providers/aerodrome_providers.dart';
import 'package:easa_digital_log/ui/providers/currency_providers.dart';
import 'package:easa_digital_log/ui/providers/database_provider.dart';
import 'package:easa_digital_log/ui/providers/easa_export_providers.dart';
import 'package:easa_digital_log/ui/providers/flight_records_providers.dart';
import 'package:easa_digital_log/ui/providers/jurisdiction_providers.dart';
import 'package:easa_digital_log/ui/shell/app_shell.dart';
import 'package:easa_digital_log/ui/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../test/support/preferences.dart';
import '../../test/support/real_fonts.dart';
import '../../test/support/sample_currency_data.dart';

/// Not a test: draws the screenshots for the Google Play page (#95), from
/// made-up flights so that no real logbook is in them.
///
///     flutter test tool/store/screenshots_test.dart
///
/// They are saved in build/store_screenshots. It is outside `test/`, so CI
/// doesn't run it.
void main() {
  final folder = Directory('build/store_screenshots');

  setUpAll(() async {
    await loadAppFonts();
    // ignore: invalid_use_of_visible_for_testing_member
    PackageInfo.setMockInitialValues(
      appName: 'DigiLog',
      packageName: 'com.decadesdesign.easalogbook',
      version: '0.1.0',
      buildNumber: '1',
      buildSignature: '',
    );
    folder.createSync(recursive: true);
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 100; i++) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump(const Duration(milliseconds: 100));
      if (!tester.binding.hasScheduledFrame) return;
    }
    fail('The screen never stopped moving');
  }

  // Google Play takes phone pictures up to twice as tall as they are wide, and
  // tablet ones at 16:9.
  for (final (device, size, ratio) in [
    ('phone', const Size(1080, 2160), 2.625),
    ('tablet', const Size(2560, 1440), 2.0),
  ]) {
    testWidgets(device, (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = ratio;
      addTearDown(tester.view.reset);
      debugDisableShadows = false;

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
        await _addFlights(db);
        await container.read(easaProjectionProvider.future);
        await container.read(currencyRuleLoaderProvider.future);
        await container.read(primaryJurisdictionIdProvider.future);
        await container.read(aerodromeDirectoryProvider.future);
        // Otherwise every screenshot carries the reminder to save a backup.
        container.read(backupTimesProvider.notifier).markSaved(DateTime.now());
        container.listen(allFlightRecordsProvider, (_, _) {});
        await container.read(allFlightRecordsProvider.future);
      });

      final picture = GlobalKey();
      Future<void> show(Widget screen) async {
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: RepaintBoundary(
              key: picture,
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: AppTheme.light(),
                home: screen,
              ),
            ),
          ),
        );
        await settle(tester);
      }

      Future<void> save(String name) async {
        final boundary =
            picture.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        await tester.runAsync(() async {
          final image = await boundary.toImage(pixelRatio: ratio);
          final png = await image.toByteData(format: ui.ImageByteFormat.png);
          image.dispose();
          await File(
            '${folder.path}/$device-$name.png',
          ).writeAsBytes(png!.buffer.asUint8List());
        });
      }

      await show(const AppShell());
      for (final (number, tab) in ['Logbook', 'Currency', 'Totals'].indexed) {
        await tester.tap(find.bySemanticsLabel(tab).last);
        await settle(tester);
        await save('${number + 1}-${tab.toLowerCase()}');
      }
      if (device == 'phone') {
        final record = container
            .read(allFlightRecordsProvider)
            .requireValue
            .first;
        await show(FlightDetailScreen(record: record, isDraft: false));
        await save('4-flight');
      }
      debugDisableShadows = true;
    });
  }
}

const _aircraft = [
  Aircraft(
    registration: 'F-ABCD',
    manufacturer: 'Cessna',
    model: '172S',
    icaoTypeDesignator: 'C172',
    category: AircraftCategory.aeroplane,
    engineType: EngineType.piston,
    engineCount: 1,
    operatingSurface: OperatingSurface.land,
    requiresMultiCrew: false,
  ),
  Aircraft(
    registration: 'F-WXYZ',
    manufacturer: 'Piper',
    model: 'PA-28-181 Archer',
    icaoTypeDesignator: 'P28A',
    category: AircraftCategory.aeroplane,
    engineType: EngineType.piston,
    engineCount: 1,
    operatingSurface: OperatingSurface.land,
    requiresMultiCrew: false,
  ),
];

/// How many of [_flights] each earlier year repeats, so that the chart on
/// Totals has something to show.
const _earlierYears = [18, 22, 13, 9];

/// Days ago, aircraft, route, minutes, landings, remarks.
const _flights = [
  (3, 0, ['LFPN', 'LFRG'], 72, 1, 'Weekend trip to the coast'),
  (3, 0, ['LFRG', 'LFPN'], 68, 1, ''),
  (12, 1, ['LFPN', 'LFPN'], 55, 5, 'Circuits, light crosswind'),
  (26, 1, ['LFPN', 'LFOB', 'LFPN'], 104, 2, ''),
  (41, 0, ['LFPN', 'LFAT'], 81, 1, ''),
  (41, 0, ['LFAT', 'LFPN'], 77, 1, ''),
  (58, 1, ['LFPN', 'LFPN'], 49, 4, 'Short field practice'),
  (73, 0, ['LFPN', 'LFLA'], 63, 1, ''),
  (73, 0, ['LFLA', 'LFPN'], 60, 1, ''),
  (97, 1, ['LFPN', 'LFRK'], 92, 1, ''),
  (97, 1, ['LFRK', 'LFPN'], 95, 1, ''),
  (124, 0, ['LFPN', 'LFQA', 'LFPN'], 118, 2, ''),
  (150, 0, ['LFPN', 'LFOT'], 84, 1, ''),
  (150, 0, ['LFOT', 'LFPN'], 80, 1, ''),
  (183, 1, ['LFPN', 'LFPN'], 45, 4, ''),
  (211, 0, ['LFPN', 'LFRG'], 70, 1, ''),
  (211, 0, ['LFRG', 'LFPN'], 74, 1, ''),
  (248, 1, ['LFPN', 'LFOB'], 38, 1, ''),
  (248, 1, ['LFOB', 'LFPN'], 41, 1, ''),
  (290, 0, ['LFPN', 'LFLD'], 88, 1, ''),
  (290, 0, ['LFLD', 'LFPN'], 86, 1, ''),
  (330, 1, ['LFPN', 'LFPN'], 52, 5, ''),
];

Future<void> _addFlights(AppDatabase db) async {
  final ids = [
    for (final aircraft in _aircraft)
      await AircraftRepository(db).upsert(aircraft),
  ];
  final now = DateTime.now().toUtc();
  final flights = DriftFlightRepository(db);
  var previousDay = -1;
  final all = [
    ..._flights,
    for (final (year, count) in _earlierYears.indexed)
      for (final (day, aircraft, route, minutes, landings, _) in _flights.take(
        count,
      ))
        (day + 365 * (year + 1), aircraft, route, minutes + year, landings, ''),
  ];
  for (final (daysAgo, aircraft, route, minutes, landings, remarks) in all) {
    // The second flight of a day is the way back, later that day.
    final start = daysAgo == previousDay ? 14 : 9;
    previousDay = daysAgo;
    final off = UtcInstant.utc(
      now.year,
      now.month,
      now.day,
      start,
      minutes % 60,
    ).add(Duration(days: -daysAgo));
    final id = await flights.createDraft(
      Flight(
        aircraftRegistration: _aircraft[aircraft].registration,
        route: route,
        prePlannedNavigation: route.first != route.last,
        offBlocks: off,
        onBlocks: off.add(Duration(minutes: minutes)),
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
        takeoffs: CircuitCounts(dayFullStop: landings),
        landings: CircuitCounts(dayFullStop: landings),
        ifrFlightPlanFiled: false,
        actualInstrumentTime: FlightDuration.zero,
        simulatedInstrumentTime: FlightDuration.zero,
        approaches: const [],
        holdingProceduresCount: 0,
        trackingPerformed: false,
        alternativeComplianceEvents: const {},
        remarks: remarks,
      ),
      aircraftId: ids[aircraft],
    );
    await flights.commit(id);
  }
}
