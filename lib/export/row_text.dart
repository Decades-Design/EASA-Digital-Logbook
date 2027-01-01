/// What the printed logbooks of different authorities word the same way.
library;

import '../domain/model/countersignature.dart';
import '../domain/model/flight.dart';
import '../domain/model/flight_duration.dart';
import '../domain/projection/projection_result.dart';

/// Only what may be logged. A PICUS claim nobody signed, or IFR time nobody
/// recorded, prints as nothing: the sheet asserts its figures to an
/// authority, and has no way to show one as pending.
FlightDuration creditedTime(ProjectionResult result, String name) {
  final quantity = result[name];
  return quantity != null && quantity.creditable
      ? quantity.value
      : FlightDuration.zero;
}

/// A phrase for each of [events] that [labels] names, in that order, such as
/// `Skill test, SEP(land), passed`.
List<String> eventRemarks(
  Map<AlternativeComplianceEvent, String> labels, {
  required Set<AlternativeComplianceEvent> events,
  required AssessmentResult? result,
  required String? rating,
}) {
  final ended = switch (result) {
    AssessmentResult.passed => 'passed',
    AssessmentResult.partiallyPassed => 'partially passed',
    AssessmentResult.failed => 'failed',
    null => null,
  };
  return [
    for (final MapEntry(key: event, value: label) in labels.entries)
      if (events.contains(event))
        [
          label,
          ?rating,
          // §61.56(c)(2): a review is endorsed, not passed.
          if (event != AlternativeComplianceEvent.faaFlightReview)
            ?ended
          else if (result != null)
            result == AssessmentResult.passed ? 'endorsed' : 'not endorsed',
        ].join(', '),
  ];
}

/// The remarks' countersignature line (#78), or null without one, the ordinary
/// case. Deliberately does not name why one applies (SPIC, PICUS, instruction):
/// that is a projection's conclusion. [credentialExpiry] is printed after the
/// number, for an authority that asks for it.
String? countersignatureLine(
  Countersignature? countersignature, {
  String? credentialExpiry,
}) {
  if (countersignature == null) return null;

  switch (countersignature.status) {
    case CountersignatureStatus.signed:
      final name = countersignature.signatoryName;
      final credential = countersignature.signatoryCredentialNumber;
      // Only the pilot's own statement: nobody signs in the app.
      const held = 'Signature held by pilot';
      final who = name == null ? held : '$held: $name';
      final details = [?credential, ?credentialExpiry].join(', ');
      return details.isEmpty ? who : '$who ($details)';
    case CountersignatureStatus.pending:
      return 'Countersignature pending';
    case CountersignatureStatus.refused:
      return 'Countersignature refused';
  }
}
