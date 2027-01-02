import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:easa_digital_log/domain/pilot_record/licence.dart';
import 'package:easa_digital_log/data/repositories/licence_repository.dart';
import 'package:easa_digital_log/data/database.dart';
import 'package:easa_digital_log/data/repositories/held_rating_repository.dart';
import 'package:easa_digital_log/data/repositories/medical_certificate_repository.dart';
import 'package:easa_digital_log/data/repositories/pilot_profile_repository.dart';
import 'package:easa_digital_log/domain/model/calendar_date.dart';
import 'package:easa_digital_log/domain/pilot_record/held_rating.dart';
import 'package:easa_digital_log/domain/pilot_record/medical_certificate.dart';
import 'package:easa_digital_log/domain/pilot_record/pilot_profile.dart';
import 'package:easa_digital_log/ui/providers/database_provider.dart';
import 'package:easa_digital_log/ui/settings/pilot_record_screen.dart';
import 'package:easa_digital_log/ui/theme/app_theme.dart';
import 'package:easa_digital_log/ui/widgets/neu.dart';
import 'package:easa_digital_log/ui/widgets/neu_field.dart';
import 'package:easa_digital_log/ui/widgets/date_format.dart';
import 'package:easa_digital_log/data/repositories/holder_address_repository.dart';
import 'package:easa_digital_log/domain/pilot_record/holder_address.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/preferences.dart';

void main() {
  Future<AppDatabase> pumpScreen(
    WidgetTester tester, {
    Future<void> Function(AppDatabase db)? seed,
  }) async {
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    // An asset cached by the test before would never finish loading in this one.
    rootBundle.clear();
    final db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    addTearDown(db.close);
    if (seed != null) await seed(db);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          await preferencesOverride(),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const PilotRecordScreen(),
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

  Future<void> choose(WidgetTester tester, String label, String option) async {
    await tester.tap(
      find.byWidgetPredicate((w) => w is NeuMenuField && w.label == label).last,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(option).last);
    await tester.pumpAndSettle();
  }

  NeuButton button(WidgetTester tester, String label) =>
      tester.widget(find.widgetWithText(NeuButton, label));

  Future<void> saveProfile(WidgetTester tester) async {
    await tester.enterText(field('Date of birth'), '03021990');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save details'));
    await tester.pumpAndSettle();
  }

  /// Opens the form for a licence that is held.
  Future<void> openLicenceForm(WidgetTester tester, String authority) async {
    await tester.tap(find.text('+ Add a licence'));
    await tester.pumpAndSettle();
    await choose(tester, 'Do you hold this licence?', 'Yes');
    await choose(tester, 'Authority', authority);
  }

  Future<void> addLicence(
    WidgetTester tester,
    String authority, {
    String? number,
    String? basedOn,
  }) async {
    await openLicenceForm(tester, authority);
    if (number != null) {
      await tester.enterText(field('Licence number (optional)'), number);
      await tester.pumpAndSettle();
    }
    if (basedOn != null) {
      await choose(tester, 'Issued under §61.75?', 'Yes, from $basedOn');
    }
    await tester.tap(find.widgetWithText(FilledButton, 'Add'));
    await tester.pumpAndSettle();
  }

  Finder inLicence(String jurisdictionId, Finder matching) => find.descendant(
    of: find.byKey(ValueKey(jurisdictionId)),
    matching: matching,
  );

  testWidgets('an EASA licence and an FAA certificate based on it each hold '
      'their own ratings', (tester) async {
    final db = await pumpScreen(tester);
    final licences = LicenceRepository(db);

    await addLicence(tester, 'EASA Part-FCL', number: 'DE.FCL.12345');
    await addLicence(tester, 'FAA Part 61', basedOn: 'EASA Part-FCL');

    expect(await licences.findAll(), const [
      Licence(jurisdictionId: 'eu.easa.part-fcl', number: 'DE.FCL.12345'),
      Licence(
        jurisdictionId: 'us.faa.part61',
        basedOnJurisdictionId: 'eu.easa.part-fcl',
      ),
    ]);
    expect(
      find.text('Issued under §61.75, based on your EASA Part-FCL licence'),
      findsOneWidget,
    );
    // §61.75(a): always a private certificate, so there is nothing to ask.
    await tester.tap(find.byTooltip('Edit FAA Part 61'));
    await tester.pumpAndSettle();
    expect(find.text('Type of licence'), findsNothing);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('DE.FCL.12345 · primary'), findsOneWidget);
    expect(find.text('+ Add a licence'), findsNothing);

    await tester.tap(inLicence('us.faa.part61', find.text('+ Add a rating')));
    await tester.pumpAndSettle();
    await choose(tester, 'Kind', 'Class rating');
    await choose(tester, 'Class', 'ASEL');
    await tester.enterText(field('Issued or last revalidated'), '10012025');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Add'));
    await tester.pumpAndSettle();
    expect(inLicence('us.faa.part61', find.text('ASEL')), findsOneWidget);
    expect(inLicence('eu.easa.part-fcl', find.text('ASEL')), findsNothing);

    // Edited in place, not added a second time.
    await tester.tap(find.text('ASEL'));
    await tester.pumpAndSettle();
    await choose(tester, 'Class', 'AMEL');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    final rating = (await HeldRatingRepository(db).findAll()).single;
    expect(rating.designator, 'AMEL');
    expect(rating.jurisdictionId, 'us.faa.part61');
    expect(rating.issueDate, const CalendarDate(2025, 1, 10));

    await tester.tap(find.byTooltip('Edit FAA Part 61'));
    await tester.pumpAndSettle();
    await tester.enterText(field('Licence number (optional)'), '1234567');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect((await licences.findAll()).last.number, '1234567');
    expect(
      (await licences.findAll()).last.basedOnJurisdictionId,
      'eu.easa.part-fcl',
    );

    await tester.tap(find.byTooltip('Remove FAA Part 61'));
    await tester.pumpAndSettle();
    expect(find.textContaining('removes the 1 rating'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Remove'));
    await tester.pumpAndSettle();
    expect(
      (await licences.findAll()).single.jurisdictionId,
      'eu.easa.part-fcl',
    );
    expect(await HeldRatingRepository(db).findAll(), isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an instrument rating on a §61.75 certificate asks where it came '
      'from, and nowhere else', (tester) async {
    final db = await pumpScreen(tester);
    await addLicence(tester, 'EASA Part-FCL');
    await addLicence(tester, 'FAA Part 61', basedOn: 'EASA Part-FCL');

    await tester.tap(inLicence('us.faa.part61', find.text('+ Add a rating')));
    await tester.pumpAndSettle();
    await choose(tester, 'Kind', 'Instrument rating');
    await tester.enterText(field('Issued or last revalidated'), '10012025');
    await tester.pumpAndSettle();
    FilledButton add() =>
        tester.widget(find.widgetWithText(FilledButton, 'Add'));
    expect(add().onPressed, isNull, reason: 'never assumed');
    await choose(tester, 'It came from', 'The FAA practical test');
    await tester.tap(find.widgetWithText(FilledButton, 'Add'));
    await tester.pumpAndSettle();
    final ratings = HeldRatingRepository(db);
    expect(
      (await ratings.findAll()).single.designator,
      HeldRating.faaTestedInstrumentRating,
    );

    await tester.tap(find.text(HeldRating.faaTestedInstrumentRating));
    await tester.pumpAndSettle();
    await choose(tester, 'It came from', 'My EASA Part-FCL rating');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect((await ratings.findAll()).single.designator, 'IR');

    await tester.tap(find.byTooltip('Edit FAA Part 61'));
    await tester.pumpAndSettle();
    await choose(tester, 'Issued under §61.75?', 'No, or converted (BASA)');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(
      (await LicenceRepository(db).findAll()).last.basedOnJurisdictionId,
      isNull,
    );
    expect(find.textContaining('Issued under §61.75'), findsNothing);
    await tester.tap(find.text('IR'));
    await tester.pumpAndSettle();
    expect(
      find.byWidgetPredicate(
        (w) => w is NeuMenuField && w.label == 'It came from',
      ),
      findsNothing,
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect((await ratings.findAll()).single.designator, 'IR');
    expect(tester.takeException(), isNull);
  });

  testWidgets('an FAA certificate that stands on its own asks for its level by '
      'the FAA names, and holds a second-in-command type rating', (
    tester,
  ) async {
    final db = await pumpScreen(tester);
    await openLicenceForm(tester, 'FAA Part 61');
    await choose(tester, 'Type of licence', 'Airline transport (ATP)');
    await tester.tap(find.widgetWithText(FilledButton, 'Add'));
    await tester.pumpAndSettle();
    expect(
      (await LicenceRepository(db).findAll()).single.level,
      LicenceLevel.atpl,
    );
    expect(find.textContaining('Airline transport (ATP)'), findsOneWidget);

    await tester.tap(find.text('+ Add a rating'));
    await tester.pumpAndSettle();
    await choose(tester, 'Kind', 'Type rating (second in command)');
    await tester.enterText(field('Type, e.g. A320'), 'ce-500');
    await tester.enterText(field('Issued or last revalidated'), '10012025');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Add'));
    await tester.pumpAndSettle();
    final rating = (await HeldRatingRepository(db).findAll()).single;
    expect(rating.kind, HeldRatingKind.secondInCommandTypeRating);
    expect(rating.designator, 'CE-500');
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'a licence in training asks which one it will be, takes a medical '
    'but no ratings, and becomes a held one without adding it again',
    (tester) async {
      final db = await pumpScreen(tester);
      final add = find.widgetWithText(FilledButton, 'Add');
      await tester.tap(find.text('+ Add a licence'));
      await tester.pumpAndSettle();
      await choose(tester, 'Authority', 'EASA Part-FCL');
      // Nobody has said whether it is held.
      expect(tester.widget<FilledButton>(add).onPressed, isNull);
      await choose(
        tester,
        'Do you hold this licence?',
        'Not yet, in training or planned',
      );
      expect(field('Licence number (optional)'), findsNothing);
      expect(tester.widget<FilledButton>(add).onPressed, isNull);
      await choose(tester, 'Which licence will it be?', 'Private (PPL)');
      await tester.tap(add);
      await tester.pumpAndSettle();
      const training = Licence(
        jurisdictionId: 'eu.easa.part-fcl',
        held: false,
        level: LicenceLevel.ppl,
      );
      expect(await LicenceRepository(db).findAll(), [training]);
      expect(find.textContaining('in training or planned'), findsOneWidget);
      expect(find.text('+ Add a rating'), findsNothing);
      expect(find.text('+ Add a medical'), findsOneWidget);

      // The skill test is passed.
      await tester.tap(find.byTooltip('Edit EASA Part-FCL'));
      await tester.pumpAndSettle();
      await choose(tester, 'Do you hold this licence?', 'Yes');
      await tester.enterText(
        field('Licence number (optional)'),
        'DE.FCL.12345',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();
      expect(await LicenceRepository(db).findAll(), [
        training.copyWith(held: true, number: 'DE.FCL.12345'),
      ]);
      expect(find.text('+ Add a rating'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('a menu opens from anywhere in its box, not only its text', (
    tester,
  ) async {
    await pumpScreen(tester);
    await tester.tap(find.text('+ Add a licence'));
    await tester.pumpAndSettle();
    final box = tester.getRect(
      find.descendant(
        of: find.widgetWithText(NeuField, 'Authority'),
        matching: find.byType(NeuWell),
      ),
    );
    await tester.tapAt(box.topCenter + const Offset(0, 4));
    await tester.pumpAndSettle();
    expect(find.text('FAA Part 61'), findsOneWidget);
    expect(box.height, lessThanOrEqualTo(48));
  });

  testWidgets('saves a profile, leaving what was not entered unset', (
    tester,
  ) async {
    final db = await pumpScreen(tester);
    expect(button(tester, 'Save details').onPressed, isNull);

    await saveProfile(tester);

    expect(
      await PilotProfileRepository(db).find(),
      const PilotProfile(dateOfBirth: CalendarDate(1990, 2, 3)),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('rejects a date that does not exist', (tester) async {
    await pumpScreen(tester);
    await tester.enterText(field('Date of birth'), '30021990');
    await tester.pumpAndSettle();

    expect(find.text('Not a valid date'), findsOneWidget);
    expect(button(tester, 'Save details').onPressed, isNull);
  });

  testWidgets('an EASA rating cannot be added without its expiry; removing it '
      'asks first', (tester) async {
    final db = await pumpScreen(tester);
    await saveProfile(tester);

    await addLicence(tester, 'EASA Part-FCL');
    await tester.tap(find.text('+ Add a rating'));
    await tester.pumpAndSettle();
    await choose(tester, 'Kind', 'Class rating');
    await choose(tester, 'Class', 'SEP(land)');
    await tester.enterText(field('Issued or last revalidated'), '10012025');
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Add'))
          .onPressed,
      isNull,
    );

    await tester.enterText(field('Expires'), '31012027');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Add'));
    await tester.pumpAndSettle();

    expect(await HeldRatingRepository(db).findAll(), const [
      HeldRating(
        kind: HeldRatingKind.classRating,
        designator: 'SEP(land)',
        jurisdictionId: 'eu.easa.part-fcl',
        issueDate: CalendarDate(2025, 1, 10),
        expiryDate: CalendarDate(2027, 1, 31),
      ),
    ]);

    await tester.tap(find.byTooltip('Remove SEP(land)'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Remove'));
    await tester.pumpAndSettle();
    expect(await HeldRatingRepository(db).findAll(), isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('saves the type of an EASA licence', (tester) async {
    final db = await pumpScreen(tester);
    await openLicenceForm(tester, 'EASA Part-FCL');
    await choose(tester, 'Type of licence', 'Private (PPL)');
    await tester.tap(find.widgetWithText(FilledButton, 'Add'));
    await tester.pumpAndSettle();

    expect(await LicenceRepository(db).findAll(), const [
      Licence(jurisdictionId: 'eu.easa.part-fcl', level: LicenceLevel.ppl),
    ]);
    expect(find.textContaining('Private (PPL)'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a LAPL needs its issue date, and takes only its own classes, '
      'without an expiry', (tester) async {
    final db = await pumpScreen(tester);
    await openLicenceForm(tester, 'EASA Part-FCL');
    expect(field('LAPL issued'), findsNothing);
    await choose(tester, 'Type of licence', 'Light aircraft (LAPL)');
    final add = find.widgetWithText(FilledButton, 'Add');
    expect(tester.widget<FilledButton>(add).onPressed, isNull);
    await tester.enterText(field('LAPL issued'), '10012025');
    await tester.pumpAndSettle();
    await tester.tap(add);
    await tester.pumpAndSettle();
    expect(await LicenceRepository(db).findAll(), const [
      Licence(
        jurisdictionId: 'eu.easa.part-fcl',
        level: LicenceLevel.lapl,
        issueDate: CalendarDate(2025, 1, 10),
        heldHigherLicence: false,
      ),
    ]);

    await tester.tap(find.text('+ Add a rating'));
    await tester.pumpAndSettle();
    await choose(tester, 'Kind', 'Class rating');
    expect(field('Expires'), findsNothing);
    await choose(tester, 'Class', 'TMG');
    await tester.enterText(field('Issued'), '10012025');
    await tester.pumpAndSettle();
    await tester.tap(add);
    await tester.pumpAndSettle();
    expect(await HeldRatingRepository(db).findAll(), const [
      HeldRating(
        kind: HeldRatingKind.classRating,
        designator: 'TMG',
        jurisdictionId: 'eu.easa.part-fcl',
        issueDate: CalendarDate(2025, 1, 10),
      ),
    ]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('towing is a rating with a kind for EASA and one endorsement for '
      'the FAA', (tester) async {
    final db = await pumpScreen(tester);
    await addLicence(tester, 'EASA Part-FCL');
    await addLicence(tester, 'FAA Part 61');
    for (final (authority, kind, name) in [
      ('eu.easa.part-fcl', 'Towing rating', 'Banner towing'),
      ('us.faa.part61', 'Towing endorsement', null),
    ]) {
      await tester.tap(inLicence(authority, find.text('+ Add a rating')));
      await tester.pumpAndSettle();
      await choose(tester, 'Kind', kind);
      if (name != null) await choose(tester, 'For', name);
      await tester.enterText(field('Issued'), '10012025');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Add'));
      await tester.pumpAndSettle();
    }
    expect(
      {
        for (final r in await HeldRatingRepository(db).findAll())
          (r.jurisdictionId, r.kind, r.designator, r.expiryDate),
      },
      {
        ('eu.easa.part-fcl', HeldRatingKind.towingRating, 'Banner', null),
        ('us.faa.part61', HeldRatingKind.towingRating, 'Glider', null),
      },
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a language needs a level, and an expiry unless it is level 6', (
    tester,
  ) async {
    final db = await pumpScreen(tester);
    await addLicence(tester, 'EASA Part-FCL');
    await tester.tap(find.text('+ Add a rating'));
    await tester.pumpAndSettle();
    await choose(tester, 'Kind', 'Language proficiency');
    await tester.enterText(field('Language, e.g. English'), 'English');
    await tester.enterText(field('Issued or last revalidated'), '10012025');
    await tester.pumpAndSettle();
    VoidCallback? add() => tester
        .widget<FilledButton>(find.widgetWithText(FilledButton, 'Add'))
        .onPressed;
    expect(add(), isNull);
    await choose(tester, 'Level', 'Level 4, operational');
    expect(add(), isNull);
    await choose(tester, 'Level', 'Level 6, expert');
    expect(find.text('Expires'), findsNothing);
    await tester.tap(find.widgetWithText(FilledButton, 'Add'));
    await tester.pumpAndSettle();

    expect(await HeldRatingRepository(db).findAll(), const [
      HeldRating(
        kind: HeldRatingKind.languageProficiency,
        designator: 'English',
        jurisdictionId: 'eu.easa.part-fcl',
        issueDate: CalendarDate(2025, 1, 10),
        languageProficiencyLevel: 6,
      ),
    ]);
    expect(find.textContaining('Language proficiency level 6'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('asks for English with an IR, not with a BIR, and only until it '
      'is on file (FCL.055(d))', (tester) async {
    final db = await pumpScreen(tester);
    await addLicence(tester, 'EASA Part-FCL');
    final english = find.byWidgetPredicate(
      (w) => w is NeuMenuField && w.label == 'English proficiency',
    );
    VoidCallback? add() => tester
        .widget<FilledButton>(find.widgetWithText(FilledButton, 'Add'))
        .onPressed;

    await tester.tap(find.text('+ Add a rating'));
    await tester.pumpAndSettle();
    await choose(tester, 'Kind', 'Instrument rating');
    await choose(tester, 'Instrument rating', 'Basic, single-engine (BIR)');
    expect(english, findsNothing);
    await choose(tester, 'Instrument rating', 'Instrument rating (IR)');
    expect(english, findsOneWidget);
    await tester.enterText(field('Issued or last revalidated'), '10012025');
    await tester.enterText(field('Expires'), '31012026');
    await tester.pumpAndSettle();
    // It can wait, but not half filled in.
    expect(add(), isNotNull);
    await choose(tester, 'English proficiency', 'Level 4, operational');
    expect(add(), isNull);
    await tester.enterText(
      field('English issued or last revalidated'),
      '05032024',
    );
    await tester.enterText(field('English expires'), '05032028');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Add'));
    await tester.pumpAndSettle();

    expect(
      await HeldRatingRepository(db).findAll(),
      unorderedEquals(const [
        HeldRating(
          kind: HeldRatingKind.instrumentRating,
          designator: 'IR',
          jurisdictionId: 'eu.easa.part-fcl',
          issueDate: CalendarDate(2025, 1, 10),
          expiryDate: CalendarDate(2026, 1, 31),
        ),
        HeldRating(
          kind: HeldRatingKind.languageProficiency,
          designator: 'English',
          jurisdictionId: 'eu.easa.part-fcl',
          issueDate: CalendarDate(2024, 3, 5),
          expiryDate: CalendarDate(2028, 3, 5),
          languageProficiencyLevel: 4,
        ),
      ]),
    );

    await tester.tap(find.text('IR'));
    await tester.pumpAndSettle();
    expect(find.text('Edit rating · EASA'), findsOneWidget);
    expect(english, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('adds an FAA medical', (tester) async {
    final db = await pumpScreen(tester);
    await saveProfile(tester);

    await addLicence(tester, 'FAA Part 61');
    await tester.tap(find.text('+ Add a medical'));
    await tester.pumpAndSettle();
    await choose(tester, 'Class', 'Third class');
    await tester.enterText(field('Date of examination'), '01052025');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Add'));
    await tester.pumpAndSettle();

    expect(await MedicalCertificateRepository(db).findAll(), const [
      MedicalCertificate(
        certificateClass: MedicalCertificateClass.faaThirdClass,
        jurisdictionId: 'us.faa.part61',
        issueDate: CalendarDate(2025, 5, 1),
      ),
    ]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an EASA Class 1 medical keeps the previous expiry and the '
      'single-pilot commercial answer', (tester) async {
    final db = await pumpScreen(tester);
    await saveProfile(tester);

    await addLicence(tester, 'EASA Part-FCL');
    await tester.tap(find.text('+ Add a medical'));
    await tester.pumpAndSettle();
    await choose(tester, 'Class', 'Class 1');
    await tester.enterText(field('Date of examination'), '01052025');
    await tester.enterText(
      field('Previous certificate expired or expires (optional)'),
      '20052025',
    );
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Add'));
    await tester.pumpAndSettle();

    expect(await MedicalCertificateRepository(db).findAll(), const [
      MedicalCertificate(
        certificateClass: MedicalCertificateClass.easaClass1,
        jurisdictionId: 'eu.easa.part-fcl',
        issueDate: CalendarDate(2025, 5, 1),
        previousExpiryDate: CalendarDate(2025, 5, 20),
        singlePilotCommercialPassengers: true,
      ),
    ]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an EASA instrument rating says whether it is an IR or a BIR', (
    tester,
  ) async {
    final db = await pumpScreen(tester);
    await saveProfile(tester);

    await addLicence(tester, 'EASA Part-FCL');
    await tester.tap(find.text('+ Add a rating'));
    await tester.pumpAndSettle();
    await choose(tester, 'Kind', 'Instrument rating');
    await choose(tester, 'Instrument rating', 'Basic, single-engine (BIR)');
    await tester.enterText(field('Issued or last revalidated'), '10012025');
    await tester.enterText(field('Expires'), '31012026');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Add'));
    await tester.pumpAndSettle();

    expect((await HeldRatingRepository(db).findAll()).single.designator, 'BIR');
  });

  testWidgets('a night rating is added to an EASA licence with no expiry, and '
      'is not offered on an FAA one', (tester) async {
    final db = await pumpScreen(tester);
    await addLicence(tester, 'EASA Part-FCL');
    await addLicence(tester, 'FAA Part 61', basedOn: 'EASA Part-FCL');

    await tester.tap(
      inLicence('eu.easa.part-fcl', find.text('+ Add a rating')),
    );
    await tester.pumpAndSettle();
    await choose(tester, 'Kind', 'Night rating');
    expect(field('Expires'), findsNothing);
    await tester.enterText(field('Issued'), '10012025');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Add'));
    await tester.pumpAndSettle();
    expect(await HeldRatingRepository(db).findAll(), const [
      HeldRating(
        kind: HeldRatingKind.nightRating,
        designator: 'Night',
        jurisdictionId: 'eu.easa.part-fcl',
        issueDate: CalendarDate(2025, 1, 10),
      ),
    ]);

    await tester.tap(inLicence('us.faa.part61', find.text('+ Add a rating')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byWidgetPredicate((w) => w is NeuMenuField && w.label == 'Kind'),
    );
    await tester.pumpAndSettle();
    expect(find.text('Instrument rating'), findsWidgets);
    expect(find.text('Night rating'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a medical dated in the future is refused with the reason, typed '
      'or picked, while an expiry date may be in the future', (tester) async {
    final db = await pumpScreen(tester);
    await addLicence(tester, 'EASA Part-FCL');
    await tester.tap(find.text('+ Add a medical'));
    await tester.pumpAndSettle();
    await choose(tester, 'Class', 'Class 2');

    FilledButton add() =>
        tester.widget(find.widgetWithText(FilledButton, 'Add'));
    final today = localToday();
    const format = AppDateFormat.dayFirstDashes;

    final exam = field('Date of examination');
    await tester.enterText(exam, format.format(today.addDays(1)));
    await tester.pumpAndSettle();
    expect(find.text(futureDateMessage), findsOneWidget);
    expect(add().onPressed, isNull);

    await tester.enterText(exam, format.format(today));
    await tester.enterText(
      field('Previous certificate expired or expires (optional)'),
      format.format(today.addDays(400)),
    );
    await tester.pumpAndSettle();
    expect(find.text(futureDateMessage), findsNothing);
    expect(add().onPressed, isNotNull);

    // Half an optional date is not dropped on saving.
    final previous = field(
      'Previous certificate expired or expires (optional)',
    );
    await tester.enterText(previous, '03-04');
    await tester.pumpAndSettle();
    expect(add().onPressed, isNull);
    await tester.enterText(previous, format.format(today.addDays(400)));
    await tester.pumpAndSettle();
    expect(add().onPressed, isNotNull);

    // The calendar's own typed entry gives the same reason.
    await tester.tap(find.byTooltip('Pick a date').at(1));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.edit_outlined).last);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(
        of: find.byType(DatePickerDialog),
        matching: find.byType(TextField),
      ),
      format.format(today.addDays(1)),
    );
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text(futureDateMessage), findsOneWidget);
    await tester.tap(find.text('Cancel').last);
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FilledButton, 'Add'));
    await tester.pumpAndSettle();
    final medical = (await MedicalCertificateRepository(db).findAll()).single;
    expect(medical.issueDate, today);
    expect(medical.previousExpiryDate, today.addDays(400));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a medical saved with a future date says so when opened, and '
      'its calendar opens on today', (tester) async {
    final future = localToday().addDays(160);
    await pumpScreen(
      tester,
      seed: (db) async {
        await LicenceRepository(
          db,
        ).save(const Licence(jurisdictionId: 'eu.easa.part-fcl'));
        await MedicalCertificateRepository(db).upsert(
          MedicalCertificate(
            certificateClass: MedicalCertificateClass.easaClass2,
            jurisdictionId: 'eu.easa.part-fcl',
            issueDate: future,
          ),
        );
      },
    );

    await tester.tap(find.textContaining('Class 2').first);
    await tester.pumpAndSettle();
    expect(find.text(futureDateMessage), findsOneWidget);

    await tester.tap(find.byTooltip('Pick a date').at(1));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text(futureDateMessage), findsNothing);
    expect(tester.takeException(), isNull);
  });

  // A save writes blanks too, so a form that leaves out something stored would
  // erase it.
  testWidgets('opening each record and saving it unchanged loses nothing', (
    tester,
  ) async {
    const profile = PilotProfile(
      dateOfBirth: CalendarDate(1980, 2, 3),
      homeBaseIcao: 'EDDS',
      holderName: 'A Pilot',
    );
    const licences = [
      Licence(
        jurisdictionId: 'eu.easa.part-fcl',
        number: 'DE.FCL.12345',
        level: LicenceLevel.cpl,
      ),
      Licence(
        jurisdictionId: 'us.faa.part61',
        number: '1234567',
        basedOnJurisdictionId: 'eu.easa.part-fcl',
      ),
    ];
    HeldRating easa(
      HeldRatingKind kind,
      String designator, {
      CalendarDate? expires = const CalendarDate(2027, 1, 31),
      int? level,
    }) => HeldRating(
      kind: kind,
      designator: designator,
      jurisdictionId: 'eu.easa.part-fcl',
      issueDate: const CalendarDate(2025, 1, 10),
      expiryDate: expires,
      languageProficiencyLevel: level,
    );
    HeldRating faa(HeldRatingKind kind, String designator) => HeldRating(
      kind: kind,
      designator: designator,
      jurisdictionId: 'us.faa.part61',
      issueDate: const CalendarDate(2025, 1, 10),
    );
    final ratings = [
      easa(HeldRatingKind.classRating, 'MEP(land)'),
      easa(HeldRatingKind.typeRating, 'A320'),
      easa(HeldRatingKind.instrumentRating, 'BIR'),
      easa(HeldRatingKind.nightRating, 'Night', expires: null),
      easa(HeldRatingKind.languageProficiency, 'English', level: 5),
      faa(HeldRatingKind.classRating, 'ASEL'),
      faa(HeldRatingKind.secondInCommandTypeRating, 'CL65'),
      faa(HeldRatingKind.instrumentRating, 'IR'),
      faa(
        HeldRatingKind.instrumentRating,
        HeldRating.faaTestedInstrumentRating,
      ),
    ];
    const medicals = [
      MedicalCertificate(
        certificateClass: MedicalCertificateClass.easaClass1,
        jurisdictionId: 'eu.easa.part-fcl',
        issueDate: CalendarDate(2025, 1, 10),
        previousExpiryDate: CalendarDate(2025, 2, 1),
        singlePilotCommercialPassengers: true,
      ),
      MedicalCertificate(
        certificateClass: MedicalCertificateClass.faaThirdClass,
        jurisdictionId: 'us.faa.part61',
        issueDate: CalendarDate(2025, 1, 10),
      ),
    ];
    final addresses = [
      const HolderAddress(address: '1 Street\nTown'),
      const HolderAddress(
        address: '2 Road\nCity',
        from: CalendarDate(2020, 5, 1),
      ),
    ];
    final db = await pumpScreen(
      tester,
      seed: (db) async {
        await PilotProfileRepository(db).save(profile);
        for (final licence in licences) {
          await LicenceRepository(db).save(licence);
        }
        for (final rating in ratings) {
          await HeldRatingRepository(db).upsert(rating);
        }
        for (final medical in medicals) {
          await MedicalCertificateRepository(db).upsert(medical);
        }
        for (final address in addresses) {
          await HolderAddressRepository(db).upsert(address);
        }
      },
    );
    tester.view.physicalSize = const Size(390, 4000);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Save details'));
    await tester.pumpAndSettle();

    Future<void> openAndSave(Finder record) async {
      await tester.tap(record);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
    }

    await openAndSave(find.byTooltip('Edit EASA Part-FCL'));
    await openAndSave(find.byTooltip('Edit FAA Part 61'));
    for (final rating in ratings) {
      await openAndSave(
        inLicence(rating.jurisdictionId, find.text(rating.designator)),
      );
    }
    for (final medical in medicals) {
      await openAndSave(
        inLicence(medical.jurisdictionId, find.textContaining('Examined')),
      );
    }
    for (final address in addresses) {
      await openAndSave(find.text(address.lines.join(', ')));
    }

    expect(await PilotProfileRepository(db).find(), profile);
    expect(await LicenceRepository(db).findAll(), licences);
    expect(await HeldRatingRepository(db).findAll(), unorderedEquals(ratings));
    expect(
      await MedicalCertificateRepository(db).findAll(),
      unorderedEquals(medicals),
    );
    expect([
      for (final row in await HolderAddressRepository(db).findAllWithIds())
        row.record,
    ], addresses);
    expect(tester.takeException(), isNull);
  });
}
