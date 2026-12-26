import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:easa_digital_log/data/database.dart';
import '../../support/seed_sample_data.dart';
import 'package:easa_digital_log/ui/providers/database_provider.dart';
import 'package:easa_digital_log/ui/providers/flight_records_providers.dart';
import 'package:easa_digital_log/ui/providers/jurisdiction_projection_providers.dart';
import 'package:easa_digital_log/ui/providers/jurisdiction_providers.dart';
import 'package:easa_digital_log/ui/theme/app_theme.dart';
import 'package:easa_digital_log/ui/totals/totals_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// #56: the first widget test for this screen — proves the provider-
/// override capability actually works against a real database, jurisdiction
/// registry and aerodrome directory, not just architecturally.
void main() {
  Future<void> pumpScreen(
    WidgetTester tester, {
    Future<void> Function(AppDatabase db)? seed,
  }) async {
    tester.view.physicalSize = const Size(390, 2000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    // See aircraft_list_screen_test.dart's own note on `closeStreamsSynchronously`.
    final db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    addTearDown(db.close);
    if (seed != null) await seed(db);

    final container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(db)],
    );
    addTearDown(container.dispose);
    await tester.runAsync(() async {
      // Listened to rather than only read, since Riverpod pauses a stream
      // nobody listens to; and inside `runAsync`, so the streams start on
      // the real clock.
      container.listen(allFlightRecordsProvider, (_, _) {});
      await container.read(jurisdictionProjectionsProvider.future);
      await container.read(allFlightRecordsProvider.future);
      await container.read(primaryJurisdictionIdProvider.future);
    });

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(theme: AppTheme.light(), home: const TotalsScreen()),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'shows the no-licence empty state for a fresh install with no pilot '
    'profile',
    (tester) async {
      await pumpScreen(tester);

      expect(find.text('No licence on file yet'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('renders real, repository-backed totals once seeded', (
    tester,
  ) async {
    await pumpScreen(tester, seed: seedSampleData);

    expect(find.text('No licence on file yet'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
