import 'dart:io';

import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:easa_digital_log/data/database.dart';
import 'package:easa_digital_log/domain/repository/flight_read_repository.dart';
import 'package:easa_digital_log/io/import_formats.dart';
import 'package:easa_digital_log/ui/io/csv_file_picker.dart';
import 'package:easa_digital_log/ui/io/import_preview_screen.dart';
import 'package:easa_digital_log/ui/io/two_file_import_screen.dart';
import 'package:easa_digital_log/ui/providers/database_provider.dart';
import 'package:easa_digital_log/ui/providers/flight_records_providers.dart';
import 'package:easa_digital_log/ui/theme/app_theme.dart';
import 'package:easa_digital_log/ui/widgets/neu.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/preferences.dart';

void main() {
  PickedCsv fixture(String name) => PickedCsv(
    name: name,
    content: File('test/io/garmin/fixtures/$name').readAsStringSync(),
  );
  final aircraft = fixture('aircraft_types_sample.csv');
  final flights = fixture('logbook_entries_sample.csv');

  /// Opens the screen from a page underneath it; each tap on a "choose"
  /// button takes the next of [picks] (null: the pilot cancelled).
  Future<void> pumpScreen(WidgetTester tester, List<PickedCsv?> picks) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    addTearDown(db.close);
    final remaining = [...picks];

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          await preferencesOverride(),
          allFlightRecordsProvider.overrideWith(
            (ref) => const <FlightRecord>[],
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (_) => TwoFileImportScreen(
                      format: garminImportFormat,
                      pickCsv: ({required dialogTitle}) async =>
                          remaining.removeAt(0),
                    ),
                  ),
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String label) async {
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

  bool enabled(WidgetTester tester, String label) =>
      tester
          .widget<NeuButton>(find.widgetWithText(NeuButton, label))
          .onPressed !=
      null;

  /// The accent button is the step to do next.
  Finder step(String label, NeuButtonStyle style) => find.byWidgetPredicate(
    (w) => w is NeuButton && w.label == label && w.style == style,
  );

  testWidgets('marks the aircraft file as the first step', (tester) async {
    await pumpScreen(tester, []);

    expect(find.text('Step 1: Aircraft file'), findsOneWidget);
    expect(find.text('Step 2: Flights file'), findsOneWidget);
    expect(step('Choose aircraft file', NeuButtonStyle.accent), findsOneWidget);
    expect(step('Choose flights file', NeuButtonStyle.soft), findsOneWidget);
    expect(enabled(tester, 'Choose both files to preview'), isFalse);
  });

  testWidgets('aircraft then flights reaches the preview, and importing '
      'closes the step list', (tester) async {
    await pumpScreen(tester, [aircraft, flights]);

    await tap(tester, 'Choose aircraft file');
    expect(find.textContaining('aircraft type(s) found'), findsOneWidget);
    expect(step('Choose flights file', NeuButtonStyle.accent), findsOneWidget);
    expect(enabled(tester, 'Choose both files to preview'), isFalse);

    await tap(tester, 'Choose flights file');
    expect(find.textContaining('logbook entries found'), findsOneWidget);
    await tap(tester, 'Preview flights');
    expect(find.byType(ImportPreviewScreen), findsOneWidget);

    final acknowledge = find.byType(CheckboxListTile);
    await tester.scrollUntilVisible(
      acknowledge,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(acknowledge);
    await tester.pumpAndSettle();
    await tester.tap(acknowledge);
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(NeuButton),
        matching: find.textContaining('Import '),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Open'), findsOneWidget);
    expect(find.byType(TwoFileImportScreen), findsNothing);
    expect(find.textContaining('flight(s) imported.'), findsOneWidget);
  });

  testWidgets('the flights file can be chosen first', (tester) async {
    await pumpScreen(tester, [flights, aircraft]);

    await tap(tester, 'Choose flights file');
    expect(enabled(tester, 'Choose both files to preview'), isFalse);
    await tap(tester, 'Choose aircraft file');
    expect(enabled(tester, 'Preview flights'), isTrue);
  });

  testWidgets('a file picked in the wrong step says which step it is for', (
    tester,
  ) async {
    await pumpScreen(tester, [flights, aircraft]);

    await tap(tester, 'Choose aircraft file');
    expect(find.textContaining('the file for step 2'), findsOneWidget);
    expect(enabled(tester, 'Choose both files to preview'), isFalse);

    await tap(tester, 'Choose flights file');
    expect(find.textContaining('the file for step 1'), findsOneWidget);
  });

  testWidgets('an unrelated or empty file is refused', (tester) async {
    await pumpScreen(tester, [
      const PickedCsv(name: 'other.csv', content: 'a,b\n1,2\n'),
      const PickedCsv(name: 'empty.csv', content: 'Name,Simulator\n'),
    ]);

    await tap(tester, 'Choose aircraft file');
    expect(find.textContaining('does not look like'), findsOneWidget);
    await tap(tester, 'Choose aircraft file');
    expect(find.text('This file has no aircraft types in it.'), findsOneWidget);
  });

  testWidgets('cancelling a replacement keeps the file already chosen', (
    tester,
  ) async {
    await pumpScreen(tester, [aircraft, null]);

    await tap(tester, 'Choose aircraft file');
    await tap(tester, 'Replace file');
    expect(find.textContaining('aircraft_types_sample.csv'), findsOneWidget);
  });
}
