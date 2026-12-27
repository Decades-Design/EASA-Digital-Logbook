import 'dart:io';
import 'package:easa_digital_log/domain/pilot_record/licence.dart';
import 'package:easa_digital_log/data/repositories/licence_repository.dart';

import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:easa_digital_log/data/database.dart';
import 'package:easa_digital_log/data/repositories/aircraft_repository.dart';
import 'package:easa_digital_log/data/repositories/flight_repository_drift.dart';
import 'package:easa_digital_log/data/repositories/held_rating_repository.dart';
import 'package:easa_digital_log/domain/model/calendar_date.dart';
import 'package:easa_digital_log/domain/model/flight_duration.dart';
import 'package:easa_digital_log/domain/model/flight_times.dart';
import 'package:easa_digital_log/domain/pilot_record/held_rating.dart';
import 'package:easa_digital_log/io/import_adapter.dart';
import 'package:easa_digital_log/io/import_formats.dart';
import 'package:easa_digital_log/io/import_pipeline.dart';
import 'package:easa_digital_log/ui/entry/new_flight_screen.dart';
import 'package:easa_digital_log/ui/providers/database_provider.dart';
import 'package:easa_digital_log/ui/providers/flight_records_providers.dart';
import 'package:easa_digital_log/ui/providers/jurisdiction_providers.dart';
import 'package:easa_digital_log/ui/theme/app_theme.dart';
import 'package:easa_digital_log/ui/totals/totals_screen.dart';
import 'package:easa_digital_log/ui/widgets/duration_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/preferences.dart';

/// An imported logbook has to show up without being exported first: imports
/// are stored as drafts, and Totals used to count committed flights only.
void main() {
  String read(String path) => File(path).readAsStringSync();

  final sources = <String, ImportParseResult Function()>{
    'ForeFlight': () => foreFlightImportFormat.parse(
      read('test/io/foreflight/fixtures/logbook_template_sample.csv'),
    ),
    'Garmin': () => garminImportFormat.parse(
      read('test/io/garmin/fixtures/aircraft_types_sample.csv'),
      read('test/io/garmin/fixtures/logbook_entries_sample.csv'),
    ),
  };

  for (final MapEntry(key: source, value: parse) in sources.entries) {
    testWidgets('$source flights reach Totals and the aircraft picker', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 4000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final db = AppDatabase(
        DatabaseConnection(
          NativeDatabase.memory(),
          closeStreamsSynchronously: true,
        ),
      );
      addTearDown(db.close);
      await LicenceRepository(
        db,
      ).save(const Licence(jurisdictionId: 'us.faa.part61'));
      await HeldRatingRepository(db).upsert(
        const HeldRating(
          kind: HeldRatingKind.classRating,
          designator: 'ASEL',
          jurisdictionId: 'us.faa.part61',
          issueDate: CalendarDate(2020, 1, 1),
        ),
      );
      final rows = parse().rows;
      expect(rows, isNotEmpty);
      await applyImport(
        rows: rows,
        sourceLabel: source,
        aircraftRepository: AircraftRepository(db),
        flightRepository: DriftFlightRepository(db),
      );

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
        await container.read(allFlightRecordsProvider.future);
        await container.read(primaryJurisdictionIdProvider.future);
      });

      Future<void> show(Widget screen) async {
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(theme: AppTheme.light(), home: screen),
          ),
        );
        await tester.pumpAndSettle();
      }

      await show(const TotalsScreen());
      final total = FlightDuration.sum([
        for (final row in rows) row.flight.blockTime,
      ]);
      expect(find.text(total.text), findsWidgets);
      expect(tester.takeException(), isNull);

      await show(const NewFlightScreen());
      await tester.tap(find.byTooltip('Change aircraft'));
      await tester.pumpAndSettle();
      for (final registration in {
        for (final row in rows) row.aircraft.registration,
      }) {
        expect(find.text(registration), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    });
  }

  test('with no licence on record, committed flights are still found by the '
      "import's duplicate check", () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final row = sources['ForeFlight']!().rows.first;
    final flights = DriftFlightRepository(db);
    await flights.commit(
      await flights.createDraft(
        row.flight,
        aircraftId: await AircraftRepository(db).upsert(row.aircraft),
      ),
    );
    final container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        await preferencesOverride(),
      ],
    );
    addTearDown(container.dispose);

    container.listen(allFlightRecordsProvider, (_, _) {});
    expect(await container.read(allFlightRecordsProvider.future), hasLength(1));
  });
}
