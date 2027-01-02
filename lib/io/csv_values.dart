/// Reads the lengths of time, clock times and dates that logbook files hold.
///
/// Every function returns null for what it can't read, and never a nearby
/// value: a pilot who logged 1.5 hours and gets zero, or who typed the 45th
/// and gets the 14th of the next month, would not notice. The caller says so
/// for the row instead.
library;

import '../domain/model/flight_duration.dart';
import '../domain/model/utc_instant.dart';

/// [raw] as a length of time: `1:30`, `1.5`, `.5`, or `1,5` as most of Europe
/// writes it. Blank is no time at all. Each says by itself which it is, so a
/// file needn't keep to one of them. Spreadsheets add seconds to `1:30`.
FlightDuration? readDuration(String raw) {
  final text = raw.trim();
  if (text.isEmpty) return FlightDuration.zero;
  try {
    if (text.contains(':')) {
      return FlightDuration.parseHoursMinutes(_withoutZeroSeconds(text));
    }
    final decimal = text.replaceFirst(',', '.');
    return FlightDuration.parseDecimalHours(
      decimal.startsWith('.') ? '0$decimal' : decimal,
    );
  } on FormatException {
    return null;
  }
}

/// [raw] as a time of day: `14:05`, `1405` or `14:05:00`. A spreadsheet turns
/// `0905` into `905`, which can only be that.
({int hour, int minute})? readTimeOfDay(String raw) {
  final match = _timeOfDay.firstMatch(_withoutZeroSeconds(raw.trim()));
  if (match == null) return null;
  final hour = int.parse(match[1]!);
  final minute = int.parse(match[2]!);
  return hour > 23 || minute > 59 ? null : (hour: hour, minute: minute);
}

final _timeOfDay = RegExp(r'^(\d{1,2}):?(\d{2})$');

String _withoutZeroSeconds(String text) =>
    _hasZeroSeconds.hasMatch(text) ? text.substring(0, text.length - 3) : text;

final _hasZeroSeconds = RegExp(r'^\d+:\d{2}:00$');

/// The instant at these parts, or null where the calendar has no such day.
/// [UtcInstant.utc] would count on into the next month. A year must be written
/// in full: 26 is the year 26, not 2026.
UtcInstant? utcInstantFromParts(
  int year,
  int month,
  int day, {
  int hour = 0,
  int minute = 0,
}) {
  if (year < 1900 || year > 9999) return null;
  final instant = UtcInstant.utc(year, month, day, hour, minute);
  final read = instant.asUtcDateTime;
  return read.month == month &&
          read.day == day &&
          read.hour == hour &&
          read.minute == minute
      ? instant
      : null;
}

/// Why the night time of a row is not on its flight.
String nightTooLongNote(String source, String figure) =>
    'The night time in $source ($figure h) is longer than the flight, so it '
    'was not used. The app works it out from the route and times.';
