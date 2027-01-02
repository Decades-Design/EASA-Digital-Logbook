/// Small UI-only vocabulary shared across the entry form's crew widgets and
/// its draft-[Flight] mapper (`flight_draft_mapper.dart`). None of these are
/// domain types — they're the *questions the form asks*, not the raw facts
/// those answers resolve to. See `docs/entry-form.md` §4 and
/// `lib/domain/model/pilot_capacity.dart`'s dartdoc for why the domain model
/// itself has no such enums.
library;

import '../../domain/model/flight.dart';

/// §4B: "What was the arrangement?" — the EASA dual/SPIC discriminator.
enum InstructorArrangement {
  receivingInstruction,
  inCommandObserving;

  String get label => switch (this) {
    InstructorArrangement.receivingInstruction => 'Receiving instruction',
    InstructorArrangement.inCommandObserving =>
      'In command, instructor observing',
  };
}

/// "What were you doing?" when instructing or examining someone else.
enum InstructingRole {
  instructor,
  examiner;

  String get label => switch (this) {
    InstructingRole.instructor => 'Instructing',
    InstructingRole.examiner => 'Examining',
  };
}

/// §4C: "Who was in command?"
enum CommandChoice {
  me,
  otherPilot;

  String get label => switch (this) {
    CommandChoice.me => 'Me',
    CommandChoice.otherPilot => 'Other pilot',
  };
}

/// §4C: "Who was flying?"
enum FlyingChoice {
  me,
  otherPilot,
  bothSplit;

  String get label => switch (this) {
    FlyingChoice.me => 'Me',
    FlyingChoice.otherPilot => 'Other',
    FlyingChoice.bothSplit => 'Both — split',
  };
}

/// The countersignature block's own choice — always present, never required
/// to save (§4B/§4C, §8).
enum SignChoice { now, defer }

/// How many night take-offs and full-stop landings fell inside
/// `§61.57(b)(1)`'s window. Three buttons, because it is nearly always all or
/// none of them.
enum NightWindowAnswer {
  all,
  none,
  some;

  String get label => switch (this) {
    NightWindowAnswer.all => 'All',
    NightWindowAnswer.none => 'None',
    NightWindowAnswer.some => 'Some',
  };
}

/// Where an amphibian took off and landed. Three buttons, because it is nearly
/// always all of one.
enum SurfaceAnswer {
  land,
  water,
  both;

  String get label => switch (this) {
    SurfaceAnswer.land => 'Land',
    SurfaceAnswer.water => 'Water',
    SurfaceAnswer.both => 'Both',
  };
}

/// `§61.51(j)`'s four qualifying kinds of aircraft, and "none of these". Asked
/// on the aircraft page.
const airworthinessLabels = {
  AirworthinessBasis.usRegistryStandardOrSpecial: 'US registered, certificated',
  AirworthinessBasis.foreignRegistryIcaoMemberApproved:
      'Foreign registered, ICAO certificated',
  AirworthinessBasis.usMilitary: 'US military',
  AirworthinessBasis.publicAircraftOperation: 'US public aircraft operation',
  AirworthinessBasis.notQualifying: 'None of these, cannot be logged',
};

const _skillTest = 'Skill test';
const _ratingCheck = 'Class or type rating proficiency check';
const _instrumentCheck = 'Instrument rating proficiency check';
const _combinedCheck = 'Rating and instrument check together';
const _mountainCheck = 'Mountain rating proficiency check';
const _competence = 'Assessment of competence';
const _refresher = 'SEP/TMG revalidation refresher';
const _faaPracticalTest = 'FAA practical test or proficiency check (§61.56(d))';
const _faaPicCheck = 'FAA PIC check or type rating test (§61.58)';
const _faaIpc = 'FAA IPC (§61.57(d))';
const _faaReview = 'FAA flight review (§61.56)';
const _instrumentTraining = 'Instrument training toward a rating';

/// §4B purpose-of-flight options, in the order docs/entry-form.md lists them,
/// each with what it records on the flight. Empty for the two that are only a
/// prompt for remarks: neither changes what the flight counts toward.
const Map<String, Set<AlternativeComplianceEvent>> flightPurposes = {
  'Training — general': {},
  _skillTest: {AlternativeComplianceEvent.easaSkillTest},
  _ratingCheck: {AlternativeComplianceEvent.easaClassRatingProficiencyCheck},
  _instrumentCheck: {AlternativeComplianceEvent.easaInstrumentProficiencyCheck},
  // FCL.740.A(a)(4), (b)(5): one flight can revalidate both.
  _combinedCheck: {
    AlternativeComplianceEvent.easaClassRatingProficiencyCheck,
    AlternativeComplianceEvent.easaInstrumentProficiencyCheck,
  },
  _mountainCheck: {
    AlternativeComplianceEvent.easaMountainRatingProficiencyCheck,
  },
  _competence: {AlternativeComplianceEvent.easaAssessmentOfCompetence},
  _refresher: {AlternativeComplianceEvent.easaRefresherTraining},
  _faaReview: {AlternativeComplianceEvent.faaFlightReview},
  _faaIpc: {AlternativeComplianceEvent.faaInstrumentProficiencyCheck},
  _faaPracticalTest: {AlternativeComplianceEvent.faaPracticalTest},
  _faaPicCheck: {AlternativeComplianceEvent.faaPicProficiencyCheck},
  'FAA second-in-command training (§61.55)': {
    AlternativeComplianceEvent.faaSecondInCommandTraining,
  },
  'FAA WINGS phase completed (§61.56(e))': {
    AlternativeComplianceEvent.faaProficiencyProgramPhase,
  },
  _instrumentTraining: {},
};

/// The purposes to offer a pilot, with the name to show for each. [current] is
/// always among them, so that an entry keeps what it says.
Map<String, String> purposeChoices({
  required bool holdsLapl,
  required bool holdsMountainRating,
  String? current,
}) => {
  for (final purpose in flightPurposes.keys)
    if (purpose != _mountainCheck || holdsMountainRating || purpose == current)
      purpose: purpose == _ratingCheck && holdsLapl
          // `FCL.140.A(a)(2)`'s, recorded as the same event: the licence has no
          // class rating for it to be mistaken for.
          ? 'LAPL proficiency check'
          : purpose == _refresher && holdsLapl
          ? 'LAPL refresher training'
          : purpose,
};

/// The purpose [events] stand for, or null when they stand for none. The form
/// asks for one purpose, so of several the first listed is shown.
String? purposeOfEvents(Set<AlternativeComplianceEvent> events) =>
    purposesOfEvents(events).firstOrNull;

/// Every purpose [events] stand for, in the picker's order.
List<String> purposesOfEvents(Set<AlternativeComplianceEvent> events) {
  final standing = [
    for (final MapEntry(key: purpose, value: recorded)
        in flightPurposes.entries)
      if (recorded.isNotEmpty && events.containsAll(recorded))
        (purpose, recorded),
  ];
  return [
    for (final (purpose, recorded) in standing)
      // The combined check says it all, so not its two halves as well.
      if (!standing.any(
        (other) =>
            other.$2.length > recorded.length && other.$2.containsAll(recorded),
      ))
        purpose,
  ];
}

const _testNote =
    'Name the examiner, give the result and rating, and sign. A passed test '
    'or check counts as EASA PIC time once it is signed.';

/// Purposes that need more than the ordinary fields (§4B), and the note
/// explaining why — shown under the purpose picker and, when remarks are
/// still empty, as a warning under the remarks field.
const Map<String, String> flightPurposeNotes = {
  _refresher:
      'The instructor has to be named and sign (AMC1 FCL.050). This flight '
      'counts toward your SEP or TMG revalidation once signed.',
  _skillTest: _testNote,
  _ratingCheck: _testNote,
  _instrumentCheck: '$_testNote Use this for a basic instrument rating too.',
  _combinedCheck: _testNote,
  _mountainCheck: _testNote,
  _competence: _testNote,
  _faaPracticalTest:
      'Name the examiner and give the result and rating. A pass counts as '
      'your FAA flight review.',
  _faaPicCheck:
      'Name the examiner and give the result and rating. A pass counts toward '
      'the check that jets and two-pilot aircraft need, and as your FAA flight '
      'review.',
  _instrumentTraining: 'A remarks entry is mandatory under AMC1 FCL.050.',
};

/// Purposes administered by an examiner rather than an ordinary instructor —
/// drives whether the result and rating fields show.
bool purposeHasExaminer(String? purpose) => const {
  _skillTest,
  _ratingCheck,
  _instrumentCheck,
  _combinedCheck,
  _mountainCheck,
  _competence,
  _faaPracticalTest,
  _faaPicCheck,
}.contains(purpose);

/// Flown by instruments, or under a hood.
bool purposeIsInstrument(String? purpose) => const {
  _instrumentTraining,
  _instrumentCheck,
  _combinedCheck,
  _faaIpc,
}.contains(purpose);

bool purposeIsFlightReview(String? purpose) => purpose == _faaReview;

/// Whether how it ended is asked. An FAA review or proficiency check counts
/// toward currency only once endorsed (`§61.56(c)(2)`) or passed, whoever gave
/// it.
bool purposeAsksResult(String? purpose) =>
    purposeHasExaminer(purpose) ||
    purposeIsFlightReview(purpose) ||
    purpose == _faaIpc;

/// The result to keep when the purpose changes [from] one [to] another: an
/// answer to one question is not an answer to a different one.
AssessmentResult? resultAfterPurposeChange(
  AssessmentResult? result, {
  required String? from,
  required String? to,
}) =>
    purposeHasExaminer(from) == purposeHasExaminer(to) &&
        purposeIsFlightReview(from) == purposeIsFlightReview(to)
    ? result
    : null;

/// [result] in words, for an entry that records [events].
String assessmentResultText(
  AssessmentResult result,
  Set<AlternativeComplianceEvent> events,
) => purposeIsFlightReview(purposeOfEvents(events))
    ? result == AssessmentResult.passed
          ? 'Endorsed'
          : 'Not endorsed'
    : switch (result) {
        AssessmentResult.passed => 'Passed',
        AssessmentResult.partiallyPassed => 'Partially passed',
        AssessmentResult.failed => 'Failed',
      };

/// `§61.56(d)(1)`: an IPC also counts as the flight review, but only when an
/// examiner gave it. An ordinary instructor can give one too, so it is asked.
bool purposeAsksForFaaExaminer(String? purpose) => purpose == _faaIpc;
