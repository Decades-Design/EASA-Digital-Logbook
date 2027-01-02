import '../model/aircraft.dart';
import '../primitives/easa_aircraft_class.dart';
import '../primitives/faa_aircraft_class.dart';
import 'currency_rule.dart';
import 'flight_condition.dart';

/// Aircraft that one authority's recency rules cannot tell apart: a class or
/// type, and what else those rules ask of the aircraft. "Am I current in
/// SEP(land)?" has one answer for all of [aircraft].
class RecencyGroup {
  const RecencyGroup({
    required this.name,
    required this.qualifications,
    required this.multiPilotOperation,
    required this.reference,
    required this.aircraft,
    required this.unplaced,
    required this.unconfirmedClass,
    required this.unconfirmedQualifications,
  });

  /// `SEP(land)`, `ASEL` or a type rating, or a registration when [unplaced].
  final String name;

  /// What sets this group apart from another of the same [name]: §61.57(a)
  /// (1)(ii) has its own rule for tailwheel aeroplanes.
  final Set<AircraftQualification> qualifications;

  /// Whether this is about multi-pilot operations, which `FCL.060(b)(1)` keeps
  /// apart from single-pilot ones. Null under an authority that does not.
  final bool? multiPilotOperation;

  /// Stands for the group when a rule is evaluated.
  final Aircraft reference;

  /// The aircraft flown, most recent first.
  final List<Aircraft> aircraft;

  /// Neither a class nor a type is recorded, so this is one aircraft alone.
  final bool unplaced;

  /// Aircraft placed here by details that were never filled in.
  final List<Aircraft> unconfirmedClass;

  /// Aircraft nobody has said the requirements of, taken as needing none of
  /// the qualifications that would put them in another group.
  final List<Aircraft> unconfirmedQualifications;

  /// Identifies the group among one jurisdiction's.
  String get key => [
    name,
    for (final q in qualifications) q.name,
    if (multiPilotOperation ?? false) 'multiPilot',
  ].join('+');

  /// Whether the pilot has to be told which form of operation this is about:
  /// [groups] has the other form too, or the aircraft can be flown in either
  /// and only multi-pilot operations were. Someone who only ever flies
  /// single-pilot has nothing to tell apart.
  bool namesFormOfOperation(Iterable<RecencyGroup> groups) =>
      multiPilotOperation != null &&
      (groups.any(
            (other) =>
                other.multiPilotOperation != multiPilotOperation &&
                other.name == name &&
                other.qualifications.length == qualifications.length &&
                other.qualifications.containsAll(qualifications),
          ) ||
          multiPilotOperation! && aircraft.any((a) => !a.requiresMultiCrew));
}

/// An aircraft flown, and whether in multi-pilot operations.
typedef FlownAircraft = ({Aircraft aircraft, bool multiPilotOperation});

/// The groups [flown] falls into under [jurisdictionId], most recently flown
/// first. [flown] is newest first; a repeated registration counts once for each
/// form of operation the rules tell apart.
///
/// How finely to group is read from the [rules] themselves, so an authority
/// needs no code of its own here. Empty when none of them asks about a class.
List<RecencyGroup> recencyGroups({
  required Iterable<FlownAircraft> flown,
  required String jurisdictionId,
  required Iterable<CurrencyRule> rules,
}) {
  final own = [
    for (final rule in rules)
      if (rule.jurisdictionId == jurisdictionId) rule,
  ];
  // A rule about one type alone does not decide how the rest are grouped:
  // §61.58(a)(2) asks about the type, §61.57(a) about the class.
  final levels = own.expand(_classMatches);
  final level =
      levels.where((l) => l != AircraftMatch.sameType).firstOrNull ??
      levels.firstOrNull;
  if (level == null) return const [];
  final splitting = {
    for (final rule in own) ...[
      ?rule.appliesTo?.aircraftRequires,
      ?rule.appliesTo?.aircraftDoesNotRequire,
    ],
  };

  final splitsOperations = own
      .expand((rule) => _leaves(rule.requirement))
      .expand((leaf) => leaf.conditions)
      .any((c) => c.kind == ConditionKind.sameFormOfOperation);

  final groups = <String, RecencyGroup>{};
  final seen = <(String, bool?)>{};
  for (final (:aircraft, :multiPilotOperation) in flown) {
    final multiPilot = splitsOperations
        ? multiPilotOperation || aircraft.requiresMultiCrew
        : null;
    if (!seen.add((aircraft.registration, multiPilot))) continue;
    final recorded = aircraft.requiredQualifications[jurisdictionId];
    final qualifications = splitting.intersection(recorded ?? const {});
    for (final place in _places(aircraft, level)) {
      final candidate = RecencyGroup(
        name: place.name,
        qualifications: qualifications,
        multiPilotOperation: multiPilot,
        reference: place.reference,
        aircraft: [aircraft],
        unplaced: place.unplaced,
        unconfirmedClass: [if (place.unconfirmed) aircraft],
        unconfirmedQualifications: [
          // The only such qualification is a tailwheel, and §61.57(a)(1)(ii)
          // is about aeroplanes.
          if (recorded == null &&
              splitting.isNotEmpty &&
              aircraft.category == AircraftCategory.aeroplane)
            aircraft,
        ],
      );
      groups.update(
        candidate.key,
        (group) => RecencyGroup(
          name: group.name,
          qualifications: group.qualifications,
          multiPilotOperation: group.multiPilotOperation,
          reference: group.reference,
          aircraft: [...group.aircraft, ...candidate.aircraft],
          unplaced: group.unplaced,
          unconfirmedClass: [
            ...group.unconfirmedClass,
            ...candidate.unconfirmedClass,
          ],
          unconfirmedQualifications: [
            ...group.unconfirmedQualifications,
            ...candidate.unconfirmedQualifications,
          ],
        ),
        ifAbsent: () => candidate,
      );
    }
  }
  return groups.values.toList();
}

/// Whether [rule]'s answer is for one class or type of aircraft.
bool asksAboutClass(CurrencyRule rule) =>
    rule.appliesTo?.referenceClass == null &&
    (rule.appliesTo?.aircraftIs != null ||
        _classMatches(rule).isNotEmpty ||
        _leaves(
          rule.requirement,
        ).any((r) => r.kind == RequirementKind.aircraftRatingCurrentlyValid));

/// Whether [rule] looks only at dates on documents, so that it can be answered
/// before any flight is logged. A rule that counts flying cannot: a logbook
/// nobody has filled yet says nothing about how much the pilot has flown.
bool needsOnlyDocuments(CurrencyRule rule) =>
    !asksAboutClass(rule) &&
    _leaves(rule.requirement).every(
      (r) => const {
        RequirementKind.heldRecordCurrentlyValid,
        RequirementKind.heldRecordsAllValid,
        RequirementKind.heldRecordsAnyValid,
      }.contains(r.kind),
    );

typedef _Place = ({
  String name,
  Aircraft reference,
  bool unplaced,
  bool unconfirmed,
});

/// Mirrors how the evaluator compares a flown aircraft at [level].
Iterable<_Place> _places(Aircraft aircraft, AircraftMatch level) {
  final type = aircraft.typeRatingDesignator;
  // The importers' "not stated" for an aeroplane, which no real one is.
  final noEngine =
      aircraft.category == AircraftCategory.aeroplane &&
      aircraft.engineType == EngineType.none;

  final surfaces = [
    for (final surface in [OperatingSurface.land, OperatingSurface.sea])
      if (aircraft.operatingSurface == surface ||
          aircraft.operatingSurface == OperatingSurface.amphibian)
        // An amphibian is in both classes, but the question is about one.
        aircraft.copyWith(operatingSurface: surface),
  ];

  if (level == AircraftMatch.classOrTypeIfRequired) {
    return [
      if (type != null)
        (name: type, reference: aircraft, unplaced: false, unconfirmed: false)
      else
        // Only aeroplanes have a class for each surface.
        for (final MapEntry(key: name, value: reference) in {
          for (final one in surfaces) faaClasses(one).single: one,
        }.entries)
          (
            name: name,
            reference: reference,
            unplaced: false,
            unconfirmed:
                noEngine ||
                // §61.31(a)(2): every turbojet needs a type rating.
                aircraft.engineType == EngineType.turbojet ||
                aircraft.engineType == EngineType.turbofan,
          ),
    ];
  }

  final classes = level == AircraftMatch.sameType
      ? const <String>{}
      : easaClassRatings(aircraft);
  if (classes.isEmpty) {
    return [
      (
        name: type ?? aircraft.registration,
        reference: aircraft,
        unplaced: type == null,
        unconfirmed: type == null,
      ),
    ];
  }
  return [
    for (final one in surfaces)
      (
        name: easaClassRatings(one).single,
        reference: one,
        unplaced: false,
        unconfirmed: false,
      ),
  ];
}

/// The class or type comparisons [rule] makes with the chosen aircraft.
/// `sameCategory` is wider than any group, so it does not shape one.
Iterable<AircraftMatch> _classMatches(CurrencyRule rule) =>
    rule.appliesTo?.referenceClass != null
    ? const []
    : _leaves(rule.requirement)
          .expand((leaf) => leaf.conditions)
          .map((condition) => condition.aircraftMatch)
          .nonNulls
          .where((match) => match != AircraftMatch.sameCategory);

Iterable<Requirement> _leaves(Requirement requirement) =>
    requirement.of.isEmpty ? [requirement] : requirement.of.expand(_leaves);
