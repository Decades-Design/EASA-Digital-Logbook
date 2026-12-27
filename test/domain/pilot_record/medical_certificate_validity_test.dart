import 'package:easa_digital_log/domain/model/calendar_date.dart';
import 'package:easa_digital_log/domain/pilot_record/medical_certificate.dart';
import 'package:easa_digital_log/domain/pilot_record/medical_certificate_validity.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('EASA Class 2 (age-banded, MED.A.045)', () {
    test('issued well under 40: 60 months, no cap triggered', () {
      final certificate = MedicalCertificate(
        certificateClass: MedicalCertificateClass.easaClass2,
        jurisdictionId: 'eu.easa.part-fcl',
        issueDate: CalendarDate(2024, 1, 15),
      );
      final dateOfBirth = CalendarDate(1999, 6, 1); // 24 at issue

      final record = medicalCertificateHeldRecord(certificate, dateOfBirth);

      expect(record.validFrom, CalendarDate(2024, 1, 15));
      expect(record.validUntil, CalendarDate(2029, 1, 15));
    });

    test(
      'the birthday-crossing trap: issued at 39, capped at the 42nd birthday, not issue+60mo',
      () {
        final dateOfBirth = CalendarDate(1985, 3, 10);
        final certificate = MedicalCertificate(
          certificateClass: MedicalCertificateClass.easaClass2,
          jurisdictionId: 'eu.easa.part-fcl',
          issueDate: CalendarDate(
            2024,
            1,
            15,
          ), // holder is 38, turns 39 on 2024-03-10
        );

        final record = medicalCertificateHeldRecord(certificate, dateOfBirth);

        // Nominal 60-month validity would run to 2029-01-15, well past the
        // holder's 42nd birthday (2027-03-10) -- the cap wins.
        expect(record.validUntil, CalendarDate(2027, 3, 10));
      },
    );

    test('issued at 40-49: 24 months', () {
      final dateOfBirth = CalendarDate(1979, 1, 1);
      final certificate = MedicalCertificate(
        certificateClass: MedicalCertificateClass.easaClass2,
        jurisdictionId: 'eu.easa.part-fcl',
        issueDate: CalendarDate(2024, 6, 1), // 45 at issue
      );

      final record = medicalCertificateHeldRecord(certificate, dateOfBirth);

      expect(record.validUntil, CalendarDate(2026, 6, 1));
    });

    test(
      'issued at 49, capped at the 51st birthday rather than the full 24 months',
      () {
        final dateOfBirth = CalendarDate(1975, 4, 20);
        final certificate = MedicalCertificate(
          certificateClass: MedicalCertificateClass.easaClass2,
          jurisdictionId: 'eu.easa.part-fcl',
          issueDate: CalendarDate(2024, 6, 1), // 49 at issue
        );

        final record = medicalCertificateHeldRecord(certificate, dateOfBirth);

        // Nominal 24 months would run to 2026-06-01, past the 51st birthday
        // (2026-04-20).
        expect(record.validUntil, CalendarDate(2026, 4, 20));
      },
    );

    test('issued at 50 or older: 12 months, no cap needed', () {
      final dateOfBirth = CalendarDate(1970, 1, 1);
      final certificate = MedicalCertificate(
        certificateClass: MedicalCertificateClass.easaClass2,
        jurisdictionId: 'eu.easa.part-fcl',
        issueDate: CalendarDate(2024, 6, 1), // 54 at issue
      );

      final record = medicalCertificateHeldRecord(certificate, dateOfBirth);

      expect(record.validUntil, CalendarDate(2025, 6, 1));
    });

    test('a leap-day birthday caps on Feb 28 in a non-leap target year', () {
      final dateOfBirth = CalendarDate(1984, 2, 29);
      final certificate = MedicalCertificate(
        certificateClass: MedicalCertificateClass.easaClass2,
        jurisdictionId: 'eu.easa.part-fcl',
        issueDate: CalendarDate(2023, 6, 1), // 39 at issue
      );

      final record = medicalCertificateHeldRecord(certificate, dateOfBirth);

      // 42nd birthday would be 2026-02-29, but 2026 is not a leap year.
      expect(record.validUntil, CalendarDate(2026, 2, 28));
    });
  });

  group('EASA Class 1 (MED.A.045(a)(1) and (2))', () {
    CalendarDate? validUntil({
      required CalendarDate born,
      required CalendarDate examined,
      CalendarDate? previousExpiry,
      bool singlePilotCommercial = false,
    }) => medicalCertificateHeldRecord(
      MedicalCertificate(
        certificateClass: MedicalCertificateClass.easaClass1,
        jurisdictionId: 'eu.easa.part-fcl',
        issueDate: examined,
        previousExpiryDate: previousExpiry,
        singlePilotCommercialPassengers: singlePilotCommercial,
      ),
      born,
    ).validUntil;

    const examined = CalendarDate(2024, 1, 15);

    test('12 months to the day under 60, 6 months from 60', () {
      expect(
        validUntil(born: const CalendarDate(1980, 1, 1), examined: examined),
        const CalendarDate(2025, 1, 15),
      );
      expect(
        validUntil(born: const CalendarDate(1960, 1, 1), examined: examined),
        const CalendarDate(2024, 7, 15),
      );
    });

    test('single-pilot commercial passenger flying halves it from 40', () {
      for (final (year, expected) in const [
        (1980, CalendarDate(2024, 7, 15)),
        (1990, CalendarDate(2025, 1, 15)),
      ]) {
        expect(
          validUntil(
            born: CalendarDate(year, 1, 1),
            examined: examined,
            singlePilotCommercial: true,
          ),
          expected,
          reason: 'born $year',
        );
      }
    });

    test('turning 60 partway through ends the 12 months early, never before '
        'the 6', () {
      expect(
        validUntil(born: const CalendarDate(1964, 10, 1), examined: examined),
        const CalendarDate(2024, 9, 30),
      );
      expect(
        validUntil(born: const CalendarDate(1964, 3, 1), examined: examined),
        const CalendarDate(2024, 7, 15),
      );
    });

    test('an examination in the last 45 days runs on from the old expiry', () {
      for (final (previous, expected) in const [
        // Exactly 45 days, then 46.
        (CalendarDate(2024, 2, 29), CalendarDate(2025, 2, 28)),
        (CalendarDate(2024, 3, 1), CalendarDate(2025, 1, 15)),
        // Already expired: a renewal.
        (CalendarDate(2024, 1, 14), CalendarDate(2025, 1, 15)),
      ]) {
        expect(
          validUntil(
            born: const CalendarDate(1980, 1, 1),
            examined: examined,
            previousExpiry: previous,
          ),
          expected,
          reason: '$previous',
        );
      }
    });

    test('also counts as a Class 2, which outlasts it', () {
      final records = medicalCertificateHeldRecords(
        const MedicalCertificate(
          certificateClass: MedicalCertificateClass.easaClass1,
          jurisdictionId: 'eu.easa.part-fcl',
          issueDate: examined,
        ),
        const CalendarDate(1990, 1, 1),
      );
      expect(
        {for (final r in records) r.kind: r.validUntil},
        const {
          'medical_certificate.easaClass1': CalendarDate(2025, 1, 15),
          'medical_certificate.easaClass2': CalendarDate(2029, 1, 15),
          'medical_privilege.easaLapl': CalendarDate(2029, 1, 15),
        },
      );
    });
  });

  group('EASA LAPL medical (MED.A.045(a)(4))', () {
    CalendarDate? lapl(
      MedicalCertificateClass held, {
      required CalendarDate born,
    }) => medicalCertificateHeldRecords(
      MedicalCertificate(
        certificateClass: held,
        jurisdictionId: 'eu.easa.part-fcl',
        issueDate: const CalendarDate(2024, 1, 15),
      ),
      born,
    ).singleWhere((r) => r.kind == 'medical_privilege.easaLapl').validUntil;

    test('lasts 60 months under 40, not past the 42nd birthday, then 24 with '
        'no shorter band from 50', () {
      const held = MedicalCertificateClass.easaLapl;
      expect(
        lapl(held, born: const CalendarDate(1990, 1, 1)),
        const CalendarDate(2029, 1, 15),
      );
      expect(
        lapl(held, born: const CalendarDate(1985, 3, 10)),
        const CalendarDate(2027, 3, 10),
      );
      expect(
        lapl(held, born: const CalendarDate(1984, 1, 15)),
        const CalendarDate(2026, 1, 15),
      );
      expect(
        lapl(held, born: const CalendarDate(1950, 1, 1)),
        const CalendarDate(2026, 1, 15),
      );
    });

    test('is included in a Class 1 or 2, and outlasts a Class 2 from 50', () {
      for (final held in [
        MedicalCertificateClass.easaClass1,
        MedicalCertificateClass.easaClass2,
      ]) {
        expect(
          lapl(held, born: const CalendarDate(1960, 1, 1)),
          const CalendarDate(2026, 1, 15),
        );
      }
    });
  });

  group(
    'FAA (§61.23(d), private/recreational/student tier -- no clawback cap)',
    () {
      test(
        'issued under 40: 60 months, full duration even if a birthday falls within it',
        () {
          final dateOfBirth = CalendarDate(1985, 3, 10);
          final certificate = MedicalCertificate(
            certificateClass: MedicalCertificateClass.faaThirdClass,
            jurisdictionId: 'us.faa.part61',
            issueDate: CalendarDate(
              2024,
              1,
              15,
            ), // 38, turns 40 well within the window
          );

          final record = medicalCertificateHeldRecord(certificate, dateOfBirth);

          // Unlike EASA Class 2, the FAA table has no cap -- the full 60
          // months stands even though the holder turns 40 partway through.
          expect(record.validUntil, CalendarDate(2029, 1, 31));
        },
      );

      test('issued at 40 or older: 24 months', () {
        final dateOfBirth = CalendarDate(1980, 1, 1);
        final certificate = MedicalCertificate(
          certificateClass: MedicalCertificateClass.faaFirstClass,
          jurisdictionId: 'us.faa.part61',
          issueDate: CalendarDate(2024, 6, 1), // 44 at issue
        );

        final record = medicalCertificateHeldRecord(certificate, dateOfBirth);

        expect(record.validUntil, CalendarDate(2026, 6, 30));
      });

      test('all three FAA classes use the same private-tier table', () {
        final dateOfBirth = CalendarDate(1990, 1, 1);
        final issueDate = CalendarDate(2024, 1, 1); // 34 at issue
        for (final certificateClass in [
          MedicalCertificateClass.faaFirstClass,
          MedicalCertificateClass.faaSecondClass,
          MedicalCertificateClass.faaThirdClass,
        ]) {
          final certificate = MedicalCertificate(
            certificateClass: certificateClass,
            jurisdictionId: 'us.faa.part61',
            issueDate: issueDate,
          );
          final record = medicalCertificateHeldRecord(certificate, dateOfBirth);
          expect(
            record.validUntil,
            CalendarDate(2029, 1, 31),
            reason: certificateClass.name,
          );
        }
      });
    },
  );

  test(
    'validFrom is the issue date and the held-record kind names the class',
    () {
      final certificate = MedicalCertificate(
        certificateClass: MedicalCertificateClass.easaClass1,
        jurisdictionId: 'eu.easa.part-fcl',
        issueDate: CalendarDate(2024, 1, 15),
      );

      final record = medicalCertificateHeldRecord(
        certificate,
        CalendarDate(1990, 1, 1),
      );

      expect(record.validFrom, CalendarDate(2024, 1, 15));
      expect(record.kind, 'medical_certificate.easaClass1');
    },
  );

  group('medicalCertificateHeldRecords, one expiry per FAA privilege', () {
    Map<String, CalendarDate?> expiries(
      MedicalCertificateClass certificateClass, {
      required CalendarDate dateOfBirth,
    }) => {
      for (final record in medicalCertificateHeldRecords(
        MedicalCertificate(
          certificateClass: certificateClass,
          jurisdictionId: 'us.faa.part61',
          issueDate: const CalendarDate(2024, 1, 15),
        ),
        dateOfBirth,
      ))
        record.kind.replaceFirst('medical_certificate.', ''): record.validUntil,
    };

    // 40th birthday the day after the examination, and on the day itself.
    const under40 = CalendarDate(1984, 1, 16);
    const age40 = CalendarDate(1984, 1, 15);

    test('first class, under 40 -- §61.23(d)(1)(i), (iii), (iv)', () {
      expect(
        expiries(MedicalCertificateClass.faaFirstClass, dateOfBirth: under40),
        {
          'faaFirstClass.airlineTransport': const CalendarDate(2025, 1, 31),
          'faaFirstClass.commercial': const CalendarDate(2025, 1, 31),
          'faaFirstClass': const CalendarDate(2029, 1, 31),
        },
      );
    });

    test('first class, 40 or older -- §61.23(d)(1)(ii), (iii), (v)', () {
      expect(
        expiries(MedicalCertificateClass.faaFirstClass, dateOfBirth: age40),
        {
          'faaFirstClass.airlineTransport': const CalendarDate(2024, 7, 31),
          'faaFirstClass.commercial': const CalendarDate(2025, 1, 31),
          'faaFirstClass': const CalendarDate(2026, 1, 31),
        },
      );
    });

    test('second class has no airline transport tier -- §61.23(d)(2)', () {
      expect(
        expiries(MedicalCertificateClass.faaSecondClass, dateOfBirth: age40),
        {
          'faaSecondClass.commercial': const CalendarDate(2025, 1, 31),
          'faaSecondClass': const CalendarDate(2026, 1, 31),
        },
      );
    });

    test('third class is private only -- §61.23(d)(3)', () {
      expect(
        expiries(MedicalCertificateClass.faaThirdClass, dateOfBirth: under40),
        {'faaThirdClass': const CalendarDate(2029, 1, 31)},
      );
    });

    test('an EASA Class 2 gives itself and the LAPL medical it includes', () {
      expect(
        expiries(MedicalCertificateClass.easaClass2, dateOfBirth: age40).keys,
        ['easaClass2', 'medical_privilege.easaLapl'],
      );
    });
  });
}
