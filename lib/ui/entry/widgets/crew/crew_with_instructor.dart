import 'package:flutter/material.dart';

import '../../../../domain/model/calendar_date.dart';
import '../../../widgets/date_format.dart';
import '../../../widgets/licence_number_field.dart';
import '../../../widgets/neu.dart';
import '../../../widgets/neu_field.dart';
import '../../entry_form_types.dart';
import '../duration_field.dart';
import '../entry_segmented_choice.dart';
import '../entry_toggle_row.dart';
import 'crew_form_data.dart';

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
    const gap = SizedBox(height: 14);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        EntrySegmentedChoice<InstructorArrangement>(
          question: 'What was the arrangement?',
          options: [
            for (final arrangement in [
              InstructorArrangement.receivingInstruction,
              if (data.spicOffered) InstructorArrangement.inCommandObserving,
            ])
              (arrangement, arrangement.label),
          ],
          selected: data.arrangement,
          onChanged: data.onArrangementChanged,
        ),
        gap,
        NeuMenuField<String>(
          label: 'Purpose of flight',
          value: data.purpose,
          options: {for (final p in flightPurposes) p: p},
          onChanged: data.onPurposeChanged,
        ),
        if (flightPurposeNotes[data.purpose] case final note?) ...[
          const SizedBox(height: 10),
          NeuNote(note),
        ],
        gap,
        NeuTextField(
          label: 'Instructor name',
          controller: data.instructorNameController,
          textCapitalization: TextCapitalization.words,
        ),
        gap,
        LicenceNumberField(
          controller: data.instructorLicenceController,
          label: 'Instructor licence or certificate number',
        ),
        if (data.hasFaaLicence) ...[
          gap,
          NeuField(
            label: 'Certificate expiry',
            onTap: data.onPickInstructorCertExpiry,
            child: Text(
              expiry == null ? 'Not set' : _formatDate(context, expiry),
            ),
          ),
        ],
        if (purposeHasExaminer(data.purpose)) ...[
          gap,
          LicenceNumberField(
            controller: data.examinerNoController,
            label: 'Examiner no.',
            hint: 'e.g. UK.FE.1284',
          ),
          gap,
          EntrySegmentedChoice<String>(
            question: 'Result',
            options: const [
              ('Pass', 'Pass'),
              ('Partial', 'Partial'),
              ('Fail', 'Fail'),
            ],
            selected: data.result,
            onChanged: data.onResultChanged,
          ),
          gap,
          NeuTextField(
            label: 'Rating affected',
            hint: 'e.g. SEP (land)',
            controller: data.ratingAffectedController,
          ),
        ],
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
