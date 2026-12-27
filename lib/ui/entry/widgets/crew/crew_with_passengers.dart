import 'package:flutter/material.dart';

import '../entry_section_label.dart';

/// §4D. No fields — selecting this path is the assertion that passengers
/// were carried and no other pilot was aboard; command is self by
/// definition. Night passenger carriage is derived elsewhere (passengers
/// aboard + night time > 0), never asked here.
class CrewWithPassengers extends StatelessWidget {
  const CrewWithPassengers({super.key});

  @override
  Widget build(BuildContext context) => const EntryHint(
    'Passengers aboard, no other pilot. Command is you by definition.',
  );
}
