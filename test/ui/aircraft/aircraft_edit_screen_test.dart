import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:easa_digital_log/data/database.dart';
import 'package:easa_digital_log/data/repositories/aircraft_repository.dart';
import 'package:easa_digital_log/data/repositories/flight_repository_drift.dart';
import 'package:easa_digital_log/data/repositories/licence_repository.dart';
import 'package:easa_digital_log/domain/model/aircraft.dart';
import 'package:easa_digital_log/domain/model/flight.dart';
import 'package:easa_digital_log/domain/model/incomplete_flight.dart';
import 'package:easa_digital_log/domain/pilot_record/licence.dart';
import 'package:easa_digital_log/ui/aircraft/aircraft_list_screen.dart';
import 'package:easa_digital_log/ui/entry/widgets/entry_toggle_row.dart';
import 'package:easa_digital_log/ui/providers/database_provider.dart';
import 'package:easa_digital_log/ui/theme/app_theme.dart';
import 'package:easa_digital_log/ui/widgets/neu_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/preferences.dart';

const _easa = 'eu.easa.part-fcl';
const _faa = 'us.faa.part61';

Aircraft _aircraft([
  Map<String, Set<AircraftQualification>> requirements = const {},
]) => Aircraft(
  registration: 'D-EABC',
  manufacturer: 'Piper',
  model: 'PA-28',
  category: AircraftCategory.aeroplane,
  engineType: EngineType.piston,
  engineCount: 1,
  operatingSurface: OperatingSurface.land,
  requiresMultiCrew: false,
  requiredQualifications: requirements,
);

void main() {
  late AppDatabase db;

  /// Opens D-EABC from the aircraft list, for a pilot holding [licences].
  Future<void> open(
    WidgetTester tester, {
    required List<String> licences,
    Map<String, Set<AircraftQualification>> requirements = const {},
  }) async {
    tester.view.physicalSize = const Size(390, 4000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    addTearDown(db.close);
    for (final id in licences) {
      await LicenceRepository(db).save(Licence(jurisdictionId: id));
    }
    await AircraftRepository(db).upsert(_aircraft(requirements));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          await preferencesOverride(),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const AircraftListScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('D-EABC'));
    await tester.pumpAndSettle();
  }

  Future<void> toggle(WidgetTester tester, String label) async {
    await tester.tap(
      find.descendant(
        of: find.widgetWithText(EntryToggleRow, label),
        matching: find.byType(Switch),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String label) async {
    await tester.tap(find.text(label).last);
    await tester.pumpAndSettle();
  }

  Future<Map<String, Set<AircraftQualification>>> stored() async =>
      (await AircraftRepository(
        db,
      ).watchAll().first).single.aircraft.requiredQualifications;

  testWidgets('shows the requirements of every licence held, with nothing to '
      'switch on first', (tester) async {
    await open(tester, licences: [_easa, _faa]);

    expect(find.textContaining('Configured for'), findsNothing);
    expect(find.text('Tailwheel (TW)'), findsOneWidget);
    expect(find.text('High performance'), findsOneWidget);

    // Requirements given for one licence, nothing said about the other.
    await toggle(tester, 'Tailwheel (TW)');
    await tap(tester, 'Save');
    expect(find.textContaining('turned on for FAA Part 61.'), findsOneWidget);
    await tap(tester, 'Not sure');
    await tap(tester, 'Continue');

    expect(await stored(), {
      _easa: {AircraftQualification.easaTailwheel},
    });
    expect(find.text('FAA requirements not confirmed'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('whether it is certificated as single-engine, Article 2(8c)', () {
    final question = find.textContaining('certificated as a single-engine');

    Future<void> makeHybrid(WidgetTester tester) async {
      await tap(tester, 'Piston');
      await tap(tester, 'Hybrid (piston and electric)');
    }

    testWidgets('is asked about a hybrid, and not once it has a type rating', (
      tester,
    ) async {
      await open(tester, licences: [_easa], requirements: {_easa: {}});
      expect(question, findsNothing);
      await makeHybrid(tester);
      expect(question, findsOneWidget);
      await tap(tester, 'Yes');

      final typeRating = find.descendant(
        of: find.widgetWithText(NeuTextField, 'Type rating (optional)'),
        matching: find.byType(TextField),
      );
      await tester.enterText(typeRating, 'X1');
      await tester.pumpAndSettle();
      expect(question, findsNothing);
      await tester.enterText(typeRating, '');
      await tester.pumpAndSettle();

      await tap(tester, 'Save');
      final saved = (await AircraftRepository(
        db,
      ).watchAll().first).single.aircraft;
      expect(saved.engineType, EngineType.hybrid);
      expect(saved.certificatedSingleEngine, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('is not asked of a pilot with no EASA licence', (tester) async {
      await open(tester, licences: [_faa], requirements: {_faa: {}});
      await makeHybrid(tester);
      expect(question, findsNothing);
    });
  });

  testWidgets('nothing required is stored only once the pilot says so', (
    tester,
  ) async {
    await open(tester, licences: [_easa, _faa]);
    // On and off again by mistake is not an answer.
    await toggle(tester, 'High performance');
    await toggle(tester, 'High performance');
    await tap(tester, 'Save');
    expect(
      find.textContaining('for EASA Part-FCL or FAA Part 61.'),
      findsOneWidget,
    );
    await tap(tester, 'Nothing required');

    // Straight back to the list: no past flight is checked differently.
    expect(await stored(), {
      _easa: <AircraftQualification>{},
      _faa: <AircraftQualification>{},
    });
    expect(find.textContaining('not confirmed'), findsNothing);

    // Answered once, not asked again.
    await tap(tester, 'D-EABC');
    await tap(tester, 'Save');
    expect(find.text('Nothing required?'), findsNothing);
    expect(find.byType(AircraftListScreen), findsOneWidget);
  });

  testWidgets('normally flown with two pilots is asked only where the '
      'certification does not say so already', (tester) async {
    const normally = 'Normally flown with two pilots';
    Future<Aircraft> saved() async =>
        (await AircraftRepository(db).watchAll().first).single.aircraft;
    await open(tester, licences: []);
    await toggle(tester, normally);
    await tap(tester, 'Save');
    expect((await saved()).usuallyTwoPilots, isTrue);

    await tap(tester, 'D-EABC');
    await toggle(tester, 'Multi-pilot certification');
    expect(find.text(normally), findsNothing);
    await tap(tester, 'Save');
    expect((await saved()).requiresMultiCrew, isTrue);
    expect((await saved()).usuallyTwoPilots, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'type codes are stored in capitals, as a type rating on a licence '
    'is, and a second tap on Save leaves the list open',
    (tester) async {
      await open(tester, licences: []);
      for (final (label, code) in [
        ('ICAO type (optional)', 'c510'),
        ('Type rating (optional)', 'c510/c525'),
      ]) {
        await tester.enterText(
          find.descendant(
            of: find.widgetWithText(NeuTextField, label),
            matching: find.byType(TextField),
          ),
          code,
        );
      }
      await tester.tap(find.text('Save'));
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(find.byType(AircraftListScreen), findsOneWidget);
      final saved = (await AircraftRepository(
        db,
      ).watchAll().first).single.aircraft;
      expect(saved.icaoTypeDesignator, 'C510');
      expect(saved.typeRatingDesignator, 'C510/C525');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('dismissing the question saves nothing', (tester) async {
    await open(tester, licences: [_faa]);
    await tap(tester, 'Save');
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(find.text('Edit aircraft'), findsOneWidget);
    expect(await stored(), isEmpty);
  });

  testWidgets('what is stored for a licence no longer held is kept but not '
      'shown', (tester) async {
    await open(
      tester,
      licences: [_easa],
      requirements: {
        _easa: {},
        _faa: {AircraftQualification.faaComplex},
      },
    );
    expect(find.text('Complex'), findsNothing);
    await toggle(tester, 'EFIS');
    await tap(tester, 'Save');
    await tap(tester, 'Continue');

    expect(await stored(), {
      _easa: {AircraftQualification.easaElectronicFlightInstrumentSystem},
      _faa: {AircraftQualification.faaComplex},
    });
  });

  testWidgets('with no licence yet, says where to add one', (tester) async {
    await open(tester, licences: []);
    expect(find.textContaining('Add your licence in Settings'), findsOneWidget);
    await tap(tester, 'Save');
    expect(await stored(), isEmpty);
    expect(find.text('Edit aircraft'), findsNothing);
  });

  testWidgets('asks an FAA pilot for the airworthiness certificate, and warns '
      'before past times change', (tester) async {
    await open(tester, licences: [_faa], requirements: {_faa: {}});
    Future<AirworthinessBasis?> basis() async => (await AircraftRepository(
      db,
    ).watchAll().first).single.aircraft.airworthinessBasis;
    Future<void> choose(String from, String to) async {
      await tap(tester, from);
      await tap(tester, to);
    }

    await choose('Not recorded', 'None of these, cannot be logged');
    await tap(tester, 'Save');
    expect(find.textContaining('no longer count towards'), findsOneWidget);
    await tap(tester, 'Cancel');
    expect(await basis(), isNull);
    await tap(tester, 'Save');
    await tap(tester, 'Continue');
    expect(await basis(), AirworthinessBasis.notQualifying);

    // Taking the answer back changes past times the other way.
    await tap(tester, 'D-EABC');
    await choose('None of these, cannot be logged', 'Not recorded');
    await tap(tester, 'Save');
    expect(find.textContaining('will count towards'), findsOneWidget);
    await tap(tester, 'Continue');
    expect(await basis(), isNull);

    // An ordinary certificate changes nothing, so it is not asked about.
    await tap(tester, 'D-EABC');
    await choose('Not recorded', 'US registered, certificated');
    await tap(tester, 'Save');
    expect(find.byType(AircraftListScreen), findsOneWidget);
    expect(await basis(), AirworthinessBasis.usRegistryStandardOrSpecial);
    expect(tester.takeException(), isNull);
  });

  testWidgets('does not ask an EASA-only pilot for the FAA certificate', (
    tester,
  ) async {
    await open(tester, licences: [_easa]);
    expect(find.text('Logging time (FAA)'), findsNothing);
  });

  for (final licences in [
    [_easa, _faa],
    <String>[],
  ]) {
    testWidgets('saving a full aircraft unchanged loses nothing, with '
        '${licences.length} licences', (tester) async {
      await open(tester, licences: licences);
      final repository = AircraftRepository(db);
      final id = (await repository.findIdByRegistration('D-EABC'))!;
      final full =
          _aircraft({
            _easa: {AircraftQualification.easaTailwheel},
            _faa: {AircraftQualification.faaComplex},
          }).copyWith(
            icaoTypeDesignator: 'P28A',
            category: AircraftCategory.helicopter,
            engineType: EngineType.turboprop,
            engineCount: 2,
            operatingSurface: OperatingSurface.sea,
            requiresMultiCrew: true,
            typeRatingDesignator: 'PA28',
            airworthinessBasis: AirworthinessBasis.notQualifying,
            archived: true,
          );
      await repository.upsert(full, id: id);
      // Reopened, so that the form starts from the full record.
      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pumpAndSettle();
      await tester.tap(find.text('D-EABC'));
      await tester.pumpAndSettle();
      await tap(tester, 'Save');
      expect(find.byType(AircraftListScreen), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
      expect(await repository.find(id), full);
      expect(tester.takeException(), isNull);
    });
  }

  Future<bool> isStored() async =>
      (await db.select(db.aircraftsTable).get()).isNotEmpty;

  testWidgets('an aircraft nothing uses is deleted once confirmed', (
    tester,
  ) async {
    await open(tester, licences: [_easa]);
    await tap(tester, 'Delete this aircraft');
    expect(find.text('Delete D-EABC?'), findsOneWidget);
    await tap(tester, 'Cancel');
    expect(await isStored(), isTrue);

    await tap(tester, 'Delete this aircraft');
    await tap(tester, 'Delete');
    expect(await isStored(), isFalse);
    expect(find.byType(AircraftListScreen), findsOneWidget);
    expect(find.text('D-EABC'), findsNothing);
  });

  testWidgets('one in use says what uses it, and offers to archive it', (
    tester,
  ) async {
    await open(tester, licences: [_easa]);
    await DriftFlightRepository(db).applyImportBatch(
      sourceLabel: 'test',
      flights: const [],
      incomplete: const [
        IncompleteFlight(aircraftRegistration: 'D-EABC', route: []),
      ],
    );
    await tap(tester, 'Delete this aircraft');
    expect(find.text('D-EABC can’t be deleted'), findsOneWidget);
    expect(
      find.textContaining('1 imported entry that still needs information'),
      findsOneWidget,
    );
    await tap(tester, 'Archive');
    expect((await db.select(db.aircraftsTable).get()).single.archived, isTrue);

    // Already archived, so there is nothing else to offer.
    await tester.tap(find.text('D-EABC'));
    await tester.pumpAndSettle();
    await tap(tester, 'Delete this aircraft');
    expect(find.text('D-EABC can’t be deleted'), findsOneWidget);
    expect(find.text('Archive'), findsNothing);
    await tap(tester, 'Close');
    expect(await isStored(), isTrue);
  });
}
