import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:easa_digital_log/domain/pilot_record/licence.dart';
import 'package:easa_digital_log/data/repositories/licence_repository.dart';
import 'package:drift/native.dart';
import 'package:easa_digital_log/data/database.dart';
import 'package:easa_digital_log/data/repositories/flight_read_repository_drift.dart';
import 'package:easa_digital_log/data/repositories/held_aircraft_qualification_repository.dart';
import 'package:easa_digital_log/data/repositories/held_rating_repository.dart';
import 'package:easa_digital_log/data/repositories/pilot_profile_repository.dart';
import 'package:easa_digital_log/domain/model/aircraft.dart';
import 'package:easa_digital_log/domain/model/calendar_date.dart';
import 'package:easa_digital_log/domain/model/countersignature.dart';
import 'package:easa_digital_log/domain/model/instructor_presence.dart';
import 'package:easa_digital_log/domain/model/flight.dart';
import 'package:easa_digital_log/domain/model/flight_duration.dart';
import 'package:easa_digital_log/domain/model/pilot_capacity.dart';
import 'package:easa_digital_log/domain/model/second_pilot.dart';
import 'package:easa_digital_log/domain/model/special_operations.dart';
import 'package:easa_digital_log/domain/model/utc_instant.dart';
import 'package:easa_digital_log/domain/pilot_record/held_aircraft_qualification.dart';
import 'package:easa_digital_log/domain/pilot_record/held_rating.dart';
import 'package:easa_digital_log/domain/repository/flight_read_repository.dart';
import 'package:easa_digital_log/ui/entry/new_flight_screen.dart';
import 'package:easa_digital_log/ui/entry/widgets/aircraft_section.dart';
import 'package:easa_digital_log/ui/entry/widgets/approach_row.dart';
import 'package:easa_digital_log/ui/entry/widgets/conditions_section.dart';
import 'package:easa_digital_log/ui/entry/widgets/duration_field.dart';
import 'package:easa_digital_log/ui/entry/widgets/entry_segmented_choice.dart';
import 'package:easa_digital_log/ui/entry/widgets/entry_toggle_row.dart';
import 'package:easa_digital_log/ui/entry/widgets/times_section.dart';
import 'package:easa_digital_log/ui/providers/database_provider.dart';
import 'package:easa_digital_log/ui/theme/app_theme.dart';
import 'package:easa_digital_log/ui/entry/widgets/countersignature_block.dart';
import 'package:easa_digital_log/ui/entry/widgets/entry_top_bar.dart';
import 'package:easa_digital_log/ui/widgets/neu_field.dart';
import 'package:easa_digital_log/ui/widgets/date_format.dart';
import 'package:easa_digital_log/data/repositories/aircraft_repository.dart';
import 'package:easa_digital_log/data/repositories/flight_repository_drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/sample_currency_data.dart'
    show sampleAircraft, samplePilotProfile;
import '../../support/sample_fleet.dart';
import '../../support/preferences.dart';

const _picCapacity = PilotCapacity(
  commandAuthority: true,
  soleManipulator: true,
  soleOccupant: true,
  multiPilotOperation: false,
  additionalCrewRequiredByRule: false,
  actingAsInstructor: false,
  actingAsExaminer: false,
  picusClaimed: false,
  picInterventionNotRequired: false,
);

const _duplicateAircraft = Aircraft(
  registration: 'G-DUPE',
  manufacturer: 'Piper',
  model: 'PA-28',
  category: AircraftCategory.aeroplane,
  engineType: EngineType.piston,
  engineCount: 1,
  operatingSurface: OperatingSurface.land,
  requiresMultiCrew: false,
);

FlightRecord _duplicateSourceRecord([UtcInstant? at]) {
  final offBlocks = at ?? UtcInstant.utc(2026, 6, 1, 9);
  return FlightRecord(
    id: 'source-flight',
    aircraft: _duplicateAircraft,
    flight: Flight(
      aircraftRegistration: _duplicateAircraft.registration,
      route: const ['EGKA', 'EGTB'],
      prePlannedNavigation: false,
      offBlocks: offBlocks,
      onBlocks: offBlocks.add(const Duration(hours: 1)),
      capacity: _picCapacity,
      carryingPassengers: false,
      takeoffs: const CircuitCounts(dayFullStop: 1),
      landings: const CircuitCounts(dayFullStop: 1),
      ifrFlightPlanFiled: false,
      actualInstrumentTime: FlightDuration.zero,
      simulatedInstrumentTime: FlightDuration.zero,
      approaches: const [],
      holdingProceduresCount: 0,
      trackingPerformed: false,
      remarks: 'Diverted for weather en route',
    ),
  );
}

/// Smoke coverage for the rebuilt Flight Entry Form (#58/#129,
/// `Flight Entry Form.dc.html`). Not a full interaction suite — just enough
/// to catch a render crash, a missing section, a layout overflow, or a
/// jurisdiction-loading regression before it reaches a device.
void main() {
  Future<AppDatabase> pumpScreen(
    WidgetTester tester, {
    Future<void> Function(AppDatabase db)? seed,
    Widget screen = const NewFlightScreen(),
  }) async {
    // The default 800x600 test surface only builds the `ListView` children
    // inside its viewport (Sliver lazy-list semantics) — a tall surface
    // means every section builds, so `find.text` can see all of them and
    // any layout overflow anywhere on the screen surfaces here rather than
    // only on a device with a shorter, but differently-proportioned, page.
    tester.view.physicalSize = const Size(390, 9000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    // The #58 qualification-gap banner reads real repository providers
    // (`heldRatingsProvider`/`heldAircraftQualificationsProvider`), which
    // need a working `databaseProvider` override — `NewFlightScreen` is a
    // `ConsumerStatefulWidget`, so it needs a `ProviderScope` ancestor
    // regardless of whether an individual test cares about held
    // qualifications. An empty in-memory database is enough for every test
    // that doesn't pass its own qualification-related [overrides]: no held
    // ratings means the banner has nothing to compare against and stays
    // hidden, exactly like before this provider existed.
    // `closeStreamsSynchronously`: see aircraft_list_screen_test.dart.
    final db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    addTearDown(db.close);
    await seedSampleFleet(db);
    if (seed != null) await seed(db);

    // `_pickTime` (new_flight_screen.dart) already forces 24-hour entry on
    // its own `showTimePicker` calls now — Zulu entry only makes sense in
    // 24-hour form — so `setTime` below can drive values like hour 21
    // without a test-side MediaQuery override to match.
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          await preferencesOverride(),
        ],
        child: MaterialApp(theme: AppTheme.light(), home: screen),
      ),
    );
    // Lets the async assets/jurisdictions/*.yaml load (see
    // `_loadJurisdictions`) settle before assertions run.
    await tester.pumpAndSettle();
    return db;
  }

  final secondPilotQuestion = find.widgetWithText(
    NeuMenuField<SecondPilot>,
    'Was a second pilot required?',
  );

  Future<void> answerSecondPilot(WidgetTester tester, String answer) async {
    await tester.tap(secondPilotQuestion);
    await tester.pumpAndSettle();
    await tester.tap(find.text(answer).last);
    await tester.pumpAndSettle();
  }

  testWidgets('renders every section in docs/entry-form.md §1 order', (
    tester,
  ) async {
    await pumpScreen(tester);

    expect(find.text('New flight'), findsOneWidget);
    expect(find.text('Aircraft'), findsOneWidget);
    expect(find.text('Date'), findsOneWidget);
    expect(find.text('Route and time'), findsOneWidget);
    expect(find.text('Crew'), findsOneWidget);
    expect(find.text('Who else was on board?'), findsOneWidget);
    expect(find.text('Take-offs and landings'), findsOneWidget);
    expect(find.text('Conditions'), findsOneWidget);
    expect(find.text('Instrument (FAA)'), findsOneWidget);
    expect(find.text('Remarks'), findsOneWidget);
    expect(find.text('Save flight'), findsOneWidget);

    expect(tester.takeException(), isNull);
  });

  testWidgets('picking a fleet aircraft resolves its type and chips', (
    tester,
  ) async {
    await pumpScreen(tester);

    await tester.enterText(find.byType(TextField).first, 'G-ARRW');
    await tester.pump();

    expect(
      find.textContaining(RegExp('Piper PA-28-161 Warrior.*SEP land.*SP')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  group('#58/#105 qualification-gap warning', () {
    // N456BD (sample_fleet.dart) is the one stored aircraft with a
    // `requiredQualifications` entry: FAA high-performance, under
    // 'us.faa.part61'.
    Future<void> seedFaaClassRating(AppDatabase db) async {
      await LicenceRepository(
        db,
      ).save(const Licence(jurisdictionId: 'us.faa.part61'));
      await HeldRatingRepository(db).upsert(
        const HeldRating(
          kind: HeldRatingKind.classRating,
          designator: 'SEP land',
          jurisdictionId: 'us.faa.part61',
          issueDate: CalendarDate(2020, 1, 1),
        ),
      );
    }

    testWidgets(
      'warns when the picked aircraft needs a qualification held under no '
      'licence',
      (tester) async {
        await pumpScreen(tester, seed: seedFaaClassRating);

        await tester.enterText(find.byType(TextField).first, 'N456BD');
        // The banner reads `FutureProvider`s backed by a real (in-memory)
        // database query — a single `pump()` isn't enough for that Future
        // to resolve and trigger the rebuild.
        await tester.pumpAndSettle();

        expect(
          find.textContaining(
            'needs a qualification you have no current record',
          ),
          findsOneWidget,
        );
        expect(
          find.textContaining('FAA Part 61: High performance'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('stays silent once the missing qualification is granted', (
      tester,
    ) async {
      await pumpScreen(
        tester,
        seed: (db) async {
          await seedFaaClassRating(db);
          await HeldAircraftQualificationRepository(db).upsert(
            const HeldAircraftQualification(
              qualification: AircraftQualification.faaHighPerformance,
              jurisdictionId: 'us.faa.part61',
              dateGranted: CalendarDate(2021, 6, 1),
            ),
          );
        },
      );

      await tester.enterText(find.byType(TextField).first, 'N456BD');
      await tester.pumpAndSettle();

      expect(
        find.textContaining('needs a qualification you have no current record'),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'stays silent with no held licence to compare against — never a '
      'false positive from absent data',
      (tester) async {
        await pumpScreen(tester);

        await tester.enterText(find.byType(TextField).first, 'N456BD');
        await tester.pumpAndSettle();

        expect(
          find.textContaining(
            'needs a qualification you have no current record',
          ),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'stays silent for an aircraft with no configured qualifications',
      (tester) async {
        await pumpScreen(tester, seed: seedFaaClassRating);

        await tester.enterText(find.byType(TextField).first, 'G-ARRW');
        await tester.pumpAndSettle();

        expect(
          find.textContaining(
            'needs a qualification you have no current record',
          ),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('#58 background autosave', () {
    Future<void> fillEnoughToBuildAFlight(WidgetTester tester) async {
      await tester.enterText(find.byType(TextField).first, 'G-ARRW');
      await tester.tap(find.text('--:--').first);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Switch to text input mode'));
      await tester.pumpAndSettle();
      var fields = find.descendant(
        of: find.byType(Dialog),
        matching: find.byType(TextField),
      );
      await tester.enterText(fields.at(0), '09');
      await tester.enterText(fields.at(1), '15');
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('--:--').first);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Switch to text input mode'));
      await tester.pumpAndSettle();
      fields = find.descendant(
        of: find.byType(Dialog),
        matching: find.byType(TextField),
      );
      await tester.enterText(fields.at(0), '11');
      await tester.enterText(fields.at(1), '30');
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Just me'));
      await tester.pumpAndSettle();
    }

    // `watchDrafts()` is a reactive drift stream — its first emission is
    // scheduled via a real `Timer`, which a widget test's fake clock never
    // advances on its own. `tester.runAsync` briefly steps outside that
    // fake clock so a real, one-off read like this actually resolves,
    // instead of hanging until the test framework's own global timeout.
    Future<List<FlightRecord>> currentDrafts(
      WidgetTester tester,
      AppDatabase db,
    ) async {
      return (await tester.runAsync(
        () => DriftFlightReadRepository(db).watchDrafts().first,
      ))!;
    }

    testWidgets('saves a typed night time and warns when it is longer than '
        'the flight', (tester) async {
      final db = await pumpScreen(tester);
      await fillEnoughToBuildAFlight(tester);

      Finder night(int box) => find
          .descendant(
            of: find.widgetWithText(DurationField, 'Night time'),
            matching: find.byType(TextField),
          )
          .at(box);
      const warning = 'Night time is longer than the flight';

      await tester.enterText(night(0), '20');
      await tester.pumpAndSettle();
      expect(find.textContaining(warning), findsOneWidget);

      await tester.enterText(night(0), '0');
      await tester.enterText(night(1), '25');
      await tester.pumpAndSettle();
      expect(find.textContaining(warning), findsNothing);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pumpAndSettle();

      final flight = (await currentDrafts(tester, db)).single.flight;
      expect(flight.recordedNight, const FlightDuration(25));
    });

    testWidgets('saves the purpose, result, rating, touch-and-goes, IFR time '
        'and planned route of a skill test', (tester) async {
      final db = await pumpScreen(tester);
      await fillEnoughToBuildAFlight(tester);

      await tester.tap(find.text('With an instructor'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(NeuMenuField<String>, 'Purpose of flight'),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Skill test').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pass'));
      await tester.enterText(
        find.descendant(
          of: find.widgetWithText(NeuTextField, 'Rating tested'),
          matching: find.byType(TextField),
        ),
        'SEP(land)',
      );
      for (var i = 0; i < 2; i++) {
        await tester.tap(find.byTooltip('Increase day landings'));
        await tester.pumpAndSettle();
      }
      // Never more touch-and-goes than landings.
      for (var i = 0; i < 3; i++) {
        await tester.tap(find.byTooltip('Increase day touch-and-goes'));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.byTooltip('Decrease day landings'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find
            .descendant(
              of: find.widgetWithText(DurationField, 'IFR time'),
              matching: find.byType(TextField),
            )
            .at(1),
        '40',
      );
      await tester.tap(
        find.descendant(
          of: find.widgetWithText(
            EntryToggleRow,
            'Navigated a pre-planned route',
          ),
          matching: find.byType(Switch),
        ),
      );
      await tester.pumpAndSettle();

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pumpAndSettle();

      final flight = (await currentDrafts(tester, db)).single.flight;
      expect(flight.alternativeComplianceEvents, {
        AlternativeComplianceEvent.easaSkillTest,
      });
      expect(flight.assessmentResult, AssessmentResult.passed);
      expect(flight.assessedRating, 'SEP(land)');
      expect(flight.landings, const CircuitCounts(dayTouchAndGo: 1));
      expect(flight.ifrTime, const FlightDuration(40));
      expect(flight.prePlannedNavigation, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('asks whether a flight review was endorsed, and does not carry '
        'the answer to a test', (tester) async {
      final db = await pumpScreen(tester);
      await fillEnoughToBuildAFlight(tester);
      await tester.tap(find.text('With an instructor'));
      await tester.pumpAndSettle();

      Future<void> choose(String purpose) async {
        final field = find.widgetWithText(
          NeuMenuField<String>,
          'Purpose of flight',
        );
        await tester.ensureVisible(field);
        await tester.tap(field);
        await tester.pumpAndSettle();
        await tester.tap(find.text(purpose).last);
        await tester.pumpAndSettle();
      }

      Future<Flight> saved() async {
        for (final state in [
          AppLifecycleState.inactive,
          AppLifecycleState.hidden,
          AppLifecycleState.paused,
          AppLifecycleState.hidden,
          AppLifecycleState.inactive,
          AppLifecycleState.resumed,
        ]) {
          tester.binding.handleAppLifecycleStateChanged(state);
          await tester.pumpAndSettle();
        }
        return (await currentDrafts(tester, db)).single.flight;
      }

      await choose('FAA flight review (§61.56)');
      final question = find.widgetWithText(
        EntrySegmentedChoice<AssessmentResult>,
        'Did the instructor endorse your logbook for it?',
      );
      await tester.ensureVisible(question);
      await tester.tap(
        find.descendant(of: question, matching: find.text('Yes')),
      );
      await tester.pumpAndSettle();
      final review = await saved();
      expect(review.assessmentResult, AssessmentResult.passed);
      expect(review.alternativeComplianceEvents, {
        AlternativeComplianceEvent.faaFlightReview,
      });

      await choose('FAA IPC (§61.57(d))');
      expect(find.text('Did you pass the check?'), findsOneWidget);
      expect((await saved()).assessmentResult, isNull);
      expect(tester.takeException(), isNull);
    });

    testWidgets('saves a combined check as both checks', (tester) async {
      final db = await pumpScreen(tester);
      await fillEnoughToBuildAFlight(tester);
      await tester.tap(find.text('With an instructor'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(NeuMenuField<String>, 'Purpose of flight'),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Rating and instrument check together').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pass'));
      await tester.pumpAndSettle();

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pumpAndSettle();

      final flight = (await currentDrafts(tester, db)).single.flight;
      expect(flight.alternativeComplianceEvents, {
        AlternativeComplianceEvent.easaClassRatingProficiencyCheck,
        AlternativeComplianceEvent.easaInstrumentProficiencyCheck,
      });
      expect(tester.takeException(), isNull);
    });

    testWidgets('asks which night landings were in the FAA window, and saves '
        'the answer', (tester) async {
      final db = await pumpScreen(
        tester,
        seed: (db) => PilotProfileRepository(db).save(samplePilotProfile),
      );
      await fillEnoughToBuildAFlight(tester);
      expect(find.textContaining('1 hour after sunset'), findsNothing);
      for (var i = 0; i < 3; i++) {
        await tester.tap(find.byTooltip('Increase night landings'));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.byTooltip('Increase night touch-and-goes'));
      await tester.pumpAndSettle();
      expect(find.textContaining('1 hour after sunset'), findsOneWidget);
      await tester.tap(find.text('All'));
      await tester.pumpAndSettle();

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pumpAndSettle();

      final flight = (await currentDrafts(tester, db)).single.flight;
      expect(flight.landingTypesRecorded, isTrue);
      // The touch-and-go is not one of them.
      expect(flight.nightCurrencyLandings, 2);
      expect(tester.takeException(), isNull);
    });

    testWidgets('asks how long the cruise was in a twin only, and saves the '
        'answer', (tester) async {
      final db = await pumpScreen(
        tester,
        seed: (db) async {
          await LicenceRepository(
            db,
          ).save(const Licence(jurisdictionId: 'eu.easa.part-fcl'));
          await AircraftRepository(db).upsert(
            sampleAircraft.copyWith(registration: 'G-TWIN', engineCount: 2),
          );
        },
      );
      await fillEnoughToBuildAFlight(tester);
      expect(find.textContaining('cruise 15 minutes'), findsNothing);

      await tester.enterText(find.byType(TextField).first, 'G-TWIN');
      await tester.pumpAndSettle();
      expect(find.textContaining('cruise 15 minutes'), findsOneWidget);
      await tester.tap(find.text('Yes'));
      await tester.pumpAndSettle();

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pumpAndSettle();
      final flight = (await currentDrafts(tester, db)).single.flight;
      expect(flight.routeSectors, 1);
      expect(tester.takeException(), isNull);
    });

    group('tows, mountain landings and water landings', () {
      const easa = 'eu.easa.part-fcl';
      const faa = 'us.faa.part61';

      Future<void> Function(AppDatabase) holding(
        List<(HeldRatingKind, String, String)> ratings,
      ) => (db) async {
        for (final authority in [easa, faa]) {
          await LicenceRepository(db).save(Licence(jurisdictionId: authority));
        }
        for (final (kind, designator, authority) in ratings) {
          await HeldRatingRepository(db).upsert(
            HeldRating(
              kind: kind,
              designator: designator,
              jurisdictionId: authority,
              issueDate: const CalendarDate(2024, 1, 1),
            ),
          );
        }
        await AircraftRepository(db).upsert(
          sampleAircraft.copyWith(
            registration: 'G-BOTH',
            operatingSurface: OperatingSurface.amphibian,
          ),
        );
      };

      Future<Flight> saved(WidgetTester tester, AppDatabase db) async {
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        return (await currentDrafts(tester, db)).single.flight;
      }

      Future<void> press(WidgetTester tester, String tooltip) async {
        await tester.tap(find.byTooltip(tooltip));
        await tester.pumpAndSettle();
      }

      testWidgets('are not asked of a pilot with class ratings in a landplane, '
          'and nothing is saved for them', (tester) async {
        final db = await pumpScreen(
          tester,
          seed: holding([
            (HeldRatingKind.classRating, 'SEP(land)', easa),
            (HeldRatingKind.classRating, 'ASEL', faa),
          ]),
        );
        await fillEnoughToBuildAFlight(tester);
        for (final text in [
          'Glider tows',
          'Simulated tows',
          'Banner tows',
          'Mountain landings',
          'Where did you take off and land?',
          'How was the glider launched?',
        ]) {
          expect(find.text(text), findsNothing, reason: text);
        }
        expect((await saved(tester, db)).special, const SpecialOperations());
      });

      testWidgets('an EASA towing and a mountain rating each add their own '
          'counter', (tester) async {
        final db = await pumpScreen(
          tester,
          seed: holding([
            (HeldRatingKind.towingRating, 'Sailplane', easa),
            (HeldRatingKind.mountainRating, 'Skis', easa),
          ]),
        );
        await fillEnoughToBuildAFlight(tester);
        expect(find.text('Banner tows'), findsNothing);
        expect(find.text('Simulated tows'), findsNothing);
        await press(tester, 'Increase glider tows');
        await press(tester, 'Increase glider tows');
        expect(find.textContaining('qualified tow pilot'), findsNothing);
        // One of the landings, so there has to be one first.
        await press(tester, 'Increase mountain landings');
        await press(tester, 'Increase day landings');
        await press(tester, 'Increase mountain landings');
        expect(
          (await saved(tester, db)).special,
          const SpecialOperations(sailplaneTows: 2, mountainLandings: 1),
        );
      });

      testWidgets('an FAA towing endorsement asks who was aboard once there '
          'are tows', (tester) async {
        final db = await pumpScreen(
          tester,
          seed: holding([(HeldRatingKind.towingRating, 'Glider', faa)]),
        );
        await fillEnoughToBuildAFlight(tester);
        const question = 'Was a qualified tow pilot aboard with you?';
        expect(find.text(question), findsNothing);
        await press(tester, 'Increase simulated tows');
        expect(find.text(question), findsOneWidget);
        expect(
          (await saved(tester, db)).special,
          const SpecialOperations(simulatedTows: 1),
        );
      });

      for (final (answer, landings) in [(null, null), ('Water', 1)]) {
        testWidgets('an amphibian asks which surface, and saves '
            '${answer ?? 'nothing when unanswered'}', (tester) async {
          final db = await pumpScreen(tester, seed: holding(const []));
          await fillEnoughToBuildAFlight(tester);
          await tester.enterText(find.byType(TextField).first, 'G-BOTH');
          await press(tester, 'Increase day take-offs');
          await press(tester, 'Increase day landings');
          expect(find.text('Where did you take off and land?'), findsOneWidget);
          if (answer != null) {
            await tester.tap(find.text(answer));
            await tester.pumpAndSettle();
          }
          final special = (await saved(tester, db)).special;
          expect(special.waterTakeoffs, landings);
          expect(special.waterLandings, landings);
        });
      }

      testWidgets('an entry that has tows keeps and shows them once the rating '
          'is gone', (tester) async {
        final source = _duplicateSourceRecord();
        await pumpScreen(
          tester,
          screen: NewFlightScreen.edit(
            isDraft: true,
            record: FlightRecord(
              id: source.id,
              aircraft: source.aircraft,
              flight: source.flight.copyWith(
                special: const SpecialOperations(sailplaneTows: 3),
              ),
            ),
          ),
        );
        expect(find.text('Glider tows'), findsOneWidget);
        expect(find.byTooltip('Decrease glider tows'), findsOneWidget);
        expect(find.text('Mountain landings'), findsNothing);
        expect(tester.takeException(), isNull);
      });
    });

    group('flown alone', () {
      Future<void> Function(AppDatabase) licences(List<Licence> licences) =>
          (db) async {
            for (final licence in licences) {
              await LicenceRepository(db).save(licence);
            }
          };
      const easaTraining = Licence(
        jurisdictionId: 'eu.easa.part-fcl',
        held: false,
        level: LicenceLevel.ppl,
      );
      const faaTraining = Licence(
        jurisdictionId: 'us.faa.part61',
        held: false,
        level: LicenceLevel.ppl,
      );
      const endorsement = 'Did you hold a solo endorsement (§61.87)?';

      Future<PilotCapacity> savedCapacity(
        WidgetTester tester,
        AppDatabase db,
      ) async {
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        return (await currentDrafts(tester, db)).single.flight.capacity;
      }

      testWidgets('a student is taken to fly as one, and is asked for the solo '
          'endorsement', (tester) async {
        final db = await pumpScreen(tester, seed: licences([faaTraining]));
        await fillEnoughToBuildAFlight(tester);
        expect(find.text('Flying as a student'), findsOneWidget);
        final question = find.ancestor(
          of: find.text(endorsement),
          matching: find.byType(EntrySegmentedChoice<bool>),
        );
        await tester.tap(
          find.descendant(of: question, matching: find.text('Yes')),
        );
        await tester.enterText(
          find.descendant(
            of: find.widgetWithText(NeuField, 'Endorsing instructor'),
            matching: find.byType(TextField),
          ),
          'J. Reilly',
        );
        await tester.pumpAndSettle();
        final capacity = await savedCapacity(tester, db);
        expect(capacity.studentPilot, isTrue);
        expect(capacity.soloEndorsementHeld, isTrue);
        expect(capacity.endorsingInstructorName, 'J. Reilly');
      });

      testWidgets('an unanswered endorsement is saved as unanswered, not as a '
          'no', (tester) async {
        final db = await pumpScreen(tester, seed: licences([faaTraining]));
        await fillEnoughToBuildAFlight(tester);
        final capacity = await savedCapacity(tester, db);
        expect(capacity.studentPilot, isTrue);
        expect(capacity.soloEndorsementHeld, isNull);
      });

      testWidgets('an EASA student is not asked about the FAA endorsement', (
        tester,
      ) async {
        final db = await pumpScreen(tester, seed: licences([easaTraining]));
        await fillEnoughToBuildAFlight(tester);
        expect(find.text('Flying as a student'), findsOneWidget);
        expect(find.text(endorsement), findsNothing);
        expect((await savedCapacity(tester, db)).studentPilot, isTrue);
      });

      testWidgets('a pilot who holds the licence is not asked at all, and '
          'nothing is saved about it', (tester) async {
        final db = await pumpScreen(
          tester,
          seed: licences([
            easaTraining.copyWith(held: true),
            faaTraining.copyWith(held: true),
          ]),
        );
        await fillEnoughToBuildAFlight(tester);
        expect(find.text('Flying as a student'), findsNothing);
        expect(find.text(endorsement), findsNothing);
        final capacity = await savedCapacity(tester, db);
        expect(capacity.studentPilot, isNull);
        expect(capacity.soloEndorsementHeld, isNull);
      });
    });

    testWidgets('an examiner in the cabin is saved as one, with the candidate '
        'flying', (tester) async {
      final db = await pumpScreen(tester);
      await fillEnoughToBuildAFlight(tester);

      await tester.tap(find.text('I was instructing or examining'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Examining'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('No').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Candidate').first);
      await tester.pumpAndSettle();

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pumpAndSettle();

      final flight = (await currentDrafts(tester, db)).single.flight;
      expect(flight.capacity.actingAsExaminer, isTrue);
      expect(flight.capacity.actingAsInstructor, isFalse);
      expect(flight.capacity.examinerInPilotSeat, isFalse);
      expect(flight.capacity.commandAuthority, isFalse);
      expect(flight.capacity.soleManipulator, isFalse);
      expect(flight.ifrTime, isNull);
      expect(flight.recordedNight, isNull);
      expect(tester.takeException(), isNull);
    });

    testWidgets("asks whether a pilot an instructor only watched was a "
        'student, and drops the signature when not', (tester) async {
      final db = await pumpScreen(tester);
      await fillEnoughToBuildAFlight(tester);

      await tester.tap(find.text('With an instructor'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('In command, instructor observing'));
      await tester.pumpAndSettle();
      expect(find.byType(CountersignatureBlock), findsOneWidget);
      await tester.tap(find.text('No').first);
      await tester.pumpAndSettle();
      expect(find.byType(CountersignatureBlock), findsNothing);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pumpAndSettle();

      final flight = (await currentDrafts(tester, db)).single.flight;
      expect(flight.capacity.studentPilot, isFalse);
      expect(flight.capacity.countersignature, isNull);
    });

    testWidgets(
      'autosaves a new entry as a draft once there is enough to build a '
      'flight, and reuses the same draft on a second backgrounding rather '
      'than duplicating it',
      (tester) async {
        final db = await pumpScreen(tester);
        await fillEnoughToBuildAFlight(tester);

        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        await tester.pumpAndSettle();

        final drafts = await currentDrafts(tester, db);
        expect(drafts, hasLength(1));
        expect(drafts.single.aircraft.registration, 'G-ARRW');

        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        await tester.pumpAndSettle();

        final draftsAfterSecondBackground = await currentDrafts(tester, db);
        expect(draftsAfterSecondBackground, hasLength(1));
        expect(draftsAfterSecondBackground.single.id, drafts.single.id);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'does not autosave before there is enough to build a valid flight',
      (tester) async {
        final db = await pumpScreen(tester);

        await tester.enterText(find.byType(TextField).first, 'G-ARRW');
        await tester.pumpAndSettle();

        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        await tester.pumpAndSettle();

        expect(await currentDrafts(tester, db), isEmpty);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'an explicit "Don\'t save" deletes the autosaved draft rather than '
      'leaving it behind',
      (tester) async {
        final db = await pumpScreen(tester);
        await fillEnoughToBuildAFlight(tester);

        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        await tester.pumpAndSettle();
        expect(await currentDrafts(tester, db), hasLength(1));

        // Simulates the pilot bringing the app back to the foreground
        // before hitting back — `handlePopRoute` is the system back-button
        // handler, which Flutter doesn't dispatch while still `paused`.
        // `AppLifecycleListener` enforces the real transition graph: paused
        // can only go back to resumed via hidden, then inactive.
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pumpAndSettle();

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('Leave without finishing?'), findsOneWidget);
        await tester.tap(find.text("Don't save"));
        await tester.pumpAndSettle();

        expect(await currentDrafts(tester, db), isEmpty);
        expect(tester.takeException(), isNull);
      },
    );
  });

  testWidgets(
    'each of the four crew paths expands without throwing or overflowing, '
    'and the FAA-only IR currency group always shows (licences stubbed on)',
    (tester) async {
      await pumpScreen(tester);

      for (final label in [
        'Just me',
        'With an instructor',
        'With another pilot',
        'With passengers',
        'I was instructing or examining',
      ]) {
        await tester.tap(find.text(label));
        await tester.pump();
        expect(tester.takeException(), isNull, reason: 'selecting "$label"');
      }

      expect(find.text('Instrument (FAA)'), findsOneWidget);
    },
  );

  testWidgets(
    'picking a multi-pilot aircraft and completing the instructor path '
    '(purpose, countersignature) does not throw or overflow',
    (tester) async {
      await pumpScreen(tester);

      await tester.enterText(find.byType(TextField).first, 'G-VMPS');
      await tester.tap(find.byTooltip('Change aircraft'));
      await tester.pump();
      expect(find.textContaining(' · MP'), findsOneWidget);

      await tester.tap(find.text('With an instructor'));
      await tester.pump();
      await tester.tap(
        find.widgetWithText(NeuMenuField<String>, 'Purpose of flight'),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Skill test').last);
      await tester.pumpAndSettle();
      expect(
        find.text('Examiner licence or certificate number'),
        findsOneWidget,
      );

      expect(find.textContaining('do not count until signed'), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: find.byType(CountersignatureBlock),
          matching: find.byType(Switch),
        ),
      );
      await tester.pump();
      expect(find.textContaining('do not count until signed'), findsNothing);
      expect(
        find.textContaining(RegExp(r'^This is your own note, made .*Z\.')),
        findsOneWidget,
      );

      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'the "with another pilot" PICUS path (second pilot required, PICUS claim, '
    'split manipulation time) does not throw or overflow',
    (tester) async {
      await pumpScreen(tester);

      await tester.tap(find.text('With another pilot'));
      await tester.pump();
      await tester.tap(find.text('Other pilot').first);
      await tester.pump();

      expect(find.text('Claim PICUS'), findsNothing);
      await answerSecondPilot(tester, 'Yes, by the operator or the rules');

      // EntryToggleRow's tap target is the Switch, not the label — tapping
      // the label text alone (as with a ChoiceChip) is a no-op here.
      await tester.tap(
        find.descendant(
          of: find.widgetWithText(Row, 'Claim PICUS'),
          matching: find.byType(Switch),
        ),
      );
      await tester.pump();
      expect(
        find.textContaining('PIC intervention was not required'),
        findsOneWidget,
      );

      await tester.tap(find.text('Both — split'));
      await tester.pump();
      expect(find.text('My manipulation time'), findsOneWidget);

      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('the aircraft answers whether a second pilot was required, until '
      'the pilot does', (tester) async {
    await pumpScreen(
      tester,
      seed: (db) => AircraftRepository(db).upsert(
        _duplicateAircraft.copyWith(
          registration: 'G-PAIR',
          usuallyTwoPilots: true,
        ),
      ),
    );
    await tester.tap(find.text('With another pilot'));
    await tester.pump();
    SecondPilot? answer() =>
        tester.widget<NeuMenuField<SecondPilot>>(secondPilotQuestion).value;
    Future<void> type(String registration) async {
      await tester.enterText(find.byType(TextField).first, registration);
      await tester.pumpAndSettle();
    }

    expect(answer(), isNull);
    await type('G-VMPS'); // certificated for two
    expect(answer(), SecondPilot.byAircraft);
    await type('G-PAIR'); // the tick on the aircraft
    expect(answer(), SecondPilot.byRules);
    await type('G-ABCD');
    expect(answer(), isNull);

    await type('G-VMPS');
    await answerSecondPilot(tester, 'No');
    expect(answer(), SecondPilot.notRequired);
    await tester.tap(find.text('Other pilot').first);
    await tester.tap(find.text('Other'));
    await tester.pump();
    expect(find.textContaining('EASA records no time'), findsOneWidget);
    await type('G-PAIR');
    expect(answer(), SecondPilot.notRequired);
  });

  testWidgets('adding and removing an IR approach row does not throw', (
    tester,
  ) async {
    await pumpScreen(tester);

    await tester.tap(find.text('+ Add approach'));
    await tester.pump();
    expect(find.text('Times flown'), findsOneWidget);

    await tester.tap(find.text('Remove approach'));
    await tester.pump();
    expect(find.text('Times flown'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a full ICAO code and runway designator are not clipped in an '
      'approach row (regression: the default InputDecorationTheme padding '
      'alone was wider than the box)', (tester) async {
    await pumpScreen(tester);

    await tester.tap(find.text('+ Add approach'));
    await tester.pump();

    final approachFields = find.descendant(
      of: find.byType(ApproachRow),
      matching: find.byType(TextField),
    );
    expect(approachFields, findsNWidgets(2));

    await tester.enterText(approachFields.first, 'EGKA');
    await tester.enterText(approachFields.last, '36L');
    await tester.pump();

    expect(
      tester.widget<TextField>(approachFields.first).controller!.text,
      'EGKA',
    );
    expect(
      tester.widget<TextField>(approachFields.last).controller!.text,
      '36L',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'the derivation strip stays a placeholder until block times are set, '
    'even once aircraft and crew are',
    (tester) async {
      await pumpScreen(tester);

      await tester.enterText(find.byType(TextField).first, 'G-ARRW');
      await tester.pump();
      await tester.tap(find.text('Just me'));
      await tester.pump();

      // Off/on blocks default to unset ("--:--"), so `buildDraftFlight`
      // (flight_draft_mapper.dart) has nothing to project yet — the footer
      // must keep showing its placeholder, not a half-built breakdown.
      expect(
        find.textContaining('to see what each licence logs'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('the scroll body starts right under the top bar, not offset by a '
      'second status-bar inset (regression: ListView auto-padding stacked '
      'on top of EntryTopBar\'s own SafeArea)', (tester) async {
    tester.view.padding = const FakeViewPadding(top: 30);
    addTearDown(tester.view.resetPadding);
    await pumpScreen(tester);

    final topBarBottom = tester.getBottomLeft(find.byType(EntryTopBar)).dy;
    final aircraftLabelTop = tester.getTopLeft(find.text('Aircraft')).dy;

    // The first card's own margin and padding are the only gap that should
    // separate the two — not another ~30px status-bar inset on top of them.
    expect(aircraftLabelTop - topBarBottom, lessThan(40));
  });

  Future<void> setTime(WidgetTester tester, String hour, String minute) async {
    await tester.tap(find.text('--:--').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Switch to text input mode'));
    await tester.pumpAndSettle();
    final fields = find.descendant(
      of: find.byType(Dialog),
      matching: find.byType(TextField),
    );
    await tester.enterText(fields.at(0), hour);
    await tester.enterText(fields.at(1), minute);
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'the derivation strip produces a real EASA/FAA breakdown from crew and '
    'block times alone (regression: previously required a resolved '
    'aircraft even for the "Just me" path, which never reads one)',
    (tester) async {
      await pumpScreen(tester);

      // No registration entered — deliberately left unresolved.
      await setTime(tester, '09', '15'); // off blocks
      await setTime(tester, '11', '30'); // on blocks
      await tester.tap(find.text('Just me'));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('to see what each licence logs'),
        findsNothing,
      );
      expect(find.textContaining('EASA:'), findsOneWidget);
      expect(find.textContaining('FAA:'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('toggling "IFR flight plan filed" changes the derivation strip '
      '(regression: easa_instrument_time.dart\'s \'ifr\' quantity was '
      'computed correctly but never included in the footer\'s label maps, '
      'so the toggle appeared to do nothing)', (tester) async {
    await pumpScreen(tester);

    await setTime(tester, '09', '15'); // off blocks
    await setTime(tester, '11', '30'); // on blocks
    await tester.tap(find.text('Just me'));
    await tester.pumpAndSettle();

    // Expand the breakdown so the new "IFR" row, if any, is visible.
    await tester.tap(find.textContaining('Show working'));
    await tester.pumpAndSettle();
    expect(find.text('IFR'), findsNothing);

    await tester.tap(
      find.descendant(
        of: find.widgetWithText(Row, 'IFR flight plan filed'),
        matching: find.byType(Switch),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('IFR'), findsOneWidget);
    expect(find.text('2:15'), findsWidgets); // block time, credited in full
    expect(tester.takeException(), isNull);
  });

  testWidgets('the "BLOCK" shortcut fills a Conditions duration field with the '
      'current block time in one tap', (tester) async {
    await pumpScreen(tester);

    await setTime(tester, '09', '15'); // off blocks
    await setTime(tester, '11', '30'); // on blocks -> 2:15 block

    // "Night time" is the first duration field with the shortcut; find
    // its TextFields directly rather than by type name, since
    // ConditionsSection doesn't export one field's fields separately.
    final nightHours = find.byWidgetPredicate(
      (w) => w is TextField && w.decoration?.hintText == '0',
    );
    final nightMinutes = find.byWidgetPredicate(
      (w) => w is TextField && w.decoration?.hintText == '00',
    );
    expect(tester.widget<TextField>(nightHours.first).controller!.text, '');

    final blockShortcut = find.descendant(
      of: find.byType(ConditionsSection),
      matching: find.text('BLOCK'),
    );
    await tester.tap(blockShortcut.first);
    await tester.pump();

    expect(tester.widget<TextField>(nightHours.first).controller!.text, '2');
    expect(tester.widget<TextField>(nightMinutes.first).controller!.text, '15');
    expect(tester.takeException(), isNull);
  });

  testWidgets('the "BLOCK" shortcut is hidden until block time is known', (
    tester,
  ) async {
    await pumpScreen(tester);

    // Off/on blocks are left unset — no block time to fill from yet.
    // (The "Block" field itself is always there.)
    expect(
      find.descendant(
        of: find.byType(ConditionsSection),
        matching: find.text('BLOCK'),
      ),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'the aircraft picker search narrows the fleet list by registration or '
    'type, and picking a match still resolves it',
    (tester) async {
      await pumpScreen(tester);

      await tester.tap(find.byTooltip('Change aircraft'));
      await tester.pump();
      expect(find.text('G-ARRW'), findsOneWidget);
      expect(find.text('G-HELI'), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextField, 'Search registration or type'),
        'cessna',
      );
      await tester.pump();
      expect(find.text('G-ABCD'), findsOneWidget);
      expect(find.text('G-ARRW'), findsNothing);
      expect(find.text('G-HELI'), findsNothing);

      await tester.tap(find.text('G-ABCD'));
      await tester.pump();
      expect(find.textContaining('Cessna 152'), findsOneWidget);

      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('the block time is worked out across midnight, and cannot be '
      'typed over: a figure typed there was never saved', (tester) async {
    await pumpScreen(tester);

    await setTime(tester, '21', '56'); // off blocks
    await setTime(tester, '13', '15'); // on blocks — crosses midnight

    final times = find.byType(TimesSection);
    expect(
      find.descendant(of: times, matching: find.text('15:19')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: times, matching: find.byType(TextField)),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('the aircraft list says how many it does not show', (
    tester,
  ) async {
    final search = TextEditingController();
    addTearDown(search.dispose);
    final fleet = [
      for (var i = 0; i < 23; i++)
        sampleFleet.first.copyWith(
          registration: 'G-AB${String.fromCharCode(65 + i)}X',
        ),
    ];
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: ListenableBuilder(
              listenable: search,
              builder: (_, _) => AircraftSection(
                controller: search,
                dateField: const SizedBox(),
                fleet: fleet,
                onAddAircraft: () {},
                resolved: null,
                fleetOpen: true,
                onToggleFleet: () {},
                onFocusRegistration: () {},
                onPickAircraft: (_) {},
                searchController: search,
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.text('G-ABTX'), findsOneWidget);
    expect(find.text('G-ABUX'), findsNothing);
    expect(find.textContaining('3 more aircraft'), findsOneWidget);

    search.text = 'ABU';
    await tester.pump();
    expect(find.text('G-ABUX'), findsOneWidget);
    expect(find.textContaining('more aircraft'), findsNothing);
  });

  testWidgets(
    'the aircraft picker search reports no matches rather than an empty '
    'silent list',
    (tester) async {
      await pumpScreen(tester);

      await tester.tap(find.byTooltip('Change aircraft'));
      await tester.pump();
      await tester.enterText(
        find.widgetWithText(TextField, 'Search registration or type'),
        'zzz-no-such-aircraft',
      );
      await tester.pump();

      expect(find.textContaining('No aircraft match'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'typing a full 4-character ICAO code in a route leg advances focus to '
    'the next leg',
    (tester) async {
      await pumpScreen(tester);

      // The route row holds exactly two ICAO fields to start with
      // (departure, destination).
      final icaoFields = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == 'ICAO',
      );
      expect(icaoFields, findsNWidgets(2));

      await tester.tap(icaoFields.first);
      await tester.pump();
      await tester.enterText(icaoFields.first, 'EGKA');
      await tester.pump();

      final secondField = tester.widget<TextField>(icaoFields.last);
      expect(secondField.focusNode!.hasFocus, isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('+ Leg adds a stop after the last one, and Remove takes the '
      'chosen stop away', (tester) async {
    await pumpScreen(tester);
    final stops = find.byWidgetPredicate(
      (w) => w is TextField && w.decoration?.hintText == 'ICAO',
    );
    List<String> route() => [
      for (final field in tester.widgetList<TextField>(stops))
        field.controller!.text,
    ];
    // Two stops are the least a flight can have.
    expect(find.text('Remove'), findsNothing);
    await tester.enterText(stops.at(0), 'EGKA');
    await tester.enterText(stops.at(1), 'EGTB');

    await tester.tap(find.text('+ Leg'));
    await tester.pumpAndSettle();
    await tester.enterText(stops.at(2), 'EGHH');
    await tester.pumpAndSettle();
    expect(route(), ['EGKA', 'EGTB', 'EGHH']);

    await tester.tap(find.text('Remove').at(1));
    await tester.pumpAndSettle();
    expect(route(), ['EGKA', 'EGHH']);
    expect(find.text('Remove'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('off/on blocks are entered and displayed as Zulu, not local', (
    tester,
  ) async {
    await pumpScreen(tester);

    expect(find.text('ALL TIMES ZULU'), findsOneWidget);

    await setTime(tester, '21', '56');
    expect(find.text('21:56Z'), findsOneWidget);
    // No separate "local echo" is shown — that computation was
    // deliberately deferred rather than half-wired (see
    // times_section.dart's dartdoc).
    expect(find.text('21:56'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the expanded derivation strip shows the working under each '
      'licence', (tester) async {
    await pumpScreen(tester);

    await setTime(tester, '09', '15');
    await setTime(tester, '11', '30');
    await tester.tap(find.text('Just me'));
    await tester.pumpAndSettle();

    // Collapsed: the inline summary is present.
    expect(find.textContaining(RegExp('EASA:.*PIC 2:15')), findsOneWidget);
    expect(find.text('PIC'), findsNothing);

    await tester.tap(find.textContaining('Show working'));
    await tester.pumpAndSettle();

    // Expanded: every figure sits under its own licence's line, with the
    // rule behind it.
    final easa = tester.getTopLeft(find.textContaining('EASA:')).dy;
    final faa = tester.getTopLeft(find.textContaining('FAA:')).dy;
    final pic = tester.getTopLeft(find.text('PIC').first).dy;
    expect(easa, lessThan(pic));
    expect(pic, lessThan(faa));
    expect(find.textContaining('Hide working'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('#65 duplicate', () {
    Future<AppDatabase> pumpDuplicate(
      WidgetTester tester, {
      bool reverseRouteOnDuplicate = false,
    }) async {
      tester.view.physicalSize = const Size(390, 9000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final db = AppDatabase(
        DatabaseConnection(
          NativeDatabase.memory(),
          closeStreamsSynchronously: true,
        ),
      );
      addTearDown(db.close);
      await AircraftRepository(db).upsert(_duplicateAircraft);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            await preferencesOverride(),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: NewFlightScreen.duplicate(
              record: _duplicateSourceRecord(),
              reverseRouteOnDuplicate: reverseRouteOnDuplicate,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return db;
    }

    testWidgets('a saved flight is not marked exported', (tester) async {
      final db = await pumpDuplicate(tester);
      await setTime(tester, '09', '00');
      await setTime(tester, '10', '00');
      await tester.tap(find.text('Save flight'));
      await tester.pumpAndSettle();

      final saved = await db.select(db.flightsTable).getSingle();
      expect(saved.committedAt, isNull);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a second tap on Save does not log the flight twice', (
      tester,
    ) async {
      final db = await pumpDuplicate(tester);
      await setTime(tester, '09', '00');
      await setTime(tester, '10', '00');
      await tester.tap(find.text('Save flight'));
      await tester.tap(find.text('Save flight'));
      await tester.pumpAndSettle();

      expect(await db.select(db.flightsTable).get(), hasLength(1));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a flight is not saved without its route, and the message says '
        'what is missing', (tester) async {
      final db = await pumpDuplicate(tester);
      await setTime(tester, '09', '00');
      await tester.enterText(find.widgetWithText(TextField, 'EGTB'), '');
      await tester.tap(find.text('Save flight'));
      await tester.pumpAndSettle();

      expect(
        find.text('Missing: departure and destination, on blocks.'),
        findsOneWidget,
      );
      expect(await db.select(db.flightsTable).get(), isEmpty);
      expect(find.byType(NewFlightScreen), findsOneWidget);
    });

    testWidgets(
      'carries aircraft, route, crew and landings, but clears times and '
      'remarks',
      (tester) async {
        await pumpDuplicate(tester);

        // Aircraft and route carried over.
        expect(find.text('G-DUPE'), findsOneWidget);
        expect(find.text('EGKA'), findsOneWidget);
        expect(find.text('EGTB'), findsOneWidget);

        // One day take-off and one day landing, as on the flight repeated.
        expect(find.text('1'), findsNWidgets(2));

        // Times and remarks are NOT carried over — this is a new,
        // unremarkable entry, not a copy of the specific occurrence.
        expect(find.text('--:--'), findsNWidgets(5));
        expect(find.text('Diverted for weather en route'), findsNothing);

        // Crew arrangement carried over — "Just me" is pre-selected, not
        // left as an unanswered wizard question. The derivation strip
        // needs block times to show anything at all (see this file's own
        // "stays a placeholder until block times are set" test), so
        // filling them in is what actually proves crew defaulted
        // correctly here, not just that the buttons render.
        await setTime(tester, '09', '00');
        await setTime(tester, '10', '00');
        expect(find.textContaining('EASA:'), findsOneWidget);

        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('reverses the route when asked for the return leg', (
      tester,
    ) async {
      await pumpDuplicate(tester, reverseRouteOnDuplicate: true);

      final route = tester
          .widgetList<TextField>(find.byType(TextField))
          .map((f) => f.controller?.text)
          .where((t) => t == 'EGKA' || t == 'EGTB')
          .toList();
      expect(route, ['EGTB', 'EGKA']);
      expect(tester.takeException(), isNull);
    });
  });

  group('exit confirmation', () {
    Future<void> pumpNewFlight(WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 9000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final db = AppDatabase(
        DatabaseConnection(
          NativeDatabase.memory(),
          closeStreamsSynchronously: true,
        ),
      );
      addTearDown(db.close);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            await preferencesOverride(),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const NewFlightScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('a single change leaves the back button free to pop', (
      tester,
    ) async {
      await pumpNewFlight(tester);

      await tester.enterText(find.byType(TextField).first, 'G-ARRW');
      await tester.pump();

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      expect(find.text('Leave without finishing?'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      '2 or more changes prompts before leaving, and "Cancel" stays on '
      'the form',
      (tester) async {
        await pumpNewFlight(tester);

        await tester.enterText(find.byType(TextField).first, 'G-ARRW');
        await tester.pump();
        await tester.tap(find.text('Just me'));
        await tester.pump();

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();

        expect(find.text('Leave without finishing?'), findsOneWidget);

        // The dialog's own "Cancel" — the top bar's identically-labelled
        // button is still in the tree underneath the dialog overlay.
        await tester.tap(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.text('Cancel'),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('New flight'), findsOneWidget);
        expect(find.text('G-ARRW'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('"Don\'t save" discards and leaves', (tester) async {
      await pumpNewFlight(tester);

      await tester.enterText(find.byType(TextField).first, 'G-ARRW');
      await tester.pump();
      await tester.tap(find.text('Just me'));
      await tester.pump();

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Leave without finishing?'), findsOneWidget);

      await tester.tap(find.text("Don't save"));
      await tester.pumpAndSettle();

      // NewFlightScreen was `home:` — actually leaving pops it with
      // nothing to replace it, so its own top bar is simply gone.
      expect(find.text('New flight'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('a new flight starts on the UTC date, and the calendar stops '
      'there', (tester) async {
    await pumpScreen(tester);
    final today = utcToday();
    expect(
      find.text(AppDateFormat.dayFirstDashes.format(today)),
      findsOneWidget,
    );

    await tester.tap(find.byTooltip('Pick a date'));
    await tester.pumpAndSettle();
    final dialog = tester.widget<DatePickerDialog>(
      find.byType(DatePickerDialog),
    );
    expect(dialog.lastDate, DateTime(today.year, today.month, today.day));
    expect(dialog.errorInvalidText, futureDateMessage);
  });

  testWidgets('a draft dated in the future is not saved until its date is '
      'changed', (tester) async {
    final tomorrow = utcToday().addDays(1);
    final record = _duplicateSourceRecord(
      UtcInstant.utc(tomorrow.year, tomorrow.month, tomorrow.day, 9),
    );
    tester.view.physicalSize = const Size(390, 9000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    addTearDown(db.close);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          await preferencesOverride(),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: NewFlightScreen.edit(record: record, isDraft: true),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(futureDateMessage), findsOneWidget);

    await tester.tap(find.text('Save').last);
    await tester.pump();
    expect(find.textContaining('Change it to save'), findsOneWidget);
    expect(find.byType(NewFlightScreen), findsOneWidget);

    await tester.tap(find.byTooltip('Pick a date'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text(futureDateMessage), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the date can be typed, and an unfinished, impossible or future '
      'one is never saved as the date before it', (tester) async {
    tester.view.physicalSize = const Size(390, 9000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    addTearDown(db.close);
    final source = _duplicateSourceRecord();
    final flights = DriftFlightRepository(db);
    final id = await flights.createDraft(
      source.flight,
      aircraftId: await AircraftRepository(db).upsert(source.aircraft),
    );
    Future<UtcInstant?> storedOffBlocks() async =>
        (await DriftFlightReadRepository(db).findDraft(id))!.flight.offBlocks;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          await preferencesOverride(),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: NewFlightScreen.edit(
            record: (await DriftFlightReadRepository(db).findDraft(id))!,
            isDraft: true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final date = find.descendant(
      of: find.widgetWithText(NeuField, 'Date'),
      matching: find.byType(TextField),
    );
    expect(tester.widget<TextField>(date).controller!.text, '01-06-2026');

    Future<void> typeAndSave(String text) async {
      await tester.enterText(date, text);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save').last);
      await tester.pumpAndSettle();
    }

    await typeAndSave('0205');
    expect(find.text('Enter the date of the flight to save.'), findsOneWidget);
    await typeAndSave('30022026');
    expect(find.text('Not a valid date'), findsOneWidget);
    await typeAndSave(
      AppDateFormat.dayFirstDashes.format(utcToday().addDays(1)),
    );
    expect(find.text(futureDateMessage), findsOneWidget);
    expect(await storedOffBlocks(), UtcInstant.utc(2026, 6, 1, 9));

    await typeAndSave('02052026');
    expect(await storedOffBlocks(), UtcInstant.utc(2026, 5, 2, 9));
    expect(tester.takeException(), isNull);
  });

  testWidgets("an instructor's certificate expiry can be typed, past or "
      'future', (tester) async {
    await pumpScreen(
      tester,
      seed: (db) => LicenceRepository(
        db,
      ).save(const Licence(jurisdictionId: 'us.faa.part61')),
    );
    await tester.tap(find.text('With an instructor'));
    await tester.pumpAndSettle();
    final expiry = find.descendant(
      of: find.widgetWithText(
        NeuField,
        'Certificate expiry or recency end date',
      ),
      matching: find.byType(TextField),
    );
    for (final typed in ['03042019', '03042039']) {
      await tester.enterText(expiry, typed);
      await tester.pumpAndSettle();
      expect(find.text(futureDateMessage), findsNothing);
      expect(find.text('Not a valid date'), findsNothing);
    }
    expect(tester.widget<TextField>(expiry).controller!.text, '03-04-2039');

    // Half a date is not the same as none: it is not dropped on saving.
    const refusal = 'Finish or clear the certificate expiry date to save.';
    await tester.enterText(expiry, '03-04');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save flight'));
    await tester.pumpAndSettle();
    expect(find.text(refusal), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.enterText(expiry, '');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save flight'));
    await tester.pumpAndSettle();
    expect(find.text(refusal), findsNothing);
    expect(tester.takeException(), isNull);
  });

  group('the §61.51(j) answer, now asked on the aircraft', () {
    FlightRecord record({AirworthinessBasis? aircraft}) {
      final source = _duplicateSourceRecord();
      return FlightRecord(
        id: source.id,
        aircraft: source.aircraft.copyWith(airworthinessBasis: aircraft),
        flight: source.flight.copyWith(
          airworthinessBasis: AirworthinessBasis.notQualifying,
        ),
      );
    }

    Future<AppDatabase> open(
      WidgetTester tester,
      FlightRecord source,
      NewFlightScreen Function(FlightRecord stored) screen,
    ) async {
      tester.view.physicalSize = const Size(390, 9000);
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
      final id = await DriftFlightRepository(db).createDraft(
        source.flight,
        aircraftId: await AircraftRepository(db).upsert(source.aircraft),
      );
      final stored = (await DriftFlightReadRepository(db).findDraft(id))!;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            await preferencesOverride(),
          ],
          child: MaterialApp(theme: AppTheme.light(), home: screen(stored)),
        ),
      );
      await tester.pumpAndSettle();
      return db;
    }

    // Read as stored, in the order saved.
    Future<List<String?>> saved(AppDatabase db) async => [
      for (final row in await db.select(db.flightsTable).get())
        row.airworthinessBasis,
    ];

    testWidgets('is not on the form, and survives editing the flight', (
      tester,
    ) async {
      final db = await open(
        tester,
        record(aircraft: AirworthinessBasis.usRegistryStandardOrSpecial),
        (stored) => NewFlightScreen.edit(record: stored, isDraft: true),
      );
      expect(find.text('Airworthiness'), findsNothing);
      await tester.tap(find.text('Save').last);
      await tester.pumpAndSettle();
      expect(await saved(db), ['notQualifying']);
    });

    for (final (aircraft, repeated) in [
      (null, 'notQualifying'),
      (AirworthinessBasis.usRegistryStandardOrSpecial, null),
    ]) {
      testWidgets('a repeat takes it only while the aircraft has none: '
          '$aircraft', (tester) async {
        final db = await open(
          tester,
          record(aircraft: aircraft),
          (stored) => NewFlightScreen.duplicate(record: stored),
        );
        await setTime(tester, '09', '00');
        await setTime(tester, '10', '00');
        await tester.tap(find.text('Save flight'));
        await tester.pumpAndSettle();
        expect(await saved(db), ['notQualifying', repeated]);
      });
    }
  });

  group('editing changes only what the pilot changed', () {
    final off = UtcInstant.utc(2026, 6, 1, 9);
    final base = _duplicateSourceRecord().flight.copyWith(
      takeoff: off.add(const Duration(minutes: 5)),
      landing: off.add(const Duration(minutes: 55)),
      recordedNight: FlightDuration.zero,
    );

    /// Opens [flight] to edit, runs [edit], saves, and returns what is stored.
    Future<Flight> editAndSave(
      WidgetTester tester,
      Flight flight, [
      Future<void> Function()? edit,
      Aircraft aircraft = _duplicateAircraft,
    ]) async {
      tester.view.physicalSize = const Size(390, 9000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final db = AppDatabase(
        DatabaseConnection(
          NativeDatabase.memory(),
          closeStreamsSynchronously: true,
        ),
      );
      addTearDown(db.close);
      final reader = DriftFlightReadRepository(db);
      final id = await DriftFlightRepository(db).createDraft(
        flight,
        aircraftId: await AircraftRepository(db).upsert(aircraft),
      );
      final record = (await reader.findDraft(id))!;
      expect(record.flight, flight);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            await preferencesOverride(),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: Builder(
              builder: (context) => TextButton(
                onPressed: () => Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (_) =>
                        NewFlightScreen.edit(record: record, isDraft: true),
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
      await edit?.call();
      await tester.tap(find.text('Save').last);
      await tester.pumpAndSettle();
      expect(find.byType(NewFlightScreen), findsNothing);
      expect(tester.takeException(), isNull);
      return (await reader.findDraft(id))!.flight;
    }

    final withPilot = _picCapacity.copyWith(soleOccupant: false);
    const pending = Countersignature(
      status: CountersignatureStatus.pending,
      signatoryName: 'I. Structor',
      signatoryCredentialExpiry: CalendarDate(2027, 1, 1),
    );
    for (final (name, flight) in [
      ('alone', base),
      (
        'past midnight, with seconds',
        base.copyWith(
          offBlocks: UtcInstant.utc(2026, 6, 1, 23, 50, 20),
          takeoff: UtcInstant.utc(2026, 6, 1, 23, 58),
          landing: UtcInstant.utc(2026, 6, 2, 0, 32),
          onBlocks: UtcInstant.utc(2026, 6, 2, 0, 40, 10),
        ),
      ),
      (
        'as the second pilot the rules ask for in a single-pilot aircraft',
        base.copyWith(
          capacity: withPilot.copyWith(
            commandAuthority: false,
            soleManipulator: false,
            multiPilotOperation: true,
            additionalCrewRequiredByRule: true,
            otherPilotRole: OtherPilotRole.requiredCrew,
          ),
        ),
      ),
      (
        'signed for on a later day, with a second pilot and an instructor',
        base.copyWith(
          otherPilotName: 'O. Ther',
          capacity: withPilot.copyWith(
            commandAuthority: false,
            multiPilotOperation: true,
            instructor: const InstructorPresence(
              capacity: InstructorCapacity.flightInstructor,
              influencedFlight: true,
              name: 'I. Structor',
            ),
            countersignature: Countersignature(
              status: CountersignatureStatus.signed,
              signatoryName: 'I. Structor',
              signedAt: UtcInstant.utc(2026, 6, 20, 17, 5, 9),
            ),
          ),
        ),
      ),
      (
        'with facts the form has no place for',
        base.copyWith(
          ownPowerMovement: off.add(const Duration(hours: -2)),
          assessmentResult: AssessmentResult.passed,
          assessedRating: 'SEP(land)',
        ),
      ),
      (
        'with an instructor whose certificate expiry is only on the signature',
        base.copyWith(
          capacity: withPilot.copyWith(
            commandAuthority: false,
            manipulationTime: const FlightDuration(20),
            instructor: const InstructorPresence(
              capacity: InstructorCapacity.flightInstructor,
              influencedFlight: true,
              name: 'I. Structor',
            ),
            countersignature: pending,
          ),
        ),
      ),
      (
        'with another pilot, a signature and safety pilot time while flying',
        base.copyWith(
          otherPilotName: 'O. Ther',
          capacity: withPilot.copyWith(
            otherPilotRole: OtherPilotRole.values.first,
            safetyPilotTime: const FlightDuration(20),
            studentPilot: false,
            countersignature: pending,
          ),
        ),
      ),
    ]) {
      testWidgets('nothing, on a flight $name', (tester) async {
        expect(await editAndSave(tester, flight), flight);
      });
    }

    // Each as the app or a file could have saved it before the form asked why.
    group('what an older flight says about its second pilot', () {
      final right = withPilot.copyWith(
        commandAuthority: false,
        soleManipulator: false,
      );
      for (final (name, capacity) in [
        (
          'only the multi-pilot switch',
          right.copyWith(multiPilotOperation: true),
        ),
        (
          'the switch and a role',
          right.copyWith(
            multiPilotOperation: true,
            otherPilotRole: OtherPilotRole.requiredCrew,
          ),
        ),
        ('nothing', right),
        (
          'a safety pilot in command',
          right.copyWith(otherPilotRole: OtherPilotRole.safetyPilot),
        ),
      ]) {
        for (final aircraft in [
          _duplicateAircraft,
          _duplicateAircraft.copyWith(requiresMultiCrew: true),
          _duplicateAircraft.copyWith(usuallyTwoPilots: true),
        ]) {
          testWidgets(
            'stays when the form is saved unchanged: $name, aircraft for two: '
            '${aircraft.requiresMultiCrew}, usually: '
            '${aircraft.usuallyTwoPilots}',
            (tester) async {
              final flight = base.copyWith(capacity: capacity);
              expect(await editAndSave(tester, flight, null, aircraft), flight);
            },
          );
        }
      }

      testWidgets('is replaced by an answer', (tester) async {
        final saved = await editAndSave(
          tester,
          base.copyWith(capacity: right.copyWith(multiPilotOperation: true)),
          () async {
            expect(find.textContaining('two pilots flew it'), findsOneWidget);
            await answerSecondPilot(
              tester,
              'Yes, by the operator or the rules',
            );
            expect(find.textContaining('two pilots flew it'), findsNothing);
          },
        );
        expect(
          secondPilotOf(saved.capacity, _duplicateAircraft),
          SecondPilot.byRules,
        );
      });
    });

    testWidgets('a cleared take-off time is cleared', (tester) async {
      final saved = await editAndSave(tester, base, () async {
        await tester.tap(find.bySemanticsLabel('Clear take-off'));
        await tester.pumpAndSettle();
      });
      expect(saved, base.copyWith(takeoff: null));
    });

    testWidgets('a flight corrected to solo does not keep the other pilot', (
      tester,
    ) async {
      final saved = await editAndSave(
        tester,
        base.copyWith(
          otherPilotName: 'O. Ther',
          otherPilotCredentialNumber: '123',
          capacity: withPilot.copyWith(
            otherPilotRole: OtherPilotRole.notRequiredCrew,
          ),
        ),
        () async {
          await tester.tap(find.text('Just me'));
          await tester.pumpAndSettle();
        },
      );
      expect(saved, base);
    });

    testWidgets('a cleared night time is cleared', (tester) async {
      final saved = await editAndSave(
        tester,
        base.copyWith(recordedNight: const FlightDuration(75)),
        () async {
          for (final part in ['1', '15']) {
            await tester.enterText(find.widgetWithText(TextField, part), '');
          }
          await tester.pumpAndSettle();
        },
      );
      expect(saved, base.copyWith(recordedNight: null));
    });
  });
}
