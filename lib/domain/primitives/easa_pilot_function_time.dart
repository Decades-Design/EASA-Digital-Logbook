import '../model/aircraft.dart';
import '../model/countersignature.dart';
import '../model/flight.dart';
import '../model/flight_duration.dart';
import '../model/instructor_presence.dart';
import '../model/second_pilot.dart';
import '../projection/derived_quantity.dart';

const String _pic = 'pic';
const String _dual = 'dual';
const String _spic = 'spic';
const String _picus = 'picus';
const String _copilot = 'copilot';
const String _instructor = 'instructor';

const List<String> _allNames = [
  _pic,
  _dual,
  _spic,
  _picus,
  _copilot,
  _instructor,
];

/// The tests and checks `AMC1 FCL.050(b)(1)(ii)` lets a candidate log as PIC.
const Set<AlternativeComplianceEvent> _assessments = {
  AlternativeComplianceEvent.easaSkillTest,
  AlternativeComplianceEvent.easaClassRatingProficiencyCheck,
  AlternativeComplianceEvent.easaInstrumentProficiencyCheck,
  AlternativeComplianceEvent.easaMountainRatingProficiencyCheck,
  AlternativeComplianceEvent.easaAssessmentOfCompetence,
};

/// EASA `FCL.010` pilot function time: PIC, dual, SPIC and PICUS, plus
/// co-pilot and instructor time. One function, not six, because the six are
/// interdependent — see the dartdoc on [PilotFunctionTimeRule].
///
/// Every branch below was checked against all sixteen scenarios in
/// `test/fixtures/capacities/`, whose header comments record the exact
/// expected EASA outcome for issues #18/#19 to assert against — see
/// `easa_pilot_function_time_test.dart`, which is table-driven over that
/// same fixture set.
///
/// Branch order matters where a flight could theoretically match more than
/// one — FCL.010 does not allow that in practice (no fixture exercises it),
/// but the first matching branch below always wins.
Map<String, DerivedQuantity> easaPilotFunctionTime(
  Flight flight,
  Aircraft aircraft,
  FlightDuration blockTime,
) {
  final capacity = flight.capacity;

  // 1. Acting as instructor. AMC1 FCL.050(b)(1)(iii) records the same time as
  // both instructor time (column 10) and PIC — flight_instructor.yaml.
  if (capacity.actingAsInstructor) {
    return _result(
      blockTime,
      reason: 'this pilot was instructing',
      overrides: {
        _pic: DerivedQuantity.creditable(
          blockTime,
          'FCL.010: PIC while serving as the authorised instructor',
        ),
        _instructor: DerivedQuantity.creditable(
          blockTime,
          'AMC1 FCL.050 column 10: instructor time',
        ),
      },
    );
  }

  // 2. Acting as examiner. AMC1 FCL.050(b)(1)(iv): PIC "during which he or
  // she occupies a pilot's seat". An examiner in command is PIC anyway.
  if (capacity.actingAsExaminer && !capacity.commandAuthority) {
    final inSeat = capacity.examinerInPilotSeat;
    return _result(
      blockTime,
      reason: 'this pilot was examining from outside a pilot seat',
      overrides: {
        if (inSeat == true)
          _pic: DerivedQuantity.creditable(
            blockTime,
            "AMC1 FCL.050(b)(1)(iv): examining from a pilot's seat",
          )
        else if (inSeat == null)
          _pic: DerivedQuantity.notCreditable(
            blockTime,
            'AMC1 FCL.050(b)(1)(iv): an examiner logs PIC only from a '
            "pilot's seat, and the seat was not recorded",
          ),
      },
    );
  }

  // 3. PICUS claimed. picus_countersigned/pending/refused.yaml: the claim
  // itself is the raw fact (PilotCapacity.picusClaimed); creditability needs
  // the countersignature that arrives after the flight, and a flight on
  // which the PIC did not have to step in (AMC1 FCL.050(b)(5)).
  if (capacity.picusClaimed) {
    final quantity = capacity.picInterventionNotRequired
        ? _countersignedQuantity(
            blockTime,
            capacity.countersignature,
            claim: 'PICUS',
          )
        : DerivedQuantity.notCreditable(
            blockTime,
            'AMC1 FCL.050(b)(5): PICUS claimed, but not recorded that the '
            'PIC had no need to intervene',
          );
    return _result(
      blockTime,
      reason: 'PICUS claimed instead',
      overrides: {_pic: quantity, _picus: quantity},
    );
  }

  if (capacity.commandAuthority) {
    final instructor = capacity.instructor;

    // 4a. SPIC: a student in command, with an instructor aboard who did not
    // influence the flight. spic.yaml. A licensed PIC with an instructor
    // watching is just PIC. Where nobody recorded which it was, the time
    // stays SPIC, which is the reading that asks for a signature.
    //
    // Do not implement this as "instructor aboard and not influencing"
    // alone: that is wrong for any flight where the pilot did not hold
    // command (sole_manipulator_receiving_instruction.yaml fails exactly
    // this test and is dual instead, below).
    if (instructor != null &&
        instructor.capacity == InstructorCapacity.flightInstructor &&
        !instructor.influencedFlight &&
        capacity.studentPilot != false) {
      final quantity = _countersignedQuantity(
        blockTime,
        capacity.countersignature,
        claim: capacity.studentPilot == null
            ? 'SPIC (not recorded whether this pilot was a student)'
            : 'SPIC',
      );
      return _result(
        blockTime,
        reason: 'SPIC claimed instead',
        overrides: {_pic: quantity, _spic: quantity},
      );
    }

    // 4b. Ordinary command PIC. FCL.010 does not care who was manipulating
    // — mid_flight_takeover.yaml, safety_pilot.yaml (EASA has no
    // safety-pilot category and reads command authority alone), examiner
    // .yaml (the mandatory column-12 remark is a Flight/export concern, not
    // a time computation), student_solo.yaml.
    return _result(
      blockTime,
      reason: 'command authority held instead',
      overrides: {
        _pic: DerivedQuantity.creditable(
          blockTime,
          'FCL.010: command authority held',
        ),
      },
    );
  }

  // 5. A test or check, flown by the candidate with the examiner in command.
  // AMC1 FCL.050(b)(1)(ii): PIC if "successfully completed" and signed.
  if (flight.alternativeComplianceEvents.any(_assessments.contains)) {
    return _result(
      blockTime,
      reason: 'a test or check that was not passed',
      overrides: {
        if (flight.assessmentResult == null)
          _pic: DerivedQuantity.notCreditable(
            blockTime,
            'AMC1 FCL.050(b)(1)(ii): a test or check counts as PIC once '
            'passed, and the result was not recorded',
          )
        else if (flight.assessmentResult == AssessmentResult.passed)
          _pic: _countersignedQuantity(
            blockTime,
            capacity.countersignature,
            claim: 'PIC for a passed test or check',
          ),
      },
    );
  }

  // 6. Dual received: an instructor aboard who did influence the flight.
  // An examiner is not one: assessing is not instructing.
  // sole_manipulator_receiving_instruction.yaml, dual_received_not_
  // manipulating.yaml. Mutually exclusive with SPIC under FCL.010 — SPIC
  // (branch 4a) requires commandAuthority, which this branch has already
  // ruled out.
  final instructor = capacity.instructor;
  if (instructor != null &&
      instructor.capacity == InstructorCapacity.flightInstructor &&
      instructor.influencedFlight) {
    return _result(
      blockTime,
      reason: 'dual instruction received instead',
      overrides: {_dual: _dualQuantity(blockTime, capacity.countersignature)},
    );
  }

  // 7. Co-pilot time, AMC1 FCL.050(b)(2): on an aircraft or under rules that
  // require a second pilot. co_pilot_sic.yaml. Another required pilot being
  // aboard is not enough — second_pilot_single_pilot_aircraft.yaml is the
  // counterintuitive case this excludes: a spare qualified pilot in a
  // single-pilot aeroplane logs nothing at all, however competent.
  if (flewAsCoPilot(capacity, aircraft)) {
    return _result(
      blockTime,
      reason: 'co-pilot time instead',
      overrides: {
        _copilot: DerivedQuantity.creditable(
          blockTime,
          'AMC1 FCL.050(b)(2): co-pilot where more than one pilot is required',
        ),
      },
    );
  }
  if (instructor == null &&
      capacity.multiPilotOperation &&
      secondPilotOf(capacity, aircraft) == null) {
    return _result(
      blockTime,
      reason: 'another pilot was in command',
      overrides: {
        _copilot: DerivedQuantity.notCreditable(
          blockTime,
          'AMC1 FCL.050(b)(2): co-pilot time needs a second pilot to have been '
          'required, and that was not recorded',
        ),
      },
    );
  }

  // 8. None of the above. second_pilot_single_pilot_aircraft.yaml,
  // skill_test_with_examiner.yaml (an examiner aboard, but no test recorded).
  return _result(
    blockTime,
    reason: instructor?.capacity == InstructorCapacity.flightExaminer
        ? 'an examiner was in command, and no test or check was recorded'
        : 'no pilot function time accrues to this pilot for this flight',
    overrides: const {},
  );
}

/// All six named quantities, zeroed with [reason] and then [overrides]
/// applied on top — every branch in [easaPilotFunctionTime] returns the
/// complete six-key set this way, so no branch can accidentally omit a name
/// the next branch happened to set.
Map<String, DerivedQuantity> _result(
  FlightDuration blockTime, {
  required String reason,
  required Map<String, DerivedQuantity> overrides,
}) {
  final result = <String, DerivedQuantity>{
    for (final name in _allNames)
      name: DerivedQuantity.zero('FCL.010: $reason'),
  };
  result.addAll(overrides);
  return result;
}

/// Dual instruction counts with or without a signature, as in a paper logbook.
/// `AMC1 FCL.050(b)(4)` has the instructor certify a "summary of all time logged
/// by an applicant", which a school usually keeps in its own records, so a
/// missing signature here says nothing. Unlike SPIC and PICUS it is not PIC time
/// that rests on one. Instruction that the instructor refused to sign does not
/// count.
DerivedQuantity _dualQuantity(
  FlightDuration blockTime,
  Countersignature? countersignature,
) => switch (countersignature?.status) {
  CountersignatureStatus.pending || null => DerivedQuantity.creditable(
    blockTime,
    'FCL.010: dual instruction received',
  ),
  CountersignatureStatus.signed ||
  CountersignatureStatus.refused => _countersignedQuantity(
    blockTime,
    countersignature,
    claim: 'dual instruction received',
  ),
};

/// The shared shape of SPIC, PICUS and passed tests: [claim] is creditable only
/// once countersigned — `AMC1 FCL.050(b)` requires the signature for each, and
/// an unsigned entry must be reported as *not creditable, with a reason*, never
/// silently 0 and never silently valid
/// (`test/fixtures/capacities/picus_pending.yaml`,
/// `test/fixtures/capacities/spic.yaml`).
DerivedQuantity _countersignedQuantity(
  FlightDuration blockTime,
  Countersignature? countersignature, {
  required String claim,
}) {
  switch (countersignature?.status) {
    case CountersignatureStatus.signed:
      return DerivedQuantity.creditable(
        blockTime,
        'FCL.010: $claim, countersigned',
      );
    case CountersignatureStatus.refused:
      return DerivedQuantity.notCreditable(
        blockTime,
        'AMC1 FCL.050: $claim; countersignature refused',
      );
    case CountersignatureStatus.pending:
    case null:
      return DerivedQuantity.notCreditable(
        blockTime,
        'AMC1 FCL.050: $claim; awaiting countersignature',
      );
  }
}
