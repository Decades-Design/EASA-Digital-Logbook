import 'dart:math';

import '../model/aircraft.dart';
import '../model/calendar_date.dart';
import '../model/flight.dart';
import '../model/flight_duration.dart';
import '../model/countersignature.dart';
import '../model/instructor_presence.dart';
import '../model/special_operations.dart';
import '../primitives/easa_aircraft_class.dart';
import '../primitives/faa_aircraft_class.dart';
import 'counted_entry.dart';
import 'currency_rule.dart';
import 'evaluation_subject.dart';
import 'flight_condition.dart';
import 'held_record.dart';
import 'rule_result.dart';
import 'rule_window.dart';

/// Evaluates any schema-conformant [CurrencyRule] against an
/// [EvaluationSubject] with no rule-specific code — #42. If a new
/// jurisdiction rule needs a change here rather than just a new
/// [CurrencyRule] value, the schema (#40) is missing an expression; see
/// that issue's own acceptance criterion.
///
/// Stateless and deterministic: the only inputs to [evaluateRequirement]
/// are its three arguments, so the same call always produces the same
/// [RuleResult] — #42's "deterministic given the same inputs and evaluation
/// date".
class CurrencyRuleEvaluator {
  const CurrencyRuleEvaluator();

  /// Evaluates [rule] as a whole, labelling the result with its id and
  /// citation for display.
  CurrencyRuleEvaluation evaluateRule(
    CurrencyRule rule,
    EvaluationSubject subject,
    CalendarDate asOf,
  ) => CurrencyRuleEvaluation(
    ruleId: rule.id,
    citation: rule.citation,
    result: evaluateRequirement(rule.requirement, subject, asOf),
  );

  /// Evaluates one [Requirement] node, recursing into [Requirement.of] for
  /// [RequirementKind.allOf]/[RequirementKind.anyOf].
  RuleResult evaluateRequirement(
    Requirement requirement,
    EvaluationSubject subject,
    CalendarDate asOf,
  ) {
    switch (requirement.kind) {
      case RequirementKind.flightEventCount:
        return _evaluateFlightEventCount(requirement, subject, asOf);
      case RequirementKind.flightEventHours:
        return _evaluateFlightEventHours(requirement, subject, asOf);
      case RequirementKind.heldRecordCurrentlyValid:
        return _evaluateHeldRecordCurrentlyValid(requirement, subject, asOf);
      case RequirementKind.metWithinMonths:
        return _evaluateMetWithinMonths(requirement, subject, asOf);
      case RequirementKind.aircraftRatingCurrentlyValid:
        return _evaluateAircraftRating(requirement, subject, asOf);
      case RequirementKind.heldRecordsAllValid:
        return _evaluateHeldRecordsAllValid(requirement, subject, asOf);
      case RequirementKind.heldRecordsAnyValid:
        return _evaluateHeldRecordsAnyValid(requirement, subject, asOf);
      case RequirementKind.allOf:
        return _evaluateAllOf(requirement, subject, asOf);
      case RequirementKind.anyOf:
        return _evaluateAnyOf(requirement, subject, asOf);
    }
  }

  RuleResult _evaluateFlightEventCount(
    Requirement requirement,
    EvaluationSubject subject,
    CalendarDate asOf,
  ) {
    final window = requirement.window!;
    final range = window.rangeEndingAt(asOf, heldRecords: subject.heldRecords);

    final occurrences = <_Occurrence<int>>[];
    final unconfirmedIds = <String>[];
    UnconfirmedFact? unconfirmedFact;
    final simulator = requirement.simulator;
    final entries = [
      if (simulator == null || !simulator.only)
        for (final flight in subject.flights) CountedEntry.flight(flight),
      if (simulator != null)
        for (final session in subject.sessions) CountedEntry.session(session),
    ];
    for (final candidate in entries) {
      // An unrecorded result is neither a pass nor a fail, so an entry that
      // meets everything else is reported instead of left out in silence.
      final resultUnknown =
          candidate.assessmentResult == null &&
          _has(requirement.conditions, ConditionKind.assessmentPassed);
      final qualifying = _qualifying(
        candidate,
        resultUnknown
            ? [
                for (final condition in requirement.conditions)
                  if (condition.kind != ConditionKind.assessmentPassed)
                    condition,
              ]
            : requirement.conditions,
        subject,
      );
      if (qualifying == null) continue;
      final (:entry, :surfaceKnown) = qualifying;
      final date = entry.date;
      if (date < range.start || date > range.end) {
        continue;
      }
      if (!surfaceKnown) {
        if (_eventCount(entry, requirement.event!, requirement.conditions) >
            0) {
          unconfirmedIds.add(entry.id);
          unconfirmedFact = UnconfirmedFact.waterLandings;
        }
        continue;
      }
      final session = entry.session;
      final accepted = session == null ? true : simulator!.accepts(session);
      if (accepted == false) continue;
      final weight = _eventCount(
        entry,
        requirement.event!,
        requirement.conditions,
      );
      if (resultUnknown) {
        if (weight > 0) {
          unconfirmedIds.add(entry.id);
          unconfirmedFact = UnconfirmedFact.assessmentResult;
        }
        continue;
      }
      if (weight > 0 && accepted == true) {
        occurrences.add(_Occurrence(entry.id, date, weight));
      }
      final unconfirmed = weight > 0 && accepted == null
          ? UnconfirmedFact.simulatorDetails
          : _unconfirmedFact(entry, requirement.event!, requirement.conditions);
      if (unconfirmed != null) {
        unconfirmedIds.add(entry.id);
        unconfirmedFact = unconfirmed;
      }
    }
    occurrences.sort((a, b) => b.date.compareTo(a.date));

    var cumulative = 0;
    final contributingIds = <String>[];
    CalendarDate? anchorDate;
    for (final occurrence in occurrences) {
      if (cumulative >= requirement.count!) {
        break;
      }
      cumulative += occurrence.weight;
      contributingIds.add(occurrence.flightId);
      anchorDate = occurrence.date;
    }

    final satisfied = cumulative >= requirement.count!;
    final label = _describeEvent(requirement.event!, requirement.conditions);
    return RuleResult(
      satisfied: satisfied,
      explanation: satisfied
          ? '$cumulative of ${requirement.count} $label within the window'
          : '$cumulative of ${requirement.count} $label; needs '
                '${requirement.count! - cumulative} more',
      expiresOn: satisfied ? _windowExpiry(window, range, anchorDate!) : null,
      contributingFlightIds: contributingIds,
      unconfirmedFlightIds: satisfied ? const [] : unconfirmedIds,
      unconfirmedFact: satisfied ? null : unconfirmedFact,
      progress: RuleProgress.count(
        current: cumulative,
        required: requirement.count!,
      ),
    );
  }

  RuleResult _evaluateFlightEventHours(
    Requirement requirement,
    EvaluationSubject subject,
    CalendarDate asOf,
  ) {
    final window = requirement.window!;
    final range = window.rangeEndingAt(asOf, heldRecords: subject.heldRecords);

    // FCL.140.A(d), the only rule that counts hours flown this way.
    final saysUnsigned = requirement.conditions.any(
      (c) => c.capacity == CapacityRequirement.picOrUnderInstruction,
    );
    final unsignedIds = <String>{};

    final occurrences = <_Occurrence<FlightDuration>>[];
    final unconfirmedIds = <String>[];
    UnconfirmedFact? unconfirmedFact;
    for (final record in subject.flights) {
      final qualifying = _qualifying(
        CountedEntry.flight(record),
        requirement.conditions,
        subject,
      );
      if (qualifying == null) continue;
      final (:entry, :surfaceKnown) = qualifying;
      final date = entry.date;
      if (date < range.start || date > range.end) {
        continue;
      }
      final unconfirmed = surfaceKnown
          ? _unconfirmedFact(entry, requirement.event!, requirement.conditions)
          : UnconfirmedFact.waterLandings;
      if (unconfirmed != null) {
        unconfirmedIds.add(entry.id);
        unconfirmedFact = unconfirmed;
      }
      if (!surfaceKnown) continue;
      final qualifies =
          _eventCount(entry, requirement.event!, requirement.conditions) > 0;
      if (!qualifies) {
        continue;
      }
      if (saysUnsigned && _isUnsignedInstruction(entry)) {
        unsignedIds.add(entry.id);
      }
      occurrences.add(
        _Occurrence(entry.id, date, _eventHours(entry, requirement.event!)),
      );
    }
    occurrences.sort((a, b) => b.date.compareTo(a.date));

    var cumulative = FlightDuration.zero;
    var unsigned = FlightDuration.zero;
    final contributingIds = <String>[];
    CalendarDate? anchorDate;
    for (final occurrence in occurrences) {
      if (cumulative >= requirement.hours!) {
        break;
      }
      cumulative += occurrence.weight;
      if (unsignedIds.contains(occurrence.flightId)) {
        unsigned += occurrence.weight;
      }
      contributingIds.add(occurrence.flightId);
      anchorDate = occurrence.date;
    }

    final satisfied = cumulative >= requirement.hours!;
    final label = switch (requirement.event!) {
      CountableFlightEvent.flights => 'flying',
      CountableFlightEvent.ifrTime => 'under IFR',
      final event => '${_describeEvent(event, requirement.conditions)} flights',
    };
    return RuleResult(
      satisfied: satisfied,
      explanation: satisfied
          ? '${cumulative.toDecimalHours()} of '
                '${requirement.hours!.toDecimalHours()} hours ($label) '
                'within the window'
          : '${cumulative.toDecimalHours()} of '
                '${requirement.hours!.toDecimalHours()} hours ($label); '
                'needs ${(requirement.hours! - cumulative).toDecimalHours()} more',
      expiresOn: satisfied ? _windowExpiry(window, range, anchorDate!) : null,
      contributingFlightIds: contributingIds,
      unconfirmedFlightIds: satisfied ? const [] : unconfirmedIds,
      unconfirmedFact: satisfied ? null : unconfirmedFact,
      unsignedInstruction: unsigned,
      progress: RuleProgress.hours(
        current: cumulative,
        required: requirement.hours!,
      ),
    );
  }

  RuleResult _evaluateHeldRecordCurrentlyValid(
    Requirement requirement,
    EvaluationSubject subject,
    CalendarDate asOf,
  ) {
    final kind = requirement.heldRecordKind!;
    final held = subject.heldRecords.where((record) => record.kind == kind);
    final covering = _longestCovering(held, asOf);
    return RuleResult(
      satisfied: covering != null,
      explanation: covering == null
          ? held.isEmpty
                ? 'None on file'
                : 'Expired'
          : 'Currently-valid "$kind" held'
                '${covering.validUntil != null ? ', expires ${covering.validUntil}' : ''}',
      expiresOn: covering?.validUntil,
      progress: covering == null
          ? null
          : RuleProgress.validity(
              validFrom: covering.validFrom,
              validUntil: covering.validUntil,
            ),
    );
  }

  /// Looks for the most recent month in which the inner requirement held:
  /// today, then the last day of each of the previous [Requirement.months]
  /// months. Month ends are enough, because a calendar-month requirement only
  /// ever lapses at one.
  RuleResult _evaluateMetWithinMonths(
    Requirement requirement,
    EvaluationSubject subject,
    CalendarDate asOf,
  ) {
    final months = requirement.months!;
    final inner = requirement.of.single;
    final now = evaluateRequirement(inner, subject, asOf);

    var lastMet = now;
    for (var back = 1; !lastMet.satisfied && back <= months; back++) {
      lastMet = evaluateRequirement(
        inner,
        subject,
        lastDayOfMonthBefore(asOf, back),
      );
    }
    final lapsed = lastMet.expiresOn;
    if (!lastMet.satisfied) {
      return RuleResult(
        satisfied: false,
        explanation: 'Not met at any time in the last $months calendar months',
        contributingFlightIds: now.contributingFlightIds,
        unconfirmedFlightIds: now.unconfirmedFlightIds,
        unconfirmedFact: now.unconfirmedFact,
        components: [now],
        progress: now.progress,
      );
    }
    final until = lapsed == null
        ? null
        : RuleWindow.calendarMonths(months).expiryFrom(lapsed);
    return RuleResult(
      satisfied: true,
      explanation: now.satisfied
          ? 'Met now'
          : 'Last met until $lapsed; within $months calendar months of that',
      expiresOn: until,
      contributingFlightIds: lastMet.contributingFlightIds,
      components: [lastMet],
      progress: now.progress,
    );
  }

  /// The rating the reference aircraft itself needs, by class or by type.
  RuleResult _evaluateAircraftRating(
    Requirement requirement,
    EvaluationSubject subject,
    CalendarDate asOf,
  ) {
    final aircraft = subject.referenceAircraft;
    if (aircraft == null) {
      throw StateError(
        'Requirement needs the reference aircraft\'s rating but '
        'EvaluationSubject.referenceAircraft is null',
      );
    }
    final prefix = requirement.heldRecordKind!;
    final classes = easaClassRatings(aircraft);
    final type = aircraft.typeRatingDesignator ?? aircraft.icaoTypeDesignator;
    final kinds = {for (final name in _ratingNames(aircraft)) '$prefix.$name'};
    final name = classes.isNotEmpty ? classes.join(' or ') : type;
    final held = subject.heldRecords.where((r) => kinds.contains(r.kind));
    final covering = _longestCovering(held, asOf);
    final until = covering?.validUntil;

    return RuleResult(
      satisfied: covering != null,
      explanation: switch ((covering, name)) {
        (_?, _) =>
          '$name rating valid${until != null ? ', expires $until' : ''}',
        (null, null) => 'This aircraft has no type recorded to check a rating',
        (null, _) =>
          held.isEmpty ? 'No $name rating on file' : '$name rating has expired',
      },
      expiresOn: until,
      progress: covering == null
          ? null
          : RuleProgress.validity(
              validFrom: covering.validFrom,
              validUntil: until,
            ),
    );
  }

  RuleResult _evaluateHeldRecordsAllValid(
    Requirement requirement,
    EvaluationSubject subject,
    CalendarDate asOf,
  ) {
    final byKind = <String, List<HeldRecord>>{};
    for (final record in _named(requirement, subject)) {
      (byKind[record.kind] ??= []).add(record);
    }

    final invalid = <String>[];
    HeldRecord? first;
    for (final MapEntry(key: kind, value: records) in byKind.entries) {
      final covering = _longestCovering(records, asOf);
      if (covering == null) {
        invalid.add(kind.substring(kind.lastIndexOf('.') + 1));
        continue;
      }
      final until = covering.validUntil;
      if (until != null && (first == null || until < first.validUntil!)) {
        first = covering;
      }
    }

    final satisfied = byKind.isNotEmpty && invalid.isEmpty;
    return RuleResult(
      satisfied: satisfied,
      explanation: byKind.isEmpty
          ? 'None on file'
          : satisfied
          ? 'All ${byKind.length} valid'
          : 'Not valid: ${invalid.join(', ')}',
      expiresOn: satisfied ? first?.validUntil : null,
      progress: satisfied && first != null
          ? RuleProgress.validity(
              validFrom: first.validFrom,
              validUntil: first.validUntil,
            )
          : null,
    );
  }

  RuleResult _evaluateHeldRecordsAnyValid(
    Requirement requirement,
    EvaluationSubject subject,
    CalendarDate asOf,
  ) {
    final held = _named(requirement, subject).toList();
    final covering = _longestCovering(held, asOf);
    if (covering != null) {
      final until = covering.validUntil;
      return RuleResult(
        satisfied: true,
        explanation: until == null ? 'Valid' : 'Valid, expires $until',
        expiresOn: until,
        progress: RuleProgress.validity(
          validFrom: covering.validFrom,
          validUntil: until,
        ),
      );
    }

    CalendarDate? lapsed;
    for (final record in held) {
      final until = record.validUntil;
      if (until != null && until < asOf && (lapsed == null || until > lapsed)) {
        lapsed = until;
      }
    }
    return RuleResult(
      satisfied: false,
      explanation: switch ((held.isEmpty, lapsed)) {
        (true, _) => 'None on file',
        (_, null) => 'None valid yet',
        (_, final date?) => 'Expired on $date',
      },
    );
  }

  /// The held records [Requirement.heldRecordKinds] names, by kind or prefix.
  Iterable<HeldRecord> _named(
    Requirement requirement,
    EvaluationSubject subject,
  ) => subject.heldRecords.where(
    (record) => requirement.heldRecordKinds.any(
      (kind) => record.kind == kind || record.kind.startsWith('$kind.'),
    ),
  );

  /// The record covering [asOf] that lasts longest. A renewed document can be
  /// on file beside the one it replaced.
  HeldRecord? _longestCovering(
    Iterable<HeldRecord> records,
    CalendarDate asOf,
  ) {
    HeldRecord? best;
    for (final record in records) {
      if (!record.coversDate(asOf)) continue;
      final until = record.validUntil;
      final bestUntil = best?.validUntil;
      if (best == null ||
          until == null ||
          (bestUntil != null && until > bestUntil)) {
        best = record;
      }
      if (until == null) break;
    }
    return best;
  }

  /// When a met count or hours total stops holding. A window fixed to a
  /// document's expiry does not slide, so what was flown in it counts right
  /// up to that expiry.
  CalendarDate? _windowExpiry(
    RuleWindow window,
    DateRange range,
    CalendarDate oldestCounted,
  ) => window.anchor == WindowAnchor.heldRecordExpiry
      ? range.end
      : window.expiryFrom(oldestCounted);

  RuleResult _evaluateAllOf(
    Requirement requirement,
    EvaluationSubject subject,
    CalendarDate asOf,
  ) {
    final components = [
      for (final sub in requirement.of) evaluateRequirement(sub, subject, asOf),
    ];
    final satisfied = components.every((c) => c.satisfied);

    // Lapses at the earliest of its components' expiries — the first
    // component to lapse breaks the whole conjunction.
    CalendarDate? expiresOn;
    if (satisfied) {
      for (final component in components) {
        final componentExpiry = component.expiresOn;
        if (componentExpiry != null &&
            (expiresOn == null || componentExpiry < expiresOn)) {
          expiresOn = componentExpiry;
        }
      }
    }

    return RuleResult(
      satisfied: satisfied,
      explanation: satisfied
          ? 'All ${components.length} requirements met'
          : '${components.where((c) => c.satisfied).length} of '
                '${components.length} requirements met',
      expiresOn: expiresOn,
      contributingFlightIds: _mergedContributingIds(components),
      unconfirmedFlightIds: satisfied
          ? const []
          : {for (final c in components) ...c.unconfirmedFlightIds}.toList(),
      unconfirmedFact: satisfied
          ? null
          : components.map((c) => c.unconfirmedFact).nonNulls.firstOrNull,
      unsignedInstruction: _mostUnsigned(components),
      components: components,
      // The tightest component is the one that decides whether the whole
      // conjunction holds, so it's the one worth putting on a progress bar
      // — matching [expiresOn] above picking the earliest component lapse.
      progress: _representativeProgress(components, pickLowest: true),
    );
  }

  RuleResult _evaluateAnyOf(
    Requirement requirement,
    EvaluationSubject subject,
    CalendarDate asOf,
  ) {
    final components = [
      for (final sub in requirement.of) evaluateRequirement(sub, subject, asOf),
    ];
    final satisfied = components.any((c) => c.satisfied);

    // The most generous satisfied alternative decides when the whole
    // disjunction lapses.
    CalendarDate? expiresOn;
    for (final component in components) {
      final componentExpiry = component.expiresOn;
      if (component.satisfied &&
          componentExpiry != null &&
          (expiresOn == null || componentExpiry > expiresOn)) {
        expiresOn = componentExpiry;
      }
    }

    return RuleResult(
      satisfied: satisfied,
      explanation: satisfied
          ? 'Satisfied by at least one of ${components.length} alternatives'
          : 'None of ${components.length} alternatives satisfied',
      expiresOn: expiresOn,
      contributingFlightIds: _mergedContributingIds(components),
      unconfirmedFlightIds: satisfied
          ? const []
          : {for (final c in components) ...c.unconfirmedFlightIds}.toList(),
      unconfirmedFact: satisfied
          ? null
          : components.map((c) => c.unconfirmedFact).nonNulls.firstOrNull,
      // Not that of an alternative the result doesn't rest on.
      unsignedInstruction: _mostUnsigned(
        satisfied ? components.where((c) => c.satisfied) : components,
      ),
      components: components,
      // The alternative closest to being satisfied is the one worth a
      // progress bar — only one branch needs to succeed, so the nearest is
      // the actionable one, matching [expiresOn] above picking the most
      // generous satisfied alternative.
      progress: _representativeProgress(components, pickLowest: false),
    );
  }

  /// Picks one [components] member's [RuleResult.progress] to represent the
  /// whole composite — a bar needs one number, and neither [_evaluateAllOf]
  /// nor [_evaluateAnyOf] has a single natural "the" requirement otherwise,
  /// since a real currency rule is almost always compound (hours AND
  /// landings AND a training flight, say). [pickLowest] selects the
  /// tightest component for a conjunction, the nearest-to-met component for
  /// a disjunction — see each caller's own comment.
  ///
  /// Only compares [RuleProgressKind.count]/[RuleProgressKind.hours]
  /// components against each other — [RuleProgressKind.validity] has no
  /// fill-ratio concept to rank against a count or hours sibling, and a
  /// component with no progress at all (itself an unrepresented composite,
  /// or a [RequirementKind.heldRecordCurrentlyValid] miss) is skipped
  /// rather than treated as a zero.
  RuleProgress? _representativeProgress(
    List<RuleResult> components, {
    required bool pickLowest,
  }) {
    RuleProgress? best;
    double? bestRatio;
    for (final component in components) {
      final progress = component.progress;
      final ratio = switch (progress?.kind) {
        RuleProgressKind.count =>
          progress!.requiredCount == 0
              ? 1.0
              : progress.currentCount! / progress.requiredCount!,
        RuleProgressKind.hours =>
          progress!.requiredHours!.inMinutes == 0
              ? 1.0
              : progress.currentHours!.inMinutes /
                    progress.requiredHours!.inMinutes,
        RuleProgressKind.validity || null => null,
      };
      if (ratio == null) continue;
      if (bestRatio == null ||
          (pickLowest ? ratio < bestRatio : ratio > bestRatio)) {
        bestRatio = ratio;
        best = progress;
      }
    }
    return best;
  }

  /// The most of any component, as they count many of the same flights.
  FlightDuration _mostUnsigned(Iterable<RuleResult> components) => components
      .map((c) => c.unsignedInstruction)
      .fold(FlightDuration.zero, (a, b) => b > a ? b : a);

  List<String> _mergedContributingIds(List<RuleResult> components) {
    final ids = <String>{};
    for (final component in components) {
      ids.addAll(component.contributingFlightIds);
    }
    return ids.toList();
  }
}

class _Occurrence<W> {
  const _Occurrence(this.flightId, this.date, this.weight);

  final String flightId;
  final CalendarDate date;
  final W weight;
}

/// The count [event], narrowed by [conditions], contributes from [flight] —
/// e.g. `landings` narrowed to [DayNight.night] and [LandingType.fullStop]
/// reads only [CircuitCounts.nightFullStop].
int _eventCount(
  CountedEntry entry,
  CountableFlightEvent event,
  List<FlightCondition> conditions,
) {
  switch (event) {
    case CountableFlightEvent.landings:
      return _circuitCount(entry, conditions, isLanding: true);
    case CountableFlightEvent.takeoffs:
      return _circuitCount(entry, conditions, isLanding: false);
    case CountableFlightEvent.approaches:
      final onInstruments = _has(
        conditions,
        ConditionKind.instrumentConditions,
      );
      var total = 0;
      for (final approach in entry.approaches) {
        if (!onInstruments || approach.flownOnInstruments == true) {
          total += approach.count;
        }
      }
      return total;
    case CountableFlightEvent.holdingProcedures:
      return _passesInstrumentConditions(entry, conditions)
          ? entry.holdingProceduresCount
          : 0;
    case CountableFlightEvent.trackingPerformed:
      return entry.trackingPerformed &&
              _passesInstrumentConditions(entry, conditions)
          ? 1
          : 0;
    case CountableFlightEvent.flights:
      return 1;
    case CountableFlightEvent.routeSectors:
      return entry.routeSectors ?? 0;
    case CountableFlightEvent.ifrTime:
      return _eventHours(entry, event) > FlightDuration.zero ? 1 : 0;
    case CountableFlightEvent.sailplaneTows:
      return entry.special.sailplaneTows ?? 0;
    case CountableFlightEvent.bannerTows:
      return entry.special.bannerTows ?? 0;
    case CountableFlightEvent.mountainLandings:
      return entry.special.mountainLandings ?? 0;
    case CountableFlightEvent.faaGliderTows:
      return entry.special.qualifiedTowPilotAboard ?? false
          ? _gliderTows(entry)
          : 0;
    case CountableFlightEvent.aerotowLaunches:
      // An entry can hold several launches, each a flight of its own. One is
      // certain even where the pilot did not make the take-off.
      return entry.special.launchMethod == LaunchMethod.aerotow
          ? max(1, _circuitCount(entry, const [], isLanding: false))
          : 0;
    case CountableFlightEvent.easaMountainRatingProficiencyCheck:
      return entry.alternativeComplianceEvents.contains(
            AlternativeComplianceEvent.easaMountainRatingProficiencyCheck,
          )
          ? 1
          : 0;
    case CountableFlightEvent.faaFlightReview:
      return entry.alternativeComplianceEvents.contains(
            AlternativeComplianceEvent.faaFlightReview,
          )
          ? 1
          : 0;
    case CountableFlightEvent.faaInstrumentProficiencyCheck:
      return entry.alternativeComplianceEvents.contains(
            AlternativeComplianceEvent.faaInstrumentProficiencyCheck,
          )
          ? 1
          : 0;
    case CountableFlightEvent.faaPracticalTestPassed:
      return entry.assessmentResult == AssessmentResult.passed &&
              entry.alternativeComplianceEvents.contains(
                AlternativeComplianceEvent.faaPracticalTest,
              )
          ? 1
          : 0;
    case CountableFlightEvent.faaProficiencyProgramPhase:
      return entry.alternativeComplianceEvents.contains(
            AlternativeComplianceEvent.faaProficiencyProgramPhase,
          )
          ? 1
          : 0;
    case CountableFlightEvent.faaPicProficiencyCheckPassed:
      return entry.assessmentResult == AssessmentResult.passed &&
              entry.alternativeComplianceEvents.contains(
                AlternativeComplianceEvent.faaPicProficiencyCheck,
              )
          ? 1
          : 0;
    case CountableFlightEvent.faaSecondInCommandTraining:
      return entry.alternativeComplianceEvents.contains(
            AlternativeComplianceEvent.faaSecondInCommandTraining,
          )
          ? 1
          : 0;
    case CountableFlightEvent.easaClassRatingProficiencyCheck:
      return entry.alternativeComplianceEvents.contains(
            AlternativeComplianceEvent.easaClassRatingProficiencyCheck,
          )
          ? 1
          : 0;
    case CountableFlightEvent.easaInstrumentProficiencyCheck:
      return entry.alternativeComplianceEvents.contains(
            AlternativeComplianceEvent.easaInstrumentProficiencyCheck,
          )
          ? 1
          : 0;
    case CountableFlightEvent.easaSkillTest:
      return entry.alternativeComplianceEvents.contains(
            AlternativeComplianceEvent.easaSkillTest,
          )
          ? 1
          : 0;
    case CountableFlightEvent.easaAssessmentOfCompetence:
      return entry.alternativeComplianceEvents.contains(
            AlternativeComplianceEvent.easaAssessmentOfCompetence,
          )
          ? 1
          : 0;
  }
}

int _gliderTows(CountedEntry entry) =>
    (entry.special.sailplaneTows ?? 0) + (entry.special.simulatedTows ?? 0);

bool _has(List<FlightCondition> conditions, ConditionKind kind) =>
    conditions.any((condition) => condition.kind == kind);

/// Holding and tracking carry no conditions of their own, so
/// [ConditionKind.instrumentConditions] asks the flight: with no instrument
/// time at all, neither can have been flown on instruments.
bool _passesInstrumentConditions(
  CountedEntry entry,
  List<FlightCondition> conditions,
) =>
    !_has(conditions, ConditionKind.instrumentConditions) ||
    (entry.hasInstrumentTime ?? false) ||
    entry.approaches.any((a) => a.flownOnInstruments == true);

/// The unrecorded fact on [flight] that decides whether [conditions] count
/// some [event] on it, or null when nothing is in doubt — see
/// [RuleResult.unconfirmedFlightIds].
UnconfirmedFact? _unconfirmedFact(
  CountedEntry entry,
  CountableFlightEvent event,
  List<FlightCondition> conditions,
) {
  switch (event) {
    case CountableFlightEvent.landings:
    case CountableFlightEvent.takeoffs:
      final isLanding = event == CountableFlightEvent.landings;
      final counts = isLanding ? entry.landings : entry.takeoffs;
      if (_has(conditions, ConditionKind.faaNightCurrencyWindow)) {
        final recorded = isLanding
            ? entry.nightCurrencyLandings
            : entry.nightCurrencyTakeoffs;
        // The window lies wholly inside civil-twilight night, so with no night
        // landings there is nothing to ask about.
        final inDoubt =
            recorded == null &&
            (counts.nightFullStop > 0 ||
                (!isLanding && counts.nightTouchAndGo > 0));
        return inDoubt ? UnconfirmedFact.nightCurrencyWindow : null;
      }
      final inDoubt =
          !entry.landingTypesRecorded &&
          _circuitCount(
                entry,
                conditions,
                isLanding: isLanding,
                assumeTypesRecorded: true,
              ) >
              0;
      return inDoubt ? UnconfirmedFact.landingTypes : null;
    case CountableFlightEvent.approaches:
      final inDoubt =
          _has(conditions, ConditionKind.instrumentConditions) &&
          (entry.hasInstrumentTime == null ||
              _passesInstrumentConditions(entry, conditions)) &&
          entry.approaches.any((a) => a.flownOnInstruments == null);
      return inDoubt ? UnconfirmedFact.approachConditions : null;
    case CountableFlightEvent.routeSectors:
      // A flight of 15 minutes cannot have had 15 minutes in the cruise.
      final inDoubt =
          entry.routeSectors == null &&
          (entry.session != null || entry.blockTime.inMinutes > 15);
      return inDoubt ? UnconfirmedFact.routeSectors : null;
    case CountableFlightEvent.ifrTime:
      final inDoubt = entry.ifrTime == null && entry.ifrFlightPlanFiled;
      return inDoubt ? UnconfirmedFact.ifrTime : null;
    case CountableFlightEvent.faaGliderTows:
      final inDoubt =
          _gliderTows(entry) > 0 &&
          entry.special.qualifiedTowPilotAboard == null;
      return inDoubt ? UnconfirmedFact.towPilotAboard : null;
    case CountableFlightEvent.aerotowLaunches:
      // A motor glider launches itself, so only a glider leaves it open.
      final inDoubt =
          entry.session == null &&
          entry.special.launchMethod == null &&
          entry.aircraft.category == AircraftCategory.glider;
      return inDoubt ? UnconfirmedFact.launchMethod : null;
    case CountableFlightEvent.holdingProcedures:
    case CountableFlightEvent.trackingPerformed:
      final performed = event == CountableFlightEvent.trackingPerformed
          ? entry.trackingPerformed
          : entry.holdingProceduresCount > 0;
      final inDoubt =
          performed &&
          entry.hasInstrumentTime == null &&
          !_passesInstrumentConditions(entry, conditions);
      return inDoubt ? UnconfirmedFact.simulatorDetails : null;
    case CountableFlightEvent.faaPracticalTestPassed:
      final inDoubt =
          entry.assessmentResult == null &&
          entry.alternativeComplianceEvents.contains(
            AlternativeComplianceEvent.faaPracticalTest,
          );
      return inDoubt ? UnconfirmedFact.assessmentResult : null;
    case CountableFlightEvent.faaPicProficiencyCheckPassed:
      final inDoubt =
          entry.assessmentResult == null &&
          entry.alternativeComplianceEvents.contains(
            AlternativeComplianceEvent.faaPicProficiencyCheck,
          );
      return inDoubt ? UnconfirmedFact.assessmentResult : null;
    case CountableFlightEvent.flights:
    case CountableFlightEvent.sailplaneTows:
    case CountableFlightEvent.bannerTows:
    case CountableFlightEvent.mountainLandings:
    case CountableFlightEvent.easaMountainRatingProficiencyCheck:
    case CountableFlightEvent.easaSkillTest:
    case CountableFlightEvent.easaAssessmentOfCompetence:
    case CountableFlightEvent.faaFlightReview:
    case CountableFlightEvent.faaInstrumentProficiencyCheck:
    case CountableFlightEvent.faaProficiencyProgramPhase:
    case CountableFlightEvent.faaSecondInCommandTraining:
    case CountableFlightEvent.easaClassRatingProficiencyCheck:
    case CountableFlightEvent.easaInstrumentProficiencyCheck:
      return null;
  }
}

int _circuitCount(
  CountedEntry entry,
  List<FlightCondition> conditions, {
  required bool isLanding,
  bool assumeTypesRecorded = false,
}) {
  final elsewhere = isLanding
      ? entry.landingsElsewhere
      : entry.takeoffsElsewhere;
  if (_has(conditions, ConditionKind.faaNightCurrencyWindow)) {
    final recorded = isLanding
        ? entry.nightCurrencyLandings
        : entry.nightCurrencyTakeoffs;
    return max(0, (recorded ?? 0) - elsewhere);
  }

  final counts = isLanding ? entry.landings : entry.takeoffs;
  DayNight? dayNight;
  LandingType? landingType;
  for (final condition in conditions) {
    switch (condition.kind) {
      case ConditionKind.dayNight:
        dayNight = condition.dayNight;
      case ConditionKind.landingType:
        landingType = condition.landingType;
      case ConditionKind.aircraftMatch:
      case ConditionKind.sameFormOfOperation:
      case ConditionKind.capacity:
      case ConditionKind.instructorAboard:
      case ConditionKind.examinerAboard:
      case ConditionKind.aircraftQualification:
      case ConditionKind.faaNightCurrencyWindow:
      case ConditionKind.instrumentConditions:
      case ConditionKind.aircraftClass:
      case ConditionKind.aircraftCategory:
      case ConditionKind.aircraftRating:
      case ConditionKind.instrumentFlight:
      case ConditionKind.combinedWithRatingCheck:
      case ConditionKind.minimumLength:
      case ConditionKind.signedInstruction:
      case ConditionKind.assessmentPassed:
      case ConditionKind.aircraftIs:
        break; // Applied at the flight-level gate, not here.
    }
  }

  if (landingType != null &&
      !entry.landingTypesRecorded &&
      !assumeTypesRecorded) {
    return 0;
  }

  final includeDay = dayNight == null || dayNight == DayNight.day;
  final includeNight = dayNight == null || dayNight == DayNight.night;
  final includeFullStop =
      landingType == null || landingType == LandingType.fullStop;
  final includeTouchAndGo =
      landingType == null || landingType == LandingType.touchAndGo;

  var total = 0;
  if (includeDay && includeFullStop) total += counts.dayFullStop;
  if (includeDay && includeTouchAndGo) total += counts.dayTouchAndGo;
  if (includeNight && includeFullStop) total += counts.nightFullStop;
  if (includeNight && includeTouchAndGo) total += counts.nightTouchAndGo;
  return max(0, total - elsewhere);
}

/// [entry] if it passes [conditions], and null if not.
///
/// An amphibian is flown in two classes, so where [conditions] want only one of
/// them the flight is narrowed to what it did on that surface. When nobody
/// recorded the surface, `surfaceKnown` is false and it must not be counted.
({CountedEntry entry, bool surfaceKnown})? _qualifying(
  CountedEntry entry,
  List<FlightCondition> conditions,
  EvaluationSubject subject,
) {
  bool passes(CountedEntry candidate) =>
      _passesFlightLevelConditions(candidate, conditions, subject);
  if (!passes(entry)) return null;
  if (!entry.isAmphibianFlight) return (entry: entry, surfaceKnown: true);

  final wanted = [
    for (final surface in [OperatingSurface.land, OperatingSurface.sea])
      if (passes(entry.onSurface(surface))) surface,
  ];
  if (wanted.length != 1) return (entry: entry, surfaceKnown: true);
  return switch (entry.usedSurface(wanted.single)) {
    true => (entry: entry.onSurface(wanted.single), surfaceKnown: true),
    false => null,
    null => (entry: entry, surfaceKnown: false),
  };
}

/// Whether [entry] passes every flight-level gate condition in
/// [conditions] — [ConditionKind.aircraftMatch] against what [subject] asks about,
/// [ConditionKind.capacity] against the entry's own facts, and
/// [ConditionKind.instructorAboard]. [ConditionKind.dayNight]/
/// [ConditionKind.landingType] are not gates: they select a [CircuitCounts]
/// sub-field inside [_circuitCount] instead, since they narrow *how much*
/// a qualifying flight contributes rather than *whether* it does.
///
/// Throws [StateError] if an aircraft-match condition is present but
/// `referenceAircraft` is null — a rule asking "same type as what?" with
/// nothing supplied to compare against is a caller error, not a state to
/// silently treat as passing or failing.
bool _passesFlightLevelConditions(
  CountedEntry entry,
  List<FlightCondition> conditions,
  EvaluationSubject subject,
) {
  final referenceAircraft = subject.referenceAircraft;
  for (final condition in conditions) {
    switch (condition.kind) {
      case ConditionKind.aircraftMatch:
        if (referenceAircraft == null) {
          throw StateError(
            'Requirement has an aircraftMatch condition but '
            'EvaluationSubject.referenceAircraft is null',
          );
        }
        if (!_aircraftMatches(
          entry.aircraft,
          referenceAircraft,
          condition.aircraftMatch!,
        )) {
          return false;
        }
      case ConditionKind.sameFormOfOperation:
        final asked = subject.multiPilotOperation;
        if (asked == null) {
          throw StateError(
            'Requirement has a sameFormOfOperation condition but '
            'EvaluationSubject.multiPilotOperation is null',
          );
        }
        if (entry.multiPilotOperation != asked) return false;
      case ConditionKind.capacity:
        if (!_passesCapacity(entry, condition.capacity!)) {
          return false;
        }
      case ConditionKind.instructorAboard:
        if (entry.instructorCapacity == null) {
          return false;
        }
      case ConditionKind.examinerAboard:
        if (entry.instructorCapacity != InstructorCapacity.flightExaminer) {
          return false;
        }
      case ConditionKind.aircraftQualification:
        if (!entry.aircraft.requiredQualifications.values.any(
          (required) => required.contains(condition.aircraftQualification),
        )) {
          return false;
        }
      case ConditionKind.aircraftClass:
        if (easaClassRatings(
          entry.aircraft,
        ).intersection(condition.aircraftClasses).isEmpty) {
          return false;
        }
      case ConditionKind.aircraftCategory:
        if (!condition.aircraftCategories.contains(entry.aircraft.category)) {
          return false;
        }
      case ConditionKind.aircraftIs:
        if (!condition.aircraftTrait!.describes(entry.aircraft)) {
          return false;
        }
      case ConditionKind.aircraftRating:
        // The kind names the authority too, which an aircraft does not.
        if (!_ratingNames(
          entry.aircraft,
        ).any((name) => condition.ratingKind!.endsWith('.$name'))) {
          return false;
        }
      case ConditionKind.instrumentFlight:
        if (!entry.hasInstrumentFlying) return false;
      case ConditionKind.combinedWithRatingCheck:
        if (!entry.alternativeComplianceEvents.contains(
          AlternativeComplianceEvent.easaClassRatingProficiencyCheck,
        )) {
          return false;
        }
      case ConditionKind.minimumLength:
        if (entry.blockTime.inMinutes < condition.minimumMinutes!) {
          return false;
        }
      case ConditionKind.signedInstruction:
        if (!_isSignedInstruction(entry)) {
          return false;
        }
      case ConditionKind.assessmentPassed:
        if (entry.assessmentResult != AssessmentResult.passed) {
          return false;
        }
      case ConditionKind.dayNight:
      case ConditionKind.landingType:
      case ConditionKind.faaNightCurrencyWindow:
      case ConditionKind.instrumentConditions:
        break; // Applied inside _eventCount, not here.
    }
  }
  return true;
}

/// What one entry adds to an hours total: its length, or for
/// [CountableFlightEvent.ifrTime] the part under IFR. An IFR time longer than
/// the flight is a mistake and adds nothing, as in `easaInstrumentTime`.
FlightDuration _eventHours(CountedEntry entry, CountableFlightEvent event) {
  if (event != CountableFlightEvent.ifrTime) return entry.blockTime;
  final ifr = entry.ifrTime ?? FlightDuration.zero;
  return ifr > entry.blockTime ? FlightDuration.zero : ifr;
}

/// The Part-FCL ratings [aircraft] can be flown on, as they end a
/// [HeldRecord.kind]: `classRating.SEP(land)` or `typeRating.A320`.
///
/// An aircraft with no class falls back from its type-rating designator to
/// its ICAO one, the same way [AircraftMatch.sameType] does.
Set<String> _ratingNames(Aircraft aircraft) {
  final classes = easaClassRatings(aircraft);
  final type = aircraft.typeRatingDesignator ?? aircraft.icaoTypeDesignator;
  return {
    for (final value in classes) 'classRating.$value',
    if (classes.isEmpty && type != null) 'typeRating.$type',
  };
}

/// `FCL.740.A(b)(1)(ii)(C)` wants training "with and to the satisfaction of"
/// an FI or CRI, and `AMC1 FCL.050(i)(10)(iv)` their signature for it. The
/// app records a CRI as a flight instructor; an examiner is neither.
bool _isSignedInstruction(CountedEntry entry) =>
    entry.instructorCapacity == InstructorCapacity.flightInstructor &&
    entry.instructionGiven &&
    entry.countersignature?.status == CountersignatureStatus.signed;

/// Flown under instruction, and only for that reason counted.
bool _isUnsignedInstruction(CountedEntry entry) =>
    !entry.commandAuthority &&
    entry.instructionGiven &&
    entry.countersignature?.status != CountersignatureStatus.signed;

bool _passesCapacity(CountedEntry entry, CapacityRequirement requirement) {
  return switch (requirement) {
    CapacityRequirement.commandAuthority => entry.commandAuthority,
    CapacityRequirement.picOrUnderInstruction =>
      entry.commandAuthority || entry.instructionGiven,
  };
}

bool _aircraftMatches(Aircraft flown, Aircraft reference, AircraftMatch level) {
  final flownType = flown.typeRatingDesignator ?? flown.icaoTypeDesignator;
  final referenceType =
      reference.typeRatingDesignator ?? reference.icaoTypeDesignator;
  final sameType = flownType != null && flownType == referenceType;
  final referenceClasses = easaClassRatings(reference);
  final sameEasaClass = easaClassRatings(
    flown,
  ).intersection(referenceClasses).isNotEmpty;

  return switch (level) {
    AircraftMatch.sameType => sameType,
    AircraftMatch.sameClass => sameEasaClass,
    AircraftMatch.sameTypeOrClass =>
      referenceClasses.isEmpty ? sameType : sameEasaClass,
    AircraftMatch.sameCategory => faaCategory(flown) == faaCategory(reference),
    // §61.57(a): a type match only if the reference aircraft is itself
    // type-rated — tested against the actual type-rating designators, not
    // the icaoTypeDesignator fallback [sameType] uses, since this is
    // specifically about type-rating currency.
    AircraftMatch.classOrTypeIfRequired =>
      reference.typeRatingDesignator == null
          ? faaClasses(flown).intersection(faaClasses(reference)).isNotEmpty
          : flown.typeRatingDesignator == reference.typeRatingDesignator,
  };
}

String _eventLabel(CountableFlightEvent event) => switch (event) {
  CountableFlightEvent.landings => 'landings',
  CountableFlightEvent.takeoffs => 'takeoffs',
  CountableFlightEvent.approaches => 'approaches',
  CountableFlightEvent.holdingProcedures => 'holding procedures',
  CountableFlightEvent.trackingPerformed => 'tracking tasks performed',
  CountableFlightEvent.flights => 'flights',
  CountableFlightEvent.routeSectors => 'route sectors',
  CountableFlightEvent.ifrTime => 'IFR flights',
  CountableFlightEvent.sailplaneTows => 'sailplane tows',
  CountableFlightEvent.bannerTows => 'banner tows',
  CountableFlightEvent.mountainLandings => 'mountain landings',
  CountableFlightEvent.faaGliderTows =>
    'glider tows with a qualified tow pilot aboard',
  CountableFlightEvent.aerotowLaunches => 'aerotow launches',
  CountableFlightEvent.easaMountainRatingProficiencyCheck =>
    'mountain rating proficiency checks',
  CountableFlightEvent.faaFlightReview => 'flight reviews',
  CountableFlightEvent.faaInstrumentProficiencyCheck =>
    'instrument proficiency checks',
  CountableFlightEvent.faaPracticalTestPassed => 'practical tests passed',
  CountableFlightEvent.faaProficiencyProgramPhase =>
    'proficiency programme phases',
  CountableFlightEvent.faaPicProficiencyCheckPassed =>
    'pilot-in-command proficiency checks',
  CountableFlightEvent.faaSecondInCommandTraining =>
    'second-in-command trainings',
  CountableFlightEvent.easaClassRatingProficiencyCheck =>
    'class or type rating proficiency checks',
  CountableFlightEvent.easaInstrumentProficiencyCheck =>
    'instrument rating proficiency checks',
  CountableFlightEvent.easaSkillTest => 'skill tests',
  CountableFlightEvent.easaAssessmentOfCompetence =>
    'assessments of competence',
};

/// [_eventLabel] qualified by [conditions]' day/night and landing-type
/// values, e.g. "night full-stop landings" — #43's own example explanation
/// names the qualifiers, not just the bare event ("needs 1 more full-stop
/// night landing", not "needs 1 more landing"). Silent about
/// [ConditionKind.aircraftMatch]: that condition narrows *which flights*
/// count, not what kind of event is being counted, so it belongs in a
/// result's flight list, not its event description.
String _describeEvent(
  CountableFlightEvent event,
  List<FlightCondition> conditions,
) {
  DayNight? dayNight;
  LandingType? landingType;
  for (final condition in conditions) {
    switch (condition.kind) {
      case ConditionKind.dayNight:
        dayNight = condition.dayNight;
      case ConditionKind.landingType:
        landingType = condition.landingType;
      case ConditionKind.aircraftMatch:
      case ConditionKind.sameFormOfOperation:
      case ConditionKind.capacity:
      case ConditionKind.instructorAboard:
      case ConditionKind.examinerAboard:
      case ConditionKind.aircraftQualification:
      case ConditionKind.instrumentConditions:
      case ConditionKind.aircraftClass:
      case ConditionKind.aircraftCategory:
      case ConditionKind.aircraftRating:
      case ConditionKind.instrumentFlight:
      case ConditionKind.combinedWithRatingCheck:
      case ConditionKind.minimumLength:
      case ConditionKind.signedInstruction:
      case ConditionKind.assessmentPassed:
      case ConditionKind.aircraftIs:
        break;
      case ConditionKind.faaNightCurrencyWindow:
        // §61.57(b)(1): "three landings to a full stop".
        dayNight = DayNight.night;
        if (event == CountableFlightEvent.landings) {
          landingType = LandingType.fullStop;
        }
    }
  }

  final qualifiers = [
    if (dayNight != null) dayNight.name,
    if (landingType == LandingType.fullStop) 'full-stop',
    if (landingType == LandingType.touchAndGo) 'touch-and-go',
  ];
  return qualifiers.isEmpty
      ? _eventLabel(event)
      : '${qualifiers.join(' ')} ${_eventLabel(event)}';
}
