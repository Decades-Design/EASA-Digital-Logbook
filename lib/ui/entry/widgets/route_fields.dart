import 'package:flutter/material.dart';

import '../../theme/app_colors.dart';
import '../../widgets/neu.dart';
import '../../widgets/neu_field.dart';

/// §1.2 of docs/entry-form.md, the upper half of the "Route and time" card.
/// Route is the full stop-by-stop list, never collapsed to a single "is
/// cross-country" figure — see CLAUDE.md rule 2. Any stop can be removed while
/// a departure and a destination would still be left.
class RouteFields extends StatelessWidget {
  const RouteFields({
    super.key,
    required this.legControllers,
    required this.legFocusNodes,
    required this.onAddStop,
    required this.onRemoveStop,
    required this.onPickLeg,
  });

  final List<TextEditingController> legControllers;

  /// Parallel to [legControllers], owned and disposed alongside it by the
  /// parent screen. Lets each field hand focus to the *next* leg once its
  /// four ICAO characters are typed, instead of leaving the pilot to tap
  /// across every field by hand.
  final List<FocusNode> legFocusNodes;
  final VoidCallback onAddStop;
  final ValueChanged<int> onRemoveStop;

  /// #63: opens the aerodrome picker for leg [index]. The text field stays
  /// the fast, primary path for a pilot who already knows the code —
  /// this is a supplementary way in for when they don't.
  final ValueChanged<int> onPickLeg;

  static const _gap = 9.0;

  @override
  Widget build(BuildContext context) {
    final last = legControllers.length - 1;
    return LayoutBuilder(
      builder: (context, constraints) {
        // The same three columns as the times underneath.
        final columns = columnsThatFit(context, 3);
        final width = (constraints.maxWidth - (columns - 1) * _gap) / columns;
        return Wrap(
          spacing: _gap,
          runSpacing: 12,
          crossAxisAlignment: WrapCrossAlignment.start,
          children: [
            for (var i = 0; i <= last; i++)
              SizedBox(
                width: width,
                child: NeuTextField(
                  key: ObjectKey(legControllers[i]),
                  label: i == 0 ? 'From' : (i == last ? 'To' : 'Via'),
                  controller: legControllers[i],
                  focusNode: legFocusNodes[i],
                  mono: true,
                  textCapitalization: TextCapitalization.characters,
                  autocorrect: false,
                  maxLength: 4,
                  hint: 'ICAO',
                  // A 4-character ICAO code is always complete at 4
                  // characters — advancing there, rather than waiting for the
                  // pilot to tap the next field by hand, is the whole point of
                  // a fixed-length identifier (docs/entry-form.md never
                  // expects a 3-character code to be topped up later).
                  onChanged: (value) {
                    if (value.length >= 4 && i < last) {
                      legFocusNodes[i + 1].requestFocus();
                    }
                  },
                  trailing: NeuFieldAction(
                    icon: Icons.search,
                    tooltip: 'Search for aerodrome',
                    onPressed: () => onPickLeg(i),
                  ),
                  below: last > 1 ? _RemoveLink(() => onRemoveStop(i)) : null,
                ),
              ),
            Padding(
              // Level with the boxes, past their labels.
              padding: const EdgeInsets.only(top: 22),
              child: NeuButton(
                label: '+ Leg',
                compact: true,
                onPressed: onAddStop,
              ),
            ),
          ],
        );
      },
    );
  }
}

class _RemoveLink extends StatelessWidget {
  const _RemoveLink(this.onTap);

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final link = context.surfaces.link;
    return Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Text(
            'Remove',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
              color: link,
              decoration: TextDecoration.underline,
              decorationColor: link,
            ),
          ),
        ),
      ),
    );
  }
}
