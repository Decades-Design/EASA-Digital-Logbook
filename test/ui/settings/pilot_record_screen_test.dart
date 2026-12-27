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
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/preferences.dart';

void main() {
  Future<AppDatabase> pumpScreen(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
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

  Future<void> addLicence(
    WidgetTester tester,
    String authority, {
    String? number,
    String? basedOn,
  }) async {
    await tester.tap(find.text('+ Add a licence'));
    await tester.pumpAndSettle();
    await choose(tester, 'Authority', authority);
    if (number != null) {
      await tester.enterText(field('Licence number (optional)'), number);
      await tester.pumpAndSettle();
    }
    if (basedOn != null) {
      await choose(tester, 'Based on another licence?', 'Yes, $basedOn');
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
    expect(find.text('Based on your EASA Part-FCL licence'), findsOneWidget);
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
    await choose(tester, 'Instrument rating', 'Basic instrument rating (BIR)');
    await tester.enterText(field('Issued or last revalidated'), '10012025');
    await tester.enterText(field('Expires'), '31012026');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Add'));
    await tester.pumpAndSettle();

    expect((await HeldRatingRepository(db).findAll()).single.designator, 'BIR');
  });
}
