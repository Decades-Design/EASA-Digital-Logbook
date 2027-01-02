import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:easa_digital_log/data/database.dart';
import 'package:easa_digital_log/data/mappers/simulator_session_mapper.dart';
import 'package:easa_digital_log/data/repositories/export_record_repository_drift.dart';
import 'package:easa_digital_log/data/repositories/simulator_repository.dart';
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
import 'package:easa_digital_log/ui/aircraft/aircraft_list_screen.dart';
import 'package:easa_digital_log/ui/entry/new_flight_screen.dart';
import 'package:easa_digital_log/ui/logbook/logbook_screen.dart';
import 'package:easa_digital_log/ui/providers/database_provider.dart';
import 'package:easa_digital_log/ui/providers/flight_question_providers.dart';
import 'package:easa_digital_log/ui/providers/flight_records_providers.dart';
import 'package:easa_digital_log/ui/providers/jurisdiction_projection_providers.dart';
import 'package:easa_digital_log/ui/providers/jurisdiction_providers.dart';
import 'package:easa_digital_log/ui/simulator/simulator_edit_screen.dart';
import 'package:easa_digital_log/ui/simulator/simulator_session_screen.dart';
import 'package:easa_digital_log/ui/theme/app_theme.dart';
import 'package:easa_digital_log/ui/totals/totals_screen.dart';
import 'package:easa_digital_log/ui/widgets/date_field.dart';
import 'package:easa_digital_log/ui/widgets/date_format.dart';
import 'package:easa_digital_log/ui/widgets/neu.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/preferences.dart';
import '../../support/sample_sessions.dart';
import '../../support/seed_sample_data.dart';

void main() {
  late AppDatabase db;
  late DriftSimulatorSessionRepository sessions;

  Future<void> pump(
    WidgetTester tester,
    Widget screen, {
    double width = 390,
  }) async {
    tester.view.physicalSize = Size(width, 6500);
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
      await container.read(flightQuestionsProvider.future);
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

  const generic = SimulatorSessionScreen(
    start: SimulatorSessionStart(device: genericTrainer),
  );

  testWidgets('cannot be saved until what decides its credit is answered, and '
      'then keeps every answer', (tester) async {
    await openDatabase();
    await pump(tester, generic);
    NeuButton save() =>
        tester.widget(find.widgetWithText(NeuButton, 'Save session'));
    expect(save().onPressed, isNull);

    final duration = find.byType(TextField);
    await tester.enterText(duration.at(1), '2');
    await tester.enterText(duration.at(2), '30');
    await tap(tester, find.text('Multi-pilot'));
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
    expect(session.device, genericTrainer);
    expect(session.totalTime, const FlightDuration(150));
    expect(session.multiPilotOperation, isTrue);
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

  group('a saved simulator', () {
    Future<SimulatorRecord> stored() async {
      final row = await db.select(db.simulatorsTable).getSingle();
      return SimulatorRecord(id: row.id, device: decodeFstd(row.device));
    }

    testWidgets('is described once, and what was left at "Not sure" is not '
        'saved as "Not qualified"', (tester) async {
      await openDatabase();
      await pump(tester, const SimulatorEditScreen());
      NeuButton save() =>
          tester.widget(find.widgetWithText(NeuButton, 'Save simulator'));
      expect(save().onPressed, isNull);
      await tester.enterText(field('Name'), 'CAE 7000XR');
      await tester.enterText(field('Aircraft it represents'), 'Airbus A320');
      await tester.enterText(field('Type rating'), 'a320');
      await choose(tester, 'Engine type', 'Turbofan');
      await choose(tester, 'Engines', '2');
      await tap(tester, find.text('Yes').first);
      await choose(tester, 'Level', 'FFS level D');
      await tap(tester, find.widgetWithText(NeuButton, 'Save simulator'));
      expect(
        (await stored()).device,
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
            'us.faa.part61': FstdQualification(),
          },
        ),
      );
    });

    for (final (answer, corrects) in [
      ('Change them', true),
      ('Leave them', false),
    ]) {
      testWidgets('edited, "$answer" ${corrects ? 'also corrects' : 'keeps'} '
          'earlier sessions', (tester) async {
        await openDatabase();
        final repository = SimulatorRepository(db, sessions);
        await repository.create(genericTrainer);
        final id = await sessions.create(plainSession);
        final other = await sessions.create(fullSession);
        final export = await DriftExportRecordRepository(db).recordExport(
          format: 'AMC1 FCL.050',
          from: const CalendarDate(2026, 1, 1),
          to: const CalendarDate(2026, 12, 31),
        );
        await sessions.sealForExport(ids: [id], exportRecordId: export);
        await pump(tester, SimulatorEditScreen(existing: await stored()));
        await tester.enterText(field('Location'), 'Milan');
        await tester.pumpAndSettle();
        await tap(tester, find.widgetWithText(NeuButton, 'Save simulator'));
        await tap(tester, find.text(answer));

        final changed = (await stored()).device;
        expect(changed.location, 'Milan');
        expect(
          (await sessions.find(id))!.session.device.location,
          corrects ? 'Milan' : isNull,
        );
        expect(await sessions.revisions(id), hasLength(corrects ? 1 : 0));
        expect((await sessions.find(other))!.session, fullSession);
      });
    }

    testWidgets('is listed under Aircraft, and can be archived', (
      tester,
    ) async {
      await openDatabase();
      await SimulatorRepository(db, sessions).create(genericTrainer);
      await pump(tester, const AircraftListScreen());
      expect(find.text('ARCHIVED'), findsNothing);
      await tap(tester, find.text('ALSIM AL250'));
      await tap(tester, find.text('Archive this simulator'));
      expect(find.text('ARCHIVED'), findsOneWidget);
      expect(find.text('ALSIM AL250'), findsOneWidget);
    });

    testWidgets('is deleted only when no session uses it', (tester) async {
      await openDatabase();
      await SimulatorRepository(db, sessions).create(genericTrainer);
      final id = await sessions.create(plainSession);
      await pump(tester, const AircraftListScreen());
      await tap(tester, find.text('ALSIM AL250'));
      await tap(tester, find.text('Delete this simulator'));
      expect(find.text('ALSIM AL250 can’t be deleted'), findsOneWidget);
      expect(
        find.textContaining('used by 1 session in your logbook.'),
        findsOneWidget,
      );
      await tap(tester, find.text('Close'));

      await sessions.remove(id);
      await tap(tester, find.text('Delete this simulator'));
      await tap(tester, find.text('Delete'));
      expect(await db.select(db.simulatorsTable).get(), isEmpty);
      expect(find.text('ALSIM AL250'), findsNothing);
    });
  });

  group('in a new flight', () {
    testWidgets('nothing mentions simulators until one is saved', (
      tester,
    ) async {
      await openDatabase();
      await pump(tester, const NewFlightScreen());
      await tap(tester, find.byTooltip('Change aircraft'));
      expect(
        find.textContaining(RegExp('simulator', caseSensitive: false)),
        findsNothing,
      );
    });

    testWidgets('choosing one makes it a session, keeping what both record', (
      tester,
    ) async {
      await openDatabase();
      await SimulatorRepository(db, sessions).create(genericTrainer);
      await pump(tester, const NewFlightScreen());
      await tap(tester, find.byTooltip('Increase day landings'));
      await tester.enterText(field('Remarks'), 'Steep turns');
      await tap(tester, find.byTooltip('Change aircraft'));
      expect(find.text('SIMULATOR'), findsOneWidget);
      await tap(tester, find.text('ALSIM AL250'));

      // Nothing only a flight records was entered, so no question.
      expect(find.text('Simulator session'), findsOneWidget);
      await tester.enterText(find.byType(TextField).at(1), '1');
      await tap(tester, find.text('Single-pilot'));
      await tap(tester, find.text('Nobody'));
      await tap(tester, find.widgetWithText(NeuButton, 'Save session'));
      final session = await saved();
      expect(session.device, genericTrainer);
      expect(session.landings, const CircuitCounts(dayFullStop: 1));
      expect(session.remarks, 'Steep turns');
      // The flight form closed with it.
      expect(find.text('Behind'), findsOneWidget);
    });

    testWidgets('says what a session would lose, and closing the session '
        'brings the flight back', (tester) async {
      await openDatabase();
      await SimulatorRepository(db, sessions).create(genericTrainer);
      await pump(tester, const NewFlightScreen());
      await tester.enterText(find.byType(TextField).at(2), 'LIMC');
      await tap(tester, find.byTooltip('Change aircraft'));
      await tap(tester, find.text('ALSIM AL250'));
      expect(find.textContaining('once you save it: route.'), findsOneWidget);
      await tap(tester, find.text('Keep the flight'));
      expect(find.text('Simulator session'), findsNothing);

      await tap(tester, find.byTooltip('Change aircraft'));
      await tap(tester, find.text('ALSIM AL250'));
      await tap(tester, find.text('Switch'));
      expect(find.text('Simulator session'), findsOneWidget);
      await tap(tester, find.byTooltip('Close'));
      expect(find.text('LIMC'), findsOneWidget);
    });
  });

  for (final (width, scale) in [(411.0, 1.0), (360.0, 1.0), (360.0, 2.0)]) {
    testWidgets('no answer breaks inside a word, $width wide with text at '
        '$scale', (tester) async {
      // The font tests use by default is much wider than the app's.
      final font = FontLoader('Inter');
      for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
        font.addFont(rootBundle.load('assets/fonts/Inter-$weight.ttf'));
      }
      await tester.runAsync(font.load);
      await openDatabase();
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pump(tester, generic, width: width);
      for (final answer in ['Instructing', 'Examining', 'Flying']) {
        await tap(tester, find.text(answer));
        final text = tester.renderObject<RenderParagraph>(find.text(answer));
        expect(
          text.size.height,
          lessThan(1.5 * text.getMaxIntrinsicHeight(double.infinity)),
          reason: answer,
        );
      }
      if (width == 411) {
        expect(
          tester.getTopLeft(find.text('Flying')).dy,
          tester.getTopLeft(find.text('Examining')).dy,
        );
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a future date is refused', (tester) async {
    await openDatabase();
    await pump(tester, generic);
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
    await pump(tester, generic);
    await tester.enterText(field('Remarks'), 'ALSIM');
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
