import '../model/aircraft.dart';
import '../model/calendar_date.dart';
import 'currency_expiry_projection.dart';
import 'currency_rule.dart';
import 'currency_rule_evaluator.dart';
import 'currency_rule_loader.dart';
import 'evaluation_subject.dart';
import 'recency_group.dart';
import 'rule_result.dart';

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
    required this.privilegeSummary,
    required this.ruleIds,
    this.referenceAircraft,
  });

  final String jurisdictionId;
  final String label;
  final bool isPrimary;
  final String privilegeSummary;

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
  });

  final String title;
  final CurrencyRuleEvaluation evaluation;

  /// Unsatisfied, or satisfied with an [RuleResult.expiresOn] inside the
  /// hero window — [isNearingExpiry]'s own criteria. This is what decides
  /// hero-row membership; "not current, with no explanation" (CLAUDE.md)
  /// applies just as much to an unsatisfied rule with no expiry as to one
  /// about to lapse, so both count as at-risk here.
  final bool isAtRisk;

  /// Not satisfied, but only for one privilege of a certificate that is still
  /// valid for others. Shown as it is, without counting as a problem.
  final bool lapsedTier;

  /// The answer is for one class or type, so it has to be shown with it.
  final bool asksAboutClass;
}

class CurrencyLicenceGroup {
  const CurrencyLicenceGroup({
    required this.jurisdictionId,
    required this.label,
    required this.isPrimary,
    required this.privilegeSummary,
    required this.rows,
  });

  final String jurisdictionId;
  final String label;
  final bool isPrimary;
  final String privilegeSummary;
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
        privilegeSummary: licence.privilegeSummary,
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
  final isAtRisk =
      (!evaluation.result.satisfied && !lapsedTier) ||
      (expiresOn != null &&
          isNearingExpiry(expiresOn, asOf, leadDays: heroLeadDays));
  return CurrencyDashboardRow(
    title: rule.title,
    evaluation: evaluation,
    isAtRisk: isAtRisk,
    lapsedTier: lapsedTier,
    asksAboutClass: asksAboutClass(rule),
  );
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
  return kind != null &&
      requirement.kind == RequirementKind.heldRecordCurrentlyValid &&
      subject.heldRecords.any(
        (r) => kind.startsWith('${r.kind}.') && r.coversDate(asOf),
      );
}
