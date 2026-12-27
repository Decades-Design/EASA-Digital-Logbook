import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:easa_digital_log/data/database.dart';
import 'package:easa_digital_log/data/mappers/simulator_session_mapper.dart';
import 'package:easa_digital_log/data/repositories/export_record_repository_drift.dart';
import 'package:easa_digital_log/data/repositories/simulator_session_repository_drift.dart';
import 'package:easa_digital_log/domain/model/aircraft.dart';
import 'package:easa_digital_log/domain/model/calendar_date.dart';
import 'package:easa_digital_log/domain/model/countersignature.dart';
import 'package:easa_digital_log/domain/model/flight.dart';
import 'package:easa_digital_log/domain/model/flight_duration.dart';
import 'package:easa_digital_log/domain/model/fstd.dart';
import 'package:easa_digital_log/domain/model/instructor_presence.dart';
import 'package:easa_digital_log/domain/model/simulator_session.dart';
import 'package:easa_digital_log/domain/repository/simulator_session_repository.dart';
import 'package:easa_digital_log/ui/logbook/logbook_screen.dart';
import 'package:easa_digital_log/ui/providers/database_provider.dart';
import 'package:easa_digital_log/ui/providers/flight_records_providers.dart';
import 'package:easa_digital_log/ui/providers/jurisdiction_projection_providers.dart';
import 'package:easa_digital_log/ui/providers/jurisdiction_providers.dart';
import 'package:easa_digital_log/ui/simulator/simulator_session_screen.dart';
import 'package:easa_digital_log/ui/theme/app_theme.dart';
import 'package:easa_digital_log/ui/totals/totals_screen.dart';
import 'package:easa_digital_log/ui/widgets/date_field.dart';
import 'package:easa_digital_log/ui/widgets/date_format.dart';
import 'package:easa_digital_log/ui/widgets/neu.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/preferences.dart';
import '../../support/sample_sessions.dart';
import '../../support/seed_sample_data.dart';

void main() {
  late AppDatabase db;
  late DriftSimulatorSessionRepository sessions;

  Future<void> pump(WidgetTester tester, Widget screen) async {
    tester.view.physicalSize = const Size(390, 4200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        await preferencesOverride(),
      ],
    );
    addTearDown(container.dispose);
    // The projections read a real asset, which a widget test's fake clock never
    // finishes; the flights they are applied to load along with them.
    await tester.runAsync(() async {
      container.listen(allFlightRecordsProvider, (_, _) {});
      await container.read(jurisdictionProjectionsProvider.future);
      await container.read(allFlightRecordsProvider.future);
      await container.read(primaryJurisdictionIdProvider.future);
    });
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(theme: AppTheme.light(), home: const Text('Behind')),
      ),
    );
    // On top of another, as in the app: a form pops itself once saved.
    tester
        .state<NavigatorState>(find.byType(Navigator))
        .push<void>(MaterialPageRoute(builder: (_) => screen))
        .ignore();
    await tester.pumpAndSettle();
  }

  // Inside the test and not in setUp, which runs outside its fake clock.
  Future<void> openDatabase() async {
    db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    sessions = DriftSimulatorSessionRepository(db);
    // An EASA and an FAA licence, and three years of flights.
    addTearDown(db.close);
    await seedSampleData(db);
  }

  Finder field(String label) => find.descendant(
    of: find.bySemanticsLabel(RegExp('^${RegExp.escape(label)}')),
    matching: find.byType(TextField),
  );

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> choose(WidgetTester tester, String label, String option) async {
    await tap(
      tester,
      find.descendant(
        of: find.bySemanticsLabel(RegExp('^${RegExp.escape(label)}')).first,
        matching: find.byIcon(Icons.expand_more),
      ),
    );
    await tap(tester, find.text(option).last);
  }

  // Read directly: a stream listened to in here is never closed by the fake
  // clock, and closing the database then waits for it forever.
  Future<List<SimulatorSession>> stored() async => [
    for (final row in await db.select(db.simulatorSessionsTable).get())
      decodeSimulatorSession(row.session),
  ];

  Future<SimulatorSession> saved() async => (await stored()).single;

  testWidgets('cannot be saved until what decides its credit is answered, and '
      'then keeps every answer', (tester) async {
    await openDatabase();
    await pump(tester, const SimulatorSessionScreen());
    NeuButton save() =>
        tester.widget(find.widgetWithText(NeuButton, 'Save session'));
    expect(save().onPressed, isNull);
    expect(find.textContaining('the engines'), findsOneWidget);

    final duration = find.byType(TextField);
    await tester.enterText(duration.at(1), '2');
    await tester.enterText(duration.at(2), '30');
    await tap(tester, find.text('Multi-pilot'));
    await tester.enterText(field('Device'), 'CAE 7000XR');
    await tester.enterText(field('Aircraft it represents'), 'Airbus A320');
    await tester.enterText(field('Type rating'), 'a320');
    await choose(tester, 'Engine type', 'Turbofan');
    await choose(tester, 'Engines', '2');
    await tap(tester, find.text('Yes').first);
    await choose(tester, 'Level', 'FFS level D');
    expect(save().onPressed, isNull);
    expect(find.text('Still needed: who ran the session.'), findsOneWidget);

    await tap(tester, find.text('Examiner'));
    await tester.enterText(field('Examiner name'), 'E. Xaminer');
    await choose(tester, 'Purpose', 'Rating and instrument check together');
    await tap(tester, find.text('Pass'));
    for (final counter in ['night take-offs', 'night landings']) {
      await tap(tester, find.byTooltip('Increase $counter'));
    }
    await tap(tester, find.text('All'));
    await tap(tester, find.widgetWithText(NeuButton, 'Save session'));

    final session = await saved();
    expect(session.totalTime, const FlightDuration(150));
    expect(session.multiPilotOperation, isTrue);
    expect(
      session.device,
      const Fstd(
        name: 'CAE 7000XR',
        represents: RepresentedAircraft(
          category: AircraftCategory.aeroplane,
          engineType: EngineType.turbofan,
          engineCount: 2,
          operatingSurface: OperatingSurface.land,
          requiresMultiCrew: true,
          name: 'Airbus A320',
          typeRatingDesignator: 'A320',
        ),
        qualifications: {
          'eu.easa.part-fcl': FstdQualification(
            level: FstdQualificationLevel.fullFlightSimulatorLevelD,
          ),
          // Left at "Not sure", which must not be saved as "Not qualified".
          'us.faa.part61': FstdQualification(),
        },
      ),
    );
    expect(session.supervisor?.capacity, InstructorCapacity.flightExaminer);
    expect(session.alternativeComplianceEvents, {
      AlternativeComplianceEvent.easaClassRatingProficiencyCheck,
      AlternativeComplianceEvent.easaInstrumentProficiencyCheck,
    });
    expect(session.assessmentResult, AssessmentResult.passed);
    expect(session.countersignature?.status, CountersignatureStatus.pending);
    expect(
      (session.nightCurrencyTakeoffs, session.nightCurrencyLandings),
      (1, 1),
    );
    // Never answered, so not recorded as a no.
    expect(session.soleManipulator, isNull);
    expect(session.approvedCourse, isNull);
    expect(session.routeSectors, isNull);
  });

  testWidgets('a future date is refused', (tester) async {
    await openDatabase();
    await pump(tester, const SimulatorSessionScreen());
    await tester.enterText(
      find.descendant(
        of: find.byType(DateField).first,
        matching: find.byType(TextField),
      ),
      '01-01-2099',
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('a valid date'), findsOneWidget);
  });

  testWidgets('a device used before needs only choosing', (tester) async {
    await openDatabase();
    await sessions.create(fullSession);
    await pump(tester, const SimulatorSessionScreen());
    await choose(
      tester,
      'Fill in from an earlier session',
      fullSession.device.name,
    );
    expect(field('Device'), findsNothing);
    await tester.enterText(find.byType(TextField).at(1), '1');
    await tap(tester, find.text('Single-pilot'));
    await tap(tester, find.text('Nobody'));
    await tap(tester, find.widgetWithText(NeuButton, 'Save session'));
    final [first, second] = await stored();
    expect(first.device, second.device);
  });

  testWidgets('opening a session and saving it changes nothing', (
    tester,
  ) async {
    await openDatabase();
    final id = await sessions.create(fullSession);
    await pump(
      tester,
      SimulatorSessionScreen(existing: await sessions.find(id)),
    );
    await tap(tester, find.widgetWithText(NeuButton, 'Save changes'));
    final after = await saved();
    // The form asks for one count of take-offs by day and one by night.
    expect(after, fullSession);
  });

  testWidgets('changing an exported session shows what changes and keeps the '
      'earlier version', (tester) async {
    await openDatabase();
    final id = await sessions.create(plainSession);
    final export = await DriftExportRecordRepository(db).recordExport(
      format: 'AMC1 FCL.050',
      from: const CalendarDate(2026, 1, 1),
      to: const CalendarDate(2026, 12, 31),
    );
    await sessions.sealForExport(ids: [id], exportRecordId: export);
    await pump(
      tester,
      SimulatorSessionScreen(existing: await sessions.find(id)),
    );
    await tester.enterText(field('Remarks'), 'Steep turns');
    await tester.pumpAndSettle();
    // Not settled: the button shows that it is busy for as long as it asks.
    await tester.tap(find.widgetWithText(NeuButton, 'Save changes'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Save changes to this session?'), findsOneWidget);
    expect(find.text('Steep turns', findRichText: true), findsWidgets);
    expect((await saved()).remarks, isEmpty);

    await tap(tester, find.widgetWithText(FilledButton, 'Save'));
    expect((await saved()).remarks, 'Steep turns');
    final revision = (await sessions.revisions(id)).single;
    expect(revision.kind, SessionRevisionKind.edit);
    expect(revision.before, plainSession);
  });

  testWidgets('leaving an unsaved session asks first', (tester) async {
    await openDatabase();
    await pump(tester, const SimulatorSessionScreen());
    await tester.enterText(field('Device'), 'ALSIM');
    await tester.pumpAndSettle();
    await tap(tester, find.byTooltip('Close'));
    expect(find.text('Leave without saving?'), findsOneWidget);
    await tap(tester, find.text("Don't save"));
    expect(find.text('Behind'), findsOneWidget);
    expect(await stored(), isEmpty);
  });

  group('in the logbook', () {
    String header(WidgetTester tester) => tester
        .widgetList<Text>(find.byType(Text))
        .map((t) => t.textSpan?.toPlainText() ?? '')
        .firstWhere((t) => t.contains(' flights · ') || t.contains('session'));

    testWidgets('a session is listed without changing the flight count or '
        'time', (tester) async {
      await openDatabase();
      await pump(tester, const LogbookScreen());
      final before = header(tester);
      expect(find.text('Simulator'), findsNothing);

      await sessions.create(plainSession.copyWith(date: utcToday()));
      await tester.pumpAndSettle();
      expect(header(tester), before);
      expect(find.text('ALSIM AL250'), findsOneWidget);
      expect(find.text('SIMULATOR'), findsOneWidget);

      await tap(tester, find.text('Simulator'));
      expect(header(tester), '1 session · 1:30');

      await tap(tester, find.text('ALSIM AL250'));
      expect(find.text('Not counted as flight time.'), findsOneWidget);
      expect(find.text('FNPT II'), findsOneWidget);

      await tap(tester, find.text('Delete this session'));
      await tap(tester, find.widgetWithText(FilledButton, 'Delete'));
      expect(await stored(), isEmpty);
      // Back to every entry, since there are no sessions left to show.
      expect(header(tester), before);
    });
  });

  testWidgets('Totals gives simulator time a figure of its own and leaves the '
      'flight total alone', (tester) async {
    await openDatabase();
    await pump(tester, const TotalsScreen());
    String total() => tester
        .widgetList<Text>(
          find.descendant(
            of: find.byType(FittedBox),
            matching: find.byType(Text),
          ),
        )
        .first
        .data!;
    final tile = find.text('Simulator, not in flight time');
    final before = total();
    await tap(tester, find.text('Ops'));
    expect(tile, findsNothing);

    await sessions.create(plainSession);
    await tester.pumpAndSettle();
    expect(tile, findsOneWidget);
    expect(find.text('1:30'), findsOneWidget);
    expect(total(), before);
  });
}
