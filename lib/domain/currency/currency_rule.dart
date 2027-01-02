import 'package:freezed_annotation/freezed_annotation.dart';

import '../model/aircraft.dart';
import '../model/calendar_date.dart';
import '../model/flight_duration.dart';
import 'flight_condition.dart';
import 'rule_window.dart';
import 'simulator_credit.dart';

part 'currency_rule.freezed.dart';

/// One versioned currency rule, as loaded from `assets/rules/*.yaml` — #40.
///
/// [id] identifies the rule across its whole lineage; [effectiveFrom] and
/// [expiresOn] place one version of it in time, per #41 — "a flight in 2019
/// must be evaluated against the rule in force in 2019". Superseded versions
/// are retained (never deleted, per #40's acceptance criteria), so several
/// [CurrencyRule]s can share the same [id].
@freezed
abstract class CurrencyRule with _$CurrencyRule {
  const factory CurrencyRule({
    /// Stable across every version of this rule, e.g.
    /// `easa.fcl060.passenger_recency`.
    required String id,

    /// The [JurisdictionProfile.id] this rule belongs to, e.g.
    /// `eu.easa.part-fcl`.
    required String jurisdictionId,

    /// The regulation this rule implements, e.g. `FCL.060(b)(1)`. Mandatory
    /// per #40 — every [RuleResult] carries it through for display.
    required String citation,

    /// Human display label, e.g. "Passenger recency" — [id] is a dotted
    /// machine string never meant for a screen. Lives here, next to
    /// [citation], rather than as a UI-side `id -> title` lookup table,
    /// which would silently drift the moment a rule file changes.
    required String title,

    /// The date this version takes effect. #41 selects, for a given
    /// evaluation date, the latest version with `effectiveFrom <=` that date.
    required CalendarDate effectiveFrom,

    /// The date this version was superseded, null while still current.
    /// Retained rather than deleted so a historical flight is always
    /// evaluated against the rule actually in force on its date.
    CalendarDate? expiresOn,

    required Requirement requirement,

    /// Which pilots and aircraft this rule concerns. Null means the rule is
    /// only ever evaluated by a caller naming its [id] — see
    /// `applicable_rules.dart`.
    RuleApplicability? appliesTo,
  }) = _CurrencyRule;

  const CurrencyRule._();

  /// This rule, written for one of [RuleApplicability.forEachHeldRecord], as
  /// it reads for the document [kind] whose own name is [name].
  CurrencyRule forHeldRecord(String kind, String name) {
    String fill(String text) =>
        text.replaceAll('{held_record}', kind).replaceAll('{name}', name);
    return copyWith(
      id: '$id:$name',
      title: fill(title),
      requirement: requirement._filled(fill),
      appliesTo: appliesTo?.copyWith(
        anyHeldRecord: [kind],
        forEachHeldRecord: const [],
      ),
    );
  }
}

/// Whether a rule concerns a pilot at all, as opposed to whether they meet
/// it — a pilot with no FAA certificate should never see §61.57.
@freezed
abstract class RuleApplicability with _$RuleApplicability {
  const factory RuleApplicability({
    /// `HeldRecord.kind` values, or dotted prefixes of them. Holding any one
    /// is enough. Empty for a rule written [forEachHeldRecord], which concerns
    /// nobody until it is filled in.
    required List<String> anyHeldRecord,

    /// Kinds, or dotted prefixes of them, each document of which gets its own
    /// copy of the rule: `FCL.740.A(a)` applies to every type rating
    /// separately, and a licence can hold any number. The rule names the
    /// document as `{held_record}`, and `{name}` in its title. See
    /// `CurrencyRuleLoader.forHeldRecords`.
    @Default(<String>[]) List<String> forEachHeldRecord,

    /// Which licence under the rule's own jurisdiction this is for: one based
    /// on the licence of this authority, by jurisdiction id, or
    /// [standaloneLicence]. Null when the rule is the same for both.
    String? licenceBasis,

    /// Must all be held as well as one of [anyHeldRecord], in the same form.
    @Default(<String>[]) List<String> alsoHeldRecords,

    /// One of these, in the same form, must be held as well. Empty asks nothing.
    @Default(<String>[]) List<String> alsoAnyHeldRecord,

    /// Holding every one of these, in the same form, means the rule does not
    /// concern the pilot: another one takes its place, or they are exempt.
    /// Empty when nothing does.
    @Default(<String>[]) List<String> unlessHeldRecords,

    /// For a licence based on another authority's: by that authority's
    /// jurisdiction id, the records of which the licence it is based on must
    /// have one. A basis not named here, or none at all, asks for nothing.
    @Default(<String, List<String>>{}) Map<String, List<String>> basisMustHold,

    /// Only for an aircraft requiring this qualification under the rule's
    /// own jurisdiction (§61.57(a)(1)(ii)'s tailwheel variant).
    AircraftQualification? aircraftRequires,

    /// The complement of [aircraftRequires].
    AircraftQualification? aircraftDoesNotRequire,

    /// Only when the chosen aircraft is of this kind.
    AircraftTrait? aircraftIs,

    /// Stands in for the pilot's chosen aircraft when evaluating
    /// `aircraftMatch` conditions. For a rule about a class rather than an
    /// aircraft: SEP revalidation counts SEP hours even if the last flight
    /// was in a twin.
    Aircraft? referenceClass,
  }) = _RuleApplicability;

  /// The [licenceBasis] of a licence issued on its own merits.
  static const standaloneLicence = 'none';
}

/// What #40 calls "must express": a count or hours total of qualifying
/// flight events within a window, a held document's current validity, or a
/// composite of other requirements — the alternative-means-of-compliance
/// case (#40: "a proficiency check satisfying a requirement in place of
/// recency") is [anyOf] over two differently-shaped requirements, not a
/// distinct kind of its own.
///
/// One flat class with a [kind] discriminator — see `FlightCondition`'s
/// dartdoc for why that shape was chosen over a sealed union in this
/// codebase.
@freezed
abstract class Requirement with _$Requirement {
  const factory Requirement({
    required RequirementKind kind,

    // ---- flightEventCount / flightEventHours.
    CountableFlightEvent? event,
    int? count,
    FlightDuration? hours,
    RuleWindow? window,
    @Default(<FlightCondition>[]) List<FlightCondition> conditions,

    // ---- flightEventCount only.
    SimulatorCredit? simulator,

    // ---- heldRecordCurrentlyValid. Also the "prerequisite on the pilot"
    // case (#40) -- "holds an instrument rating" and "the medical
    // certificate is valid" are the same check: is there a currently-valid
    // HeldRecord of this kind.
    //
    // For aircraftRatingCurrentlyValid it is the prefix the aircraft's own
    // rating is looked up under, e.g. `rating.eu.easa.part-fcl`.
    String? heldRecordKind,

    // ---- metWithinMonths: how long after the single requirement in [of]
    // last held this one still does.
    int? months,

    // ---- heldRecordsAllValid / heldRecordsAnyValid: kinds, or
    // dotted prefixes of them.
    @Default(<String>[]) List<String> heldRecordKinds,

    // ---- allOf / anyOf.
    @Default(<Requirement>[]) List<Requirement> of,
  }) = _Requirement;

  factory Requirement.flightEventCount({
    required CountableFlightEvent event,
    required int count,
    required RuleWindow window,
    List<FlightCondition> conditions = const [],
    SimulatorCredit? simulator,
  }) => Requirement(
    kind: RequirementKind.flightEventCount,
    event: event,
    count: count,
    window: window,
    conditions: conditions,
    simulator: simulator,
  );

  factory Requirement.flightEventHours({
    required CountableFlightEvent event,
    required FlightDuration hours,
    required RuleWindow window,
    List<FlightCondition> conditions = const [],
  }) => Requirement(
    kind: RequirementKind.flightEventHours,
    event: event,
    hours: hours,
    window: window,
    conditions: conditions,
  );

  factory Requirement.heldRecordCurrentlyValid(String heldRecordKind) =>
      Requirement(
        kind: RequirementKind.heldRecordCurrentlyValid,
        heldRecordKind: heldRecordKind,
      );

  /// Holds while [requirement] is met, and for [months] calendar months after
  /// it last was. `§61.57(d)(1)`: an instrument pilot can regain currency
  /// alone until the requirement has gone unmet "for more than six calendar
  /// months". A longer window over the same tasks is not the same question —
  /// it would accept tasks too spread out ever to have made the pilot current.
  factory Requirement.metWithinMonths(int months, Requirement requirement) =>
      Requirement(
        kind: RequirementKind.metWithinMonths,
        months: months,
        of: [requirement],
      );

  factory Requirement.aircraftRatingCurrentlyValid(String prefix) =>
      Requirement(
        kind: RequirementKind.aircraftRatingCurrentlyValid,
        heldRecordKind: prefix,
      );

  factory Requirement.heldRecordsAllValid(List<String> kinds) => Requirement(
    kind: RequirementKind.heldRecordsAllValid,
    heldRecordKinds: kinds,
  );

  factory Requirement.heldRecordsAnyValid(List<String> kinds) => Requirement(
    kind: RequirementKind.heldRecordsAnyValid,
    heldRecordKinds: kinds,
  );

  const Requirement._();

  /// With [fill] applied to everything that can name a held document.
  Requirement _filled(String Function(String) fill) => copyWith(
    heldRecordKind: heldRecordKind == null ? null : fill(heldRecordKind!),
    heldRecordKinds: [for (final kind in heldRecordKinds) fill(kind)],
    window: window?.withAnchorKind(fill),
    conditions: [
      for (final condition in conditions)
        condition.copyWith(
          ratingKind: condition.ratingKind == null
              ? null
              : fill(condition.ratingKind!),
        ),
    ],
    of: [for (final requirement in of) requirement._filled(fill)],
  );

  factory Requirement.allOf(List<Requirement> of) =>
      Requirement(kind: RequirementKind.allOf, of: of);

  factory Requirement.anyOf(List<Requirement> of) =>
      Requirement(kind: RequirementKind.anyOf, of: of);
}

enum RequirementKind {
  flightEventCount,
  flightEventHours,
  heldRecordCurrentlyValid,
  metWithinMonths,

  /// The pilot's class or type rating for the reference aircraft is valid.
  aircraftRatingCurrentlyValid,

  /// Every document of the given kinds that the pilot holds is valid.
  heldRecordsAllValid,

  /// At least one document of the given kinds is valid.
  heldRecordsAnyValid,
  allOf,
  anyOf,
}

/// A per-flight numeric fact [Requirement.flightEventCount] and
/// [Requirement.flightEventHours] can sum across a flight set.
///
/// `landings` and `takeoffs` read [Flight.landings]/[Flight.takeoffs]
/// narrowed by [FlightCondition.dayNight] and [FlightCondition.landingType];
/// `approaches` sums [Approach.count]; `holdingProcedures` reads
/// [Flight.holdingProceduresCount]; `trackingPerformed` reads
/// [Flight.trackingPerformed] as a presence fact (0 or 1, not a count);
/// `flights` counts the flight itself, so hours can be totalled without
/// asking for a landing on each one;
/// `sailplaneTows`, `bannerTows` and `mountainLandings` read
/// [Flight.special]; `faaGliderTows` counts real and simulated tows made with
/// a qualified tow pilot aboard, and `aerotowLaunches` how many times a glider
/// was launched by aerotow (`§61.69(a)(6)`);
/// `routeSectors` reads [Flight.routeSectors], and `ifrTime` totals
/// [Flight.ifrTime] rather than the length of the flight;
/// the alt-compliance values (#121) read
/// [Flight.alternativeComplianceEvents] the same way — each is a growth of
/// this enum with one more `_eventCount` dispatch case, the kind of
/// addition CLAUDE.md's jurisdiction-primitive acceptance test describes,
/// not "touching the evaluator" in the sense #42 warns against.
enum CountableFlightEvent {
  landings,
  takeoffs,
  approaches,
  holdingProcedures,
  trackingPerformed,
  flights,
  routeSectors,
  ifrTime,
  sailplaneTows,
  bannerTows,
  mountainLandings,
  faaGliderTows,
  aerotowLaunches,
  faaFlightReview,
  faaInstrumentProficiencyCheck,
  faaPracticalTestPassed,
  faaProficiencyProgramPhase,

  /// Passed ones only, like [faaPracticalTestPassed].
  faaPicProficiencyCheckPassed,
  faaSecondInCommandTraining,
  easaClassRatingProficiencyCheck,
  easaInstrumentProficiencyCheck,
  easaMountainRatingProficiencyCheck,
  easaSkillTest,
  easaAssessmentOfCompetence,
}
