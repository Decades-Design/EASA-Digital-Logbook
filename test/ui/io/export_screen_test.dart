import 'dart:convert';

import 'package:drift/native.dart';
import 'package:easa_digital_log/data/database.dart';
import 'package:easa_digital_log/data/repositories/export_record_repository_drift.dart';
import 'package:easa_digital_log/domain/jurisdiction/jurisdiction_registry.dart';
import 'package:easa_digital_log/domain/model/aerodrome_directory.dart';
import 'package:easa_digital_log/domain/model/calendar_date.dart';
import 'package:easa_digital_log/domain/primitives/default_primitives.dart';
import 'package:easa_digital_log/domain/projection/jurisdiction_projection.dart';
import 'package:easa_digital_log/domain/projection/projection.dart';
import 'package:easa_digital_log/domain/repository/flight_read_repository.dart';
import 'package:easa_digital_log/ui/io/export_screen.dart';
import 'package:easa_digital_log/ui/logbook/logbook_filter.dart';
import 'package:easa_digital_log/ui/providers/database_provider.dart';
import 'package:easa_digital_log/ui/providers/foreflight_export_providers.dart';
import 'package:easa_digital_log/ui/providers/repository_providers.dart';
import 'package:easa_digital_log/ui/theme/app_theme.dart';
import 'package:easa_digital_log/ui/widgets/neu.dart';
import 'package:easa_digital_log/ui/widgets/neu_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/experience_logbook.dart';
import '../../support/preferences.dart';

/// A minimal fake: what `ExportScreen` never calls just throws, so that a
/// change there is noticed.
class _FakeFlightReadRepository implements FlightReadRepository {
  _FakeFlightReadRepository(this.projectedFlights, this.drafts);

  final List<ProjectedFlight> projectedFlights;
  final List<FlightRecord> drafts;

  @override
  Stream<List<ProjectedFlight>> watchFlights({
    required Projection projection,
    FlightQuery query = const FlightQuery(),
  }) => Stream.value(projectedFlights);

  @override
  Future<ProjectedFlight?> find(
    String flightId, {
    required Projection projection,
  }) => throw UnimplementedError();

  @override
  Stream<List<FlightRecord>> watchDeleted() => throw UnimplementedError();

  @override
  Stream<List<FlightRecord>> watchDrafts() => Stream.value(drafts);

  @override
  Stream<List<IncompleteFlightRecord>> watchIncomplete() =>
      Stream.value(const []);

  @override
  Future<FlightRecord?> findDraft(String flightId) =>
      throw UnimplementedError();

  @override
  Future<List<CorrectedFlight>> correctedFlights() =>
      throw UnimplementedError();

  @override
  Future<FlightHistory?> revisionHistory(String flightId) =>
      throw UnimplementedError();
}

/// A render/flow test. `file_picker`'s native save dialog is a platform channel,
/// so [ExportScreen.save] stands in for it.
///
/// `faaProjectionProvider`/`flightReadRepositoryProvider` are overridden
/// directly rather than exercising `jurisdictionProjectionsProvider`'s real
/// asset-loading chain — this screen's own logic doesn't care where the
/// data came from, only what it does with it.
void main() {
  final fakeFaaProjection = JurisdictionProjection(
    registry: JurisdictionRegistry(const []),
    primitives: defaultPrimitives,
    aerodromes: AerodromeDirectory(const []),
    jurisdictionId: 'us.faa.part61',
  );

  Future<AppDatabase> pumpScreen(
    WidgetTester tester, {
    List<ProjectedFlight> projectedFlights = const [],
    List<FlightRecord> drafts = const [],
    LogbookFilter filter = const LogbookFilter(),
    JurisdictionProjection? projection,
    void Function(String csv)? onSaved,
  }) async {
    tester.view.physicalSize = const Size(390, 2000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    final container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        await preferencesOverride(),
        faaProjectionProvider.overrideWith(
          (ref) async => projection ?? fakeFaaProjection,
        ),
        flightReadRepositoryProvider.overrideWithValue(
          _FakeFlightReadRepository(projectedFlights, drafts),
        ),
      ],
    );
    addTearDown(container.dispose);
    container.read(logbookFilterProvider.notifier).set(filter);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: onSaved == null
              ? const ExportScreen()
              : ExportScreen(
                  save:
                      (
                        fileName,
                        bytes, {
                        required mimeType,
                        required dialogTitle,
                      }) async {
                        onSaved(utf8.decode(bytes));
                        return true;
                      },
                ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return db;
  }

  Future<void> pickDate(WidgetTester tester, String label) async {
    await tester.tap(find.widgetWithText(NeuField, label));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
  }

  testWidgets('the Export button is disabled until a valid range is picked', (
    tester,
  ) async {
    await pumpScreen(tester);

    final button = tester.widget<NeuButton>(find.byType(NeuButton));
    expect(button.onPressed, isNull);

    await pickDate(tester, 'From');
    await pickDate(tester, 'To');

    final buttonAfter = tester.widget<NeuButton>(find.byType(NeuButton));
    expect(buttonAfter.onPressed, isNotNull);
  });

  testWidgets('exporting a range with no flights reports that rather than '
      'opening a save dialog', (tester) async {
    await pumpScreen(tester);

    await pickDate(tester, 'From');
    await pickDate(tester, 'To');

    await tester.tap(find.widgetWithText(NeuButton, 'Export'));
    await tester.pumpAndSettle();

    expect(find.textContaining('No flights between'), findsOneWidget);
  });

  testWidgets(
    'a range overlapping a previously recorded export shows a warning',
    (tester) async {
      final db = await pumpScreen(tester);
      final today = DateTime.now();
      await DriftExportRecordRepository(db).recordExport(
        format: 'ForeFlight',
        from: CalendarDate(today.year, today.month, 1),
        to: CalendarDate(today.year, today.month, today.day),
      );

      await pickDate(tester, 'From');
      await pickDate(tester, 'To');
      await tester.pumpAndSettle();

      expect(find.textContaining('overlaps'), findsOneWidget);
    },
  );

  testWidgets(
    'flights no logbook PDF has included go in with the others, in date order',
    (tester) async {
      final projection = projectionOf(faa);
      FlightRecord on(int day, String registration) => flight(
        date: CalendarDate(2026, 6, day),
        aircraft: sep.copyWith(registration: registration),
      );
      final exported = on(10, 'I-PDFA');
      String? csv;
      final db = await pumpScreen(
        tester,
        projection: projection,
        projectedFlights: [
          ProjectedFlight(
            record: exported,
            projection: projection.project(exported.flight, exported.aircraft),
          ),
        ],
        drafts: [on(20, 'I-NEWA'), on(1, 'I-OLDA'), on(30, 'I-LATE')],
        filter: const LogbookFilter(
          from: CalendarDate(2026, 6, 1),
          to: CalendarDate(2026, 6, 20),
        ),
        onSaved: (saved) => csv = saved,
      );

      await tester.tap(find.widgetWithText(NeuButton, 'Export'));
      await tester.pumpAndSettle();

      final flights = csv!.split('Flights Table').last;
      expect(
        RegExp(r'2026-06-\d\d,I-\w+').allMatches(flights).map((m) => m[0]),
        ['2026-06-01,I-OLDA', '2026-06-10,I-PDFA', '2026-06-20,I-NEWA'],
      );
      expect(find.textContaining('3 flights exported'), findsOneWidget);
      final records = await tester.runAsync(
        () => DriftExportRecordRepository(db).findOverlapping(
          format: 'ForeFlight',
          from: const CalendarDate(2026, 6, 1),
          to: const CalendarDate(2026, 6, 20),
        ),
      );
      expect(records, hasLength(1));
    },
  );

  testWidgets("starts from the Logbook filter's dates", (tester) async {
    await pumpScreen(
      tester,
      filter: const LogbookFilter(
        from: CalendarDate(2025, 1, 1),
        to: CalendarDate(2025, 6, 30),
      ),
    );
    expect(find.text('01-01-2025'), findsOneWidget);
    expect(find.text('30-06-2025'), findsOneWidget);
    final button = tester.widget<NeuButton>(find.byType(NeuButton));
    expect(button.onPressed, isNotNull);
  });
}
