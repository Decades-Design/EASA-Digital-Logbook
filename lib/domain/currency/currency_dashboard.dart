import '../model/aircraft.dart';
import '../model/calendar_date.dart';
import 'currency_expiry_projection.dart';
import 'currency_rule.dart';
import 'currency_rule_evaluator.dart';
import 'currency_rule_loader.dart';
import 'evaluation_subject.dart';
import 'recency_group.dart';
import 'rule_result.dart';
import 'rule_window.dart';

/// One held licence's worth of currency rows to evaluate — the Currency
/// screen's per-licence grouping (CLAUDE.md: "show all held licences
/// grouped, always").
///
/// Built from what the pilot actually holds by `currencyLicences`
/// (`applicable_rules.dart`).
class CurrencyLicenceSpec {
  const CurrencyLicenceSpec({
    required this.jurisdictionId,
    required this.label,
    required this.isPrimary,
    required this.ruleIds,
    this.referenceAircraft,
  });

  final String jurisdictionId;
  final String label;
  final bool isPrimary;

  /// Stands for the class or type asked about under this licence, since two
  /// authorities do not group aircraft alike. Null leaves the subject's own.
  final Aircraft? referenceAircraft;

  /// Which loaded [CurrencyRule] ids apply under this licence, in display
  /// order.
  final List<String> ruleIds;
}

/// One evaluated currency rule, ready to render as a row.
class CurrencyDashboardRow {
  const CurrencyDashboardRow({
    required this.title,
    required this.evaluation,
    required this.isAtRisk,
    this.lapsedTier = false,
    this.asksAboutClass = false,
    this.dueBy,
  });

  final String title;
  final CurrencyRuleEvaluation evaluation;

  /// Unsatisfied, or satisfied with an [RuleResult.expiresOn] inside the
  /// hero window — [isNearingExpiry]'s own criteria. For a revalidation see
  /// [dueBy]. This is what decides
  /// hero-row membership; "not current, with no explanation" (CLAUDE.md)
  /// applies just as much to an unsatisfied rule with no expiry as to one
  /// about to lapse, so both count as at-risk here.
  final bool isAtRisk;

  /// Not satisfied, but only for one privilege of a certificate that is still
  /// valid for others. Shown as it is, without counting as a problem.
  final bool lapsedTier;

  /// The answer is for one class or type, so it has to be shown with it.
  final bool asksAboutClass;

  /// Set for a revalidation not done yet while the rating it renews is still
  /// valid: the rating's expiry. The pilot is legal until then, so this is
  /// something to do and not something wrong.
  final CalendarDate? dueBy;

  /// The pilot is missing something now.
  bool get isNotCurrent =>
      !evaluation.result.satisfied && !lapsedTier && dueBy == null;
}

class CurrencyLicenceGroup {
  const CurrencyLicenceGroup({
    required this.jurisdictionId,
    required this.label,
    required this.isPrimary,
    required this.rows,
  });

  final String jurisdictionId;
  final String label;
  final bool isPrimary;
  final List<CurrencyDashboardRow> rows;
}

/// Every held licence's currency rows, grouped for display — the Currency
/// screen's whole data model, built fresh from [buildCurrencyDashboard] on
/// each load rather than cached, since it is cheap and always as-of "now".
class CurrencyDashboard {
  const CurrencyDashboard({required this.groups});

  final List<CurrencyLicenceGroup> groups;

  /// Rows worth surfacing in the hero row — across every group, in group
  /// order. Empty when nothing is expired or due soon, which hides the
  /// whole hero row (the mockup's own rule: "nothing appears there unless
  /// it is expired or inside 30 days").
  List<CurrencyDashboardRow> get atRiskRows => [
    for (final group in groups)
      for (final row in group.rows)
        if (row.isAtRisk) row,
  ];
}

/// Resolves, evaluates and groups every rule named by [licences] — the
/// Currency screen's whole pipeline, kept as one pure function so it can be
/// unit-tested without a widget tree.
///
/// [heroLeadDays] is [isNearingExpiry]'s own `leadDays` parameter, exposed
/// rather than hard-coded per that function's own dartdoc ("always
/// caller-supplied, never a fixed default").
CurrencyDashboard buildCurrencyDashboard({
  required List<CurrencyLicenceSpec> licences,
  required CurrencyRuleLoader loader,
  required EvaluationSubject subject,
  required CalendarDate asOf,
  CurrencyRuleEvaluator evaluator = const CurrencyRuleEvaluator(),
  int heroLeadDays = 30,
}) {
  final groups = <CurrencyLicenceGroup>[];
  for (final licence in licences) {
    final licenceSubject = EvaluationSubject(
      flights: subject.flights,
      referenceAircraft: licence.referenceAircraft ?? subject.referenceAircraft,
      heldRecords: subject.heldRecords,
    );
    final rows = <CurrencyDashboardRow>[
      for (final ruleId in licence.ruleIds)
        _evaluateRow(
          ruleId,
          loader,
          evaluator,
          licenceSubject,
          asOf,
          heroLeadDays,
        ),
    ];
    groups.add(
      CurrencyLicenceGroup(
        jurisdictionId: licence.jurisdictionId,
        label: licence.label,
        isPrimary: licence.isPrimary,
        rows: rows,
      ),
    );
  }
  return CurrencyDashboard(groups: groups);
}

CurrencyDashboardRow _evaluateRow(
  String ruleId,
  CurrencyRuleLoader loader,
  CurrencyRuleEvaluator evaluator,
  EvaluationSubject subject,
  CalendarDate asOf,
  int heroLeadDays,
) {
  final rule = loader.resolve(ruleId, asOf);
  final referenceClass = rule.appliesTo?.referenceClass;
  final evaluation = evaluator.evaluateRule(
    rule,
    referenceClass == null
        ? subject
        : EvaluationSubject(
            flights: subject.flights,
            referenceAircraft: referenceClass,
            heldRecords: subject.heldRecords,
          ),
    asOf,
  );
  final expiresOn = evaluation.result.expiresOn;
  final lapsedTier =
      !evaluation.result.satisfied &&
      _onlyHigherPrivilegeLapsed(rule.requirement, subject, asOf);
  final revalidation = evaluation.result.satisfied
      ? null
      : _openRevalidation(rule.requirement, subject, asOf);
  final isAtRisk =
      (!evaluation.result.satisfied &&
          !lapsedTier &&
          (revalidation?.isUrgent ?? true)) ||
      (expiresOn != null &&
          isNearingExpiry(expiresOn, asOf, leadDays: heroLeadDays));
  return CurrencyDashboardRow(
    title: rule.title,
    evaluation: evaluation,
    isAtRisk: isAtRisk,
    lapsedTier: lapsedTier,
    asksAboutClass: asksAboutClass(rule),
    dueBy: revalidation?.dueBy,
  );
}

/// When [requirement] counts back from the expiry of a rating that is still
/// valid, that expiry, and whether every period it counts over has begun: for
/// `FCL.740.A(b)(1)`, the last 3 months, when a proficiency check can be taken.
({CalendarDate dueBy, bool isUrgent})? _openRevalidation(
  Requirement requirement,
  EvaluationSubject subject,
  CalendarDate asOf,
) {
  final ranges = [
    for (final window in _expiryWindows(requirement))
      window.rangeEndingAt(asOf, heldRecords: subject.heldRecords),
  ];
  if (ranges.isEmpty || ranges.any((range) => range.end < asOf)) return null;
  return (
    dueBy: ranges.map((r) => r.end).reduce((a, b) => a < b ? a : b),
    isUrgent: ranges.every((range) => range.start <= asOf),
  );
}

Iterable<RuleWindow> _expiryWindows(Requirement requirement) sync* {
  final window = requirement.window;
  if (window != null && window.anchor == WindowAnchor.heldRecordExpiry) {
    yield window;
  }
  yield* requirement.of.expand(_expiryWindows);
}

/// Whether [requirement] asks for one privilege of a certificate that is still
/// valid for the others. `§61.23(d)`: a first-class medical stops covering
/// airline transport flying long before private flying, and the app does not
/// know which the pilot does, so that is stated and not raised as an alarm.
///
/// Kinds are dotted, the narrower one being the certificate's plus a segment.
bool _onlyHigherPrivilegeLapsed(
  Requirement requirement,
  EvaluationSubject subject,
  CalendarDate asOf,
) {
  final kind = requirement.heldRecordKind;
  bool holds(String wanted) =>
      subject.heldRecords.any((r) => r.kind == wanted && r.coversDate(asOf));
  // MED.A.030(c)(2): a private licence needs no more than Class 2, which a
  // Class 1 goes on being after its own shorter period.
  if (kind == 'medical_certificate.easaClass1') {
    return holds('medical_certificate.easaClass2') &&
        holds('licence.eu.easa.part-fcl.ppl');
  }
  return kind != null &&
      requirement.kind == RequirementKind.heldRecordCurrentlyValid &&
      subject.heldRecords.any(
        (r) => kind.startsWith('${r.kind}.') && r.coversDate(asOf),
      );
}
