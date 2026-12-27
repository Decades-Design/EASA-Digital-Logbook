import 'package:flutter/material.dart';

import '../../../../domain/model/calendar_date.dart';
import '../../../../domain/model/flight.dart';
import '../../../widgets/date_format.dart';
import '../../../widgets/licence_number_field.dart';
import '../../../widgets/neu.dart';
import '../../../widgets/neu_field.dart';
import '../../entry_form_types.dart';
import '../duration_field.dart';
import '../entry_segmented_choice.dart';
import '../entry_toggle_row.dart';
import 'crew_form_data.dart';
import 'rated_question.dart';

/// §4B. Both arrangements share the same field set; only the arrangement
/// choice itself changes what gets derived (Dual vs SPIC under EASA — see
/// `flight_draft_mapper.dart`). The countersignature block itself lives in
/// the remarks section (§7), not here — docs/entry-form.md places it
/// alongside §4C's PICUS countersignature under one "always present, never
/// required to save" block, gated on `crew == instructor || picus`.
class CrewWithInstructor extends StatelessWidget {
  const CrewWithInstructor({super.key, required this.data});

  final CrewFormData data;

  @override
  Widget build(BuildContext context) {
    final receiving =
        data.arrangement == InstructorArrangement.receivingInstruction;
    final expiry = data.instructorCertExpiry;
    final examined = purposeHasExaminer(data.purpose);
    final person = examined ? 'Examiner' : 'Instructor';
    const gap = SizedBox(height: 14);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        EntrySegmentedChoice<InstructorArrangement>(
          question: examined
              ? 'Who was in command?'
              : 'What was the arrangement?',
          options: [
            for (final arrangement in [
              InstructorArrangement.receivingInstruction,
              if (data.spicOffered) InstructorArrangement.inCommandObserving,
            ])
              (
                arrangement,
                !examined
                    ? arrangement.label
                    : arrangement == InstructorArrangement.inCommandObserving
                    ? 'Me'
                    : 'The examiner',
              ),
          ],
          selected: data.arrangement,
          onChanged: data.onArrangementChanged,
        ),
        if (!receiving && !examined) ...[
          gap,
          EntrySegmentedChoice<bool>(
            question: 'Were you flying as a student?',
            options: const [(true, 'Yes, as a student'), (false, 'No')],
            selected: data.studentPilot,
            onChanged: data.onStudentPilotChanged,
          ),
        ],
        gap,
        NeuMenuField<String>(
          label: 'Purpose of flight',
          value: data.purpose,
          options: {for (final p in flightPurposes.keys) p: p},
          onChanged: data.onPurposeChanged,
        ),
        if (flightPurposeNotes[data.purpose] case final note?) ...[
          const SizedBox(height: 10),
          NeuNote(note),
        ],
        gap,
        NeuTextField(
          label: '$person name',
          controller: data.instructorNameController,
          textCapitalization: TextCapitalization.words,
        ),
        gap,
        LicenceNumberField(
          controller: data.instructorLicenceController,
          label: '$person licence or certificate number',
        ),
        if (data.hasFaaLicence) ...[
          gap,
          NeuField(
            label: 'Certificate expiry or recency end date',
            onTap: data.onPickInstructorCertExpiry,
            child: Text(
              expiry == null ? 'Not set' : _formatDate(context, expiry),
            ),
          ),
        ],
        if (examined) ...[
          gap,
          EntrySegmentedChoice<AssessmentResult>(
            question: 'Result',
            options: const [
              (AssessmentResult.passed, 'Pass'),
              (AssessmentResult.partiallyPassed, 'Partial'),
              (AssessmentResult.failed, 'Fail'),
            ],
            selected: data.result,
            onChanged: data.onResultChanged,
          ),
          gap,
          NeuTextField(
            label: 'Rating tested',
            hint: 'e.g. SEP (land)',
            controller: data.ratingAffectedController,
          ),
        ],
        if (purposeAsksForFaaExaminer(data.purpose))
          EntryToggleRow(
            label: 'They were an FAA examiner',
            subtitle: 'The check then counts as your flight review too',
            value: data.givenByFaaExaminer,
            onChanged: (_) => data.onToggleGivenByFaaExaminer(),
          ),
        RatedQuestion(data: data),
        const SizedBox(height: 8),
        EntryToggleRow(
          label: 'I was sole manipulator',
          value: data.instructorSoleManipulator,
          onChanged: (_) => data.onToggleInstructorSoleManipulator(),
        ),
        if (!data.instructorSoleManipulator && receiving) ...[
          const SizedBox(height: 6),
          DurationField(
            label: 'My manipulation time',
            hoursController: data.instructorManipHoursController,
            minutesController: data.instructorManipMinutesController,
          ),
          const SizedBox(height: 6),
        ],
        EntryToggleRow(
          label: 'Passengers on board',
          value: data.instructorPassengers,
          onChanged: (_) => data.onToggleInstructorPassengers(),
        ),
      ],
    );
  }
}

String _formatDate(BuildContext context, DateTime d) =>
    context.dateFormat.format(CalendarDate(d.year, d.month, d.day));
