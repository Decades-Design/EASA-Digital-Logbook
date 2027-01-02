import '../model/aircraft.dart';
import '../model/calendar_date.dart';
import '../pilot_record/held_rating.dart';
import '../pilot_record/licence.dart';
import 'currency_dashboard.dart';
import 'currency_rule.dart';
import 'currency_rule_loader.dart';
import 'held_record.dart';
import 'rule_window.dart';

/// The rules in force on [asOf] that concern a pilot holding [heldRecords]
/// under [licences], asking about [referenceAircraft] — each rule's own `applies_to` decides.
///
/// A lapsed record still selects its rules: the pilot needs to see "medical
/// expired", not have the row vanish.
///
/// A rule whose window is anchored to a document's expiry or issue is left out
/// when no such date is on record, because the engine has no window to evaluate
/// and refuses rather than guessing one.
List<CurrencyRule> applicableRules({
  required CurrencyRuleLoader loader,
  required List<Licence> licences,
  required List<HeldRecord> heldRecords,
  required Aircraft? referenceAircraft,
  required CalendarDate asOf,
}) => [
  for (final rule in loader.allInForce(asOf))
    if (_applies(rule, licences, heldRecords, referenceAircraft) &&
        _anchorsResolve(rule.requirement, heldRecords))
      rule,
];

bool _applies(
  CurrencyRule rule,
  List<Licence> licences,
  List<HeldRecord> held,
  Aircraft? aircraft,
) {
  final appliesTo = rule.appliesTo;
  if (appliesTo == null) return false;

  bool holds(String kind) =>
      held.any((r) => r.kind == kind || r.kind.startsWith('$kind.'));
  if (!appliesTo.anyHeldRecord.any(holds)) return false;
  if (!appliesTo.alsoHeldRecords.every(holds)) return false;
  final unless = appliesTo.unlessHeldRecords;
  if (unless.isNotEmpty && unless.every(holds)) return false;

  final own = licences.where((l) => l.jurisdictionId == rule.jurisdictionId);
  // A licence not held yet gives no privileges to be current for. Only the rules
  // that name a student apply.
  if (own.any((l) => !l.held) &&
      !appliesTo.anyHeldRecord.any(
        (kind) => kind.startsWith('training.') && holds(kind),
      )) {
    return false;
  }
  final basis = appliesTo.licenceBasis;
  if (basis == RuleApplicability.standaloneLicence) {
    if (own.any((l) => l.basedOnJurisdictionId != null)) return false;
  } else if (basis != null &&
      !own.any((l) => l.basedOnJurisdictionId == basis)) {
    return false;
  }
  for (final licence in own) {
    final needed = appliesTo.basisMustHold[licence.basedOnJurisdictionId];
    if (needed != null && !holds(needed)) return false;
  }

  final trait = appliesTo.aircraftIs;
  if (trait != null && (aircraft == null || !trait.describes(aircraft))) {
    return false;
  }

  final required =
      aircraft?.requiredQualifications[rule.jurisdictionId] ?? const {};
  final needs = appliesTo.aircraftRequires;
  if (needs != null && !required.contains(needs)) return false;
  final excludes = appliesTo.aircraftDoesNotRequire;
  return excludes == null || !required.contains(excludes);
}

bool _anchorsResolve(Requirement requirement, List<HeldRecord> held) {
  final window = requirement.window;
  if (window != null && window.anchor == WindowAnchor.heldRecordExpiry) {
    final kind = window.anchorHeldRecordKind;
    if (!held.any((r) => r.kind == kind && r.validUntil != null)) return false;
  }
  if (window != null && window.anchor == WindowAnchor.heldRecordIssue) {
    if (!held.any((r) => r.kind == window.anchorHeldRecordKind)) return false;
  }
  return requirement.of.every((r) => _anchorsResolve(r, held));
}

/// One [CurrencyLicenceSpec] per licence held, in the pilot's own order.
/// [labels] supplies display names by jurisdiction id, and [referenceAircraft]
/// what the pilot is asking about under each.
List<CurrencyLicenceSpec> currencyLicences({
  required List<Licence> licences,
  required List<CurrencyRule> rules,
  required Map<String, String> labels,
  Map<String, Aircraft> referenceAircraft = const {},
  Map<String, bool?> multiPilotOperation = const {},
}) => [
  for (final (index, licence) in licences.indexed)
    CurrencyLicenceSpec(
      jurisdictionId: licence.jurisdictionId,
      label: labels[licence.jurisdictionId] ?? licence.jurisdictionId,
      isPrimary: index == 0,
      ruleIds: [
        for (final rule in rules)
          if (rule.jurisdictionId == licence.jurisdictionId) rule.id,
      ],
      referenceAircraft: referenceAircraft[licence.jurisdictionId],
      multiPilotOperation: multiPilotOperation[licence.jurisdictionId],
    ),
];

/// The designators held under [jurisdictionId], e.g. `SEP(land) · IR`.
String ratingSummary(List<HeldRating> ratings, String jurisdictionId) => {
  for (final rating in ratings)
    if (rating.jurisdictionId == jurisdictionId)
      switch (rating.kind) {
        HeldRatingKind.towingRating => '${rating.designator} towing',
        HeldRatingKind.aerobaticRating => 'Aerobatic',
        HeldRatingKind.mountainRating => 'Mountain',
        _ => rating.designator,
      },
}.join(' · ');
