import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../widgets/app_sheet.dart';

/// The flying each authority has rules for that the app does not, by
/// jurisdiction id. A gap has to be said: a pilot who sees no row for their
/// helicopter rating would otherwise take it as nothing to do.
///
/// Take an entry out in the change that adds its rules.
const notCovered = {
  'eu.easa.part-fcl': [
    'Helicopters, gyroplanes, gliders, balloons, airships and powered-lift. '
        'Motor gliders are covered on an aeroplane licence, not on a sailplane '
        'licence (SPL)',
    'Student pilots, apart from the medical for flying solo',
    'Instructor and examiner certificates',
    'Flight test ratings',
    'Airline and commercial operations, including operator checks, evidence-'
        'based training and cruise relief',
    'Types that may share recent experience with each other',
  ],
  'us.faa.part61': [
    'Gliders, gyroplanes, weight-shift aircraft, powered parachutes, balloons '
        'and airships',
    'Rules only for helicopters',
    'Student pilots, apart from the medical for flying solo',
    'Sport and recreational pilots',
    'Flight instructors',
    'Airline and charter operations',
    'The 100 hours in class needed before towing gliders (§61.69(a)(2))',
    'Night vision goggles and enhanced vision systems',
    'BasicMed',
    'Second-in-command on a US domestic flight without a type rating',
    'The night alternative for crewed turbine aeroplanes (§61.57(e)(4))',
    "Limitations printed on a certificate, such as 'Night Flying Prohibited'",
    'Class and type ratings added to a §61.75 certificate by an FAA test. '
        'Currency still asks for the EASA rating',
  ],
};

/// Opens the list of what the app has no rules for under [jurisdictionId].
/// Nothing for an authority with no entry, which would claim full cover.
class NotCoveredButton extends StatelessWidget {
  const NotCoveredButton({
    super.key,
    required this.jurisdictionId,
    required this.label,
  });

  final String jurisdictionId;

  /// The licence's name, since the list is only about its rules.
  final String label;

  @override
  Widget build(BuildContext context) {
    final items = notCovered[jurisdictionId];
    if (items == null) return const SizedBox.shrink();
    return Center(
      child: TextButton(
        onPressed: () => showAppSheet<void>(
          context: context,
          showDragHandle: true,
          isScrollControlled: true,
          builder: (context) => _NotCoveredSheet(label: label, items: items),
        ),
        child: const Text("What isn't covered yet"),
      ),
    );
  }
}

class _NotCoveredSheet extends StatelessWidget {
  const _NotCoveredSheet({required this.label, required this.items});

  final String label;
  final List<String> items;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Not covered yet · $label', style: theme.textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(
              'The app has no currency rules for these. Check them against '
              'the regulation yourself.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: context.inkTiers.muted,
              ),
            ),
            for (final item in items)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('•  '),
                    Expanded(child: Text(item)),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
