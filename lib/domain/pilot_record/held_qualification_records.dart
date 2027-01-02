import '../currency/held_record.dart';
import '../model/calendar_date.dart';
import 'held_aircraft_qualification.dart';
import 'held_rating.dart';
import 'licence.dart';

/// [HeldAircraftQualification] projected to the generic [HeldRecord] shape
/// the currency engine consumes — #52. No expiry date on either authority
/// (see the class dartdoc), so this is a straight field copy. The EASA lapse
/// for not flying a variant depends on flights, so `qualificationGaps`
/// checks it.
HeldRecord heldAircraftQualificationHeldRecord(HeldAircraftQualification held) {
  return HeldRecord(
    kind:
        'aircraft_qualification.${held.jurisdictionId}.'
        '${held.qualification.name}',
    validFrom: held.dateGranted,
    validUntil: null,
  );
}

/// [licence] as `licence.<jurisdiction>.<level>`, for rules about what that
/// level needs. Empty when the level was never entered. A licence itself does
/// not expire, and its issue date is asked only where a rule needs it, so
/// without one it covers any date.
///
/// One not held yet is `training.<jurisdiction>.<level>` instead, which only
/// the rules for a student name.
///
/// `previous_licence.<jurisdiction>` is added for a pilot who held a higher
/// licence before, see [Licence.heldHigherLicence].
List<HeldRecord> licenceHeldRecords(Licence licence) {
  const always = CalendarDate(1900, 1, 1);
  final level = licence.level;
  if (!licence.held) {
    return [
      HeldRecord(
        kind: ['training', licence.jurisdictionId, ?level?.name].join('.'),
        validFrom: always,
      ),
    ];
  }
  return [
    if (level != null)
      HeldRecord(
        kind: 'licence.${licence.jurisdictionId}.${level.name}',
        validFrom: licence.issueDate ?? always,
      ),
    if (licence.heldHigherLicence ?? false)
      HeldRecord(
        kind: 'previous_licence.${licence.jurisdictionId}',
        validFrom: always,
      ),
  ];
}

/// FCL.055's fixed per-level validity: Level 6 never expires, Level 5 is
/// valid 6 years, Level 4 is valid 4 years — EASA's implemented figure,
/// not ICAO Doc 9835's own 3-year recommendation for Level 4, which EASA
/// did not adopt as-is.
const Map<int, int> _languageProficiencyValidityMonths = {5: 72, 4: 48};

/// How `FCL.055(d)`'s rule names the language. The pilot types it in, so what
/// they typed is matched loosely, by [isEnglishProficiency].
const englishLanguage = 'English';

/// Whether [held] is a language endorsement for English, however it was typed:
/// `english`, `ENG`, `English (level 4)`.
bool isEnglishProficiency(HeldRating held) =>
    held.kind == HeldRatingKind.languageProficiency &&
    _english.hasMatch(held.designator);

final _english = RegExp(r'^\s*(english|eng|en)\b', caseSensitive: false);

/// [HeldRating] projected to the generic [HeldRecord] shape the currency
/// engine consumes — #52.
///
/// Every kind but [HeldRatingKind.languageProficiency] passes
/// [HeldRating.expiryDate] straight through — it is already the raw fact
/// the licence states, not something to recompute (see the class
/// dartdoc). Language proficiency states its validity date too
/// (`FCL.055(a)`), and only where that was not entered is it worked out from
/// the level.
HeldRecord heldRatingHeldRecord(HeldRating held) {
  final designator = isEnglishProficiency(held)
      ? englishLanguage
      : held.designator;
  return HeldRecord(
    kind: 'rating.${held.jurisdictionId}.${held.kind.name}.$designator',
    validFrom: held.issueDate,
    validUntil: held.kind == HeldRatingKind.languageProficiency
        ? held.expiryDate ??
              _languageProficiencyExpiry(
                held.issueDate,
                held.languageProficiencyLevel,
              )
        : held.expiryDate,
  );
}

CalendarDate? _languageProficiencyExpiry(CalendarDate issueDate, int? level) {
  final months = _languageProficiencyValidityMonths[level];
  if (months == null) {
    return null; // Level 6, or an unrecognised level -- never expires.
  }
  return issueDate.addMonths(months);
}
