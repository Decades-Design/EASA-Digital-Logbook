import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../theme/app_colors.dart';
import '../../theme/app_typography.dart';
import '../../widgets/neu_field.dart';

/// A compact hours/minutes entry, for durations that are typed directly
/// rather than derived — manipulation time (§4B, §4C), and the
/// instrument-time fields in §6.
class DurationField extends StatelessWidget {
  const DurationField({
    super.key,
    required this.label,
    required this.hoursController,
    required this.minutesController,
    this.blockTimeText,
    this.onFillFromBlock,
    this.career = false,
    this.onChanged,
    this.below,
  });

  final String label;
  final TextEditingController hoursController;
  final TextEditingController minutesController;

  /// The current block time, formatted as `H:MM` (e.g. `2:15`) — shown in
  /// the fill button's tooltip so the pilot can see what one tap will
  /// enter without having to scroll up to the times first.
  final String? blockTimeText;

  /// Fills [hoursController]/[minutesController] with the flight's block
  /// time in one tap. Null hides the button — either the caller doesn't
  /// offer the shortcut for this field (manipulation time is, by
  /// definition, usually *less* than the whole flight), or block time
  /// isn't known yet.
  final VoidCallback? onFillFromBlock;

  /// For a figure built up over years rather than on one flight: room for
  /// thousands of hours, dashes instead of zeros while empty because blank
  /// means unknown, and decimal hours can be typed in the hours box. The
  /// caller turns those into hours and minutes.
  final bool career;
  final ValueChanged<String>? onChanged;
  final Widget? below;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ink = context.inkTiers;

    Widget box(
      TextEditingController controller,
      String hint, {
      bool decimal = false,
    }) => IntrinsicWidth(
      child: TextField(
        controller: controller,
        onChanged: onChanged,
        keyboardType: TextInputType.numberWithOptions(decimal: decimal),
        inputFormatters: [
          decimal
              ? FilteringTextInputFormatter.allow(RegExp('[0-9.,]'))
              : FilteringTextInputFormatter.digitsOnly,
          LengthLimitingTextInputFormatter(decimal ? 8 : 2),
        ],
        style: AppMonoText.value(
          theme.colorScheme.onSurface,
          size: 14.5,
          weight: FontWeight.w600,
        ),
        decoration: bareInputDecoration(
          hint: hint,
        ).copyWith(contentPadding: const EdgeInsets.symmetric(vertical: 13)),
      ),
    );

    Widget unit(String text) => Padding(
      padding: const EdgeInsets.only(left: 2, right: 5),
      child: Text(
        text,
        style: theme.textTheme.bodySmall?.copyWith(color: ink.muted),
      ),
    );

    return NeuField(
      label: label,
      below: below,
      padding: const EdgeInsets.only(left: 12, right: 5),
      child: Row(
        children: [
          // Shrinks rather than overflows beside the button on a narrow phone
          // or at a large text size.
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Row(
                children: [
                  box(hoursController, career ? '–' : '0', decimal: career),
                  unit('h'),
                  box(minutesController, career ? '–' : '00'),
                  unit('m'),
                ],
              ),
            ),
          ),
          if (onFillFromBlock != null)
            Tooltip(
              message: blockTimeText != null
                  ? 'Fill with block time ($blockTimeText)'
                  : 'Fill with block time',
              child: InkWell(
                onTap: onFillFromBlock,
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 12,
                  ),
                  child: Text(
                    'BLOCK',
                    style: AppMonoText.tag(theme.colorScheme.primary),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
