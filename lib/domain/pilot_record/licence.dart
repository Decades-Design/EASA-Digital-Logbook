import 'package:freezed_annotation/freezed_annotation.dart';

part 'licence.freezed.dart';

/// A pilot licence or certificate, identified by the authority that issued it.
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

    /// As printed on the licence. Null until entered, never guessed: an export
    /// that needs it asks.
    String? number,

    /// The held licence this one was issued on the basis of, by its
    /// [jurisdictionId], such as an FAA certificate based on an EASA licence
    /// (§61.75). Null when it stands on its own.
    ///
    /// Recorded because it cannot be worked out later. No rule reads it yet.
    String? basedOnJurisdictionId,
  }) = _Licence;
}
