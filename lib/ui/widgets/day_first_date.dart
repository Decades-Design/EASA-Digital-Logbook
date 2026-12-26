import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../domain/model/calendar_date.dart';

/// `DD-MM-YYYY`, the form a date is typed and shown in. Display only: dates
/// are stored as [CalendarDate.toString]'s `YYYY-MM-DD`.
String formatDayFirst(CalendarDate date) =>
    '${date.day.toString().padLeft(2, '0')}-'
    '${date.month.toString().padLeft(2, '0')}-'
    '${date.year.toString().padLeft(4, '0')}';

/// Null for anything that is not a real day from 1900 on, including
/// `30-02-2025`.
CalendarDate? parseDayFirst(String text) {
  final match = RegExp(r'^(\d{2})-(\d{2})-(\d{4})$').firstMatch(text.trim());
  if (match == null) return null;
  final [day, month, year] = [
    for (var i = 1; i <= 3; i++) int.parse(match.group(i)!),
  ];
  final date = DateTime.utc(year, month, day);
  if (year < 1900 || date.month != month || date.day != day) return null;
  return CalendarDate(year, month, day);
}

/// Puts the dashes into a `DD-MM-YYYY` date as its digits are typed.
class DayFirstDateFormatter extends TextInputFormatter {
  const DayFirstDateFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    var text = newValue.text;
    var cursor = newValue.selection.end;
    if (cursor < 0) cursor = text.length;

    // A separator typed after a single digit completes it: `3-` is `03-`.
    final typedAtEnd =
        text.length > oldValue.text.length && cursor == text.length;
    if (typedAtEnd) {
      final short = RegExp(r'^((?:\d{2}-)?)(\d)[-/. ]$').firstMatch(text);
      if (short != null) {
        text = '${short.group(1)}0${short.group(2)}';
        cursor = text.length;
      }
    }

    final nonDigit = RegExp(r'\D');
    var digits = text.replaceAll(nonDigit, '');
    if (digits.length > 8) digits = digits.substring(0, 8);
    var digitsBeforeCursor = text
        .substring(0, cursor)
        .replaceAll(nonDigit, '')
        .length;
    if (digitsBeforeCursor > digits.length) digitsBeforeCursor = digits.length;

    final out = StringBuffer();
    var offset = 0;
    for (var i = 0; i < digits.length; i++) {
      if (i == 2 || i == 4) out.write('-');
      out.write(digits[i]);
      if (i + 1 == digitsBeforeCursor) offset = out.length;
    }
    // The dash appears as soon as the day or month is complete, but only
    // while typing forward: adding it back after a backspace would make it
    // impossible to delete past.
    if (typedAtEnd && (digits.length == 2 || digits.length == 4)) {
      out.write('-');
      offset = out.length;
    }
    return TextEditingValue(
      text: out.toString(),
      selection: TextSelection.collapsed(offset: offset),
    );
  }
}

/// [showDatePicker], with its typed-entry mode reading `DD-MM-YYYY`. The app
/// has no locale set, so the stock dialog takes `mm/dd/yyyy` and would read
/// 3 April typed as `03/04` as 4 March without complaint.
Future<DateTime?> showDayFirstDatePicker({
  required BuildContext context,
  required DateTime initialDate,
  required DateTime firstDate,
  required DateTime lastDate,
}) => showDatePicker(
  context: context,
  initialDate: initialDate,
  firstDate: firstDate,
  lastDate: lastDate,
  calendarDelegate: const _DayFirstCalendarDelegate(),
);

class _DayFirstCalendarDelegate extends GregorianCalendarDelegate {
  const _DayFirstCalendarDelegate();

  @override
  String formatCompactDate(DateTime date, MaterialLocalizations _) =>
      formatDayFirst(CalendarDate(date.year, date.month, date.day));

  /// Any separator, since the dialog's own field cannot insert dashes.
  @override
  DateTime? parseCompactDate(String? inputString, MaterialLocalizations _) {
    final match = RegExp(
      r'^(\d{1,2})[-/. ]?(\d{1,2})[-/. ]?(\d{4})$',
    ).firstMatch(inputString?.trim() ?? '');
    if (match == null) return null;
    final date = parseDayFirst(
      '${match.group(1)!.padLeft(2, '0')}-'
      '${match.group(2)!.padLeft(2, '0')}-${match.group(3)}',
    );
    return date == null ? null : DateTime(date.year, date.month, date.day);
  }

  @override
  String dateHelpText(MaterialLocalizations _) => 'DD-MM-YYYY';
}
