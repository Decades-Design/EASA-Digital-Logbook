import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:easa_digital_log/data/database.dart';
import 'package:easa_digital_log/data/repositories/aircraft_repository.dart';
import 'package:easa_digital_log/data/repositories/flight_read_repository_drift.dart';
import 'package:easa_digital_log/data/repositories/flight_repository_drift.dart';
import 'package:easa_digital_log/data/repositories/held_rating_repository.dart';
import 'package:easa_digital_log/data/repositories/licence_repository.dart';
import 'package:easa_digital_log/domain/model/calendar_date.dart';
import 'package:easa_digital_log/domain/model/flight.dart';
import 'package:easa_digital_log/domain/model/flight_question.dart';
import 'package:easa_digital_log/domain/pilot_record/held_rating.dart';
import 'package:easa_digital_log/domain/pilot_record/licence.dart';
import 'package:easa_digital_log/domain/repository/flight_read_repository.dart';
import 'package:easa_digital_log/ui/entry/new_flight_screen.dart';
import 'package:easa_digital_log/ui/entry/past_questions_screen.dart';
import 'package:easa_digital_log/ui/providers/aerodrome_providers.dart';
import 'package:easa_digital_log/ui/providers/database_provider.dart';
import 'package:easa_digital_log/ui/providers/flight_question_providers.dart';
import 'package:easa_digital_log/ui/providers/flight_records_providers.dart';
import 'package:easa_digital_log/ui/providers/jurisdiction_providers.dart';
import 'package:easa_digital_log/ui/settings/pilot_record_screen.dart';
import 'package:easa_digital_log/ui/theme/app_theme.dart';
import 'package:easa_digital_log/ui/widgets/neu.dart';
import 'package:easa_digital_log/ui/widgets/neu_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/experience_logbook.dart' as logbook;
import '../../support/experience_logbook.dart' show easa, faa;
import '../../support/export_flight.dart';
import '../../support/preferences.dart';
import '../../support/sample_fleet.dart';

/// The form asks only what the pilot's licences need, and a licence added
/// later asks about the flights that were there already.
void main() {
  late AppDatabase db;
  late DriftFlightRepository flights;
  late ProviderContainer container;

  Future<void> open(
    WidgetTester tester, {
    List<Licence> licences = const [Licence(jurisdictionId: easa)],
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
    flights = DriftFlightRepository(db);
    await seedSampleFleet(db);
    for (final licence in licences) {
      await LicenceRepository(db).save(licence);
    }
    container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        // The assets, which a widget test's fake clock never finishes loading.
        jurisdictionRegistryProvider.overrideWith(
          (ref) async => logbook.registry,
        ),
        aerodromeDirectoryProvider.overrideWith(
          (ref) async => logbook.aerodromes,
        ),
        await preferencesOverride(),
      ],
    );
    addTearDown(container.dispose);
  }

  Future<String> add(
    FlightRecord record,
    Set<FlightQuestion> notAsked,
  ) async => flights.createDraft(
    record.flight.copyWith(aircraftRegistration: 'G-ARRW', notAsked: notAsked),
    aircraftId: (await AircraftRepository(db).findIdByRegistration('G-ARRW'))!,
  );

  Future<void> show(WidgetTester tester, Widget screen) async {
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(theme: AppTheme.light(), home: const Text('Behind')),
      ),
    );
    tester
        .state<NavigatorState>(find.byType(Navigator))
        .push<void>(MaterialPageRoute(builder: (_) => screen))
        .ignore();
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<Flight> stored(String id) async {
    final reader = DriftFlightReadRepository(db);
    return ((await reader.findDraft(id)) ??
            (await reader
                    .watchFlights(
                      projection: logbook.projectionOf(easa),
                      query: const FlightQuery(),
                    )
                    .first)
                .singleWhere((f) => f.record.id == id)
                .record)
        .flight;
  }

  group('the questions of', () {
    for (final (name, licences, instrumentRating, expected) in [
      ('no licence are all of them', <Licence>[], false, null),
      (
        'an EASA licence',
        const [Licence(jurisdictionId: easa)],
        false,
        {
          FlightQuestion.blockTimes,
          FlightQuestion.prePlannedRoute,
          FlightQuestion.ifr,
        },
      ),
      (
        'an EASA licence with an instrument rating',
        const [Licence(jurisdictionId: easa)],
        true,
        {
          FlightQuestion.blockTimes,
          FlightQuestion.prePlannedRoute,
          FlightQuestion.ifr,
          FlightQuestion.instrumentTime,
        },
      ),
      (
        'an EASA ATPL',
        const [Licence(jurisdictionId: easa, level: LicenceLevel.atpl)],
        false,
        {
          FlightQuestion.blockTimes,
          FlightQuestion.prePlannedRoute,
          FlightQuestion.ifr,
          FlightQuestion.instrumentTime,
        },
      ),
      (
        'an EASA licence with an FAA one planned are all of them',
        const [
          Licence(jurisdictionId: easa),
          Licence(jurisdictionId: faa, held: false),
        ],
        false,
        null,
      ),
    ]) {
      testWidgets(name, (tester) async {
        await open(tester, licences: licences);
        if (instrumentRating) {
          await HeldRatingRepository(db).upsert(
            const HeldRating(
              kind: HeldRatingKind.instrumentRating,
              designator: 'IR',
              jurisdictionId: easa,
              issueDate: CalendarDate(2024, 1, 1),
            ),
          );
        }
        expect(
          await container.read(flightQuestionsProvider.future),
          expected ?? FlightQuestion.values.toSet(),
        );
      });
    }
  });

  group('the flight form', () {
    final faaOnly = [
      find.text('Flown over without landing'),
      find.text('Own power'),
      find.text('Holds'),
      find.text('Actual instrument'),
    ];
    final easaOnly = find.text('Navigated a pre-planned route');

    testWidgets('leaves out what an EASA licence does not need, and remembers '
        'that it did', (tester) async {
      await open(tester);
      final id = await add(logbook.flight(route: const ['HOME', 'AWAY']), {
        FlightQuestion.overflownPoints,
        FlightQuestion.ownPower,
        FlightQuestion.nightCurrencyWindow,
        FlightQuestion.instrumentTime,
        FlightQuestion.instrumentProcedures,
      });
      final record = (await DriftFlightReadRepository(db).findDraft(id))!;
      await show(tester, NewFlightScreen.edit(record: record, isDraft: true));
      expect(easaOnly, findsOneWidget);
      for (final field in faaOnly) {
        expect(field, findsNothing);
      }
      await tester.enterText(find.byType(TextField).last, 'Calm');
      await tester.pumpAndSettle();
      await tap(tester, find.text('Save').last);
      expect(
        await stored(id),
        record.flight.copyWith(remarks: 'Calm'),
        reason: 'what was not asked stays so',
      );
    });

    testWidgets('asks both with both licences, and what it asked counts as '
        'asked', (tester) async {
      await open(
        tester,
        licences: const [
          Licence(jurisdictionId: easa),
          Licence(jurisdictionId: faa),
        ],
      );
      final id = await add(
        logbook.flight(route: const ['HOME', 'AWAY']),
        FlightQuestion.values.toSet(),
      );
      final record = (await DriftFlightReadRepository(db).findDraft(id))!;
      await show(tester, NewFlightScreen.edit(record: record, isDraft: true));
      for (final field in [easaOnly, ...faaOnly]) {
        expect(field, findsOneWidget);
      }
      await tester.enterText(find.byType(TextField).last, 'Calm');
      await tester.pumpAndSettle();
      await tap(tester, find.text('Save').last);
      expect((await stored(id)).notAsked, isEmpty);
    });

    testWidgets('never hides what a flight already says', (tester) async {
      await open(tester);
      final id = await add(logbook.flight(hood: 1), {
        FlightQuestion.overflownPoints,
      });
      final record = (await DriftFlightReadRepository(db).findDraft(id))!;
      await show(tester, NewFlightScreen.edit(record: record, isDraft: true));
      expect(find.text('Actual instrument'), findsOneWidget);
      expect(find.text('Flown over without landing'), findsNothing);
    });
  });

  group('a licence added later', () {
    const faaQuestions = {
      FlightQuestion.ratedForAircraft,
      FlightQuestion.overflownPoints,
      FlightQuestion.ownPower,
    };

    testWidgets('opens the list, where one answer covers many flights and can '
        'be taken back', (tester) async {
      await open(tester);
      final draft = await add(
        logbook.flight(seat: logbook.Seat.dual),
        faaQuestions,
      );
      final exported = await add(
        logbook.flight(seat: logbook.Seat.dual),
        faaQuestions,
      );
      await exportFlight(db, exported);

      await show(tester, const PilotRecordScreen());
      expect(find.byType(NeuNotice), findsNothing);
      await tap(tester, find.text('+ Add a licence'));
      for (final (label, option) in [
        ('Do you hold this licence?', 'Yes'),
        ('Authority', 'FAA Part 61'),
        ('Issued under §61.75?', 'No'),
      ]) {
        await tap(
          tester,
          find
              .byWidgetPredicate((w) => w is NeuMenuField && w.label == label)
              .last,
        );
        await tap(tester, find.textContaining(option).last);
      }
      await tap(tester, find.widgetWithText(FilledButton, 'Add'));

      expect(find.byType(PastQuestionsScreen), findsOneWidget);
      final rated = find.byKey(const ValueKey(FlightQuestion.ratedForAircraft));
      expect(
        find.descendant(of: rated, matching: find.textContaining('G-ARRW')),
        findsOneWidget,
      );
      await tap(
        tester,
        find.descendant(of: rated, matching: find.text('Yes, all of them')),
      );
      expect(rated, findsNothing);
      for (final id in [draft, exported]) {
        final answered = await stored(id);
        expect(answered.capacity.ratedForAircraft, isTrue);
        expect(
          answered.notAsked,
          faaQuestions.difference({FlightQuestion.ratedForAircraft}),
        );
      }
      final revision = (await db.select(db.flightRevisionsTable).get()).single;
      expect(revision.flightId, exported);
      expect(
        revision.reason,
        'Answered for past flights: rated for the aircraft',
      );

      await tap(tester, find.text('Undo'));
      expect(rated, findsOneWidget);
      expect((await stored(draft)).capacity.ratedForAircraft, isNull);
      expect((await stored(exported)).notAsked, faaQuestions);

      await tap(tester, find.byTooltip('Back'));
      expect(
        find.textContaining(
          '2 flights entered before you added a licence.',
          findRichText: true,
        ),
        findsOneWidget,
      );
    });

    testWidgets('lets one flight be answered in the form', (tester) async {
      await open(
        tester,
        licences: const [
          Licence(jurisdictionId: easa),
          Licence(jurisdictionId: faa),
        ],
      );
      await add(logbook.flight(), {FlightQuestion.ownPower});
      await add(logbook.flight(), {FlightQuestion.ownPower});
      await show(tester, const PastQuestionsScreen());
      await tap(tester, find.text('2 flights'));
      expect(find.byType(QuestionFlightsScreen), findsOneWidget);
      await tap(tester, find.textContaining('G-ARRW').first);
      await tester.enterText(find.byType(TextField).last, 'Calm');
      await tester.pumpAndSettle();
      await tap(tester, find.text('Save').last);

      expect(find.byType(QuestionFlightsScreen), findsOneWidget);
      expect(find.textContaining('G-ARRW'), findsOneWidget);
      expect(
        container.read(openFlightQuestionsProvider)[FlightQuestion.ownPower],
        hasLength(1),
      );
    });

    testWidgets('leaves nothing to answer where the form asked everything', (
      tester,
    ) async {
      await open(
        tester,
        licences: const [
          Licence(jurisdictionId: easa),
          Licence(jurisdictionId: faa),
        ],
      );
      await add(logbook.flight(), {});
      await show(tester, const PastQuestionsScreen());
      await container.read(allFlightRecordsProvider.future);
      await tester.pumpAndSettle();
      expect(find.text('Nothing left to answer.'), findsOneWidget);
    });
  });
}
