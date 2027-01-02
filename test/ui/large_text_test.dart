import 'dart:io';
import 'dart:math';

import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:easa_digital_log/data/database.dart';
import 'package:easa_digital_log/data/repositories/aircraft_repository.dart';
import 'package:easa_digital_log/data/repositories/custom_goal_repository.dart';
import 'package:easa_digital_log/data/repositories/held_rating_repository.dart';
import 'package:easa_digital_log/data/repositories/licence_repository.dart';
import 'package:easa_digital_log/data/repositories/medical_certificate_repository.dart';
import 'package:easa_digital_log/data/repositories/pilot_profile_repository.dart';
import 'package:easa_digital_log/domain/experience/custom_goal.dart';
import 'package:easa_digital_log/domain/pilot_record/licence.dart';
import 'package:easa_digital_log/domain/repository/simulator_session_repository.dart';
import 'package:easa_digital_log/domain/model/calendar_date.dart';
import 'package:easa_digital_log/domain/model/incomplete_flight.dart';
import 'package:easa_digital_log/domain/repository/flight_read_repository.dart';
import 'package:easa_digital_log/domain/model/utc_instant.dart';
import 'package:easa_digital_log/ui/aerodromes/add_custom_aerodrome_screen.dart';
import 'package:easa_digital_log/ui/aerodromes/aerodrome_map.dart';
import 'package:easa_digital_log/ui/aerodromes/aerodromes_screen.dart';
import 'package:easa_digital_log/ui/aircraft/aircraft_edit_screen.dart';
import 'package:easa_digital_log/ui/aircraft/aircraft_list_screen.dart';
import 'package:easa_digital_log/ui/currency/currency_screen.dart';
import 'package:easa_digital_log/ui/entry/new_flight_screen.dart';
import 'package:easa_digital_log/ui/io/print_logbook_screen.dart';
import 'package:easa_digital_log/export/pilot_signature.dart';
import 'package:easa_digital_log/ui/io/export_screen.dart';
import 'package:easa_digital_log/io/canonical_import_row.dart';
import 'package:easa_digital_log/io/import_adapter.dart';
import 'package:easa_digital_log/io/import_formats.dart';
import 'package:easa_digital_log/ui/io/credit_cross_country_screen.dart';
import 'package:easa_digital_log/ui/io/generic_csv_mapping_screen.dart';
import 'package:easa_digital_log/ui/io/import_preview_screen.dart';
import 'package:easa_digital_log/ui/io/import_screen.dart';
import 'package:easa_digital_log/ui/io/two_file_import_screen.dart';
import 'package:easa_digital_log/ui/logbook/logbook_filter.dart';
import 'package:easa_digital_log/ui/logbook/logbook_filters_screen.dart';
import 'package:easa_digital_log/ui/io/signature_pad.dart';
import 'package:easa_digital_log/ui/preferences/app_preferences.dart';
import 'package:easa_digital_log/ui/jurisdiction_display.dart';
import 'package:easa_digital_log/ui/logbook/deleted_flights_screen.dart';
import 'package:easa_digital_log/ui/logbook/flight_detail_screen.dart';
import 'package:easa_digital_log/ui/logbook/incomplete_flights.dart';
import 'package:easa_digital_log/ui/logbook/total_times_screen.dart';
import 'package:easa_digital_log/ui/logbook/wheel_times_screen.dart';
import 'package:easa_digital_log/ui/logbook/logbook_screen.dart';
import 'package:easa_digital_log/ui/progress/custom_goal_screen.dart';
import 'package:easa_digital_log/ui/progress/goal_screen.dart';
import 'package:easa_digital_log/ui/progress/progress_screen.dart';
import 'package:easa_digital_log/ui/providers/aerodrome_providers.dart';
import 'package:easa_digital_log/ui/providers/currency_providers.dart';
import 'package:easa_digital_log/ui/providers/database_provider.dart';
import 'package:easa_digital_log/ui/providers/logbook_export_providers.dart';
import 'package:easa_digital_log/ui/providers/flight_records_providers.dart';
import 'package:easa_digital_log/ui/providers/jurisdiction_projection_providers.dart';
import 'package:easa_digital_log/ui/providers/jurisdiction_providers.dart';
import 'package:easa_digital_log/ui/providers/pilot_profile_providers.dart';
import 'package:easa_digital_log/ui/providers/progress_providers.dart';
import 'package:easa_digital_log/ui/recovery/database_recovery_screen.dart';
import 'package:easa_digital_log/ui/settings/about_logbook_screen.dart';
import 'package:easa_digital_log/ui/settings/backup_screen.dart';
import 'package:easa_digital_log/ui/providers/flight_question_providers.dart';
import 'package:easa_digital_log/ui/settings/pilot_record_screen.dart';
import 'package:easa_digital_log/ui/entry/past_questions_screen.dart';
import 'package:easa_digital_log/domain/model/flight_question.dart';
import 'package:easa_digital_log/ui/settings/privacy_policy_screen.dart';
import 'package:easa_digital_log/ui/settings/privacy_screen.dart';
import 'package:easa_digital_log/ui/settings/settings_screen.dart';
import 'package:easa_digital_log/ui/settings/starting_totals_screen.dart';
import 'package:easa_digital_log/ui/shell/app_shell.dart';
import 'package:easa_digital_log/ui/simulator/simulator_edit_screen.dart';
import 'package:easa_digital_log/ui/simulator/simulator_session_screen.dart';
import 'package:easa_digital_log/data/sync/crypto/recovery_code.dart';
import 'package:easa_digital_log/ui/sync/recovery_code_view.dart';
import 'package:easa_digital_log/ui/sync/sync_conflicts_screen.dart';
import 'package:easa_digital_log/ui/sync/sync_controller.dart';
import 'package:easa_digital_log/ui/sync/sync_email_screen.dart';
import 'package:easa_digital_log/ui/sync/sync_screen.dart';
import 'package:easa_digital_log/ui/sync/sync_sign_in_screen.dart';
import 'package:easa_digital_log/ui/theme/app_theme.dart';
import 'package:easa_digital_log/data/logbook_storage_io.dart';
import 'package:easa_digital_log/domain/totals/totals_period.dart';
import 'package:easa_digital_log/ui/recovery/storage_unavailable_screen.dart';
import 'package:easa_digital_log/ui/totals/figure_flights_screen.dart';
import 'package:easa_digital_log/ui/totals/totals_screen.dart';
import 'package:easa_digital_log/ui/welcome/welcome_screen.dart';
import 'package:easa_digital_log/ui/widgets/neu.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../tool/seed_dev_data.dart';
import '../support/preferences.dart';
import '../support/real_fonts.dart';
import '../support/sample_currency_data.dart';
import '../support/sample_fleet.dart';
import '../support/sample_sessions.dart';
import '../support/memory_key_store.dart';
import '../support/sync_app.dart';
import '../support/sync_devices.dart';

/// #135: the app with the phone's text size turned up. 3x is Flutter's own
/// ceiling for what a phone can ask for, and 1.3x is a common everyday choice.
/// Anything that runs off its box throws, which fails the test.
void main() {
  setUpAll(() async {
    await loadAppFonts();
    PackageInfo.setMockInitialValues(
      appName: 'Quillog',
      packageName: 'com.decadesdesign.logbook',
      version: '0.1.0',
      buildNumber: '1',
      buildSignature: '',
    );
  });

  FileLogbookStorage storageIn(Directory folder) =>
      FileLogbookStorage(File('${folder.path}/none.sqlite'), folder);

  /// Lets files and assets load, which only happens in real time, until
  /// nothing on the screen moves.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 100; i++) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump(const Duration(milliseconds: 100));
      if (!tester.binding.hasScheduledFrame) return;
    }
    fail('The screen never stopped moving');
  }

  Future<ProviderContainer> open(
    WidgetTester tester,
    double scale, {
    // The narrowest phone width still common.
    double width = 360,
    double height = 844,
    List<Override> overrides = const [],
    bool filled = true,
  }) async {
    tester.view.physicalSize = Size(width, height);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    // An asset cached by the test before would never finish loading in this one.
    rootBundle.clear();
    final db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    addTearDown(db.close);
    final support = Directory.systemTemp.createTempSync('large_text_test');
    addTearDown(() => support.deleteSync(recursive: true));
    final container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        await preferencesOverride(),
        logbookStorageProvider.overrideWithValue(storageIn(support)),
        ...overrides,
      ],
    );
    addTearDown(container.dispose);
    await tester.runAsync(() async {
      final today = CalendarDate.fromUtcInstant(
        UtcInstant.fromDateTime(DateTime.now().toUtc()),
      );
      if (filled) {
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
        await seedDevFlights(
          db,
          flightCount: 40,
          years: 1,
          random: Random(135),
        );
        await AircraftRepository(
          db,
        ).upsert(sampleFleet.singleWhere((a) => a.requiresMultiCrew));
      }
      await container.read(easaProjectionProvider.future);
      await container.read(currencyRuleLoaderProvider.future);
      await container.read(primaryJurisdictionIdProvider.future);
      await container.read(aerodromeDirectoryProvider.future);
      container.listen(allFlightRecordsProvider, (_, _) {});
      await container.read(allFlightRecordsProvider.future);
    });
    return container;
  }

  Future<void> show(
    WidgetTester tester,
    ProviderContainer container,
    Widget screen,
  ) async {
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(theme: AppTheme.light(), home: screen),
      ),
    );
    await settle(tester);
  }

  Future<void> check(WidgetTester tester, String state) async {
    await settle(tester);
    expect(tester.takeException(), isNull, reason: state);
  }

  for (final scale in [1.3, 2.0, 3.0]) {
    group('at $scale times the normal text size', () {
      testWidgets('the four tabs fit, top to bottom', (tester) async {
        final container = await open(tester, scale);
        await show(tester, container, const AppShell());
        for (final tab in ['Logbook', 'Currency', 'Totals', 'Settings']) {
          await tester.tap(find.bySemanticsLabel(tab).last);
          await check(tester, '$tab $scale');
          for (var i = 0; i < 12; i++) {
            await tester.dragFrom(
              const Offset(180, 600),
              const Offset(0, -450),
            );
            await settle(tester);
            expect(tester.takeException(), isNull, reason: '$tab, drag $i');
          }
        }
      });

      for (final (width, height) in [(1280.0, 800.0), (800.0, 1280.0)]) {
        testWidgets('a $width wide tablet fits the tabs and the entry form', (
          tester,
        ) async {
          final container = await open(
            tester,
            scale,
            width: width,
            height: height,
          );
          await show(tester, container, const AppShell());
          for (final tab in ['Logbook', 'Currency', 'Totals', 'Settings']) {
            await tester.tap(find.bySemanticsLabel(tab).last);
            await check(tester, '$tab tablet $width $scale');
          }
          await show(tester, container, const NewFlightScreen());
          await check(tester, 'entry tablet $width $scale');
          await show(tester, container, const AerodromesScreen());
          await check(tester, 'aerodromes tablet $width $scale');
        });
      }

      testWidgets('the flights behind a figure fit', (tester) async {
        final container = await open(tester, scale, height: 12000);
        await show(tester, container, const TotalsScreen());
        await tester.tap(find.text('Table'));
        await check(tester, 'table of total hours $scale');
        await tester.tap(find.text('FLIGHTS').first);
        await check(tester, 'figure flights $scale');
        expect(find.byType(PushedScreenBar), findsOneWidget);
        await show(
          tester,
          container,
          const FigureSessionsScreen(period: TotalsPeriod.allTime),
        );
        await check(tester, 'figure sessions $scale');
      });

      // Tall enough that a whole screen is laid out at once.
      testWidgets('every other screen fits', (tester) async {
        final container = await open(
          tester,
          scale,
          height: 12000,
          overrides: [
            openFlightQuestionsProvider.overrideWith(
              (ref) => {
                for (final question in FlightQuestion.values)
                  question: ?ref.watch(allFlightRecordsProvider).value,
              },
            ),
          ],
        );
        final record = container
            .read(allFlightRecordsProvider)
            .requireValue
            .first;
        final waiting = [
          for (final (index, hours) in [1.4, 0.9].indexed)
            IncompleteFlightRecord(
              id: 'waiting-$index',
              flight: IncompleteFlight(
                aircraftRegistration: record.aircraft.registration,
                route: record.flight.route,
                date: const CalendarDate(2026, 6, 1),
                capacity: record.flight.capacity,
                takeoff: UtcInstant.utc(2026, 6, 1, 10, 7),
                landing: index == 0 ? null : UtcInstant.utc(2026, 6, 1, 11, 1),
                notes: ['Total duration in ForeFlight: $hours h.'],
              ),
            ),
        ];
        final screens = <String, Widget>{
          'flight detail': FlightDetailScreen(record: record, isDraft: false),
          'incomplete flights': const IncompleteFlightsScreen(),
          'wheel times': WheelTimesScreen(records: waiting),
          'total times': TotalTimesScreen(records: waiting),
          'deleted flights': const DeletedFlightsScreen(),
          'aircraft': const AircraftListScreen(),
          'edit aircraft': const AircraftEditScreen(),
          'add aerodrome': const AddCustomAerodromeScreen(),
          'simulator': const SimulatorEditScreen(),
          'simulator session': SimulatorSessionScreen(
            existing: SimulatorSessionRecord(
              id: 'session',
              session: fullSession,
            ),
          ),
          'pilot record': const PilotRecordScreen(),
          'past questions': const PastQuestionsScreen(),
          'flights of a question': QuestionFlightsScreen(
            question: FlightQuestion.ratedForAircraft,
            only: {
              for (final record
                  in container.read(allFlightRecordsProvider).requireValue)
                record.id,
            },
          ),
          'starting totals': const StartingTotalsScreen(),
          'backup': const BackupScreen(),
          'about': const AboutLogbookScreen(),
          'before you start': AboutLogbookScreen(onAccepted: () {}),
          'welcome guide': const WelcomeScreen(),
          'privacy': const PrivacyScreen(),
          'privacy policy': const PrivacyPolicyScreen(),
          'export': const ExportScreen(),
          'EASA logbook': const PrintEasaLogbookScreen(),
          'FAA logbook': const PrintFaaLogbookScreen(),
        };
        for (final MapEntry(key: name, value: screen) in screens.entries) {
          await show(tester, container, screen);
          await check(tester, '$name $scale');
        }
      });

      testWidgets('importing and filtering fit', (tester) async {
        final container = await open(tester, scale, height: 12000);
        final parsed = foreFlightImportFormat.parse(
          File(
            'test/io/foreflight/fixtures/logbook_template_sample.csv',
          ).readAsStringSync(),
        );
        expect(parsed.incomplete, isNotEmpty);
        final records = container.read(allFlightRecordsProvider).requireValue;
        final screens = <String, Widget>{
          'import preview': ImportPreviewScreen(
            parseResult: ImportParseResult(
              rows: [
                ...parsed.rows,
                // One the logbook already has.
                CanonicalImportRow(
                  sourceRowNumber: 99,
                  flight: records.first.flight,
                  aircraft: records.first.aircraft,
                ),
              ],
              incomplete: parsed.incomplete,
              sessions: parsed.sessions,
              errors: const [
                ImportRowError(rowNumber: 100, message: 'Date is not a date.'),
              ],
              aircraftNotes: {
                for (final row in parsed.rows)
                  row.aircraft.registration: ['Entered as a land aeroplane.'],
              },
            ),
            sourceLabel: 'sample.csv',
          ),
          'two-file import': TwoFileImportScreen(format: garminImportFormat),
          'columns of a spreadsheet': const GenericCsvMappingScreen(
            csv: 'Date of flight,Registration of the aircraft,From,To\n',
          ),
          'cross-country credit': CreditCrossCountryScreen(
            candidates: [
              (record: records.first, exported: false),
              (record: records.last, exported: true),
            ],
            sourceLabel: 'sample.csv',
          ),
          'filters': const LogbookFiltersScreen(initial: LogbookFilter()),
        };
        for (final MapEntry(key: name, value: screen) in screens.entries) {
          await show(tester, container, screen);
          await check(tester, '$name $scale');
        }
      });

      testWidgets('the pages of a new logbook fit a short phone', (
        tester,
      ) async {
        final container = await open(tester, scale, height: 640, filled: false);
        for (final screen in const [
          LogbookScreen(),
          CurrencyScreen(),
          TotalsScreen(),
          IncompleteFlightsScreen(),
        ]) {
          await show(tester, container, screen);
          await check(tester, '$screen without a licence $scale');
        }
        await tester.runAsync(() async {
          await LicenceRepository(
            container.read(databaseProvider),
          ).save(sampleLicences.first);
          container.invalidate(licencesProvider);
          await container.read(jurisdictionProjectionsProvider.future);
          await container.read(currencyRuleLoaderProvider.future);
        });
        for (final (screen, text) in const [
          (LogbookScreen(), 'No flights logged yet'),
          (CurrencyScreen(), 'Nothing is checked yet'),
        ]) {
          await show(tester, container, screen);
          await check(tester, '$screen without flights $scale');
          expect(find.textContaining(text), findsOneWidget);
        }
      });

      testWidgets('what a student sees fits', (tester) async {
        final container = await open(tester, scale, filled: false);
        await tester.runAsync(() async {
          final db = container.read(databaseProvider);
          await PilotProfileRepository(db).save(samplePilotProfile);
          await AircraftRepository(db).upsert(sampleAircraft);
          for (final id in jurisdictionLabels.keys) {
            await LicenceRepository(db).save(
              Licence(jurisdictionId: id, held: false, level: LicenceLevel.ppl),
            );
          }
          container.invalidate(licencesProvider);
          container.invalidate(pilotProfileProvider);
          await container.read(jurisdictionProjectionsProvider.future);
        });
        for (final screen in const [
          CurrencyScreen(),
          TotalsScreen(),
          PilotRecordScreen(),
        ]) {
          await show(tester, container, screen);
          await check(tester, '$screen in training $scale');
        }
        final edit = find.byTooltip('Edit FAA Part 61');
        await tester.ensureVisible(edit);
        await settle(tester);
        await tester.tap(edit);
        await check(tester, 'editing a licence in training $scale');
        expect(find.text('Which licence will it be?'), findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await settle(tester);

        tester.view.physicalSize = const Size(360, 20000);
        await show(tester, container, const NewFlightScreen());
        await tester.tap(find.text('Just me'));
        await check(tester, 'entry alone as a student $scale');
        expect(find.text('Endorsing instructor'), findsOneWidget);
      });

      testWidgets('the syncing screens fit', (tester) async {
        final server = FakeSyncServer();
        final account = FakeSyncAccount(server);
        final container = await open(
          tester,
          scale,
          height: 12000,
          overrides: [
            syncAddressProvider.overrideWithValue(
              Uri.parse('https://example.com'),
            ),
            syncAccountProvider.overrideWith((ref) => account),
            keyBackupProvider.overrideWithValue(MemoryKeyBackup()),
          ],
        );
        await tester.runAsync(() async {
          final other = Device(server);
          await LicenceRepository(other.db).save(
            Licence(
              jurisdictionId: sampleLicences.first.jurisdictionId,
              number: 'IT.FCL.OTHER',
            ),
          );
          await other.join();
          await container.read(syncControllerProvider.future);
          await container.read(syncControllerProvider.notifier).connect();
        });
        await show(tester, container, const SyncScreen());
        await check(tester, 'syncing, two logbooks $scale');
        await tester.tap(find.text('Choose'));
        await check(tester, 'choosing a logbook $scale');
        await tester.tap(find.text('Combine the two'));
        await check(tester, 'combining $scale');
        await show(tester, container, const SyncConflictsScreen());
        await check(tester, 'choosing a version $scale');
        expect(find.text('IT.FCL.OTHER'), findsOneWidget);
        await show(tester, container, const SyncScreen());
        await check(tester, 'syncing $scale');
        expect(find.textContaining('1 entry was changed'), findsOneWidget);
        await show(tester, container, const SyncEmailScreen());
        await check(tester, 'creating an account $scale');
        await show(tester, container, const SyncSignInScreen());
        await check(tester, 'signing in $scale');
        final code = RecoveryCode.tryParse('0' * 28)!;
        await show(
          tester,
          container,
          Scaffold(
            body: SingleChildScrollView(
              child: RecoveryCodeView(code: code, action: 'Go', onSaved: () {}),
            ),
          ),
        );
        await check(tester, 'recovery code $scale');
        await show(tester, container, WelcomeScreen(onFinished: () {}));
        await check(tester, 'welcome with syncing $scale');
        expect(find.text('I use the app on another device'), findsOneWidget);
        // Its timers.
        container.dispose();
      });

      testWidgets('every page of the welcome fits', (tester) async {
        final container = await open(tester, scale);
        await show(tester, container, WelcomeScreen(onFinished: () {}));
        await tester.tap(find.text('Skip'));
        await check(tester, 'skipping the welcome $scale');
        await tester.tap(find.text('Continue set-up'));
        for (final next in ['Get started', 'Next', 'Next']) {
          await settle(tester);
          await tester.tap(find.text(next));
          await check(tester, 'welcome after $next $scale');
        }
      });

      testWidgets('choosing and writing feedback fits', (tester) async {
        // Unanswered here, the question goes to the real engine, which can take
        // longer than [settle] waits once nothing moves.
        const channel = MethodChannel('logbook/feedback');
        final messenger = tester.binding.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(channel, (_) async => false);
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        final container = await open(tester, scale);
        await show(tester, container, const SettingsScreen());
        await tester.tap(find.text('Send feedback'));
        await check(tester, 'kinds of feedback $scale');
        await tester.ensureVisible(find.text('Something else'));
        await tester.tap(find.text('Something else'));
        await check(tester, 'no email app $scale');
        expect(find.text('Copy text'), findsOneWidget);
      });

      testWidgets('signing an export fits', (tester) async {
        final container = await open(tester, scale);
        container
            .read(savedSignatureProvider.notifier)
            .save(
              const PilotSignature([
                [Point(0, 0), Point(60, 20)],
              ]),
            );
        await show(
          tester,
          container,
          const SignatureDialog(covers: 'Flights from 04-11-2021 to today'),
        );
        await check(tester, 'drawing a signature $scale');
        await show(
          tester,
          container,
          SignatureDialog(
            key: UniqueKey(),
            covers: 'Flights from 04-11-2021 to today',
            saved: container.read(savedSignatureProvider),
          ),
        );
        await check(tester, 'a saved signature $scale');
        await show(tester, container, const PrintEasaLogbookScreen());
        final delete = find.text('Delete saved signature');
        await tester.scrollUntilVisible(
          delete,
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await check(tester, 'deleting a saved signature $scale');
      });

      testWidgets('progress and every goal fit', (tester) async {
        final container = await open(tester, scale, height: 20000);
        const own = CustomGoal(
          title: 'Insurance minimum on the DA42',
          measure: 'total',
          target: 60000,
          by: CalendarDate(2020, 1, 1),
        );
        final goals = await tester.runAsync(() async {
          final db = container.read(databaseProvider);
          await CustomGoalRepository(db).save(own);
          // With no level or basis, no goal is hidden as already reached.
          for (final licence in sampleLicences) {
            await LicenceRepository(
              db,
            ).save(Licence(jurisdictionId: licence.jurisdictionId));
          }
          container.invalidate(licencesProvider);
          container.listen(customGoalsProvider, (_, _) {});
          await container.read(customGoalsProvider.future);
          for (final licence in sampleLicences) {
            final progress = goalProgressProvider(licence.jurisdictionId);
            container.listen(progress, (_, _) {});
            await container.read(progress.future);
          }
          return container.read(experienceGoalsProvider.future);
        });
        await show(tester, container, const ProgressScreen());
        await check(tester, 'progress $scale');
        expect(find.text(own.title), findsOneWidget);
        await show(tester, container, const CustomGoalScreen());
        await check(tester, 'new goal $scale');
        await show(
          tester,
          container,
          CustomGoalScreen(
            record: container.read(customGoalsProvider).requireValue.single,
          ),
        );
        await check(tester, 'edit goal $scale');
        expect(goals, isNotEmpty);
        for (final goal in goals!) {
          await show(
            tester,
            container,
            GoalScreen(
              key: ValueKey(goal.id),
              goalId: goal.id,
              title: goal.title,
              jurisdictionId: goal.jurisdictionId,
            ),
          );
          await check(tester, '${goal.id} $scale');
          expect(find.textContaining(' met'), findsWidgets, reason: goal.id);
        }
      });

      testWidgets('screens that may not scroll fit a short phone', (
        tester,
      ) async {
        final container = await open(tester, scale, height: 640);
        await show(tester, container, const AerodromesScreen());
        await check(tester, 'aerodromes map $scale');
        final map = tester.widget<AerodromeMap>(find.byType(AerodromeMap));
        map.onSelected(map.visits.first.icao);
        await check(tester, 'aerodrome chosen on the map $scale');
        expect(find.textContaining('Last flight'), findsOneWidget);
        await tester.tap(find.text('List'));
        await check(tester, 'aerodromes list $scale');
        await show(tester, container, const ImportScreen());
        await check(tester, 'import $scale');
        await show(
          tester,
          container,
          StorageUnavailableScreen(
            message:
                'The logbook is open in another tab. Close that one first.',
            onRetry: () async {},
          ),
        );
        await check(tester, 'storage unavailable $scale');
        await show(
          tester,
          container,
          DatabaseRecoveryScreen(
            storage: storageIn(Directory.systemTemp),
            onRestored: () async {},
            detail: 'file is not a database',
          ),
        );
        await check(tester, 'recovery $scale');
      });

      testWidgets('the entry form fits with every group open', (tester) async {
        final container = await open(tester, scale, height: 20000);
        await show(tester, container, const NewFlightScreen());
        await check(tester, 'entry empty $scale');

        await tester.enterText(find.byType(TextField).first, 'G-VMPS');
        await check(tester, 'entry aircraft $scale');
        for (final crew in [
          'Just me',
          'With passengers',
          'With an instructor',
          'I was instructing or examining',
          'With another pilot',
        ]) {
          await tester.tap(find.text(crew));
          await check(tester, 'entry $crew $scale');
        }
        // The other pilot in command, which is when PICUS can be claimed.
        await tester.tap(find.text('Other pilot').first);
        await check(tester, 'entry other pilot $scale');
        await tester.tap(
          find.descendant(
            of: find.widgetWithText(Row, 'Claim PICUS'),
            matching: find.byType(Switch),
          ),
        );
        await check(tester, 'entry PICUS $scale');
        await tester.tap(find.text('Both — split'));
        await check(tester, 'entry split $scale');
        await tester.tap(find.text('+ Add approach'));
        await tester.tap(find.byTooltip('Increase night landings'));
        await check(tester, 'entry approach $scale');
      });

      testWidgets('the time picker fits', (tester) async {
        final container = await open(tester, scale);
        await show(tester, container, const NewFlightScreen());
        await tester.scrollUntilVisible(
          find.text('Flown over without landing'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(find.text('--:--').first);
        await settle(tester);
        await tester.tap(find.text('--:--').first);
        await check(tester, 'time picker $scale');
        expect(find.byType(TimePickerDialog), findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await check(tester, 'time picker closed $scale');
      });
    });
  }
}
