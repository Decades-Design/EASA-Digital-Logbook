import 'flight.dart';
import 'flight_logbook_date.dart';
import 'utc_instant.dart';

/// A question of the flight form that matters only to some authorities. Each
/// profile in `assets/jurisdictions/` lists the ones it needs answered, and the
/// form leaves out what no licence of the pilot needs.
enum FlightQuestion {
  /// [Flight.offBlocks] and [Flight.onBlocks]. Where no licence needs them, a
  /// flight can be logged with [Flight.recordedTotal] instead.
  blockTimes('block_times'),

  /// [Flight.prePlannedNavigation].
  prePlannedRoute('pre_planned_route'),

  /// [Flight.ifrFlightPlanFiled] and [Flight.ifrTime].
  ifr('ifr'),

  /// `PilotCapacity.ratedForAircraft`.
  ratedForAircraft('rated_for_aircraft'),

  /// `PilotCapacity.safetyPilotTime`.
  safetyPilotTime('safety_pilot_time'),
  overflownPoints('overflown_points'),

  /// [Flight.ownPowerMovement].
  ownPower('own_power'),

  /// [Flight.nightCurrencyTakeoffs] and [Flight.nightCurrencyLandings].
  nightCurrencyWindow('night_currency_window'),

  /// [Flight.actualInstrumentTime] and [Flight.simulatedInstrumentTime].
  instrumentTime('instrument_time'),

  /// Approaches, holds and tracking.
  instrumentProcedures('instrument_procedures');

  const FlightQuestion(this.id);

  /// The name in the profiles and in the database.
  final String id;

  /// Throws [ArgumentError] for a name this version does not know.
  static FlightQuestion byId(String id) => values.firstWhere(
    (q) => q.id == id,
    orElse: () => throw ArgumentError.value(id, 'id', 'no such question'),
  );
}

/// The questions in [asked] that [flight] was never asked and that an answer
/// still changes something for on [today].
///
/// Night landings count for 90 days (`§61.57(b)`) and approaches for six
/// calendar months (`§61.57(c)`), so older flights need no answer about them.
Set<FlightQuestion> openQuestions(
  Flight flight, {
  required Set<FlightQuestion> asked,
  required UtcInstant today,
}) {
  final now = today.asUtcDateTime;
  bool since(DateTime first) =>
      !flight.logbookOrder.asUtcDateTime.isBefore(first);
  return {
    for (final question in flight.notAsked)
      if (asked.contains(question))
        if (switch (question) {
          FlightQuestion.nightCurrencyWindow =>
            flight.takeoffs.nightFullStop +
                        flight.takeoffs.nightTouchAndGo +
                        flight.landings.nightFullStop >
                    0 &&
                since(now.subtract(const Duration(days: 91))),
          FlightQuestion.instrumentProcedures => since(
            DateTime.utc(now.year, now.month - 6),
          ),
          FlightQuestion.blockTimes => flight.offBlocks == null,
          _ => true,
        })
          question,
  };
}

/// [imported] with the questions outside [asked] that its file left open marked
/// as never asked. Files have columns for instrument time, approaches and
/// holds, so an empty one is an answer.
Flight markNotAsked(Flight imported, Set<FlightQuestion> asked) {
  final capacity = imported.capacity;
  return imported.copyWith(
    notAsked: {
      for (final question in FlightQuestion.values)
        if (!asked.contains(question) &&
            switch (question) {
              FlightQuestion.blockTimes => imported.offBlocks == null,
              FlightQuestion.prePlannedRoute => !imported.prePlannedNavigation,
              FlightQuestion.ifr =>
                !imported.ifrFlightPlanFiled && imported.ifrTime == null,
              // In command without another pilot, it follows from the ratings.
              FlightQuestion.ratedForAircraft =>
                capacity.ratedForAircraft == null &&
                    (capacity.instructor != null ||
                        capacity.otherPilotRole != null ||
                        !capacity.commandAuthority),
              FlightQuestion.safetyPilotTime =>
                capacity.safetyPilotTime == null &&
                    capacity.otherPilotRole != null,
              FlightQuestion.overflownPoints =>
                imported.overflownPoints.isEmpty,
              FlightQuestion.ownPower => imported.ownPowerMovement == null,
              FlightQuestion.nightCurrencyWindow =>
                imported.nightCurrencyLandings == null,
              FlightQuestion.instrumentTime ||
              FlightQuestion.instrumentProcedures => false,
            })
          question,
    },
  );
}

/// [flight] with the "nothing of the kind" answer to [question] recorded: no
/// for a question with a yes or no, none for one that asks how much or where.
Flight answerNo(Flight flight, FlightQuestion question) =>
    _answered(flight, question, yes: false);

/// As [answerNo], for the questions where a yes needs nothing more.
Flight answerYes(Flight flight, FlightQuestion question) {
  assert(
    question == FlightQuestion.prePlannedRoute ||
        question == FlightQuestion.ratedForAircraft,
  );
  return _answered(flight, question, yes: true);
}

Flight _answered(Flight flight, FlightQuestion question, {required bool yes}) {
  final answered = flight.copyWith(
    notAsked: flight.notAsked.difference({question}),
  );
  // The other facts already hold "none" where nobody was asked.
  return switch (question) {
    FlightQuestion.prePlannedRoute => answered.copyWith(
      prePlannedNavigation: yes,
    ),
    FlightQuestion.ratedForAircraft => answered.copyWith(
      capacity: answered.capacity.copyWith(ratedForAircraft: yes),
    ),
    FlightQuestion.nightCurrencyWindow => answered.copyWith(
      nightCurrencyTakeoffs: 0,
      nightCurrencyLandings: 0,
    ),
    _ => answered,
  };
}
