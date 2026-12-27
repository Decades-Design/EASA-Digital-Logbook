import '../currency/held_record.dart';
import '../currency/rule_window.dart';
import '../model/calendar_date.dart';
import 'medical_certificate.dart';

/// Computes the [HeldRecord] a [MedicalCertificate] currently materialises
/// to, for a `held_record_currently_valid` currency rule (#51) to consume.
///
/// Real logic in Dart, not YAML, per CLAUDE.md's "declarative stops" rule:
/// age-banded duration is exactly the kind of thing a rule author
/// references by name rather than expresses inline.
///
/// For an FAA certificate this is the private/recreational/student tier only.
/// `§61.23(d)` gives one certificate up to three expiry dates, one per
/// privilege being exercised; [medicalCertificateHeldRecords] returns all of
/// them.
///
/// EASA figures are `MED.A.045` as in force since 30 January 2019, checked
/// against EASA's Easy Access Rules for Aircrew (November 2026).
HeldRecord medicalCertificateHeldRecord(
  MedicalCertificate certificate,
  CalendarDate dateOfBirth,
) {
  return HeldRecord(
    kind: _heldRecordKind(certificate.certificateClass),
    validFrom: certificate.issueDate,
    validUntil: _validUntil(certificate, dateOfBirth),
  );
}

/// Everything [certificate] is valid for: what [medicalCertificateHeldRecord]
/// gives, plus the Class 2 a Class 1 carries (`AMC1 MED.A.030(a)`), or for an
/// FAA first- or second-class certificate one record per higher privilege in
/// `§61.23(d)`'s table.
///
/// Each FAA tier has its own kind and so its own currency rule, because "valid"
/// has no answer without saying for what: a first-class certificate that has
/// lapsed for airline transport use is still good for private flying.
///
/// The app does not record which certificate level the pilot holds, so it
/// states all of them rather than guessing one.
List<HeldRecord> medicalCertificateHeldRecords(
  MedicalCertificate certificate,
  CalendarDate dateOfBirth,
) {
  final kind = _heldRecordKind(certificate.certificateClass);
  final examined = certificate.issueDate;
  HeldRecord tier(String privilege, int months) => HeldRecord(
    kind: '$kind.$privilege',
    validFrom: examined,
    validUntil: RuleWindow.calendarMonths(months).expiryFrom(examined),
  );

  return [
    // §61.23(d)(1)(i)-(ii).
    if (certificate.certificateClass == MedicalCertificateClass.faaFirstClass)
      tier('airlineTransport', _ageAt(dateOfBirth, examined) < 40 ? 12 : 6),
    // §61.23(d)(1)(iii), (d)(2)(i): any age.
    if (certificate.certificateClass == MedicalCertificateClass.faaFirstClass ||
        certificate.certificateClass == MedicalCertificateClass.faaSecondClass)
      tier('commercial', 12),
    medicalCertificateHeldRecord(certificate, dateOfBirth),
    // AMC1 MED.A.030(a). The Class 2 part of a Class 1 always runs from the
    // examination: previousExpiryDate is the old Class 1 date and says nothing
    // about when its Class 2 part ended.
    if (certificate.certificateClass == MedicalCertificateClass.easaClass1)
      medicalCertificateHeldRecord(
        MedicalCertificate(
          certificateClass: MedicalCertificateClass.easaClass2,
          jurisdictionId: certificate.jurisdictionId,
          issueDate: certificate.issueDate,
        ),
        dateOfBirth,
      ),
    // AMC1 MED.A.030: a Class 1 or 2 includes "the privileges and validities"
    // of a LAPL medical. A kind apart from the certificate's own, so that
    // holding a Class 2 does not look like holding a LAPL medical.
    if (certificate.certificateClass == MedicalCertificateClass.easaClass1 ||
        certificate.certificateClass == MedicalCertificateClass.easaClass2 ||
        certificate.certificateClass == MedicalCertificateClass.easaLapl)
      HeldRecord(
        kind: 'medical_privilege.easaLapl',
        validFrom: examined,
        validUntil: _easaLaplValidUntil(
          // A Class 1's previous date says nothing about its other parts, as
          // for the Class 2 above.
          certificate.certificateClass == MedicalCertificateClass.easaClass1
              ? examined
              : _easaPeriodStart(certificate),
          dateOfBirth,
          _ageAt(dateOfBirth, examined),
        ),
      ),
  ];
}

String _heldRecordKind(MedicalCertificateClass certificateClass) =>
    'medical_certificate.${certificateClass.name}';

CalendarDate _validUntil(
  MedicalCertificate certificate,
  CalendarDate dateOfBirth,
) {
  final ageAtIssue = _ageAt(dateOfBirth, certificate.issueDate);

  switch (certificate.certificateClass) {
    case MedicalCertificateClass.easaClass1:
      return _easaClass1ValidUntil(certificate, dateOfBirth);

    case MedicalCertificateClass.easaClass2:
      return _easaClass2ValidUntil(
        _easaPeriodStart(certificate),
        dateOfBirth,
        ageAtIssue,
      );

    case MedicalCertificateClass.easaLapl:
      return _easaLaplValidUntil(
        _easaPeriodStart(certificate),
        dateOfBirth,
        ageAtIssue,
      );

    case MedicalCertificateClass.faaFirstClass:
    case MedicalCertificateClass.faaSecondClass:
    case MedicalCertificateClass.faaThirdClass:
      // §61.23(d)(1)(iv)-(v), (2)(ii)-(iii), (3): private/recreational/
      // student/sport tier -- no
      // birthday clawback, unlike EASA: the full nominal duration stands
      // even if the holder ages into the next band before it lapses.
      final months = ageAtIssue < 40 ? 60 : 24;
      return RuleWindow.calendarMonths(
        months,
      ).expiryFrom(certificate.issueDate)!;
  }
}

/// MED.A.045(a)(5): from the examination, or from the previous certificate's
/// expiry when it was revalidated within the 45 days (b) allows. An
/// examination earlier than that, or after it expired, is a renewal.
CalendarDate _easaPeriodStart(MedicalCertificate certificate) {
  final examined = certificate.issueDate;
  final previous = certificate.previousExpiryDate;
  final revalidated =
      previous != null &&
      examined <= previous &&
      examined >= previous.addDays(-45);
  return revalidated ? previous : examined;
}

/// MED.A.045(a)(1) and (2): 12 months, or 6 for a holder who has reached 60,
/// or 40 when flying single-pilot commercial air transport with passengers.
///
/// The regulation does not say what happens to a 12-month certificate whose
/// holder reaches that age partway through. This takes the stricter reading:
/// from the birthday on, only the 6-month period counts.
CalendarDate _easaClass1ValidUntil(
  MedicalCertificate certificate,
  CalendarDate dateOfBirth,
) {
  final start = _easaPeriodStart(certificate);
  final full = start.addMonths(12);
  final reduced = start.addMonths(6);
  final birthday = _nthBirthday(
    dateOfBirth,
    certificate.singlePilotCommercialPassengers ? 40 : 60,
  );
  if (birthday > full) return full;
  final lastDayUnderAge = birthday.addDays(-1);
  return lastDayUnderAge > reduced ? lastDayUnderAge : reduced;
}

/// MED.A.045(a)(3): 60/24/12 months by age band at issue, each of the first two
/// bands additionally capped at a fixed birthday -- "a certificate can
/// shorten its own validity partway through its life" (#51). A certificate
/// issued at 39 does not get the full 60 months; it is clawed back to the
/// 42nd birthday. Whichever of the nominal duration and the cap is
/// *earlier* governs.
CalendarDate _easaClass2ValidUntil(
  CalendarDate periodStart,
  CalendarDate dateOfBirth,
  int ageAtIssue,
) {
  final (months, capAge) = switch (ageAtIssue) {
    < 40 => (60, 42),
    < 50 => (24, 51),
    _ => (12, null),
  };

  final nominal = periodStart.addMonths(months);
  if (capAge == null) {
    return nominal;
  }
  final cap = _nthBirthday(dateOfBirth, capAge);
  return nominal < cap ? nominal : cap;
}

/// MED.A.045(a)(4): 60 months until 40, ending at the 42nd birthday, then 24
/// with no further band.
CalendarDate _easaLaplValidUntil(
  CalendarDate periodStart,
  CalendarDate dateOfBirth,
  int ageAtIssue,
) {
  if (ageAtIssue >= 40) return periodStart.addMonths(24);
  final nominal = periodStart.addMonths(60);
  final cap = _nthBirthday(dateOfBirth, 42);
  return nominal < cap ? nominal : cap;
}

int _ageAt(CalendarDate dateOfBirth, CalendarDate date) {
  var age = date.year - dateOfBirth.year;
  final hadBirthdayYet =
      date.month > dateOfBirth.month ||
      (date.month == dateOfBirth.month && date.day >= dateOfBirth.day);
  if (!hadBirthdayYet) {
    age -= 1;
  }
  return age;
}

/// [dateOfBirth]'s [n]th anniversary, clamped to the last real day of the
/// month for a 29 February birthday landing on a non-leap year.
CalendarDate _nthBirthday(CalendarDate dateOfBirth, int n) {
  final year = dateOfBirth.year + n;
  final isLeapFeb29 = dateOfBirth.month == 2 && dateOfBirth.day == 29;
  final isLeapYear = (year % 4 == 0 && year % 100 != 0) || year % 400 == 0;
  final day = (isLeapFeb29 && !isLeapYear) ? 28 : dateOfBirth.day;
  return CalendarDate(year, dateOfBirth.month, day);
}
