import 'package:easa_digital_log/domain/model/flight.dart';
import 'package:easa_digital_log/export/row_text.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'a flight review is endorsed where a check is passed (§61.56(c)(2))',
    () {
      List<String> printed(AssessmentResult? result) => eventRemarks(
        const {
          AlternativeComplianceEvent.faaFlightReview: 'Review',
          AlternativeComplianceEvent.faaInstrumentProficiencyCheck: 'IPC',
        },
        events: const {
          AlternativeComplianceEvent.faaFlightReview,
          AlternativeComplianceEvent.faaInstrumentProficiencyCheck,
        },
        result: result,
        rating: null,
      );
      expect(printed(AssessmentResult.passed), [
        'Review, endorsed',
        'IPC, passed',
      ]);
      expect(printed(AssessmentResult.failed), [
        'Review, not endorsed',
        'IPC, failed',
      ]);
      expect(printed(null), ['Review', 'IPC']);
    },
  );
}
