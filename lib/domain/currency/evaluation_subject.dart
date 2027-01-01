import '../model/aircraft.dart';
import '../repository/flight_read_repository.dart';
import '../repository/simulator_session_repository.dart';
import 'held_record.dart';

/// Everything [CurrencyRuleEvaluator.evaluate] needs about one pilot to
/// evaluate one [CurrencyRule] against them — a flight set plus held
/// documents, never just "a flight set" (#42's issue text says that, but a
/// document-validity or held-rating requirement has no flights in it at
/// all).
///
/// Hand-written, not `@freezed`: constructed fresh for each evaluation call
/// from data a repository already owns, with no need for `copyWith` or
/// value equality — the same reasoning as `PrimitiveRegistry`.
class EvaluationSubject {
  const EvaluationSubject({
    required this.flights,
    this.sessions = const [],
    this.referenceAircraft,
    this.multiPilotOperation,
    this.heldRecords = const [],
  });

  /// This pilot's flights, each paired with the aircraft it names — needed
  /// so [FlightCondition.aircraftMatch] can compare against
  /// [referenceAircraft].
  final List<FlightRecord> flights;

  /// This pilot's simulator sessions. Counted only by a requirement with a
  /// `Requirement.simulator`.
  final List<SimulatorSessionRecord> sessions;

  /// The aircraft a recency question is being asked about, e.g. "am I
  /// current to carry passengers in this aircraft" — null when the rule
  /// being evaluated has no [FlightCondition.aircraftMatch] condition and so
  /// never reads it.
  final Aircraft? referenceAircraft;

  /// The form of operation a recency question is being asked about. Null when
  /// the rule has no [FlightCondition.sameFormOfOperation] condition.
  final bool? multiPilotOperation;

  /// Medical certificates, ratings and other held documents — see
  /// `held_record.dart` for why this is the minimal, decoupled shape rather
  /// than the real pilot-record model.
  final List<HeldRecord> heldRecords;

  /// The same pilot, asked about [aircraft], and about [multiPilotOperation]
  /// where that is given.
  EvaluationSubject about(Aircraft? aircraft, {bool? multiPilotOperation}) =>
      EvaluationSubject(
        flights: flights,
        sessions: sessions,
        referenceAircraft: aircraft,
        multiPilotOperation: multiPilotOperation ?? this.multiPilotOperation,
        heldRecords: heldRecords,
      );
}
