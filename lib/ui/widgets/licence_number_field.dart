import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'neu_field.dart';

/// A licence, certificate or examiner number, such as `DE.FCL.12345`.
///
/// Phone keyboards treat the periods as sentence ends and add a space after
/// each one. Turning suggestions off stops most of them, and the formatter
/// removes the space from any that still insert it.
class LicenceNumberField extends StatelessWidget {
  const LicenceNumberField({
    required this.controller,
    required this.label,
    this.hint,
    this.onChanged,
    super.key,
  });

  final TextEditingController controller;
  final String label;
  final String? hint;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) => NeuTextField(
    controller: controller,
    label: label,
    hint: hint,
    onChanged: onChanged,
    mono: true,
    autocorrect: false,
    enableSuggestions: false,
    textCapitalization: TextCapitalization.characters,
    inputFormatters: [TextInputFormatter.withFunction(_removeSpaceAfterPeriod)],
  );
}

TextEditingValue _removeSpaceAfterPeriod(
  TextEditingValue _,
  TextEditingValue value,
) {
  final spaces = RegExp(r'(?<=\.)\s+');
  if (!spaces.hasMatch(value.text)) return value;
  final text = value.text.replaceAll(spaces, '');
  final end = value.selection.end;
  final offset = end < 0
      ? text.length
      : value.text.substring(0, end).replaceAll(spaces, '').length;
  return TextEditingValue(
    text: text,
    selection: TextSelection.collapsed(offset: offset),
  );
}
