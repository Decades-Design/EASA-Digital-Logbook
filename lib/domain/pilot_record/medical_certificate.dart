import 'package:freezed_annotation/freezed_annotation.dart';

import '../model/calendar_date.dart';

part 'medical_certificate.freezed.dart';

/// A medical certificate the pilot holds, as issued — class, issuing
/// authority and the dates its validity is counted from.
///
/// Validity is computed, never stored: see
/// `medical_certificate_validity.dart`. The duration depends on the
/// pilot's age at issue and, for EASA, on age bands the certificate can
/// age *into* during its own life (MED.A.045's birthday-crossing case) —
/// storing a `validUntil` here would be exactly the derived-quantity
/// mistake CLAUDE.md rule 1 warns against for `Flight`, one layer up.
///
/// UK Part-MED, the LAPL medical and the UK PMD are deliberately not
/// covered: CLAUDE.md scopes UK CAA as "planned", not current, and
/// `docs/ratings-and-endorsements.md` marks those specific rows ⚠️
/// unverified in any case.
@freezed
abstract class MedicalCertificate with _$MedicalCertificate {
  const factory MedicalCertificate({
    required MedicalCertificateClass certificateClass,

    /// The jurisdiction profile id this certificate was issued under, e.g.
    /// `eu.easa.part-fcl`, `us.faa.part61`.
    required String jurisdictionId,

    /// The date of the medical examination, which is what every period is
    /// counted from (`MED.A.045(a)(5)`, `§61.23(d)`).
    required CalendarDate issueDate,

    /// EASA only: when the certificate this one revalidated ran out. An
    /// examination up to 45 days before that date starts the new period on
    /// it instead of on [issueDate] (`MED.A.045(a)(5)`, (b)). Null for an
    /// initial issue or a renewal.
    CalendarDate? previousExpiryDate,

    /// EASA Class 1 only: whether the holder flies single-pilot commercial
    /// air transport with passengers, which halves the period from age 40
    /// (`MED.A.045(a)(2)(i)`).
    @Default(false) bool singlePilotCommercialPassengers,
  }) = _MedicalCertificate;
}

enum MedicalCertificateClass {
  easaClass1,
  easaClass2,
  faaFirstClass,
  faaSecondClass,
  faaThirdClass,
}
