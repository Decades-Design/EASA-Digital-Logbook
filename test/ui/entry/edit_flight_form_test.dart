import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:easa_digital_log/data/database.dart';
import 'package:easa_digital_log/data/repositories/aircraft_repository.dart';
import 'package:easa_digital_log/data/repositories/flight_read_repository_drift.dart';
import 'package:easa_digital_log/data/repositories/flight_repository_drift.dart';
import 'package:easa_digital_log/domain/model/aerodrome.dart';
import 'package:easa_digital_log/domain/model/aerodrome_directory.dart';
import 'package:easa_digital_log/domain/model/flight.dart';
import 'package:easa_digital_log/domain/model/geo_coordinate.dart';
import 'package:easa_digital_log/domain/model/special_operations.dart';
import 'package:easa_digital_log/domain/model/utc_instant.dart';
import 'package:easa_digital_log/domain/repository/flight_read_repository.dart';
import 'package:easa_digital_log/ui/aircraft/aircraft_edit_screen.dart';
import 'package:easa_digital_log/ui/entry/new_flight_screen.dart';
import 'package:easa_digital_log/ui/providers/aerodrome_providers.dart';
import 'package:easa_digital_log/ui/providers/database_provider.dart';
import 'package:easa_digital_log/ui/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/experience_logbook.dart' as logbook;
import '../../support/preferences.dart';
import '../../support/sample_fleet.dart';

/// Correcting the aircraft of a saved flight, and the take-offs and landings
/// nobody counted.
void main() {
  final aerodromes = AerodromeDirectory([
    for (final code in ['EGKA', 'EGTB'])
      Aerodrome(
        icaoCode: code,
        name: code,
        position: GeoCoordinate(latitude: 51, longitude: -0.5),
      ),
  ]);
  late AppDatabase db;
  late DriftFlightReadRepository reader;

  /// Stores [flight] with G-ARRW and opens it to edit.
  Future<String> open(
    WidgetTester tester,
    Flight flight, {
    bool exported = false,
  }) async {
    tester.view.physicalSize = const Size(390, 9000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    addTearDown(db.close);
    reader = DriftFlightReadRepository(db);
    await seedSampleFleet(db);
    final id = await DriftFlightRepository(db).createDraft(
      flight,
      aircraftId: (await AircraftRepository(
        db,
      ).findIdByRegistration('G-ARRW'))!,
    );
    final record = (await reader.findDraft(id))!;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          aerodromeDirectoryProvider.overrideWith((ref) async => aerodromes),
          await preferencesOverride(),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.of(context).push<void>(
                MaterialPageRoute(
                  builder: (_) =>
                      NewFlightScreen.edit(record: record, isDraft: !exported),
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    return id;
  }

  Future<FlightRecord> save(WidgetTester tester, String id) async {
    await tester.tap(find.text('Save').last);
    await tester.pumpAndSettle();
    expect(find.byType(NewFlightScreen), findsNothing);
    return (await reader.findDraft(id))!;
  }

  final registration = find.byType(TextField).first;
  final flight = logbook
      .flight(route: const ['EGKA', 'EGTB'])
      .flight
      .copyWith(aircraftRegistration: 'G-ARRW');

  group('the aircraft of a saved flight', () {
    testWidgets('can be changed until the flight is in a logbook', (
      tester,
    ) async {
      final id = await open(
        tester,
        // Recorded for the first aircraft, and wrong for the second.
        flight.copyWith(
          special: const SpecialOperations(waterTakeoffs: 1, waterLandings: 1),
        ),
      );
      await tester.enterText(registration, 'g-abcd');
      await tester.pumpAndSettle();
      expect(find.textContaining('Cessna 152'), findsWidgets);

      final saved = await save(tester, id);
      expect(saved.aircraft.registration, 'G-ABCD');
      expect(
        saved.flight,
        flight.copyWith(
          aircraftRegistration: 'G-ABCD',
          special: const SpecialOperations(),
        ),
      );
    });

    testWidgets('is asked for again when it names no stored aircraft', (
      tester,
    ) async {
      final id = await open(tester, flight);
      await tester.enterText(registration, 'G-XXXX');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save').last);
      await tester.pumpAndSettle();

      expect(find.textContaining('aircraft'), findsWidgets);
      expect(find.byType(NewFlightScreen), findsOneWidget);
      expect((await reader.findDraft(id))!.flight, flight);
    });

    testWidgets('stays as it was printed once the flight is in a logbook', (
      tester,
    ) async {
      await open(tester, flight, exported: true);
      expect(find.byIcon(Icons.lock_outline), findsOneWidget);
      expect(find.byTooltip('Change aircraft'), findsNothing);
    });
  });

  testWidgets('adding an aircraft starts from the registration typed, and the '
      'flight then has the one that was saved', (tester) async {
    final id = await open(tester, flight);
    await tester.tap(registration);
    await tester.enterText(registration, 'dekab');
    await tester.pumpAndSettle();
    await tester.tap(find.text('+ Add an aircraft'));
    await tester.pumpAndSettle();

    final page = find.byType(AircraftEditScreen);
    Finder field(String label) => find
        .descendant(
          of: find.ancestor(
            of: find.descendant(of: page, matching: find.text(label)),
            matching: find.byType(Column),
          ),
          matching: find.byType(TextField),
        )
        .first;
    expect(find.descendant(of: page, matching: find.text('dekab')), findsOne);
    await tester.enterText(field('Registration'), 'D-EKAB');
    await tester.enterText(field('Manufacturer'), 'Cessna');
    await tester.enterText(field('Model'), '172');
    await tester.tap(find.descendant(of: page, matching: find.text('Save')));
    await tester.pumpAndSettle();

    expect(find.byType(AircraftEditScreen), findsNothing);
    expect((await save(tester, id)).aircraft.registration, 'D-EKAB');
  });

  group('no take-offs and no landings', () {
    const nothing = CircuitCounts();
    final reminder = find.textContaining('No take-offs or landings entered');
    final add = find.text('Add 1 take-off and 1 landing');
    final uncounted = flight.copyWith(takeoffs: nothing, landings: nothing);

    testWidgets('are pointed out, and one tap adds one of each', (
      tester,
    ) async {
      final id = await open(tester, uncounted);
      expect(reminder, findsOneWidget);
      await tester.tap(add);
      await tester.pumpAndSettle();
      expect(reminder, findsNothing);
      expect(add, findsNothing);

      final saved = (await save(tester, id)).flight;
      expect(saved.takeoffs, const CircuitCounts(dayFullStop: 1));
      expect(saved.landings, const CircuitCounts(dayFullStop: 1));
    });

    testWidgets('never stop the flight being saved', (tester) async {
      final id = await open(tester, uncounted);
      expect((await save(tester, id)).flight, uncounted);
    });

    testWidgets('say nothing when someone else was flying', (tester) async {
      await open(
        tester,
        uncounted.copyWith(
          capacity: uncounted.capacity.copyWith(
            soleOccupant: false,
            soleManipulator: false,
          ),
          otherPilotName: 'O. Ther',
        ),
      );
      expect(reminder, findsNothing);
    });

    testWidgets('say nothing while either is counted', (tester) async {
      await open(
        tester,
        uncounted.copyWith(landings: const CircuitCounts(dayFullStop: 1)),
      );
      expect(reminder, findsNothing);
    });

    testWidgets('offer no button where day or night is unknown', (
      tester,
    ) async {
      await open(tester, uncounted.copyWith(route: const ['ZZZZ', 'ZZZZ']));
      expect(reminder, findsOneWidget);
      expect(add, findsNothing);
    });

    testWidgets('are added as night ones after dark', (tester) async {
      final off = UtcInstant.utc(2026, 1, 10, 20);
      final id = await open(
        tester,
        uncounted.copyWith(
          offBlocks: off,
          onBlocks: off.add(const Duration(hours: 1)),
          takeoff: null,
          landing: null,
        ),
      );
      await tester.tap(add);
      await tester.pumpAndSettle();
      final saved = (await save(tester, id)).flight;
      expect(saved.takeoffs, const CircuitCounts(nightFullStop: 1));
      expect(saved.landings, const CircuitCounts(nightFullStop: 1));
    });
  });
}
