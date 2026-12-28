import 'package:easa_digital_log/ui/currency/not_covered.dart';
import 'package:easa_digital_log/ui/preferences/app_preferences.dart';
import 'package:easa_digital_log/ui/settings/about_logbook_screen.dart';
import 'package:easa_digital_log/ui/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/preferences.dart';
import '../../support/real_fonts.dart';

void main() {
  setUpAll(loadAppFonts);

  Future<void> start(WidgetTester tester, Map<String, Object> settings) async {
    tester.view.physicalSize = const Size(390, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        // A new scope each time, as on a new start of the app.
        key: UniqueKey(),
        overrides: [await preferencesOverride(settings)],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const AboutLogbookGate(child: Text('the app')),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('is shown before the app until accepted, and not again', (
    tester,
  ) async {
    await start(tester, const {});
    expect(find.text('the app'), findsNothing);
    await tester.tap(find.text('I understand'));
    await tester.pumpAndSettle();
    expect(find.text('the app'), findsOneWidget);

    await start(tester, const {aboutLogbookAcceptedKey: aboutLogbookVersion});
    expect(find.text('the app'), findsOneWidget);
  });

  testWidgets('is shown again once its version is raised', (tester) async {
    await start(tester, const {
      aboutLogbookAcceptedKey: aboutLogbookVersion - 1,
    });
    expect(find.text('the app'), findsNothing);
  });

  testWidgets(
    'names every rule not covered, and those that are, by authority',
    (tester) async {
      await start(tester, const {});
      for (final item in notCovered.values.expand((items) => items)) {
        expect(find.text(item), findsWidgets, reason: item);
      }
      expect(find.text('EASA Part-FCL'), findsNWidgets(2));
      expect(find.text('FAA Part 61'), findsNWidgets(2));
      expect(find.text('Passenger recency (FCL.060(b)(1))'), findsOneWidget);
      expect(find.textContaining('{'), findsNothing);
    },
  );
}
