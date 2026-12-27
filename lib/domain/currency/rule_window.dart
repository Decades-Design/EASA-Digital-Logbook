import '../model/calendar_date.dart';
import 'held_record.dart';

/// The window shapes #40 requires as distinct concepts: "3 in the
/// preceding 90 days" is a sliding rolling-day window; "24 calendar months"
/// is not "730 days" — it runs to the end of a specific month regardless of
/// which day of the month the anchor fell on.
///
/// [rollingMonths] is EASA's "during the last 24 months" and "in the last 2
/// years", from a date to the same date. Only the FAA counts whole months.
///
/// [sinceHeldRecord] has no length: everything after a document was issued
/// counts, for good (`FCL.105.A(b)(1)`).
enum WindowKind { rollingDays, calendarMonths, rollingMonths, sinceHeldRecord }

/// What a [RuleWindow] is measured relative to.
enum WindowAnchor {
  /// The date the rule is being evaluated as of — the ordinary case, and
  /// the only anchor a *rolling* recency rule (EASA/FAA passenger currency)
  /// ever uses.
  evaluationDate,

  /// A held record's expiry date, e.g. FCL.740.A's SEP revalidation window,
  /// which runs against the *rating's* expiry, not against today (#47). The
  /// window does not slide as the evaluation date changes; it is fixed once
  /// the anchoring record's expiry is known.
  heldRecordExpiry,

  /// The date a held record was issued, for [WindowKind.sinceHeldRecord].
  heldRecordIssue,
}

/// The `[start, end]` range a window resolves to for one evaluation —
/// occurrences dated within this range, inclusive at both ends, count
/// toward the requirement.
class DateRange {
  const DateRange(this.start, this.end);

  final CalendarDate start;
  final CalendarDate end;
}

/// A recency window, as #40 requires it expressible: a rolling number of
/// days, or a number of calendar months, optionally anchored to a held
/// record's expiry rather than to the evaluation date.
///
/// Two independent questions a window answers, kept as two methods rather
/// than folded into one, because they answer genuinely different things:
/// [rangeEndingAt] sums *multiple* occurrences backward from a reference
/// point (how the evaluator filters a flight set); [expiryFrom] projects
/// forward from a *single* occurrence (how a satisfied [RuleResult]'s
/// expiry date, and #44's forward projection, are computed).
class RuleWindow {
  const RuleWindow._({
    required this.kind,
    this.days,
    this.months,
    this.anchor = WindowAnchor.evaluationDate,
    this.anchorHeldRecordKind,
  });

  factory RuleWindow.rollingDays(int days) =>
      RuleWindow._(kind: WindowKind.rollingDays, days: days);

  factory RuleWindow.calendarMonths(
    int months, {
    WindowAnchor anchor = WindowAnchor.evaluationDate,
    String? anchorHeldRecordKind,
  }) {
    if (anchor == WindowAnchor.heldRecordExpiry &&
        anchorHeldRecordKind == null) {
      throw ArgumentError(
        'anchorHeldRecordKind is required when anchor is heldRecordExpiry',
      );
    }
    return RuleWindow._(
      kind: WindowKind.calendarMonths,
      months: months,
      anchor: anchor,
      anchorHeldRecordKind: anchorHeldRecordKind,
    );
  }

  factory RuleWindow.rollingMonths(int months) =>
      RuleWindow._(kind: WindowKind.rollingMonths, months: months);

  factory RuleWindow.sinceHeldRecord(String kind) => RuleWindow._(
    kind: WindowKind.sinceHeldRecord,
    anchor: WindowAnchor.heldRecordIssue,
    anchorHeldRecordKind: kind,
  );

  /// This window with [change] applied to the name of the document it is
  /// anchored to, if it is.
  RuleWindow withAnchorKind(String Function(String) change) => RuleWindow._(
    kind: kind,
    days: days,
    months: months,
    anchor: anchor,
    anchorHeldRecordKind: anchorHeldRecordKind == null
        ? null
        : change(anchorHeldRecordKind!),
  );

  final WindowKind kind;

  /// Set when [kind] is [WindowKind.rollingDays].
  final int? days;

  /// Set when [kind] is [WindowKind.calendarMonths] or
  /// [WindowKind.rollingMonths].
  final int? months;
  final WindowAnchor anchor;

  /// The [HeldRecord.kind] to anchor to, when [anchor] is
  /// [WindowAnchor.heldRecordExpiry] or [WindowAnchor.heldRecordIssue], and
  /// null otherwise.
  final String? anchorHeldRecordKind;

  /// The window's reference point: [evaluationDate] itself, or — for
  /// [WindowAnchor.heldRecordExpiry] — the matching [HeldRecord]'s expiry.
  ///
  /// Throws [StateError] naming the missing kind if no matching held record
  /// with an expiry is present: an expiry-anchored rule with nothing to
  /// anchor to is a configuration or data problem, not a state to silently
  /// treat as "not applicable".
  CalendarDate _referenceDate(
    CalendarDate evaluationDate,
    List<HeldRecord> heldRecords,
  ) {
    if (anchor != WindowAnchor.heldRecordExpiry) {
      return evaluationDate;
    }
    final recordKind = anchorHeldRecordKind!;
    // The latest one: a revalidated rating can be on file beside the entry
    // it replaced.
    CalendarDate? latest;
    for (final record in heldRecords) {
      final until = record.validUntil;
      if (record.kind == recordKind &&
          until != null &&
          (latest == null || until > latest)) {
        latest = until;
      }
    }
    if (latest != null) return latest;
    throw StateError(
      'Window anchors to held record kind "$recordKind" with an expiry, '
      'but no such record was supplied',
    );
  }

  /// The first issue of the document this window starts from.
  CalendarDate _issueDate(List<HeldRecord> heldRecords) {
    CalendarDate? first;
    for (final record in heldRecords) {
      if (record.kind == anchorHeldRecordKind &&
          (first == null || record.validFrom < first)) {
        first = record.validFrom;
      }
    }
    if (first != null) return first;
    throw StateError(
      'Window starts from held record kind "$anchorHeldRecordKind", but no '
      'such record was supplied',
    );
  }

  /// The range to sum qualifying occurrences across, ending at this
  /// window's reference point (see [_referenceDate]).
  ///
  /// A calendar-month window ending today starts on the *first* of its
  /// earliest month: §61.56(c) counts "since the beginning of the 24th
  /// calendar month before the month in which that pilot acts as pilot in
  /// command", and §61.57(c)(1) likewise counts whole months. This is the
  /// same reading [expiryFrom] projects forward. One anchored to a held
  /// record's expiry keeps the day of the month, because it measures back
  /// from that date rather than from a month.
  DateRange rangeEndingAt(
    CalendarDate evaluationDate, {
    required List<HeldRecord> heldRecords,
  }) {
    final end = _referenceDate(evaluationDate, heldRecords);
    final start = switch (kind) {
      WindowKind.rollingDays => end.addDays(-days!),
      WindowKind.calendarMonths => switch (anchor) {
        WindowAnchor.evaluationDate => _firstDayOfMonth(
          _shiftMonthOnly(end.year, end.month, -months!),
        ),
        WindowAnchor.heldRecordExpiry ||
        WindowAnchor.heldRecordIssue => end.addMonths(-months!),
      },
      WindowKind.rollingMonths => end.addMonths(-months!),
      WindowKind.sinceHeldRecord => _issueDate(heldRecords),
    };
    return DateRange(start, end);
  }

  /// The last date a single occurrence dated [occurrenceDate] still counts
  /// toward this window — the day recency lapses is the day after.
  ///
  /// For [WindowKind.calendarMonths] this is always the last day of the
  /// target month, never a day-of-month-preserving shift — "24 calendar
  /// months" is valid *through the end of* the 24th month regardless of
  /// which day of the month the occurrence fell on (#49).
  ///
  /// Null for [WindowKind.sinceHeldRecord], which nothing drops out of.
  CalendarDate? expiryFrom(CalendarDate occurrenceDate) {
    return switch (kind) {
      WindowKind.rollingDays => occurrenceDate.addDays(days!),
      WindowKind.calendarMonths => _lastDayOfMonth(
        _shiftMonthOnly(occurrenceDate.year, occurrenceDate.month, months!),
      ),
      WindowKind.rollingMonths => occurrenceDate.addMonths(months!),
      WindowKind.sinceHeldRecord => null,
    };
  }

  @override
  bool operator ==(Object other) =>
      other is RuleWindow &&
      other.kind == kind &&
      other.days == days &&
      other.months == months &&
      other.anchor == anchor &&
      other.anchorHeldRecordKind == anchorHeldRecordKind;

  @override
  int get hashCode =>
      Object.hash(kind, days, months, anchor, anchorHeldRecordKind);

  @override
  String toString() =>
      'RuleWindow(kind: $kind, days: $days, months: $months, '
      'anchor: $anchor, anchorHeldRecordKind: $anchorHeldRecordKind)';
}

bool _isLeapYear(int year) =>
    (year % 4 == 0 && year % 100 != 0) || year % 400 == 0;

int _daysInMonth(int year, int month) {
  const lengths = [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31];
  if (month == 2 && _isLeapYear(year)) {
    return 29;
  }
  return lengths[month - 1];
}

/// (year, month) shifted by [deltaMonths], normalising overflow/underflow
/// into year carries. Floor division, not truncating `~/`, so this is also
/// correct for a negative [deltaMonths] that crosses a year boundary — Dart's
/// `%` already returns a non-negative remainder against a positive divisor,
/// so `total - (total % 12)` is always the exact multiple of 12 at or below
/// `total`.
(int, int) _shiftMonthOnly(int year, int month, int deltaMonths) {
  final total = year * 12 + (month - 1) + deltaMonths;
  final remainder = total % 12;
  final newYear = (total - remainder) ~/ 12;
  return (newYear, remainder + 1);
}

/// The last day of the month [months] before [date]'s.
CalendarDate lastDayOfMonthBefore(CalendarDate date, int months) =>
    _lastDayOfMonth(_shiftMonthOnly(date.year, date.month, -months));

CalendarDate _firstDayOfMonth((int, int) yearMonth) {
  final (year, month) = yearMonth;
  return CalendarDate(year, month, 1);
}

CalendarDate _lastDayOfMonth((int, int) yearMonth) {
  final (year, month) = yearMonth;
  return CalendarDate(year, month, _daysInMonth(year, month));
}
