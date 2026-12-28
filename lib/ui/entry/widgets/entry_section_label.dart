import 'package:flutter/material.dart';

import '../../theme/app_colors.dart';
import '../../theme/app_typography.dart';
import '../../widgets/neu.dart';

/// The small uppercase mono label above a group of settings on the shorter
/// forms: aircraft, custom aerodrome, logbook filters.
class EntrySectionLabel extends StatelessWidget {
  const EntrySectionLabel(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text.toUpperCase(),
    style: AppMonoText.tag(context.inkTiers.muted).copyWith(letterSpacing: 1.4),
  );
}

/// One card of the flight entry form: a title with the accent dot, an optional
/// trailing note, then its fields.
class EntrySection extends StatelessWidget {
  const EntrySection({
    super.key,
    required this.label,
    required this.child,
    this.trailing,
  });

  final String label;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final surfaces = context.surfaces;
    return NeuCard(
      radius: 26,
      depth: NeuDepth.large,
      margin: const EdgeInsets.fromLTRB(18, 8, 18, 14),
      padding: const EdgeInsets.fromLTRB(18, 17, 18, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: surfaces.accentGradient,
                  boxShadow: [
                    BoxShadow(
                      color: surfaces.accentStart.withValues(alpha: 0.4),
                      blurRadius: 6,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        label,
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(
                              fontSize: 16.5,
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                    ),
                    ?trailing,
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }
}

/// Fields in rows of [columns], each row as tall as its tallest field. A short
/// last row keeps its fields the same width as the rows above.
class EntryGrid extends StatelessWidget {
  const EntryGrid({super.key, required this.children, this.columns = 2});

  final List<Widget> children;

  /// Fewer are used when the phone's text is large ([columnsThatFit]).
  final int columns;

  @override
  Widget build(BuildContext context) {
    final columns = columnsThatFit(context, this.columns);
    return Column(
      children: [
        for (var row = 0; row < children.length; row += columns) ...[
          if (row > 0) const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = row; i < row + columns; i++) ...[
                if (i > row) const SizedBox(width: 9),
                Expanded(
                  child: i < children.length
                      ? children[i]
                      : const SizedBox.shrink(),
                ),
              ],
            ],
          ),
        ],
      ],
    );
  }
}

/// The quiet line that explains a group of fields.
class EntryHint extends StatelessWidget {
  const EntryHint(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: Theme.of(
      context,
    ).textTheme.bodySmall?.copyWith(color: context.inkTiers.muted),
  );
}
