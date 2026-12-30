import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_colors.dart';
import '../theme/app_typography.dart';
import 'neu.dart';

/// A label over a pressed-in box: every form field in the app.
///
/// The box holds whatever [child] is, a text field, a menu or a plain value
/// that [onTap] opens a picker for, so they all line up beside each other.
class NeuField extends StatefulWidget {
  const NeuField({
    super.key,
    required this.label,
    required this.child,
    this.onTap,
    this.below,
    this.padding = const EdgeInsets.symmetric(horizontal: 12),
  });

  final String label;
  final Widget child;
  final VoidCallback? onTap;

  /// A line under the box, such as "computed".
  final Widget? below;
  final EdgeInsetsGeometry padding;

  @override
  State<NeuField> createState() => _NeuFieldState();
}

class _NeuFieldState extends State<NeuField> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final content = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 46),
      child: Padding(
        padding: widget.padding,
        child: Align(
          alignment: Alignment.centerLeft,
          heightFactor: 1,
          child: widget.child,
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        // Read out as part of the box below instead.
        GestureDetector(
          onTap: widget.onTap,
          excludeFromSemantics: true,
          child: ExcludeSemantics(
            child: Text(
              widget.label,
              style: theme.textTheme.labelMedium?.copyWith(
                color: context.inkTiers.muted,
              ),
            ),
          ),
        ),
        const SizedBox(height: 6),
        Focus(
          canRequestFocus: false,
          skipTraversal: true,
          onFocusChange: (focused) => setState(() => _focused = focused),
          child: Semantics(
            label: widget.label,
            child: NeuWell(
              edge: true,
              edgeColor: _focused ? theme.colorScheme.primary : null,
              child: widget.onTap == null
                  ? content
                  : InkWell(onTap: widget.onTap, child: content),
            ),
          ),
        ),
        if (widget.below case final below?) ...[
          const SizedBox(height: 5),
          below,
        ],
      ],
    );
  }
}

/// The decoration of a text field whose box is drawn around it, by [NeuField]
/// or a search well.
InputDecoration bareInputDecoration({String? hint}) => InputDecoration(
  isDense: true,
  filled: false,
  counterText: '',
  border: InputBorder.none,
  enabledBorder: InputBorder.none,
  focusedBorder: InputBorder.none,
  contentPadding: EdgeInsets.zero,
  hintText: hint,
);

/// A [NeuField] the pilot types in.
class NeuTextField extends StatelessWidget {
  const NeuTextField({
    super.key,
    required this.label,
    required this.controller,
    this.hint,
    this.mono = false,
    this.maxLines = 1,
    this.maxLength,
    this.focusNode,
    this.keyboardType,
    this.textCapitalization = TextCapitalization.none,
    this.autocorrect = true,
    this.enableSuggestions = true,
    this.obscureText = false,
    this.autofillHints,
    this.inputFormatters,
    this.onTap,
    this.onChanged,
    this.trailing,
    this.below,
  });

  final String label;
  final TextEditingController controller;
  final String? hint;

  /// For codes and figures.
  final bool mono;
  final int maxLines;
  final int? maxLength;
  final FocusNode? focusNode;
  final TextInputType? keyboardType;
  final TextCapitalization textCapitalization;
  final bool autocorrect;
  final bool enableSuggestions;
  final bool obscureText;

  /// What a password manager may fill in here, from [AutofillHints].
  final List<String>? autofillHints;
  final List<TextInputFormatter>? inputFormatters;
  final VoidCallback? onTap;
  final ValueChanged<String>? onChanged;

  /// A small button inside the box, after the text.
  final Widget? trailing;
  final Widget? below;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final trailing = this.trailing;
    final field = TextField(
      controller: controller,
      focusNode: focusNode,
      keyboardType: keyboardType,
      textCapitalization: textCapitalization,
      autocorrect: autocorrect,
      enableSuggestions: enableSuggestions,
      obscureText: obscureText,
      autofillHints: autofillHints,
      inputFormatters: inputFormatters,
      maxLines: maxLines,
      maxLength: maxLength,
      onTap: onTap,
      onChanged: onChanged,
      style: mono
          ? AppMonoText.value(
              theme.colorScheme.onSurface,
              size: 14.5,
              weight: FontWeight.w600,
            )
          : theme.textTheme.bodyLarge,
      decoration: bareInputDecoration(
        hint: hint,
        // Inside the field rather than around it, so the whole box takes a tap.
      ).copyWith(contentPadding: const EdgeInsets.symmetric(vertical: 13)),
    );
    return NeuField(
      label: label,
      below: below,
      padding: EdgeInsets.only(left: 12, right: trailing == null ? 12 : 4),
      child: trailing == null
          ? field
          : Row(
              children: [
                Expanded(child: field),
                trailing,
              ],
            ),
    );
  }
}

/// A [NeuField] that opens a menu.
class NeuMenuField<T> extends StatelessWidget {
  const NeuMenuField({
    super.key,
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
    this.mono = false,
  });

  final String label;
  final T? value;

  /// Menu items in display order, value to label.
  final Map<T, String> options;
  final ValueChanged<T?> onChanged;
  final bool mono;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return NeuField(
      label: label,
      padding: const EdgeInsets.only(left: 12, right: 6),
      child: DropdownButtonFormField<T>(
        initialValue: value,
        isExpanded: true,
        icon: const Icon(Icons.expand_more, size: 20),
        // Inside the menu rather than around it, so the whole box takes a tap.
        decoration: bareInputDecoration().copyWith(
          contentPadding: const EdgeInsets.symmetric(vertical: 11),
        ),
        // With its colour spelled out: the menu's own items are not under this
        // field and would otherwise be nearly invisible in light mode.
        style: mono
            ? AppMonoText.value(
                theme.colorScheme.onSurface,
                size: 13.5,
                weight: FontWeight.w600,
              )
            : theme.textTheme.bodyLarge?.copyWith(
                color: theme.colorScheme.onSurface,
              ),
        items: [
          for (final entry in options.entries)
            DropdownMenuItem(
              value: entry.key,
              child: Text(entry.value, overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: onChanged,
      ),
    );
  }
}

/// A small icon button that fits inside a [NeuField].
class NeuFieldAction extends StatelessWidget {
  const NeuFieldAction({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    child: Semantics(
      button: true,
      child: InkWell(
        onTap: onPressed,
        customBorder: const CircleBorder(),
        child: SizedBox.square(
          dimension: 36,
          child: Icon(icon, size: 19, color: context.inkTiers.muted),
        ),
      ),
    ),
  );
}
