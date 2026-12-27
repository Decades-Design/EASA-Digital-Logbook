import 'package:drift/native.dart';
import 'package:easa_digital_log/data/database.dart';
import 'package:easa_digital_log/data/repositories/holder_address_repository.dart';
import 'package:easa_digital_log/data/repositories/licence_repository.dart';
import 'package:easa_digital_log/domain/model/calendar_date.dart';
import 'package:easa_digital_log/domain/pilot_record/holder_address.dart';
import 'package:easa_digital_log/domain/pilot_record/licence.dart';
import 'package:easa_digital_log/domain/jurisdiction/jurisdiction_registry.dart';
import 'package:easa_digital_log/domain/model/aerodrome_directory.dart';
import 'package:easa_digital_log/domain/primitives/default_primitives.dart';
import 'package:easa_digital_log/domain/projection/jurisdiction_projection.dart';
import 'package:easa_digital_log/domain/projection/projection.dart';
import 'package:easa_digital_log/domain/repository/flight_read_repository.dart';
import 'package:easa_digital_log/domain/model/flight_duration.dart';
import 'package:easa_digital_log/data/repositories/starting_totals_repository.dart';
import 'package:easa_digital_log/domain/totals/starting_totals.dart';
import 'package:easa_digital_log/ui/io/amc1_fcl050_export_screen.dart';
import 'package:easa_digital_log/ui/io/signature_pad.dart';
import 'package:easa_digital_log/ui/providers/database_provider.dart';
import 'package:easa_digital_log/ui/providers/easa_export_providers.dart';
import 'package:easa_digital_log/ui/providers/repository_providers.dart';
import 'package:easa_digital_log/ui/theme/app_theme.dart';
import 'package:easa_digital_log/ui/widgets/neu.dart';
import 'package:easa_digital_log/ui/widgets/neu_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/preferences.dart';

/// A minimal fake, same convention as `export_screen_test.dart`'s own
/// `_FakeFlightReadRepository` — this screen only ever calls `watchFlights`
/// and `watchDrafts` (via `buildAmc1Fcl050ExportPlan`), so everything else
/// is unreachable and just throws if that ever changes without this fake
/// being noticed.
class _FakeFlightReadRepository implements FlightReadRepository {
  @override
  Stream<List<ProjectedFlight>> watchFlights({
    required Projection projection,
    FlightQuery query = const FlightQuery(),
  }) => Stream.value(const []);

  @override
  Stream<List<FlightRecord>> watchDeleted() => throw UnimplementedError();

  @override
  Stream<List<FlightRecord>> watchDrafts() => Stream.value(const []);

  @override
  Stream<List<IncompleteFlightRecord>> watchIncomplete() =>
      Stream.value(const []);

  @override
  Future<ProjectedFlight?> find(
    String flightId, {
    required Projection projection,
  }) => throw UnimplementedError();

  @override
  Future<FlightRecord?> findDraft(String flightId) =>
      throw UnimplementedError();

  @override
  Future<FlightHistory?> revisionHistory(String flightId) =>
      throw UnimplementedError();
}

void main() {
  final fakeEasaProjection = JurisdictionProjection(
    registry: JurisdictionRegistry(const []),
    primitives: defaultPrimitives,
    aerodromes: AerodromeDirectory(const []),
    jurisdictionId: 'eu.easa.part-fcl',
  );

  const span = (
    from: CalendarDate(2021, 11, 4),
    to: CalendarDate(2026, 12, 20),
  );

  Future<AppDatabase> pumpScreen(
    WidgetTester tester, {
    List<Licence>? licences,
    ({CalendarDate from, CalendarDate to})? flown = span,
    StartingTotals? starting,
  }) async {
    tester.view.physicalSize = const Size(390, 2000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    for (final licence in licences ?? const <Licence>[]) {
      await LicenceRepository(db).save(licence);
    }
    await StartingTotalsRepository(db).save(starting);

    final container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        await preferencesOverride(),
        easaProjectionProvider.overrideWith((ref) async => fakeEasaProjection),
        flightDateSpanProvider.overrideWith((ref) async => flown),
        flightReadRepositoryProvider.overrideWithValue(
          _FakeFlightReadRepository(),
        ),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const Amc1Fcl050ExportScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return db;
  }

  Finder field(String label) => find.descendant(
    of: find.widgetWithText(NeuField, label),
    matching: find.byType(TextField),
  );

  bool canExport(WidgetTester tester) => ['Preview', 'Export & Seal'].every(
    (label) =>
        tester
            .widget<NeuButton>(find.widgetWithText(NeuButton, label))
            .onPressed !=
        null,
  );

  testWidgets('all dates is ready to export without picking any', (
    tester,
  ) async {
    await pumpScreen(tester);

    expect(
      find.text('Every flight, from 04-11-2021 to 20-12-2026.'),
      findsOneWidget,
    );
    expect(find.text('From'), findsNothing);
    expect(canExport(tester), isTrue);
  });

  testWidgets('an empty logbook has nothing to export', (tester) async {
    await pumpScreen(tester, flown: null);

    expect(find.text('There are no flights to export yet.'), findsOneWidget);
    expect(canExport(tester), isFalse);
  });

  testWidgets('a chosen range starts from every flight and can be typed', (
    tester,
  ) async {
    await pumpScreen(tester);
    await tester.tap(find.text('Choose dates'));
    await tester.pumpAndSettle();

    expect(find.text('04-11-2021'), findsOneWidget);
    expect(find.text('20-12-2026'), findsOneWidget);
    expect(canExport(tester), isTrue);

    await tester.enterText(field('From'), '21122026');
    await tester.pumpAndSettle();
    expect(find.textContaining('must be on or before'), findsOneWidget);
    expect(canExport(tester), isFalse);

    await tester.enterText(field('From'), '01012026');
    await tester.pumpAndSettle();
    expect(canExport(tester), isTrue);
  });

  testWidgets('addresses are optional, and each ends when the next starts', (
    tester,
  ) async {
    final db = await pumpScreen(tester);
    expect(
      find.textContaining('left blank to fill in by hand'),
      findsOneWidget,
    );

    bool canAdd() =>
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Add'))
            .onPressed !=
        null;
    Future<void> type(String label, String text) async {
      await tester.enterText(field(label), text);
      await tester.pumpAndSettle();
    }

    const address = 'Address, up to 3 lines';
    const firstStart = 'Lived here from (optional for your first address)';

    // The current address first, to show that entry order doesn't matter.
    await tester.tap(find.text('+ Add an address'));
    await tester.pumpAndSettle();
    expect(canAdd(), isFalse);
    await type(address, '2 New Road\nTown');
    expect(canAdd(), isTrue);
    await type(firstStart, '0103');
    expect(find.text('Finish this date, or clear it'), findsOneWidget);
    expect(canAdd(), isFalse);
    await type(firstStart, '01032015');
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    expect(find.text('From 01-03-2015'), findsOneWidget);

    await tester.tap(find.text('+ Add an address'));
    await tester.pumpAndSettle();
    await type(address, '1 Old Road');
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();

    expect(find.text('Until 01-03-2015'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('1 Old Road')).dy,
      lessThan(tester.getTopLeft(find.text('2 New Road, Town')).dy),
    );
    expect(
      [
        for (final row in await HolderAddressRepository(db).findAllWithIds())
          row.record,
      ],
      const [
        HolderAddress(address: '1 Old Road'),
        HolderAddress(
          address: '2 New Road\nTown',
          from: CalendarDate(2015, 3, 1),
        ),
      ],
    );

    // A second one with no start date could go either side of the first.
    await tester.tap(find.text('+ Add an address'));
    await tester.pumpAndSettle();
    await type(address, '3 Other Road');
    expect(canAdd(), isFalse);
    await type('Lived here from', '01012020');
    expect(canAdd(), isTrue);
  });

  testWidgets('a signature is drawn for the chosen dates, and changing them '
      'drops it', (tester) async {
    await pumpScreen(tester);
    await tester.tap(find.text('Draw signature'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Flights from 04-11-2021 to 20-12-2026'),
      findsOneWidget,
    );
    bool canSign() =>
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Sign'))
            .onPressed !=
        null;
    expect(canSign(), isFalse);

    final pad = find.byKey(const ValueKey('signature-pad'));
    await tester.drag(pad, const Offset(60, 20));
    await tester.pumpAndSettle();
    expect(canSign(), isTrue);
    await tester.tap(find.text('Clear'));
    await tester.pumpAndSettle();
    expect(canSign(), isFalse);

    await tester.drag(pad, const Offset(60, 20));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sign'));
    await tester.pumpAndSettle();
    expect(find.byType(SignatureView), findsOneWidget);
    expect(find.text('Remove signature'), findsOneWidget);

    await tester.tap(find.text('Choose dates'));
    await tester.pumpAndSettle();
    expect(find.byType(SignatureView), findsOneWidget); // The same dates.
    await tester.enterText(field('From'), '01012026');
    await tester.pumpAndSettle();
    expect(find.byType(SignatureView), findsNothing);
    expect(find.text('Draw signature'), findsOneWidget);
  });

  testWidgets('the EASA sheet carries the EASA number, whichever licence is '
      'primary', (tester) async {
    await pumpScreen(
      tester,
      licences: const [
        Licence(jurisdictionId: 'us.faa.part61', number: '1234567'),
        Licence(jurisdictionId: 'eu.easa.part-fcl', number: 'DE.FCL.12345'),
      ],
    );

    expect(find.text('DE.FCL.12345'), findsOneWidget);
    expect(find.text('1234567'), findsNothing);
  });

  testWidgets('starting totals say which columns they leave short, and a range '
      'they cover entirely has nothing to print', (tester) async {
    await pumpScreen(
      tester,
      starting: const StartingTotals(
        upTo: CalendarDate(2022, 12, 31),
        totalTime: FlightDuration(60000),
        byJurisdiction: {
          'eu.easa.part-fcl': {'pic': FlightDuration(50000)},
        },
      ),
    );
    expect(find.textContaining('up to 31-12-2022 are brought'), findsOneWidget);
    final short = tester.widget<NeuNote>(find.byType(NeuNote)).text;
    expect(short, contains('night landings, night, IFR, co-pilot'));
    expect(short, isNot(contains('PIC')));

    await tester.tap(find.text('Choose dates'));
    await tester.pumpAndSettle();
    expect(canExport(tester), isTrue);
    await tester.enterText(field('To'), '31122022');
    await tester.pumpAndSettle();
    expect(find.textContaining('after your starting totals'), findsOneWidget);
    expect(canExport(tester), isFalse);
    await tester.enterText(field('To'), '01012023');
    await tester.pumpAndSettle();
    expect(canExport(tester), isTrue);
  });
}
