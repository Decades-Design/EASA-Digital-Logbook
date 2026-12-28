import 'package:flutter/material.dart';

import '../../../domain/model/calendar_date.dart';
import '../../widgets/date_format.dart';
import '../entry_form_types.dart';
import 'entry_section_label.dart';
import 'entry_toggle_row.dart';

/// Always present when shown, never required to save (docs/entry-form.md
/// §4B/§4C, §8). Covers both the §4B instructor-received/SPIC case and the
/// §4C PICUS case — `NewFlightScreen` decides when to show it
/// (`crew == instructor || (crew == otherPilot && picus)`).
///
/// Uncountersigned SPIC/PICUS time is not creditable, and EASA dual counts but
/// is marked. See `flight_draft_mapper.dart`'s `_countersignature`, which returns
/// [CountersignatureStatus.pending] rather than silently treating a
/// deferred signature as valid.
class CountersignatureBlock extends StatelessWidget {
  const CountersignatureBlock({
    super.key,
    required this.sign,
    required this.onSignChanged,
    required this.signedAt,
  });

  final SignChoice sign;
  final ValueChanged<SignChoice> onSignChanged;
  final DateTime? signedAt;

  @override
  Widget build(BuildContext context) {
    final signed = sign == SignChoice.now;
    final signedAt = this.signedAt;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        EntryToggleRow(
          // A switch proves nothing, so it must not read as a check.
          label: 'I have the signature for this flight',
          subtitle: 'Never required to save',
          value: signed,
          onChanged: (value) =>
              onSignChanged(value ? SignChoice.now : SignChoice.defer),
        ),
        const SizedBox(height: 4),
        EntryHint(
          !signed
              ? 'Marked as unsigned. EASA dual time still counts. SPIC, PICUS '
                    'and FAA training do not count until signed.'
              : signedAt == null
              ? 'This is your own note. The app doesn\'t check it.'
              : 'This is your own note, made ${_formatSignedAt(context, signedAt)}. '
                    'The app doesn\'t check it.',
        ),
      ],
    );
  }
}

String _formatSignedAt(BuildContext context, DateTime signedAt) {
  final t = signedAt.toUtc();
  final hh = t.hour.toString().padLeft(2, '0');
  final mm = t.minute.toString().padLeft(2, '0');
  final date = context.dateFormat.format(CalendarDate(t.year, t.month, t.day));
  return '$date at $hh:${mm}Z';
}
