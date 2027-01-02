import 'package:freezed_annotation/freezed_annotation.dart';

import '../model/calendar_date.dart';

part 'licence.freezed.dart';

/// A pilot licence or certificate, identified by the authority that issued it,
/// or one the pilot is training for or planning, see [held].
///
/// One per authority: ratings, medicals, projections and currency rules are
/// all keyed on [jurisdictionId], so a second licence from the same authority
/// would share every one of them.
///
/// The order licences are stored in is the pilot's own, and the first is the
/// primary one: the authority whose figures the Logbook and Totals start from.
@freezed
abstract class Licence with _$Licence {
  const factory Licence({
    /// The `JurisdictionProfile.id` of the issuing authority.
    required String jurisdictionId,

    /// False while the pilot is training for it or planning it. Its figures are
    /// shown and the flight form asks its questions, so that nothing has to be
    /// remembered later, but it gives no privileges: of the currency rules only
    /// the medical a student needs to fly solo applies (`MED.A.030(a)`,
    /// `§61.23(a)(3)(i)`).
    @Default(true) bool held,

    /// As printed on the licence. Null until entered, never guessed: an export
    /// that needs it asks.
    String? number,

    /// The held licence this one was issued on the basis of, by its
    /// [jurisdictionId], such as an FAA certificate based on an EASA licence
    /// (§61.75). Null when it stands on its own, as one converted under the
    /// EU-US agreement does (Annex 3, §61.71(c)).
    ///
    /// Such a certificate is also subject to the limitations of the licence it is
    /// based on (§61.75(e)(3)), which `RuleApplicability.basisMustHold`
    /// and `RuleApplicability.licenceBasis` read.
    String? basedOnJurisdictionId,

    /// What kind of licence it is, or will be, which decides the medical it needs
    /// (`MED.A.030(c)`) and whether it includes instrument privileges
    /// (`§61.3(e)(2)`). Null until entered. Not asked for an FAA certificate
    /// based on another licence, which is always private (`§61.75(a)`).
    LicenceLevel? level,

    /// Asked only for a LAPL, whose holder may carry passengers once they have
    /// flown 10 hours as PIC "after the issuance of the licence"
    /// (`FCL.105.A(b)(1)`).
    CalendarDate? issueDate,

    /// Also only for a LAPL: whether the pilot held a PPL, CPL, MPL or ATPL
    /// for aeroplanes before it, who needs none of those hours
    /// (`FCL.105.A(b)(2)`).
    bool? heldHigherLicence,
  }) = _Licence;
}

enum LicenceLevel {
  /// EASA's light aircraft pilot licence. Its class privileges never expire
  /// (`FCL.700(a)(1)`): recent flying takes the place of revalidation
  /// (`FCL.140.A`).
  lapl,
  ppl,
  cpl,
  mpl,
  atpl,
}
