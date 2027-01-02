import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:easa_digital_log/data/database.dart';
import 'package:easa_digital_log/data/repositories/aircraft_repository.dart';
import 'package:easa_digital_log/data/repositories/custom_goal_repository.dart';
import 'package:easa_digital_log/data/repositories/flight_repository_drift.dart';
import 'package:easa_digital_log/data/repositories/licence_repository.dart';
import 'package:easa_digital_log/data/repositories/simulator_session_repository_drift.dart';
import 'package:easa_digital_log/data/repositories/starting_totals_repository.dart';
import 'package:easa_digital_log/domain/experience/custom_goal.dart';
import 'package:easa_digital_log/domain/model/calendar_date.dart';
import 'package:easa_digital_log/domain/model/flight_duration.dart';
import 'package:easa_digital_log/domain/pilot_record/licence.dart';
import 'package:easa_digital_log/domain/repository/flight_read_repository.dart';
import 'package:easa_digital_log/domain/totals/starting_totals.dart';
import 'package:easa_digital_log/ui/progress/custom_goal_screen.dart';
import 'package:easa_digital_log/ui/progress/goal_screen.dart';
import 'package:easa_digital_log/ui/progress/progress_screen.dart';
import 'package:easa_digital_log/ui/providers/database_provider.dart';
import 'package:easa_digital_log/ui/providers/flight_records_providers.dart';
import 'package:easa_digital_log/ui/providers/pilot_profile_providers.dart';
import 'package:easa_digital_log/ui/providers/progress_providers.dart';
import 'package:easa_digital_log/ui/theme/app_theme.dart';
import 'package:easa_digital_log/ui/totals/figure_flights_screen.dart';
import 'package:easa_digital_log/ui/widgets/neu.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/experience_logbook.dart' as logbook;
import '../../support/experience_logbook.dart' show Seat, easa, faa;
import '../../support/preferences.dart';

void main() {
  late AppDatabase db;

  setUp(() {
    db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
  });
  tearDown(() => db.close());

  Future<void> save(List<FlightRecord> flights) async {
    final aircraft = <String, String>{};
    for (final record in flights) {
      final id = aircraft[record.aircraft.registration] ??=
          await AircraftRepository(db).upsert(record.aircraft);
      await DriftFlightRepository(
        db,
      ).createDraft(record.flight, aircraftId: id);
    }
  }

  Future<void> hold(String jurisdiction, [LicenceLevel? level]) =>
      LicenceRepository(
        db,
      ).save(Licence(jurisdictionId: jurisdiction, level: level));

  Future<void> pump(
    WidgetTester tester, {
    Size size = const Size(390, 3000),
    double textScale = 1,
    List<String> load = const [easa],
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        await preferencesOverride(),
      ],
    );
    addTearDown(container.dispose);
    await tester.runAsync(() async {
      container.listen(customGoalsProvider, (_, _) {});
      container.listen(allFlightRecordsProvider, (_, _) {});
      await container.read(customGoalsProvider.future);
      await container.read(allFlightRecordsProvider.future);
      await container.read(startingTotalsProvider.future);
      for (final id in load) {
        container.listen(goalProgressProvider(id), (_, _) {});
        await container.read(goalProgressProvider(id).future);
      }
    });
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: MediaQuery.withClampedTextScaling(
            minScaleFactor: textScale,
            maxScaleFactor: textScale,
            child: const ProgressScreen(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// Database writes made by a tap finish on the real clock.
  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('without a licence there is nothing to work towards', (
    tester,
  ) async {
    await pump(tester, load: const []);
    expect(
      find.textContaining('one you hold or one you are training for'),
      findsOneWidget,
    );
    expect(find.text('Add goal'), findsOneWidget);
  });

  testWidgets('offers what the pilot does not hold, and says what is short', (
    tester,
  ) async {
    await hold(easa, LicenceLevel.ppl);
    await save(logbook.hoursOf(20, logbook.flight));
    await pump(tester);
    expect(find.text('EASA Part-FCL'), findsOneWidget);
    expect(find.text('PPL(A)'), findsNothing);
    expect(find.text('CPL(A)'), findsOneWidget);
    // 70 hours as PIC for a first multi-engine rating.
    expect(find.text('PIC in aeroplanes: 50:00 to go'), findsOneWidget);
  });

  testWidgets('the licence in view is always named, and can be changed', (
    tester,
  ) async {
    await hold(easa, LicenceLevel.ppl);
    await hold(faa, LicenceLevel.ppl);
    await pump(tester, load: const [easa, faa]);
    expect(find.text('CPL(A)'), findsOneWidget);
    await tester.tap(find.text('EASA Part-FCL'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('FAA Part 61').last);
    await tester.pumpAndSettle();
    expect(find.text('CPL(A)'), findsNothing);
    expect(find.text('Commercial pilot, single-engine'), findsOneWidget);
    expect(find.text('FAA Part 61'), findsOneWidget);
  });

  testWidgets('a requirement opens its flights, which add up to it', (
    tester,
  ) async {
    await hold(easa, LicenceLevel.ppl);
    await save([
      ...logbook.hoursOf(8, logbook.flight),
      logbook.flight(aircraft: logbook.tmg),
      logbook.flight(seat: Seat.picus),
    ]);
    await tester.runAsync(
      () => DriftSimulatorSessionRepository(
        db,
      ).create(logbook.session(hours: 7, instrument: 6.5)),
    );
    await StartingTotalsRepository(db).save(
      const StartingTotals(
        upTo: CalendarDate(2025, 12, 31),
        source: 'Old book',
        totalTime: FlightDuration(6000),
      ),
    );
    await pump(tester);
    await tester.tap(find.text('CPL(A)'));
    await tester.pumpAndSettle();
    expect(find.byType(GoalScreen), findsOneWidget);
    expect(find.text('EASA Part-FCL'), findsOneWidget);
    expect(find.textContaining('CPL(A)'), findsOneWidget);
    expect(find.textContaining('100 hours of flight'), findsNothing);
    expect(find.text('112:00 / 200:00'), findsOneWidget);
    expect(find.text('88:00 to go'), findsOneWidget);
    expect(find.textContaining('PIC in TMGs and sailplanes'), findsWidgets);

    await tester.tap(find.text('Flight time'));
    await settle(tester);
    expect(find.byType(FigureFlightsScreen<FlightDuration>), findsOneWidget);
    expect(find.text('112:00'), findsOneWidget);
    expect(find.text('Old book, up to 31-12-2025'), findsOneWidget);
    expect(find.text('5 flights · All time'), findsOneWidget);
    expect(find.text('PIC in TMGs and sailplanes'), findsOneWidget);

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Instrument instruction'));
    await tester.tap(find.text('Instrument instruction'));
    await settle(tester);
    expect(find.text('Simulator time'), findsOneWidget);
    expect(
      find.text('6:30 in the logbook, at most 5:00 counts'),
      findsOneWidget,
    );
  });

  testWidgets('a goal of the pilot\'s own is made, met, changed and deleted', (
    tester,
  ) async {
    await hold(easa, LicenceLevel.ppl);
    await save(logbook.hoursOf(10, logbook.flight));
    await pump(tester);

    await tester.tap(find.text('Add goal'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save goal'));
    await tester.pumpAndSettle();
    expect(find.text('Enter hours, such as 100 or 12:30'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, '12:30');
    await tester.tap(find.text('Save goal'));
    await settle(tester);
    expect(find.byType(CustomGoalScreen), findsNothing);
    expect(find.text('10:00 / 12:30'), findsOneWidget);
    expect(find.text('2:30 to go'), findsOneWidget);

    await tester.tap(find.byTooltip('Edit goal'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '10');
    await tester.tap(find.text('Save goal'));
    await settle(tester);
    expect(find.text('Reached'), findsOneWidget);

    await tester.tap(find.byTooltip('Edit goal'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Delete goal'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await settle(tester);
    expect(find.textContaining('Set a goal of your own'), findsOneWidget);
  });

  testWidgets('goals count by type, by date and by the rules they name', (
    tester,
  ) async {
    await hold(easa, LicenceLevel.ppl);
    await hold(faa, LicenceLevel.ppl);
    await save([
      ...logbook.hoursOf(10, () => logbook.flight(seat: Seat.dual)),
      logbook.flight(date: const CalendarDate(2025, 1, 1)),
      logbook.flight(
        aircraft: logbook.mep.copyWith(icaoTypeDesignator: 'DA42'),
      ),
    ]);
    await StartingTotalsRepository(db).save(
      const StartingTotals(
        upTo: CalendarDate(2025, 12, 31),
        totalTime: FlightDuration(6000),
        landingsDay: 200,
        landingsNight: 10,
      ),
    );
    final goals = CustomGoalRepository(db);
    const goal = CustomGoal(title: '', measure: 'total', target: 60000);
    for (final (title, one) in [
      ('All', goal),
      ('Type', goal.copyWith(aircraftType: 'DA42')),
      ('Since', goal.copyWith(from: const CalendarDate(2026, 1, 1))),
      ('Late', goal.copyWith(by: const CalendarDate(2025, 12, 31))),
      ('EASA', goal.copyWith(measure: 'pic', jurisdictionId: easa)),
      ('FAA', goal.copyWith(measure: 'loggedPic', jurisdictionId: faa)),
      ('Landings', goal.copyWith(measure: 'landings', target: 500)),
      ('Gone', goal.copyWith(measure: 'pic', jurisdictionId: 'uk.caa')),
    ]) {
      await goals.save(one.copyWith(title: title));
    }
    await pump(tester);
    String shown(String title) => tester
        .widget<Text>(
          find.descendant(
            of: find.ancestor(
              of: find.text(title),
              matching: find.byType(NeuCard),
            ),
            matching: find.textContaining(' / '),
          ),
        )
        .data!;
    expect(shown('All'), '112:00 / 1000:00');
    expect(shown('Type'), '2:00 / 1000:00');
    expect(shown('Since'), '12:00 / 1000:00');
    expect(shown('Late'), '100:00 / 1000:00');
    expect(find.textContaining('the date has passed'), findsOneWidget);
    // Dual with the pilot flying is PIC to the FAA alone. No PIC was carried
    // over, so every flight in the app counts under each.
    expect(shown('EASA'), '2:00 / 1000:00');
    expect(shown('FAA'), '12:00 / 1000:00');
    expect(find.text('EASA PIC'), findsOneWidget);
    expect(shown('Landings'), '216 / 500');
    expect(find.textContaining('no longer in the app'), findsOneWidget);
  });

  testWidgets(
    'unsigned dual counts like any other, with no mark on any level',
    (tester) async {
      await hold(easa, LicenceLevel.ppl);
      await save([
        logbook.flight(seat: Seat.dual),
        logbook.flight(seat: Seat.unsignedDual),
      ]);
      await CustomGoalRepository(db).save(
        const CustomGoal(
          title: 'Dual hours',
          measure: 'dual',
          jurisdictionId: easa,
          target: 600,
        ),
      );
      await pump(tester);
      expect(find.textContaining('nsigned'), findsNothing);
      await tester.tap(find.text('CPL(A)'));
      await tester.pumpAndSettle();
      expect(find.textContaining('nsigned'), findsNothing);
      await tester.tap(find.textContaining('4:00').first);
      await settle(tester);
      expect(find.byType(FigureFlightsScreen<FlightDuration>), findsOneWidget);
      expect(find.text('4:00'), findsOneWidget);
      expect(find.textContaining('nsigned'), findsNothing);
      expect(find.text('NOT COUNTED YET'), findsNothing);
    },
  );

  testWidgets('fits a small phone with the largest text', (tester) async {
    await hold(easa, LicenceLevel.ppl);
    await save(logbook.hoursOf(20, logbook.flight));
    await CustomGoalRepository(db).save(
      const CustomGoal(title: 'Hours this year', measure: 'total', target: 99),
    );
    await pump(tester, size: const Size(320, 640), textScale: 2);
    expect(tester.takeException(), isNull);
    await tester.scrollUntilVisible(
      find.text('CPL(A)'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('CPL(A)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('CPL(A)'));
    await tester.pumpAndSettle();
    expect(find.byType(GoalScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
