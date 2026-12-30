import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:easa_digital_log/data/database.dart';
import 'package:easa_digital_log/data/repositories/licence_repository.dart';
import 'package:easa_digital_log/domain/pilot_record/licence.dart';
import 'package:easa_digital_log/ui/preferences/app_preferences.dart';
import 'package:easa_digital_log/ui/providers/database_provider.dart';
import 'package:easa_digital_log/ui/providers/pilot_profile_providers.dart';
import 'package:easa_digital_log/ui/theme/app_theme.dart';
import 'package:easa_digital_log/ui/welcome/welcome_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/preferences.dart';
import '../../support/real_fonts.dart';

void main() {
  const stepKey = 'welcome.step';
  const easa = Licence(jurisdictionId: 'eu.easa.part-fcl');

  setUpAll(loadAppFonts);

  late AppDatabase db;
  late ProviderContainer container;

  Future<void> start(
    WidgetTester tester, {
    Map<String, Object> settings = const {},
    bool withLicence = false,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    addTearDown(db.close);
    container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        await preferencesOverride(settings),
      ],
    );
    addTearDown(container.dispose);
    await tester.runAsync(() async {
      if (withLicence) await LicenceRepository(db).save(easa);
      await container.read(licencesProvider.future);
    });
    await tester.pumpWidget(
      UncontrolledProviderScope(
        // Built anew each time, as on a new start of the app.
        key: UniqueKey(),
        container: container,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const WelcomeGate(child: Text('the app')),
        ),
      ),
    );
    // The gate asks the database whether there is a licence.
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String label) async {
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

  bool? finished() =>
      container.read(sharedPreferencesProvider).getBool(welcomeFinishedKey);

  testWidgets('a new pilot goes through it once, then gets the app', (
    tester,
  ) async {
    await start(tester);
    expect(find.text('the app'), findsNothing);
    await tap(tester, 'Get started');
    expect(find.text('Your licences'), findsOneWidget);
    await tap(tester, 'Next');
    expect(find.text('Your flying so far'), findsOneWidget);
    await tap(tester, 'Next');
    expect(find.text('Where things are'), findsOneWidget);
    expect(find.text('Skip'), findsNothing);
    await tap(tester, 'Open my logbook');
    expect(find.text('the app'), findsOneWidget);
    expect(finished(), isTrue);

    await start(tester, settings: const {welcomeFinishedKey: true});
    expect(find.text('the app'), findsOneWidget);
  });

  testWidgets('skipping is asked about first, and only leaves on a clear yes', (
    tester,
  ) async {
    await start(tester);
    await tap(tester, 'Skip');
    expect(find.textContaining('We recommend you don’t'), findsOneWidget);
    await tap(tester, 'Continue set-up');
    expect(find.text('Welcome'), findsOneWidget);

    await tap(tester, 'Skip');
    // Beside the dialog, which closes it without an answer.
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(find.text('Welcome'), findsOneWidget);
    expect(finished(), isNull);

    await tap(tester, 'Skip');
    await tap(tester, 'Skip anyway');
    expect(find.text('the app'), findsOneWidget);
    expect(finished(), isTrue);
  });

  testWidgets('a logbook already set up opens without it, and removing its '
      'only licence later does not bring it back', (tester) async {
    await start(tester, withLicence: true);
    expect(find.text('the app'), findsOneWidget);
    expect(finished(), isTrue);
    await tester.runAsync(() async {
      await LicenceRepository(db).delete(easa.jurisdictionId);
      container.invalidate(licencesProvider);
      await container.read(licencesProvider.future);
    });
    await tester.pumpAndSettle();
    expect(find.text('the app'), findsOneWidget);
  });

  testWidgets('adding a licence ticks it off and stays on the page', (
    tester,
  ) async {
    await start(tester);
    await tap(tester, 'Get started');
    expect(find.text('EASA Part-FCL'), findsNothing);
    await tester.runAsync(() async {
      await LicenceRepository(db).save(easa);
      container.invalidate(licencesProvider);
      await container.read(licencesProvider.future);
    });
    await tester.pumpAndSettle();
    expect(find.text('EASA Part-FCL'), findsOneWidget);
    expect(find.text('Add the rest'), findsOneWidget);
  });

  testWidgets('carries on where the phone closed it', (tester) async {
    await start(tester, settings: const {stepKey: 2}, withLicence: true);
    expect(find.text('Your flying so far'), findsOneWidget);
  });

  testWidgets('after a restore only the tour is left, but starts over when '
      'nothing was restored', (tester) async {
    await start(tester, settings: const {stepKey: 3}, withLicence: true);
    expect(find.text('Where things are'), findsOneWidget);
    await start(tester, settings: const {stepKey: 3});
    expect(find.text('Welcome'), findsOneWidget);
  });

  testWidgets('the phone’s Back button goes back a page', (tester) async {
    await start(tester);
    await tap(tester, 'Get started');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Welcome'), findsOneWidget);
  });
}
