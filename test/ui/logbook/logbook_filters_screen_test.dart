import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:easa_digital_log/data/database.dart';
import 'package:easa_digital_log/data/repositories/aircraft_repository.dart';
import 'package:easa_digital_log/domain/model/aircraft.dart';
import 'package:easa_digital_log/ui/logbook/logbook_filter.dart';
import 'package:easa_digital_log/ui/logbook/logbook_filters_screen.dart';
import 'package:easa_digital_log/ui/providers/database_provider.dart';
import 'package:easa_digital_log/ui/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/preferences.dart';

Aircraft _aircraft(String registration, {bool archived = false}) => Aircraft(
  registration: registration,
  manufacturer: 'Cessna',
  model: '152',
  category: AircraftCategory.aeroplane,
  engineType: EngineType.piston,
  engineCount: 1,
  operatingSurface: OperatingSurface.land,
  requiresMultiCrew: false,
  archived: archived,
);

void main() {
  Future<void> open(WidgetTester tester, List<Aircraft> aircraft) async {
    final db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    addTearDown(db.close);
    for (final a in aircraft) {
      await AircraftRepository(db).upsert(a);
    }
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          await preferencesOverride(),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const LogbookFiltersScreen(initial: LogbookFilter()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Any').at(2));
    await tester.pumpAndSettle();
    expect(find.text('Any aircraft'), findsOneWidget);
  }

  testWidgets('archived aircraft can be filtered by, in a section below the '
      'others', (tester) async {
    await open(tester, [
      _aircraft('G-AAAA', archived: true),
      _aircraft('G-ZZZZ'),
    ]);

    double top(String text) => tester.getTopLeft(find.text(text)).dy;
    expect(top('G-ZZZZ'), lessThan(top('ARCHIVED')));
    expect(top('ARCHIVED'), lessThan(top('G-AAAA')));

    await tester.tap(find.text('G-AAAA'));
    await tester.pumpAndSettle();
    expect(find.text('Any aircraft'), findsNothing);
    expect(find.text('G-AAAA'), findsOneWidget);
  });

  testWidgets('without any, there is no such section', (tester) async {
    await open(tester, [_aircraft('G-ZZZZ')]);
    expect(find.text('G-ZZZZ'), findsOneWidget);
    expect(find.text('ARCHIVED'), findsNothing);
  });
}
