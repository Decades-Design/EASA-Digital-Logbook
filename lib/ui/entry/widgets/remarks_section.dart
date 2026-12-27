import 'package:flutter/material.dart';

import '../../widgets/neu.dart';
import '../../widgets/neu_field.dart';
import '../entry_form_types.dart';
import 'countersignature_block.dart';
import 'entry_section_label.dart';

/// §4B/§4C + §7 of docs/entry-form.md: the remarks textarea (AMC1 FCL.050
/// column 12), the mandatory-remarks nudge some purposes-of-flight force,
/// and the countersignature block — shown whenever the flight needs one
/// (receiving instruction, SPIC, or a claimed PICUS), never gated on
/// whether the entry is a draft.
class RemarksSection extends StatelessWidget {
  const RemarksSection({
    super.key,
    required this.controller,
    required this.remarksRequired,
    required this.showCountersignature,
    required this.sign,
    required this.onSignChanged,
    required this.signedAt,
  });

  final TextEditingController controller;

  /// The selected purpose of flight requires a remarks entry.
  final bool remarksRequired;

  final bool showCountersignature;
  final SignChoice sign;
  final ValueChanged<SignChoice> onSignChanged;
  final DateTime? signedAt;

  @override
  Widget build(BuildContext context) => EntrySection(
    label: 'Remarks',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        NeuTextField(
          label: 'Remarks and endorsements',
          controller: controller,
          maxLines: 3,
          textCapitalization: TextCapitalization.sentences,
          hint: remarksRequired
              ? 'Required for this purpose of flight'
              : 'Optional',
        ),
        if (remarksRequired && controller.text.isEmpty) ...[
          const SizedBox(height: 10),
          const NeuNote(
            'AMC1 FCL.050 requires an entry here. You can still save.',
          ),
        ],
        if (showCountersignature) ...[
          const SizedBox(height: 10),
          CountersignatureBlock(
            sign: sign,
            onSignChanged: onSignChanged,
            signedAt: signedAt,
          ),
        ],
      ],
    ),
  );
}
