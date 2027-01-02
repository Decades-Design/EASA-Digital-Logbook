import 'package:freezed_annotation/freezed_annotation.dart';

import '../model/calendar_date.dart';
import '../model/flight.dart';
import '../model/flight_duration.dart';
import '../model/flight_logbook_date.dart';

part 'starting_totals.freezed.dart';

/// What a pilot's earlier logbook added up to on the day they stopped using it
/// (#81), so that a career on paper counts without retyping every flight.
///
/// These are the pilot's own figures, copied from the last totals line. That is
/// why storing a "PIC" here does not break the rule against storing derived
/// quantities: there are no flights to derive it from.
///
/// They count towards totals only. Currency asks when something was flown,
/// which a total cannot say, so nothing in `currency/` reads this.
@freezed
abstract class StartingTotals with _$StartingTotals {
  const factory StartingTotals({
    /// The last day these figures include. A flight on or before it is already
    /// in them: see [covers].
    required CalendarDate upTo,

    /// Which logbook they come from, in the pilot's words.
    String? source,
    required FlightDuration totalTime,

    /// Null here and in the figures below means "not entered", never zero: a
    /// screen has to say so rather than show a total that is quietly too low.
    FlightDuration? solo,
    int? landingsDay,
    int? landingsNight,
    int? approaches,

    /// Never part of [totalTime]: a simulator session is not a flight.
    FlightDuration? simulatorTime,

    /// Jurisdiction id, then the name its projection gives the quantity. Kept
    /// apart per authority because the same career has, for example, one
    /// cross-country total under EASA rules and another under FAA rules.
    @Default({}) Map<String, Map<String, FlightDuration>> byJurisdiction,
  }) = _StartingTotals;

  const StartingTotals._();

  FlightDuration? figure(String jurisdictionId, String quantity) =>
      byJurisdiction[jurisdictionId]?[quantity];

  /// Whether [flight] is one of those already added up here. Counting it again
  /// is what importing older flights later would otherwise do.
  bool covers(Flight flight) => coversDate(flight.logbookDate);

  /// As [covers], for a simulator session, which has a date and no times.
  bool coversDate(CalendarDate date) => date <= upTo;
}
