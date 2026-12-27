import 'dart:math';

import 'package:flutter/material.dart';

import '../../theme/app_colors.dart';
import '../../widgets/neu.dart';

/// A question answered by one of a few big buttons. The crew question, the 4B
/// arrangement question and 4C's "who was in command"/"who was flying" all use
/// this rather than a dropdown, matching how docs/entry-form.md presents them
/// as buttons, not menus.
class EntrySegmentedChoice<T> extends StatelessWidget {
  const EntrySegmentedChoice({
    super.key,
    required this.question,
    required this.options,
    required this.selected,
    required this.onChanged,
  });

  final String question;
  final List<(T value, String label)> options;
  final T? selected;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) =>
          _build(context, _columns(context, constraints.maxWidth)),
    );
  }

  /// Three short answers fit on one line; anything else goes two by two. One
  /// below the other where that would break a word in the middle, as on a
  /// narrow phone or with large text.
  int _columns(BuildContext context, double width) {
    final columns = options.length == 3 ? 3 : 2;
    final available =
        (width - _gap * (columns - 1)) / columns - _Answer.widthBesideLabel;
    final painter = TextPainter(
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    );
    var widest = 0.0;
    for (final (_, label) in options) {
      for (final word in label.split(' ')) {
        painter
          ..text = TextSpan(
            text: word,
            style: DefaultTextStyle.of(
              context,
            ).style.merge(_Answer.labelStyle(context)),
          )
          ..layout();
        widest = max(widest, painter.width);
      }
    }
    painter.dispose();
    return widest.ceil() > available ? 1 : columns;
  }

  static const _gap = 8.0;

  Widget _build(BuildContext context, int columns) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          question,
          style: Theme.of(
            context,
          ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
        ),
        for (var row = 0; row < options.length; row += columns)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = row; i < row + columns; i++) ...[
                    if (i > row) const SizedBox(width: _gap),
                    Expanded(
                      child: i < options.length
                          ? _Answer(
                              label: options[i].$2,
                              selected: options[i].$1 == selected,
                              onTap: () => onChanged(options[i].$1),
                            )
                          : const SizedBox.shrink(),
                    ),
                  ],
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _Answer extends StatelessWidget {
  const _Answer({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  static const _padding = 4.0;
  static const _checkSize = 14.0;
  static const _checkGap = 3.0;

  /// The border, the padding and the check mark, whether or not it is
  /// selected, so that answering never rearranges the answers.
  static const widthBesideLabel = 2 + _padding * 2 + _checkSize + _checkGap;

  static TextStyle? labelStyle(BuildContext context) => Theme.of(
    context,
  ).textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700);

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final surfaces = context.surfaces;
    final ink = selected ? surfaces.onAccent : theme.colorScheme.onSurface;
    return Semantics(
      button: true,
      selected: selected,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: selected ? null : theme.colorScheme.surface,
          gradient: selected ? surfaces.accentGradient : null,
          border: Border.all(
            color: selected ? Colors.transparent : surfaces.edge,
          ),
          borderRadius: BorderRadius.circular(16),
          boxShadow: selected ? null : neuShadows(surfaces, NeuDepth.small),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(16),
            child: Container(
              constraints: const BoxConstraints(minHeight: 54),
              padding: const EdgeInsets.symmetric(
                horizontal: _padding,
                vertical: 9,
              ),
              alignment: Alignment.center,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Selection is never shown by colour alone.
                  if (selected) ...[
                    Icon(Icons.check, size: _checkSize, color: ink),
                    const SizedBox(width: _checkGap),
                  ],
                  Flexible(
                    child: Text(
                      label,
                      textAlign: TextAlign.center,
                      style: labelStyle(context)?.copyWith(color: ink),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
