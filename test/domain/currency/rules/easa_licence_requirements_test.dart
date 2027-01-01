import 'dart:io';

import 'package:easa_digital_log/domain/currency/applicable_rules.dart';
import 'package:easa_digital_log/domain/currency/currency_dashboard.dart';
import 'package:easa_digital_log/domain/currency/currency_rule_loader.dart';
import 'package:easa_digital_log/domain/currency/evaluation_subject.dart';
import 'package:easa_digital_log/domain/currency/held_record.dart';
import 'package:easa_digital_log/domain/model/calendar_date.dart';
import 'package:easa_digital_log/domain/model/flight.dart';
import 'package:easa_digital_log/domain/pilot_record/held_qualification_records.dart';
import 'package:easa_digital_log/domain/pilot_record/held_rating.dart';
import 'package:easa_digital_log/domain/pilot_record/licence.dart';
import 'package:easa_digital_log/domain/pilot_record/medical_certificate.dart';
import 'package:easa_digital_log/domain/pilot_record/medical_certificate_validity.dart';
import 'package:easa_digital_log/domain/repository/flight_read_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import '../currency_test_helpers.dart';

const _easa = 'eu.easa.part-fcl';
const _today = CalendarDate(2026, 12, 27);

/// The EASA rows a pilot sees, by title, from the shipped rule files.
Map<String, CurrencyDashboardRow> _rows(
  List<HeldRecord> held, {
  CalendarDate asOf = _today,
  List<FlightRecord> flights = const [],
}) {
  const licences = [Licence(jurisdictionId: _easa)];
  final loader = CurrencyRuleLoader.fromYaml([
    for (final file in Directory('assets/rules/easa').listSync())
      if (file is File) file.readAsStringSync(),
  ]);
  final dashboard = buildCurrencyDashboard(
    licences: currencyLicences(
      licences: licences,
      rules: applicableRules(
        loader: loader,
        licences: licences,
        heldRecords: held,
        referenceAircraft: testAircraft,
        asOf: asOf,
      ),
      labels: const {},
    ),
    loader: loader,
    subject: EvaluationSubject(
      flights: flights,
      referenceAircraft: testAircraft,
      multiPilotOperation: false,
      heldRecords: held,
    ),
    asOf: asOf,
  );
  return {for (final row in dashboard.groups.single.rows) row.title: row};
}

HeldRecord _licence(LicenceLevel level) =>
    licenceHeldRecords(Licence(jurisdictionId: _easa, level: level)).single;

/// Examined 18 months ago at age 35: a Class 1 has run out, the Class 2 has
/// not.
List<HeldRecord> _medical(MedicalCertificateClass certificateClass) =>
    medicalCertificateHeldRecords(
      MedicalCertificate(
        certificateClass: certificateClass,
        jurisdictionId: _easa,
        issueDate: const CalendarDate(2025, 6, 27),
      ),
      const CalendarDate(1990, 1, 1),
    );

HeldRecord _language(String name, int level, CalendarDate? expiry) =>
    heldRatingHeldRecord(
      HeldRating(
        kind: HeldRatingKind.languageProficiency,
        designator: name,
        jurisdictionId: _easa,
        issueDate: const CalendarDate(2022, 1, 1),
        expiryDate: expiry,
        languageProficiencyLevel: level,
      ),
    );

void main() {
  group('English for an instrument rating (FCL.055(d))', () {
    const title = 'Instrument rating (English proficiency)';
    HeldRecord rating(String name) => heldRatingHeldRecord(
      HeldRating(
        kind: HeldRatingKind.instrumentRating,
        designator: name,
        jurisdictionId: _easa,
        issueDate: const CalendarDate(2026, 6, 1),
        expiryDate: const CalendarDate(2027, 5, 31),
      ),
    );
    final ir = rating('IR');
    const lapsed = CalendarDate(2026, 12, 26);

    test('an expired level 4 or 5 stops the IR, though not its validity', () {
      for (final level in [4, 5]) {
        final rows = _rows([ir, _language('English', level, lapsed)]);
        expect(rows[title]!.isNotCurrent, isTrue);
        expect(rows[title]!.isAtRisk, isTrue);
        expect(
          rows[title]!.evaluation.result.explanation,
          'Expired on 2026-12-26',
        );
        expect(rows['Ratings valid']!.evaluation.result.satisfied, isTrue);
      }
    });

    test('a valid one meets it until it expires, and level 6 for good', () {
      const expiry = CalendarDate(2027, 1, 10);
      final four = _rows([ir, _language('English', 4, expiry)])[title]!;
      expect(four.evaluation.result.satisfied, isTrue);
      expect(four.evaluation.result.expiresOn, expiry);
      expect(four.isAtRisk, isTrue);
      final six = _rows([ir, _language('English', 6, null)])[title]!;
      expect(six.evaluation.result.satisfied, isTrue);
      expect(six.evaluation.result.expiresOn, isNull);
    });

    test('however it was typed, and no other language instead', () {
      for (final name in ['english', ' ENG', 'English (level 6)']) {
        expect(
          _rows([ir, _language(name, 6, null)])[title]!.isNotCurrent,
          isFalse,
          reason: name,
        );
      }
      for (final name in ['Italian', 'Enga']) {
        final row = _rows([ir, _language(name, 6, null)])[title]!;
        expect(row.isNotCurrent, isTrue, reason: name);
        expect(row.evaluation.result.explanation, 'None on file');
      }
    });

    test('a BIR is not named by (d), so it asks for nothing', () {
      for (final name in ['BIR', 'BIR ME']) {
        expect(_rows([rating(name)]).keys, isNot(contains(title)));
      }
    });
  });

  group('the medical each licence needs (MED.A.030(c))', () {
    test('a licence of no known type asks for nothing', () {
      expect(licenceHeldRecords(const Licence(jurisdictionId: _easa)), isEmpty);
      expect(_rows([]), isEmpty);
    });

    test('a PPL with no medical is told a Class 2 is missing', () {
      final rows = _rows([_licence(LicenceLevel.ppl)]);
      expect(rows.keys, ['Class 2 medical']);
      final row = rows.values.single;
      expect(row.isNotCurrent, isTrue);
      expect(row.evaluation.result.explanation, 'None on file');
    });

    test('a PPL with a Class 2 is met, by the certificate or by a Class 1', () {
      for (final held in [
        MedicalCertificateClass.easaClass2,
        MedicalCertificateClass.easaClass1,
      ]) {
        final rows = _rows([_licence(LicenceLevel.ppl), ..._medical(held)]);
        expect(rows['Class 2 medical']!.evaluation.result.satisfied, isTrue);
      }
    });

    for (final level in [
      LicenceLevel.cpl,
      LicenceLevel.mpl,
      LicenceLevel.atpl,
    ]) {
      test('a ${level.name.toUpperCase()} needs a Class 1, not a Class 2', () {
        final rows = _rows([
          _licence(level),
          ..._medical(MedicalCertificateClass.easaClass2),
        ]);
        expect(rows['Class 1 medical']!.isNotCurrent, isTrue);
        expect(rows['Class 1 medical']!.isAtRisk, isTrue);
      });
    }

    test('a Class 1 past its own period is stated to a PPL and flagged to a '
        'CPL', () {
      final medical = _medical(MedicalCertificateClass.easaClass1);
      final ppl = _rows([
        _licence(LicenceLevel.ppl),
        ...medical,
      ])['Class 1 medical']!;
      expect(ppl.evaluation.result.satisfied, isFalse);
      expect(ppl.lapsedTier, isTrue);
      expect(ppl.isAtRisk, isFalse);

      final cpl = _rows([
        _licence(LicenceLevel.cpl),
        ...medical,
      ])['Class 1 medical']!;
      expect(cpl.isNotCurrent, isTrue);
      expect(cpl.evaluation.result.explanation, 'Expired');
    });
  });

  group('language proficiency (FCL.055)', () {
    test('is met while every language is valid, and level 6 never lapses', () {
      final rows = _rows([
        _language('English', 6, null),
        _language('Italian', 4, const CalendarDate(2027, 6, 1)),
      ]);
      expect(rows.keys, ['Language proficiency']);
      final result = rows.values.single.evaluation.result;
      expect(result.satisfied, isTrue);
      expect(result.expiresOn, const CalendarDate(2027, 6, 1));
    });

    test('names the language that has lapsed', () {
      final rows = _rows([
        _language('English', 6, null),
        _language('Italian', 4, const CalendarDate(2026, 6, 1)),
      ]);
      final row = rows['Language proficiency']!;
      expect(row.isNotCurrent, isTrue);
      expect(row.evaluation.result.explanation, 'Not valid: Italian');
    });

    test('a lapsed one does not make the ratings invalid', () {
      final rows = _rows([
        _language('Italian', 4, const CalendarDate(2026, 6, 1)),
        const HeldRecord(
          kind: 'rating.$_easa.classRating.SEP(land)',
          validFrom: CalendarDate(2025, 6, 30),
          validUntil: CalendarDate(2027, 6, 30),
        ),
      ]);
      expect(rows['Ratings valid']!.evaluation.result.satisfied, isTrue);
    });
  });

  group('SEP (land) revalidation while the rating is still valid', () {
    CurrencyDashboardRow row(
      CalendarDate asOf, {
      List<FlightRecord> flights = const [],
    }) => _rows(
      const [
        HeldRecord(
          kind: 'rating.$_easa.classRating.SEP(land)',
          validFrom: CalendarDate(2025, 6, 30),
          validUntil: CalendarDate(2027, 6, 30),
        ),
      ],
      asOf: asOf,
      flights: flights,
    )['SEP (land) revalidation']!;

    test('is something to do by the expiry, not something wrong', () {
      final early = row(_today);
      expect(early.dueBy, const CalendarDate(2027, 6, 30));
      expect(early.isNotCurrent, isFalse);
      expect(early.isAtRisk, isFalse);
    });

    test('is called out once a check can be taken, 3 months before', () {
      expect(row(const CalendarDate(2027, 3, 29)).isAtRisk, isFalse);
      final open = row(const CalendarDate(2027, 3, 30));
      expect(open.isAtRisk, isTrue);
      expect(open.isNotCurrent, isFalse);
      expect(row(const CalendarDate(2027, 6, 30)).isNotCurrent, isFalse);
    });

    test('is wrong once the rating has expired', () {
      final expired = row(const CalendarDate(2027, 7, 1));
      expect(expired.dueBy, isNull);
      expect(expired.isNotCurrent, isTrue);
      expect(expired.isAtRisk, isTrue);
    });

    test('has no due date once it is done', () {
      final done = row(
        const CalendarDate(2027, 5, 2),
        flights: [
          currencyTestRecord(
            'check',
            currencyTestFlight(
              date: const CalendarDate(2027, 5, 1),
              alternativeComplianceEvents: const {
                AlternativeComplianceEvent.easaClassRatingProficiencyCheck,
              },
            ).copyWith(assessmentResult: AssessmentResult.passed),
          ),
        ],
      );
      expect(done.evaluation.result.satisfied, isTrue);
      expect(done.dueBy, isNull);
    });
  });
}
