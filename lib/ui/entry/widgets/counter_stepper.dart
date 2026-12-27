import 'package:flutter/material.dart';

import '../../theme/app_colors.dart';
import '../../theme/app_typography.dart';
import '../../widgets/neu.dart';

/// The "− n +" counter used throughout §5 (take-offs/landings) and §6 (IR
/// currency: approach repeat count, holding-procedure count). Pre-filled
/// values are immediately editable with no confirmation gate
/// (docs/entry-form.md §5) — this widget is the primary interface, not an
/// override hidden behind a disclosure triangle.
class CounterStepper extends StatelessWidget {
  const CounterStepper({
    super.key,
    required this.title,
    required this.value,
    required this.onChanged,
    required this.label,
    this.minimum = 0,
    this.maximum,
  });

  /// Shown above the counter.
  final String title;
  final int value;
  final ValueChanged<int> onChanged;
  final int minimum;
  final int? maximum;

  /// What this stepper counts, lowercase and without "count" — e.g. "day
  /// take-offs", "holding procedures". #66: read into each button's own
  /// `tooltip` ("Decrease day take-offs") since a bare +/- icon otherwise
  /// announces nothing to a screen reader beyond "button".
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          title,
          style: theme.textTheme.labelMedium?.copyWith(
            color: context.inkTiers.muted,
          ),
        ),
        const SizedBox(height: 6),
        NeuWell(
          radius: 26,
          padding: const EdgeInsets.all(6),
          child: Row(
            children: [
              NeuIconButton(
                icon: Icons.remove,
                size: 40,
                outlined: true,
                tooltip: 'Decrease $label',
                color: theme.colorScheme.primary,
                onPressed: value > minimum ? () => onChanged(value - 1) : null,
              ),
              Expanded(
                child: Text(
                  '$value',
                  textAlign: TextAlign.center,
                  style: AppMonoText.value(
                    theme.colorScheme.onSurface,
                    size: 19,
                    weight: FontWeight.w600,
                  ),
                ),
              ),
              NeuIconButton(
                icon: Icons.add,
                size: 40,
                outlined: true,
                tooltip: 'Increase $label',
                color: theme.colorScheme.primary,
                onPressed: maximum == null || value < maximum!
                    ? () => onChanged(value + 1)
                    : null,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
