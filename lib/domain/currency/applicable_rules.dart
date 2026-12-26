import '../model/aircraft.dart';
import '../model/calendar_date.dart';
import '../pilot_record/held_rating.dart';
import '../pilot_record/medical_certificate.dart';
import 'currency_dashboard.dart';
import 'currency_rule.dart';
import 'currency_rule_loader.dart';
import 'held_record.dart';
import 'rule_window.dart';

/// The rules in force on [asOf] that concern a pilot holding [heldRecords],
/// asking about [referenceAircraft] — each rule's own `applies_to` decides.
///
/// A lapsed record still selects its rules: the pilot needs to see "medical
/// expired", not have the row vanish.
///
/// A rule whose window is anchored to a rating's expiry is left out when no
/// such expiry is on record, because the engine has no window to evaluate
/// and refuses rather than guessing one.
List<CurrencyRule> applicableRules({
  required CurrencyRuleLoader loader,
  required List<HeldRecord> heldRecords,
  required Aircraft? referenceAircraft,
  required CalendarDate asOf,
}) => [
  for (final rule in loader.allInForce(asOf))
    if (_applies(rule, heldRecords, referenceAircraft) &&
        _anchorsResolve(rule.requirement, heldRecords))
      rule,
];

bool _applies(CurrencyRule rule, List<HeldRecord> held, Aircraft? aircraft) {
  final appliesTo = rule.appliesTo;
  if (appliesTo == null) return false;

  final holds = held.any(
    (record) => appliesTo.anyHeldRecord.any(
      (kind) => record.kind == kind || record.kind.startsWith('$kind.'),
    ),
  );
  if (!holds) return false;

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
  return requirement.of.every((r) => _anchorsResolve(r, held));
}

/// One [CurrencyLicenceSpec] per authority the pilot holds a rating or
/// medical under, primary first. [labels] supplies display names by
/// jurisdiction id.
List<CurrencyLicenceSpec> currencyLicences({
  required List<HeldRating> ratings,
  required List<MedicalCertificate> medicals,
  required List<CurrencyRule> rules,
  required String? primaryJurisdictionId,
  required Map<String, String> labels,
}) {
  final ids = {
    for (final rating in ratings) rating.jurisdictionId,
    for (final medical in medicals) medical.jurisdictionId,
  }.toList();
  ids.sort((a, b) {
    if (a == primaryJurisdictionId) return -1;
    if (b == primaryJurisdictionId) return 1;
    return a.compareTo(b);
  });
  return [
    for (final id in ids)
      CurrencyLicenceSpec(
        jurisdictionId: id,
        label: labels[id] ?? id,
        isPrimary: id == primaryJurisdictionId,
        privilegeSummary: ratingSummary(ratings, id),
        ruleIds: [
          for (final rule in rules)
            if (rule.jurisdictionId == id) rule.id,
        ],
      ),
  ];
}

/// The designators held under [jurisdictionId], e.g. `SEP(land) · IR`.
String ratingSummary(List<HeldRating> ratings, String jurisdictionId) => {
  for (final rating in ratings)
    if (rating.jurisdictionId == jurisdictionId) rating.designator,
}.join(' · ');
