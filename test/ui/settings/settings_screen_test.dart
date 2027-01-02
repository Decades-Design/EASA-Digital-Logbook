import 'package:drift/drift.dart' hide isNull;
import 'package:easa_digital_log/data/repositories/licence_repository.dart';
import 'package:drift/native.dart';
import 'package:easa_digital_log/data/database.dart';
import 'package:easa_digital_log/ui/preferences/app_preferences.dart';
import 'package:easa_digital_log/ui/providers/database_provider.dart';
import 'package:easa_digital_log/ui/settings/settings_screen.dart';
import 'package:easa_digital_log/ui/theme/app_theme.dart';
import 'package:easa_digital_log/ui/widgets/neu_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/sample_currency_data.dart' show sampleLicences;
import '../../support/seed_sample_data.dart';

/// #56: the first widget test for this screen — proves provider overrides
/// (database, shared preferences) actually work end to end.
void main() {
  Future<SharedPreferences> pumpScreen(
    WidgetTester tester, {
    Future<void> Function(AppDatabase db)? seed,
  }) async {
    // See aircraft_list_screen_test.dart's own note on why this flag is
    // needed: without it, drift's query-stream debounce timer never fires
    // under a widget test's fake clock.
    final db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    addTearDown(db.close);
    if (seed != null) await seed(db);

    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();

    PackageInfo.setMockInitialValues(
      appName: 'EASA Digital Logbook',
      packageName: 'com.example.easa_digital_log',
      version: '1.0.0',
      buildNumber: '1',
      buildSignature: '',
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          sharedPreferencesProvider.overrideWithValue(prefs),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const SettingsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return prefs;
  }

  testWidgets('renders every section without crashing', (tester) async {
    await pumpScreen(tester);

    expect(find.text('Settings'), findsOneWidget);
    expect(find.text('Aircraft'), findsOneWidget);
    expect(find.text('Theme'), findsOneWidget);
    // Hidden until flight times can really be shown in local time.
    expect(find.text('Time display'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'the theme choice is genuinely persisted via shared_preferences, not '
    'just held in provider state',
    (tester) async {
      final prefs = await pumpScreen(tester);

      await tester.tap(find.text('Dark'));
      await tester.pumpAndSettle();

      // A fresh `ProviderContainer` over the same (mocked) `prefs` instance
      // simulates the app being fully restarted — proving the choice
      // outlives the provider that wrote it, not just this widget's state.
      final restarted = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(restarted.dispose);
      expect(restarted.read(themeModeProvider), ThemeMode.dark);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('moving a licence to the top makes it the primary one', (
    tester,
  ) async {
    late AppDatabase db;
    await pumpScreen(tester, seed: (opened) => seedSampleData(db = opened));
    double top(String label) => tester.getTopLeft(find.text(label)).dy;
    expect(top('EASA Part-FCL'), lessThan(top('FAA Part 61')));

    await tester.tap(find.byTooltip('Move FAA Part 61 up'));
    await tester.pumpAndSettle();

    expect(top('FAA Part 61'), lessThan(top('EASA Part-FCL')));
    // Nothing else about the licences changes with it.
    expect(
      await LicenceRepository(db).findAll(),
      sampleLicences.reversed.toList(),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('with one licence held, a second can be added from here', (
    tester,
  ) async {
    late AppDatabase db;
    await pumpScreen(
      tester,
      seed: (opened) =>
          LicenceRepository(db = opened).save(sampleLicences.first),
    );

    await tester.ensureVisible(find.text('+ Add a licence'));
    await tester.tap(find.text('+ Add a licence'));
    await tester.pumpAndSettle();
    for (final (menu, option) in [
      ('Do you hold this licence?', 'Yes'),
      ('Authority', 'FAA Part 61'),
    ]) {
      await tester.tap(
        find.byWidgetPredicate((w) => w is NeuMenuField && w.label == menu),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(option).last);
      await tester.pumpAndSettle();
    }
    await tester.tap(find.widgetWithText(FilledButton, 'Add'));
    await tester.pumpAndSettle();

    expect(
      [for (final l in await LicenceRepository(db).findAll()) l.jurisdictionId],
      ['eu.easa.part-fcl', 'us.faa.part61'],
    );
    expect(find.byTooltip('Move FAA Part 61 up'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
