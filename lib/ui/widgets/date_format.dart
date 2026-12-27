import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../domain/model/calendar_date.dart';
import '../../domain/model/utc_instant.dart';

/// How dates are typed and shown, chosen in Settings. Display only: dates are
/// stored as [CalendarDate.toString]'s `YYYY-MM-DD`, and the printed logbook
/// keeps its own format.
///
/// All-numeric formats only, because the same one has to work for typing.
enum AppDateFormat {
  dayFirstDashes('DD-MM-YYYY'),
  dayFirstSlashes('DD/MM/YYYY'),
  dayFirstDots('DD.MM.YYYY'),
  monthFirst('MM/DD/YYYY'),
  yearFirst('YYYY-MM-DD');

  const AppDateFormat(this.pattern);

  /// Shown to the pilot, and the definition the rest of this enum reads.
  final String pattern;

  String get _separator => pattern.replaceAll(RegExp('[DMY]'), '')[0];

  List<String> get _parts => pattern.split(_separator);

  String format(CalendarDate date) => _parts
      .map(
        (part) => switch (part) {
          'DD' => date.day.toString().padLeft(2, '0'),
          'MM' => date.month.toString().padLeft(2, '0'),
          _ => date.year.toString().padLeft(4, '0'),
        },
      )
      .join(_separator);

  /// [instant]'s UTC date.
  String formatInstant(UtcInstant instant) =>
      format(CalendarDate.fromUtcInstant(instant));

  /// Null for anything that is not a real day from 1900 on, including
  /// 30 February. Any separator is accepted, and a day or month of one digit
  /// only when separators make it clear which it is.
  CalendarDate? parse(String text) {
    var pieces = text.trim().split(RegExp('[-/. ]'));
    if (pieces.length == 1 && pieces.single.length == 8) {
      var start = 0;
      pieces = [
        for (final part in _parts)
          pieces.single.substring(start, start += part.length),
      ];
    }
    if (pieces.length != 3) return null;
    final values = <String, int>{};
    for (final (i, part) in _parts.indexed) {
      final digits = part == 'YYYY' ? r'^\d{4}$' : r'^\d{1,2}$';
      if (!RegExp(digits).hasMatch(pieces[i])) return null;
      values[part] = int.parse(pieces[i]);
    }
    final (year, month, day) = (values['YYYY']!, values['MM']!, values['DD']!);
    final date = DateTime.utc(year, month, day);
    if (year < 1900 || date.month != month || date.day != day) return null;
    return CalendarDate(year, month, day);
  }
}

/// Hands the pilot's [AppDateFormat] to every screen; read it with
/// `context.dateFormat`. Without one, as in most widget tests, the default
/// applies.
class DateFormatScope extends InheritedWidget {
  const DateFormatScope({
    required this.format,
    required super.child,
    super.key,
  });

  final AppDateFormat format;

  @override
  bool updateShouldNotify(DateFormatScope oldWidget) =>
      format != oldWidget.format;
}

extension DateFormatContext on BuildContext {
  AppDateFormat get dateFormat =>
      dependOnInheritedWidgetOfExactType<DateFormatScope>()?.format ??
      AppDateFormat.dayFirstDashes;
}

/// Shown wherever a date for something that has already happened is refused.
const futureDateMessage = "This date hasn't happened yet";

/// Today where the pilot is, for dates read off a document: an examination, a
/// rating, a birth.
CalendarDate localToday([DateTime? now]) {
  final local = (now ?? DateTime.now()).toLocal();
  return CalendarDate(local.year, local.month, local.day);
}

/// Today in UTC, for flight dates, which are UTC like the times beside them.
/// Either side of midnight this is a day ahead of or behind [localToday].
CalendarDate utcToday([DateTime? now]) => CalendarDate.fromUtcInstant(
  UtcInstant.fromDateTime((now ?? DateTime.now()).toUtc()),
);

/// Puts the separators into a date as its digits are typed.
class DateTextFormatter extends TextInputFormatter {
  const DateTextFormatter(this.format);

  final AppDateFormat format;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final separator = format._separator;
    final lengths = [for (final part in format._parts) part.length];
    // How many digits come before each separator, e.g. 2 and 4.
    final breaks = [lengths[0], lengths[0] + lengths[1]];

    var text = newValue.text;
    var cursor = newValue.selection.end;
    if (cursor < 0) cursor = text.length;

    // A separator typed after a single digit completes it: `3-` is `03-`.
    final typedAtEnd =
        text.length > oldValue.text.length && cursor == text.length;
    if (typedAtEnd && RegExp(r'\d[-/. ]$').hasMatch(text)) {
      final pieces = text.substring(0, text.length - 1).split(separator);
      final last = pieces.length - 1;
      if (last < 3 && lengths[last] == 2 && pieces[last].length == 1) {
        pieces[last] = '0${pieces[last]}';
        text = pieces.join(separator);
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
      if (breaks.contains(i)) out.write(separator);
      out.write(digits[i]);
      if (i + 1 == digitsBeforeCursor) offset = out.length;
    }
    // The separator appears as soon as a part is complete, but only while
    // typing forward: adding it back after a backspace would make it
    // impossible to delete past.
    if (typedAtEnd && breaks.contains(digits.length)) {
      out.write(separator);
      offset = out.length;
    }
    return TextEditingValue(
      text: out.toString(),
      selection: TextSelection.collapsed(offset: offset),
    );
  }
}

/// [showDatePicker], with its typed-entry mode using the pilot's format. The
/// app has no locale set, so the stock dialog takes `mm/dd/yyyy` and would
/// read 3 April typed as `03/04` as 4 March without complaint.
///
/// Set [pastOnly] when [lastDate] is today because the event has already
/// happened, so that a later date typed here is refused with that reason. An
/// [initialDate] after [lastDate] opens on [lastDate].
Future<DateTime?> showAppDatePicker({
  required BuildContext context,
  required DateTime initialDate,
  required DateTime firstDate,
  required DateTime lastDate,
  bool pastOnly = false,
}) => showDatePicker(
  context: context,
  initialDate: initialDate.isAfter(lastDate) ? lastDate : initialDate,
  firstDate: firstDate,
  lastDate: lastDate,
  errorInvalidText: pastOnly ? futureDateMessage : null,
  calendarDelegate: _CalendarDelegate(context.dateFormat),
);

class _CalendarDelegate extends GregorianCalendarDelegate {
  const _CalendarDelegate(this.format);

  final AppDateFormat format;

  @override
  String formatCompactDate(DateTime date, MaterialLocalizations _) =>
      format.format(CalendarDate(date.year, date.month, date.day));

  @override
  DateTime? parseCompactDate(String? inputString, MaterialLocalizations _) {
    final date = format.parse(inputString ?? '');
    return date == null ? null : DateTime(date.year, date.month, date.day);
  }

  @override
  String dateHelpText(MaterialLocalizations _) => format.pattern;
}
