import 'package:freezed_annotation/freezed_annotation.dart';

import 'countersignature.dart';
import 'flight_duration.dart';
import 'instructor_presence.dart';

part 'pilot_capacity.freezed.dart';

/// The capacity in which the logbook holder operated on a flight, as
/// independent raw facts.
///
/// **Not a role enum, deliberately.** There is no `pic` / `spic` / `picus`
/// value here. SPIC and PICUS are EASA conclusions: `FCL.010` makes PICUS turn
/// on whether the PIC had to intervene, and `AMC1 FCL.050` makes it turn
/// additionally on a countersignature that arrives after the flight. A stored
/// role would be correct on Tuesday and wrong on Thursday — and it would be
/// *EASA's* conclusion, while an FAA reading needs [commandAuthority] and
/// [soleManipulator] separately. Neither survives being collapsed into the
/// word "PICUS". `docs/entry-form.md` §4C: capture the arrangement, not the
/// conclusion.
///
/// Every field here is unbackfillable (CLAUDE.md rule 2). Each exists because
/// at least one authority's numbers are unrecoverable without it —
/// `docs/jurisdiction-matrix.md` §9 is the list.
///
/// Deliberately elsewhere: `carryingPassengers` and crew identity are facts
/// about the flight, not this pilot's capacity, and land on `Flight` (#11);
/// `aircraftRequiresMultiCrew` is a type-certificate attribute on `Aircraft`
/// (#12) that pre-fills [multiPilotOperation] without replacing it.
@freezed
abstract class PilotCapacity with _$PilotCapacity {
  const factory PilotCapacity({
    /// Whether this pilot held command authority. `FCL.010`; `§91.3`.
    ///
    /// Independent of [soleManipulator] on purpose: under the FAA both pilots
    /// aboard can log PIC for the same hour, one under `§91.3` and one as sole
    /// manipulator under `§61.51(e)(1)(i)`. That is impossible under EASA, and
    /// merging the two flags destroys the distinction permanently.
    required bool commandAuthority,

    /// Whether this pilot was sole manipulator of the controls.
    /// `§61.51(e)(1)(i)` — the FAA PIC trigger. EASA has no general
    /// sole-manipulator concept, so the same hand-flying hour is not PIC time.
    ///
    /// Whether the pilot was *rated* for the aircraft is a separate fact,
    /// [ratedForAircraft].
    /// See [manipulationTime] for the partial case.
    required bool soleManipulator,

    /// Whether this pilot was the sole occupant. `§61.51(d)` (solo) and
    /// `§61.51(e)(4)(i)` (student PIC) both test this, and both are binary —
    /// which is why no headcount is stored anywhere.
    required bool soleOccupant,

    /// Whether the flight was a multi-pilot *operation* in the logbook sense.
    /// `AMC1 FCL.050` column 5 holds single-pilot time (split SE/ME) and
    /// multi-pilot time side by side as one group, so an EASA logbook cannot
    /// be printed without this. See `docs/amc1-fcl050-layout.md`.
    ///
    /// Deliberately **not** the same question as
    /// [additionalCrewRequiredByRule]. A light aeroplane flown under a hood
    /// with a `§91.109(c)` safety pilot legally requires two pilots and is
    /// still not multi-pilot time. One boolean cannot answer both, and
    /// collapsing them loses whichever answer the reader did not ask for.
    required bool multiPilotOperation,

    /// Whether the rules this flight was conducted under obliged a second
    /// pilot to be aboard, independently of the aircraft's type certificate.
    ///
    /// `§61.51(f)` gates SIC time on an aircraft that requires more than one
    /// pilot "by the regulations under which the flight is being conducted",
    /// and `§61.51(e)(1)(iii)` says the same for acting-PIC logging.
    /// `§91.109(c)` (safety pilot) and `§135.99(c)` are the common cases.
    ///
    /// A per-flight fact, so it cannot be recovered from `Aircraft` (#12),
    /// which only knows what the type certificate requires.
    required bool additionalCrewRequiredByRule,

    /// Whether this pilot was the authorised instructor. `AMC1 FCL.050`
    /// column 10 (pilot function time) records instructor time as its own
    /// function; `§61.51(e)(3)`
    /// lets a CFI log PIC for instruction given when rated to act as PIC.
    ///
    /// The mirror of [instructor]: this flag says *this* pilot instructed,
    /// [instructor] says somebody else did.
    required bool actingAsInstructor,

    /// Whether this pilot was the examiner. `AMC1 FCL.050` requires the
    /// details of all skill tests and proficiency checks in column 12, so the
    /// examiner case produces a mandatory remark the instructor case does not.
    required bool actingAsExaminer,

    /// Whether this pilot sat in a pilot's seat while acting as examiner.
    /// `AMC1 FCL.050(b)(1)(iv)` lets an examiner log PIC only for that time.
    /// Null when not acting as examiner, or not recorded.
    bool? examinerInPilotSeat,

    /// Whether this pilot flew as a student: without a licence for the flight,
    /// or as part of a course. Per flight, because a licence holder can still
    /// be on one. Null when not recorded. Each authority draws its own
    /// conclusion, e.g. `FCL.010` reserves SPIC for "a student pilot acting as
    /// pilot-in-command".
    bool? studentPilot,

    /// Whether this pilot claimed the flight as PICUS. `FCL.010`.
    ///
    /// The *claim* is the pilot's assertion and so a raw fact. Whether it is
    /// creditable is a projection output depending additionally on
    /// [picInterventionNotRequired] and [countersignature]. Up to 500 hours
    /// counts toward the ATPL(A) PIC requirement under `FCL.510.A(b)(2)`; the
    /// FAA has no analogue, so this is inert under the FAA projection.
    required bool picusClaimed,

    /// Whether the PIC's intervention in the interest of safety was not
    /// required — the substantive PICUS condition under `FCL.010`.
    ///
    /// Affirmed at entry time because nobody can reconstruct it later. Carries
    /// no meaning unless [picusClaimed] is also true.
    required bool picInterventionNotRequired,

    /// Time spent manipulating the controls, when that was less than the whole
    /// flight. What makes a mid-flight takeover loggable under
    /// `§61.51(e)(1)(i)`; a bare boolean throws the figure away permanently.
    ///
    /// Scoped by [soleManipulator]:
    /// - true + null — manipulated throughout (the normal case).
    /// - false + null — did not manipulate at all.
    /// - false + value — manipulated for exactly that long.
    /// - true + value — contradictory. `Flight` (#11) validates it, since only
    ///   it knows the block time this must not exceed.
    FlightDuration? manipulationTime,

    /// Time spent as the safety pilot `§91.109(c)` requires while the other
    /// pilot flew in simulated instrument conditions; null when none. The
    /// mirror of [OtherPilotRole.safetyPilot], which says somebody else was.
    ///
    /// A duration, not a flag: this pilot is required crew, and may log
    /// `§61.51(f)(2)` SIC or `(e)(1)(iii)` PIC time, only while the other pilot
    /// was under the hood.
    FlightDuration? safetyPilotTime,

    /// Whether this pilot was rated for the aircraft on the day — category,
    /// class, and type where one is required, or sport privileges for it.
    /// `§61.51(e)(1)(i)` and `(e)(3)` turn on it. Null when nobody has said.
    ///
    /// Asked per flight rather than read off the ratings held: a rating's
    /// record says when it was issued, not whether an unrecorded one covered
    /// this aircraft on this date.
    bool? ratedForAircraft,

    /// Whether a `§61.87` solo endorsement was held for this flight; null when
    /// the pilot was not a student flying solo, which is the ordinary case.
    ///
    /// `§61.51(e)(4)` lets a student log PIC only while sole occupant, holding
    /// the endorsement, and undergoing training for a certificate or rating.
    /// The endorsement is per-flight and time-limited, so the licence record
    /// cannot answer it retrospectively — `docs/entry-form.md` §4A asks at
    /// entry time for exactly this reason. Read together with
    /// [endorsingInstructorName].
    bool? soloEndorsementHeld,

    /// Who gave the `§61.87` endorsement. Null unless [soloEndorsementHeld] is
    /// set. Provenance for a claim nobody can reconstruct later.
    String? endorsingInstructorName,

    /// The instructor or examiner aboard; null asserts nobody was instructing.
    /// `FCL.010` and `§61.51(h)(1)` both require a *properly authorised*
    /// instructor before the time counts as instruction.
    ///
    /// [InstructorPresence.influencedFlight] is the SPIC/dual discriminator —
    /// the single most consequential bit in this model under EASA.
    InstructorPresence? instructor,

    /// The role of another pilot aboard who was not an instructor; null when
    /// none was. Describes the **other** pilot — this pilot's own standing is
    /// carried by [commandAuthority], [multiPilotOperation] and
    /// [soleManipulator]. `docs/entry-form.md` §4C asks who was in command and
    /// who was flying as two separate questions, because they are two.
    OtherPilotRole? otherPilotRole,

    /// Countersignature state; null when none is required or expected.
    /// `AMC1 FCL.050` requires it for SPIC and PICUS entries and for each
    /// flight of instruction received (`AMC1 FCL.050(b)(4)`);
    /// `§61.51(h)(2)` sets the FAA endorsement requirements.
    Countersignature? countersignature,
  }) = _PilotCapacity;
}

/// The role of another pilot aboard who was not an instructor. Always
/// describes the *other* pilot.
enum OtherPilotRole {
  /// Required to be there by the type certificate or the operating rules.
  ///
  /// Covers both the EASA co-pilot / FAA SIC case (`AMC1 FCL.050` column 10,
  /// `§61.51(f)`) *and* the case where the other pilot is the single required
  /// pilot of a single-pilot aircraft — a projection must therefore read
  /// [PilotCapacity.multiPilotOperation] alongside this value rather than
  /// treating it as meaning "a second crewmember was aboard".
  ///
  /// Required crew are not passengers for `FCL.060(b)(1)` or `§61.57(a)`.
  requiredCrew,

  /// Aboard and qualified, but not required.
  ///
  /// EASA records nothing for a pilot who is neither required crew nor in
  /// command, whatever they did (`docs/jurisdiction-matrix.md` §4). Whether
  /// such a pilot counts as a passenger under EASA is unresolved — which is
  /// why the role is stored and the question is not forced.
  notRequiredCrew,

  /// An FAA safety pilot for simulated instrument flight. `§91.109(c)` makes
  /// them required crew; `§61.51(b)(1)(v)` makes their name mandatory logbook
  /// content. EASA has no equivalent, so this is inert under the EASA
  /// projection — stored anyway, because a flight logged under one licence may
  /// need reading under the other in ten years.
  safetyPilot,
}

/// Whether the pilot was being instructed, and not in command.
bool receivedInstruction(PilotCapacity capacity) {
  final instructor = capacity.instructor;
  return instructor != null &&
      instructor.capacity == InstructorCapacity.flightInstructor &&
      instructor.influencedFlight &&
      !capacity.commandAuthority &&
      !capacity.actingAsInstructor;
}

/// Whether a flight flown in [capacity] is without a signature it should have:
/// one recorded as pending, or instruction received with none recorded at all,
/// which is how an import leaves it. Whether the time counts meanwhile is up to
/// each authority: EASA dual does, `§61.51(h)(2)` training does not.
bool awaitsCountersignature(PilotCapacity capacity) =>
    switch (capacity.countersignature) {
      final countersignature? =>
        countersignature.status == CountersignatureStatus.pending,
      null => receivedInstruction(capacity),
    };
