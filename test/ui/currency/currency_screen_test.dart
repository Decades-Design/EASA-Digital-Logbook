import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:easa_digital_log/data/repositories/licence_repository.dart';
import 'package:easa_digital_log/data/repositories/simulator_session_repository_drift.dart';
import 'package:easa_digital_log/domain/model/fstd.dart';
import 'package:easa_digital_log/domain/model/simulator_session.dart';
import 'package:easa_digital_log/ui/simulator/simulator_session_detail_screen.dart';
import 'package:easa_digital_log/domain/model/flight_duration.dart';
import 'package:drift/native.dart';
import 'package:easa_digital_log/data/database.dart';
import 'package:easa_digital_log/data/repositories/aircraft_repository.dart';
import 'package:easa_digital_log/data/repositories/flight_repository_drift.dart';
import 'package:easa_digital_log/data/repositories/held_rating_repository.dart';
import 'package:easa_digital_log/data/repositories/medical_certificate_repository.dart';
import 'package:easa_digital_log/data/repositories/pilot_profile_repository.dart';
import 'package:easa_digital_log/domain/model/aircraft.dart';
import 'package:easa_digital_log/domain/model/calendar_date.dart';
import 'package:easa_digital_log/domain/model/flight.dart';
import 'package:easa_digital_log/domain/model/incomplete_flight.dart';
import 'package:easa_digital_log/domain/model/instructor_presence.dart';
import 'package:easa_digital_log/domain/model/utc_instant.dart';
import 'package:easa_digital_log/domain/pilot_record/held_rating.dart';
import 'package:easa_digital_log/domain/pilot_record/licence.dart';
import 'package:easa_digital_log/domain/pilot_record/medical_certificate.dart';
import 'package:easa_digital_log/ui/currency/currency_screen.dart';
import 'package:easa_digital_log/ui/logbook/flight_detail_screen.dart';
import 'package:easa_digital_log/ui/providers/currency_providers.dart';
import 'package:easa_digital_log/ui/providers/database_provider.dart';
import 'package:easa_digital_log/ui/providers/flight_records_providers.dart';
import 'package:easa_digital_log/ui/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/sample_currency_data.dart';
import '../../support/preferences.dart';

void main() {
  Future<void> seedPilot(AppDatabase db, {bool withFlights = true}) async {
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
    if (!withFlights) return;
    final aircraftId = await AircraftRepository(db).upsert(sampleAircraft);
    // Left as drafts, exactly as an import leaves them.
    for (final record in sampleCurrencyFlights(today)) {
      await DriftFlightRepository(
        db,
      ).createDraft(record.flight, aircraftId: aircraftId);
    }
  }

  Future<void> pumpScreen(
    WidgetTester tester, {
    double textScale = 1.0,
    Future<void> Function(AppDatabase db)? seed,
  }) async {
    tester.view.physicalSize = const Size(390, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    // See aircraft_list_screen_test.dart's own note on this flag.
    final db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    addTearDown(db.close);
    if (seed != null) await seed(db);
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
      await container.read(currencyRuleLoaderProvider.future);
    });

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: const CurrencyScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('a fresh install shows no currency at all, only the way to add '
      'a licence', (tester) async {
    await pumpScreen(tester);

    expect(find.text('No licence on file yet'), findsOneWidget);
    expect(find.text('Add your licence'), findsOneWidget);
    expect(find.text('Passenger recency'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  group('with no flights logged', () {
    for (final (label, licences, aircraft, incomplete) in [
      ('licences only', true, false, false),
      ('licences and an aircraft', true, true, false),
      ('licences and only incomplete drafts', true, true, true),
      ('an aircraft only', false, true, false),
      ('only incomplete drafts', false, false, true),
    ]) {
      testWidgets('$label: says what is missing', (tester) async {
        await pumpScreen(
          tester,
          seed: (db) async {
            if (licences) await seedPilot(db, withFlights: false);
            if (aircraft) await AircraftRepository(db).upsert(sampleAircraft);
            if (incomplete) {
              await DriftFlightRepository(db).applyImportBatch(
                sourceLabel: 'Test importer',
                flights: const [],
                incomplete: const [
                  IncompleteFlight(aircraftRegistration: 'G-ABCD', route: []),
                ],
              );
            }
          },
        );

        expect(tester.takeException(), isNull);
        expect(
          find.textContaining(
            licences
                ? 'checked once you log your first flight'
                : 'No licence on file yet',
          ),
          findsOneWidget,
        );
        if (licences) {
          // Nobody has said how much was flown, so nothing may say "not
          // current" about it, or "current".
          expect(find.text('Class 2 medical'), findsOneWidget);
          expect(find.textContaining('Passenger recency'), findsNothing);
          expect(find.textContaining('revalidation'), findsNothing);
          expect(find.textContaining('all current'), findsNothing);
          expect(
            find.textContaining('Not counted'),
            incomplete ? findsOneWidget : findsNothing,
          );
        }
      });
    }
  });

  testWidgets('an expired medical shows before the first flight is logged', (
    tester,
  ) async {
    await pumpScreen(
      tester,
      seed: (db) async {
        await PilotProfileRepository(db).save(samplePilotProfile);
        await LicenceRepository(
          db,
        ).save(const Licence(jurisdictionId: 'eu.easa.part-fcl'));
        await MedicalCertificateRepository(db).upsert(
          const MedicalCertificate(
            certificateClass: MedicalCertificateClass.easaClass2,
            jurisdictionId: 'eu.easa.part-fcl',
            issueDate: CalendarDate(2015, 1, 1),
          ),
        );
      },
    );

    expect(find.text('NOT CURRENT · EASA'), findsOneWidget);
    expect(find.text('Class 2 medical'), findsNWidgets(2));
    expect(find.text('Expired'), findsNWidgets(2));
    // Rules about flying say nothing yet, not even that they are not met.
    expect(
      find.textContaining('checked once you log your first flight'),
      findsOneWidget,
    );
  });

  testWidgets("evaluates the pilot's own draft flights, and only the rules "
      'for what they hold', (tester) async {
    await pumpScreen(tester, seed: seedPilot);

    expect(find.text('Passengers in SEP(land)'), findsOneWidget);
    // Neither the ratings held nor the aircraft flown are listed.
    expect(find.text('SEP(land)'), findsNothing);
    expect(find.textContaining('G-ABCD'), findsNothing);
    expect(find.text('Passenger recency'), findsWidgets);
    // 12 landings but only 4 take-offs: the tighter of the two shows.
    expect(find.text('4 / 3'), findsWidgets);
    expect(find.text('Class 2 medical'), findsWidgets);
    expect(find.text('Third-class medical'), findsNothing);

    // Each licence has its own page. No FAA rating is held in this fixture,
    // only medicals, and the certificate is based on the EASA licence.
    await tester.tap(find.text('FAA'));
    await tester.pumpAndSettle();
    expect(find.text('Medical (EASA or FAA)'), findsWidgets);
    expect(find.text('Third-class medical'), findsNothing);
    expect(find.text('Flight review'), findsNothing);
    expect(find.textContaining('Passengers in ASEL'), findsNothing);
    expect(find.text('Class 2 medical'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'asks about a class or type, chosen separately for each licence',
    (tester) async {
      await pumpScreen(
        tester,
        seed: (db) async {
          await seedPilot(db);
          final today = CalendarDate.fromUtcInstant(
            UtcInstant.fromDateTime(DateTime.now().toUtc()),
          );
          await HeldRatingRepository(db).upsert(
            HeldRating(
              jurisdictionId: 'us.faa.part61',
              kind: HeldRatingKind.classRating,
              designator: 'ASEL',
              issueDate: CalendarDate(2020, 1, 1),
            ),
          );
          // Flown longer ago than the 172, so neither is where a page starts.
          for (final (days, aircraft) in [
            (
              11,
              sampleAircraft.copyWith(
                registration: 'G-CUBB',
                requiredQualifications: const {
                  'us.faa.part61': {AircraftQualification.faaTailwheel},
                },
              ),
            ),
            (
              12,
              sampleAircraft.copyWith(registration: 'G-TWIN', engineCount: 2),
            ),
          ]) {
            final id = await AircraftRepository(db).upsert(aircraft);
            final flight = sampleCurrencyFlights(today).first.flight;
            await DriftFlightRepository(db).createDraft(
              flight.copyWith(
                aircraftRegistration: aircraft.registration,
                offBlocks: flight.offBlocks!.add(Duration(days: 10 - days)),
                onBlocks: flight.onBlocks!.add(Duration(days: 10 - days)),
              ),
              aircraftId: id,
            );
          }
        },
      );

      // One EASA class for both: tailwheel is differences training there.
      await tester.tap(find.text('Passengers in SEP(land)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('MEP(land)'));
      await tester.pumpAndSettle();
      expect(find.text('Passengers in MEP(land)'), findsOneWidget);
      expect(find.text('NOT CURRENT · EASA · MEP(land)'), findsWidgets);

      await tester.tap(find.text('FAA').first);
      await tester.pumpAndSettle();
      expect(find.text('Passengers in ASEL'), findsOneWidget);
      expect(
        find.textContaining('Assuming no tailwheel on G-ABCD'),
        findsOneWidget,
      );
      await tester.tap(find.text('Passengers in ASEL'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('ASEL · Tailwheel'));
      await tester.pumpAndSettle();
      expect(find.text('Tailwheel take-off & landing currency'), findsWidgets);
      expect(find.textContaining('Assuming'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('a class flown single-pilot and multi-pilot has a result for '
      'each under EASA, FCL.060(b)(1)', (tester) async {
    await pumpScreen(
      tester,
      seed: (db) async {
        await seedPilot(db);
        final today = CalendarDate.fromUtcInstant(
          UtcInstant.fromDateTime(DateTime.now().toUtc()),
        );
        final flight = sampleCurrencyFlights(today).first.flight;
        final other = sampleAircraft.copyWith(registration: 'G-MULT');
        // Flown longer ago than the others, so not where the page starts.
        await DriftFlightRepository(db).createDraft(
          flight.copyWith(
            aircraftRegistration: other.registration,
            offBlocks: flight.offBlocks!.add(const Duration(days: -1)),
            onBlocks: flight.onBlocks!.add(const Duration(days: -1)),
            takeoffs: const CircuitCounts(dayFullStop: 1),
            landings: const CircuitCounts(dayFullStop: 1),
            capacity: flight.capacity.copyWith(multiPilotOperation: true),
          ),
          aircraftId: await AircraftRepository(db).upsert(other),
        );
      },
    );

    // The multi-pilot flight adds nothing to the single-pilot count.
    expect(find.text('4 / 3'), findsWidgets);
    await tester.tap(find.text('Passengers in SEP(land) · single-pilot'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('SEP(land) · multi-pilot'));
    await tester.pumpAndSettle();
    expect(find.text('Passengers in SEP(land) · multi-pilot'), findsOneWidget);
    expect(
      find.text('NOT CURRENT · EASA · SEP(land) · multi-pilot'),
      findsWidgets,
    );
    expect(find.text('1 / 3'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'the hero card row holds at a large but common text scale (regression: '
    'a fixed-height SizedBox around it used to clip at anything above '
    'default)',
    (tester) async {
      await pumpScreen(tester, textScale: 1.6, seed: seedPilot);

      expect(find.text('Currency'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('a revalidation not due yet is not called out, and a licence '
      'with no medical is', (tester) async {
    await pumpScreen(
      tester,
      seed: (db) async {
        final today = CalendarDate.fromUtcInstant(
          UtcInstant.fromDateTime(DateTime.now().toUtc()),
        );
        await PilotProfileRepository(db).save(samplePilotProfile);
        await LicenceRepository(db).save(
          const Licence(
            jurisdictionId: 'eu.easa.part-fcl',
            level: LicenceLevel.ppl,
          ),
        );
        await HeldRatingRepository(db).upsert(
          HeldRating(
            jurisdictionId: 'eu.easa.part-fcl',
            kind: HeldRatingKind.classRating,
            designator: 'SEP(land)',
            issueDate: today.addMonths(-18),
            expiryDate: today.addMonths(6),
          ),
        );
        await HeldRatingRepository(db).upsert(
          HeldRating(
            jurisdictionId: 'eu.easa.part-fcl',
            kind: HeldRatingKind.languageProficiency,
            designator: 'English',
            issueDate: today.addMonths(-18),
            expiryDate: today.addMonths(30),
            languageProficiencyLevel: 4,
          ),
        );
        // Flown, so that the page asks about the class.
        final aircraftId = await AircraftRepository(db).upsert(sampleAircraft);
        for (final record in sampleCurrencyFlights(today)) {
          await DriftFlightRepository(
            db,
          ).createDraft(record.flight, aircraftId: aircraftId);
        }
      },
    );

    // Once, in the list: not among the cards above it.
    expect(find.text('SEP (land) revalidation'), findsOneWidget);
    expect(
      find.text('Not done yet. The rating is valid until then.'),
      findsOneWidget,
    );
    expect(find.text('Language proficiency'), findsOneWidget);
    // In both: the pilot needs one and has none.
    expect(find.text('Class 2 medical'), findsNWidgets(2));
    expect(find.text('None on file'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  group('a licence in training', () {
    const training = Licence(
      jurisdictionId: 'eu.easa.part-fcl',
      held: false,
      level: LicenceLevel.ppl,
    );

    testWidgets('shows the medical needed to fly solo, and says why nothing '
        'else is checked', (tester) async {
      await pumpScreen(
        tester,
        seed: (db) async {
          await seedPilot(db);
          for (final licence in sampleLicences) {
            await LicenceRepository(db).delete(licence.jurisdictionId);
          }
          await LicenceRepository(db).save(training);
        },
      );
      expect(find.text('Class 2 medical'), findsWidgets);
      expect(find.text('Passenger recency'), findsNothing);
      expect(find.text('Passengers in SEP(land)'), findsNothing);
      expect(
        find.textContaining("You don't hold this licence yet"),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('asks for the date of birth the medical depends on', (
      tester,
    ) async {
      await pumpScreen(
        tester,
        seed: (db) => LicenceRepository(db).save(training),
      );
      expect(find.text('Add date of birth and medical'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('a licence with nothing entered under it is not "all current"', (
    tester,
  ) async {
    Future<void> seed(AppDatabase db, {required bool withEasa}) async {
      final today = CalendarDate.fromUtcInstant(
        UtcInstant.fromDateTime(DateTime.now().toUtc()),
      );
      await PilotProfileRepository(db).save(samplePilotProfile);
      for (final id in [if (withEasa) 'eu.easa.part-fcl', 'us.faa.part61']) {
        await LicenceRepository(
          db,
        ).save(Licence(jurisdictionId: id, level: LicenceLevel.ppl));
      }
      final aircraftId = await AircraftRepository(db).upsert(sampleAircraft);
      for (final record in sampleCurrencyFlights(today)) {
        await DriftFlightRepository(
          db,
        ).createDraft(record.flight, aircraftId: aircraftId);
      }
    }

    await pumpScreen(tester, seed: (db) => seed(db, withEasa: false));
    expect(find.textContaining('Nothing is checked yet'), findsOneWidget);
    expect(find.text('Add ratings and medical'), findsOneWidget);
    expect(find.textContaining('Nothing expired'), findsNothing);

    await pumpScreen(tester, seed: (db) => seed(db, withEasa: true));
    expect(find.text('nothing to check'), findsOneWidget);
    expect(find.text('all current'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('says why night landings nobody described do not count for the '
      'FAA, and opens them', (tester) async {
    late CalendarDate today;
    await pumpScreen(
      tester,
      seed: (db) async {
        today = CalendarDate.fromUtcInstant(
          UtcInstant.fromDateTime(DateTime.now().toUtc()),
        );
        await PilotProfileRepository(db).save(samplePilotProfile);
        await LicenceRepository(db).save(
          // Not one based on an EASA licence, which follows its night rating.
          const Licence(jurisdictionId: 'us.faa.part61'),
        );
        await HeldRatingRepository(db).upsert(
          HeldRating(
            jurisdictionId: 'us.faa.part61',
            kind: HeldRatingKind.classRating,
            designator: 'ASEL',
            issueDate: CalendarDate(2020, 1, 1),
          ),
        );
        final aircraftId = await AircraftRepository(db).upsert(sampleAircraft);
        await DriftFlightRepository(db).createDraft(
          sampleCurrencyFlights(today).first.flight.copyWith(
            takeoffs: const CircuitCounts(nightFullStop: 3),
            landings: const CircuitCounts(nightFullStop: 3),
            landingTypesRecorded: false,
          ),
          aircraftId: aircraftId,
        );
      },
    );

    final note = find.textContaining('1 flight not counted');
    expect(note, findsOneWidget);
    expect(find.textContaining('1 hour after sunset'), findsOneWidget);

    await tester.tap(note);
    await tester.pumpAndSettle();
    expect(find.text('To confirm'), findsOneWidget);
    await tester.tap(find.text('EGKA → EGKA'));
    await tester.pumpAndSettle();
    expect(find.byType(FlightDetailScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('lists the simulator sessions that counted, and says when one '
      'might', (tester) async {
    late CalendarDate today;
    await pumpScreen(
      tester,
      seed: (db) async {
        today = CalendarDate.fromUtcInstant(
          UtcInstant.fromDateTime(DateTime.now().toUtc()),
        );
        await LicenceRepository(
          db,
        ).save(const Licence(jurisdictionId: 'us.faa.part61'));
        await HeldRatingRepository(db).upsert(
          HeldRating(
            jurisdictionId: 'us.faa.part61',
            kind: HeldRatingKind.classRating,
            designator: 'ASEL',
            issueDate: CalendarDate(2020, 1, 1),
          ),
        );
        final aircraftId = await AircraftRepository(db).upsert(sampleAircraft);
        await DriftFlightRepository(db).createDraft(
          sampleCurrencyFlights(today).first.flight.copyWith(
            takeoffs: const CircuitCounts(),
            landings: const CircuitCounts(),
          ),
          aircraftId: aircraftId,
        );
        final sessions = DriftSimulatorSessionRepository(db);
        for (final (name, landings, approved) in [
          ('Approved simulator', 2, true),
          ('Unknown simulator', 1, null),
        ]) {
          await sessions.create(
            SimulatorSession(
              date: today.addDays(-5),
              device: Fstd(
                name: name,
                represents: const RepresentedAircraft(
                  category: AircraftCategory.aeroplane,
                  engineType: EngineType.piston,
                  engineCount: 1,
                  operatingSurface: OperatingSurface.land,
                  requiresMultiCrew: false,
                ),
                qualifications: {
                  'us.faa.part61': FstdQualification(
                    level: FstdQualificationLevel.fullFlightSimulatorLevelD,
                    approvedForLandings: approved,
                  ),
                },
              ),
              totalTime: const FlightDuration(60),
              role: SessionRole.pilot,
              multiPilotOperation: false,
              soleManipulator: true,
              approvedCourse: true,
              takeoffs: CircuitCounts(dayFullStop: landings),
              landings: CircuitCounts(dayFullStop: landings),
            ),
          );
        }
      },
    );

    expect(find.text('2 / 3'), findsWidgets);
    final note = find.textContaining('1 simulator session not counted');
    expect(note, findsOneWidget);
    await tester.tap(note);
    await tester.pumpAndSettle();
    expect(find.text('Simulator · Unknown simulator'), findsOneWidget);
    expect(find.text('Simulator · Approved simulator'), findsNothing);

    // Opens the session, which is where the missing answer is given.
    await tester.tap(find.text('Simulator · Unknown simulator'));
    await tester.pumpAndSettle();
    expect(find.byType(SimulatorSessionDetailScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('says how much LAPL dual is not marked as signed, and counts it, '
      'FCL.140.A(d)', (tester) async {
    await pumpScreen(
      tester,
      seed: (db) async {
        final today = CalendarDate.fromUtcInstant(
          UtcInstant.fromDateTime(DateTime.now().toUtc()),
        );
        await PilotProfileRepository(db).save(samplePilotProfile);
        await LicenceRepository(db).save(
          Licence(
            jurisdictionId: 'eu.easa.part-fcl',
            level: LicenceLevel.lapl,
            issueDate: today.addMonths(-30),
          ),
        );
        final flight = sampleCurrencyFlights(today).first.flight;
        await DriftFlightRepository(db).createDraft(
          flight.copyWith(
            onBlocks: flight.offBlocks!.add(const Duration(hours: 2)),
            capacity: flight.capacity.copyWith(
              commandAuthority: false,
              soleOccupant: false,
              instructor: const InstructorPresence(
                capacity: InstructorCapacity.flightInstructor,
                influencedFlight: true,
              ),
            ),
          ),
          aircraftId: await AircraftRepository(db).upsert(sampleAircraft),
        );
      },
    );
    expect(find.textContaining('of dual not marked as signed'), findsOneWidget);
    expect(find.textContaining('Includes 2:00'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('gives a type and an instrument rating their own rows, and says '
      'what the app has no rules for', (tester) async {
    await pumpScreen(
      tester,
      seed: (db) async {
        final today = CalendarDate.fromUtcInstant(
          UtcInstant.fromDateTime(DateTime.now().toUtc()),
        );
        await LicenceRepository(
          db,
        ).save(const Licence(jurisdictionId: 'eu.easa.part-fcl'));
        for (final (kind, designator) in [
          (HeldRatingKind.typeRating, 'A320'),
          (HeldRatingKind.instrumentRating, 'IR'),
        ]) {
          await HeldRatingRepository(db).upsert(
            HeldRating(
              jurisdictionId: 'eu.easa.part-fcl',
              kind: kind,
              designator: designator,
              issueDate: today.addMonths(-10),
              expiryDate: today.addMonths(2),
            ),
          );
        }
        final aircraftId = await AircraftRepository(db).upsert(
          sampleAircraft.copyWith(
            registration: 'G-AIRB',
            engineCount: 2,
            engineType: EngineType.turbofan,
            requiresMultiCrew: true,
            typeRatingDesignator: 'A320',
          ),
        );
        for (final record in sampleCurrencyFlights(today)) {
          await DriftFlightRepository(
            db,
          ).createDraft(record.flight, aircraftId: aircraftId);
        }
      },
    );
    expect(find.text('A320 revalidation'), findsWidgets);
    expect(find.text('Instrument rating revalidation'), findsWidgets);
    expect(find.textContaining('MEP'), findsNothing);
    await tester.tap(find.text("What isn't covered yet"));
    await tester.pumpAndSettle();
    expect(find.textContaining('Helicopters, gyroplanes'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
