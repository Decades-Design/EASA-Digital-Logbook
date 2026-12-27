import 'utc_instant.dart';

/// A calendar date with no time-of-day component — year, month, day only.
///
/// Exists because `lib/domain/` bans a raw `DateTime` (rule 3,
/// `tool/check_domain_types.dart`) and several facts genuinely are dates,
/// not instants: a flight's logbook date (#29 — see
/// `flight_logbook_date.dart` and `docs/adr/0009-date-boundary-policy.md`),
/// and, eventually, a licence or countersignature's credential expiry,
/// today provisionally typed as [UtcInstant] with a "a proper calendar-date
/// type is #29's territory" note on it.
class CalendarDate implements Comparable<CalendarDate> {
  const CalendarDate(this.year, this.month, this.day);

  /// [instant]'s calendar date **in UTC** — the only timezone `lib/domain/`
  /// ever reads a date against (rule 3, ADR-0002). Never a local date:
  /// nothing in this codebase stores one to read.
  factory CalendarDate.fromUtcInstant(UtcInstant instant) {
    final utc = instant.asUtcDateTime;
    return CalendarDate(utc.year, utc.month, utc.day);
  }

  final int year;
  final int month;
  final int day;

  /// Parses a zero-padded `YYYY-MM-DD` string — the exact form [toString]
  /// produces. Throws [FormatException] naming [source] if malformed.
  factory CalendarDate.parse(String source) {
    final match = _pattern.firstMatch(source);
    if (match == null) {
      throw FormatException('Not a valid YYYY-MM-DD calendar date', source);
    }
    return CalendarDate(
      int.parse(match.group(1)!),
      int.parse(match.group(2)!),
      int.parse(match.group(3)!),
    );
  }

  static final RegExp _pattern = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$');

  /// This date shifted by [days] days; negative moves backward.
  ///
  /// Pure integer calendar arithmetic (Fliegel & van Flandern's Julian day
  /// number algorithm) rather than `DateTime`, which `lib/domain/` may not
  /// name at all — rule 3, `tool/check_domain_types.dart`.
  CalendarDate addDays(int days) {
    final jdn = _toJulianDayNumber(year, month, day) + days;
    return _fromJulianDayNumber(jdn);
  }

  /// This date shifted by [months] calendar months, keeping the day of the
  /// month and clamping it to the target month's last day (31 January plus
  /// one month is 28 or 29 February).
  ///
  /// How EU law counts a period in months: it ends on "the same date as the
  /// day from which the period runs" (Regulation (EEC, Euratom) No 1182/71,
  /// Article 3(2)(c)). FAA calendar months run to the end of the month
  /// instead -- `RuleWindow.expiryFrom` does that.
  CalendarDate addMonths(int months) {
    final total = year * 12 + (month - 1) + months;
    final newMonth = total % 12 + 1;
    final newYear = (total - total % 12) ~/ 12;
    final leap = (newYear % 4 == 0 && newYear % 100 != 0) || newYear % 400 == 0;
    const lengths = [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31];
    final last = newMonth == 2 && leap ? 29 : lengths[newMonth - 1];
    return CalendarDate(newYear, newMonth, day > last ? last : day);
  }

  /// Number of days from [other] to this date — positive when this date is
  /// later, negative when earlier. The inverse of [addDays]:
  /// `other.addDays(this.differenceInDays(other)) == this`.
  int differenceInDays(CalendarDate other) =>
      _toJulianDayNumber(year, month, day) -
      _toJulianDayNumber(other.year, other.month, other.day);

  static int _toJulianDayNumber(int y, int m, int d) {
    final a = (14 - m) ~/ 12;
    final y2 = y + 4800 - a;
    final m2 = m + 12 * a - 3;
    return d +
        (153 * m2 + 2) ~/ 5 +
        365 * y2 +
        y2 ~/ 4 -
        y2 ~/ 100 +
        y2 ~/ 400 -
        32045;
  }

  static CalendarDate _fromJulianDayNumber(int jdn) {
    final a = jdn + 32044;
    final b = (4 * a + 3) ~/ 146097;
    final c = a - (146097 * b) ~/ 4;
    final d = (4 * c + 3) ~/ 1461;
    final e = c - (1461 * d) ~/ 4;
    final m = (5 * e + 2) ~/ 153;
    final day = e - (153 * m + 2) ~/ 5 + 1;
    final month = m + 3 - 12 * (m ~/ 10);
    final year = 100 * b + d - 4800 + (m ~/ 10);
    return CalendarDate(year, month, day);
  }

  @override
  int compareTo(CalendarDate other) {
    if (year != other.year) {
      return year.compareTo(other.year);
    }
    if (month != other.month) {
      return month.compareTo(other.month);
    }
    return day.compareTo(other.day);
  }

  bool operator <(CalendarDate other) => compareTo(other) < 0;

  bool operator <=(CalendarDate other) => compareTo(other) <= 0;

  bool operator >(CalendarDate other) => compareTo(other) > 0;

  bool operator >=(CalendarDate other) => compareTo(other) >= 0;

  @override
  bool operator ==(Object other) =>
      other is CalendarDate &&
      year == other.year &&
      month == other.month &&
      day == other.day;

  @override
  int get hashCode => Object.hash(year, month, day);

  @override
  String toString() =>
      '${year.toString().padLeft(4, '0')}-'
      '${month.toString().padLeft(2, '0')}-'
      '${day.toString().padLeft(2, '0')}';
}
