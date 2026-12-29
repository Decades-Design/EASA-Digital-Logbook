import 'dart:io';

import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:easa_digital_log/data/app_database_bootstrap.dart';
import 'package:easa_digital_log/data/database.dart';
import 'package:easa_digital_log/data/logbook_storage_io.dart';
import 'package:easa_digital_log/domain/repository/flight_read_repository.dart';
import 'package:easa_digital_log/main.dart';
import 'package:easa_digital_log/ui/preferences/app_preferences.dart';
import 'package:easa_digital_log/ui/providers/flight_records_providers.dart';
import 'package:easa_digital_log/ui/settings/pilot_record_screen.dart';
import 'package:easa_digital_log/ui/settings/settings_screen.dart';
import 'package:easa_digital_log/ui/shell/app_shell.dart';
import 'package:easa_digital_log/ui/widgets/neu_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/seed_sample_data.dart';

/// Starts the app the way `main()` does. Every other widget test builds its
/// own single `ProviderScope`, so none of them can notice the real one being
/// wired so that no screen reaches the database.
void main() {
  Future<List<FlightRecord>> startApp(
    WidgetTester tester, {
    required bool seeded,
  }) async {
    SharedPreferences.setMockInitialValues({
      aboutLogbookAcceptedKey: aboutLogbookVersion,
      welcomeFinishedKey: true,
    });
    // The shell builds every tab, and Settings asks for the app version.
    PackageInfo.setMockInitialValues(
      appName: 'Quillog',
      packageName: 'test',
      version: '1.0.0',
      buildNumber: '1',
      buildSignature: '',
    );
    final prefs = await SharedPreferences.getInstance();
    final support = Directory.systemTemp.createTempSync('root_app_test');
    addTearDown(() => support.deleteSync(recursive: true));
    final db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    addTearDown(db.close);
    if (seeded) {
      await seedSampleData(db);
    }

    late List<FlightRecord> records;
    await tester.runAsync(() async {
      await tester.pumpWidget(
        RootApp(
          prefs: prefs,
          bootstrap: () async => DatabaseBootstrapReady(
            db,
            storage: FileLogbookStorage(
              File('${support.path}/unused.sqlite'),
              support,
            ),
          ),
        ),
      );
      // Bootstrap finishes on the real clock (it writes a snapshot file).
      for (var i = 0; i < 100 && !tester.any(find.byType(AppShell)); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await tester.pump();
      }
      final container = ProviderScope.containerOf(
        tester.element(find.byType(AppShell)),
      );
      records = await container.read(allFlightRecordsProvider.future);
    });
    await tester.pump();

    expect(find.text('Logbook could not be loaded'), findsNothing);
    return records;
  }

  testWidgets('a fresh install opens on an empty logbook, not an error', (
    tester,
  ) async {
    expect(await startApp(tester, seeded: false), isEmpty);
    expect(find.byType(AddLicenceButton), findsOneWidget);
  });

  testWidgets('a database that already holds flights opens on them', (
    tester,
  ) async {
    expect(await startApp(tester, seeded: true), isNotEmpty);
    expect(find.byType(AddLicenceButton), findsNothing);
  });

  testWidgets('a date format chosen in Settings reaches the other screens', (
    tester,
  ) async {
    await startApp(tester, seeded: false);
    await tester.tap(find.text('Settings').last);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('DD-MM-YYYY'),
      200,
      scrollable: find
          .descendant(
            of: find.byType(SettingsScreen),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('DD-MM-YYYY'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('YYYY-MM-DD').last);
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Your details, ratings and medicals'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Your details, ratings and medicals'));
    await tester.pumpAndSettle();
    final dateOfBirth = find.descendant(
      of: find.widgetWithText(NeuField, 'Date of birth'),
      matching: find.byType(TextField),
    );
    expect(
      tester.widget<TextField>(dateOfBirth).decoration!.hintText,
      'YYYY-MM-DD',
    );
    await tester.enterText(dateOfBirth, '19900203');
    expect(find.text('1990-02-03'), findsOneWidget);
  });

  testWidgets('storage that cannot be reached says why, and can be tried '
      'again', (tester) async {
    SharedPreferences.setMockInitialValues({});
    var attempts = 0;
    await tester.pumpWidget(
      RootApp(
        prefs: await SharedPreferences.getInstance(),
        bootstrap: () async {
          attempts++;
          return const DatabaseBootstrapUnavailable('Open in another tab.');
        },
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Open in another tab.'), findsOneWidget);
    expect(find.textContaining('backup'), findsNothing);
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(attempts, 2);
  });
}
