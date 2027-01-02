import 'calendar_date.dart';
import 'flight.dart';
import 'utc_instant.dart';

/// #29: which calendar date a flight belongs to in the logbook — the answer
/// to "a flight departing 23:40 UTC and arriving 01:10 UTC belongs to which
/// date?" See `docs/adr/0009-date-boundary-policy.md`: the date of
/// departure, in UTC — never the date of arrival, and never a local date,
/// since none is stored (rule 3).
///
/// The single place this truncation happens. List ordering, PDF pagination
/// and currency-window bucketing (none of which exist yet as of M1) must
/// all call this rather than reading [Flight.offBlocks] and truncating it
/// themselves, so the policy can never quietly diverge between them.
extension FlightLogbookDate on Flight {
  CalendarDate get logbookDate =>
      recordedDate ?? CalendarDate.fromUtcInstant(offBlocks!);

  /// Where the flight goes among others when they are put in order. Not a time
  /// of departure: one without times comes last on its day, as it does on the
  /// printed page.
  UtcInstant get logbookOrder =>
      offBlocks ??
      UtcInstant.utc(
        logbookDate.year,
        logbookDate.month,
        logbookDate.day,
        23,
        59,
      );
}
